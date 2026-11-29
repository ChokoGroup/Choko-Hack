/* Keep the loading picture on scanout until SDL submits its rendered frame. */
#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include <drm/drm.h>
#include <errno.h>
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include "list-handoff-trace.h"

#ifndef CHA_KMS_CALL
extern int cha_kms_ioctl(int,unsigned long,...);
__asm__(".symver cha_kms_ioctl,ioctl@GLIBC_2.4");
#define CHA_KMS_CALL cha_kms_ioctl
#endif

static int kms_ioctl(int fd,unsigned long request,void *data)
{
    int result;
    do {
        result=CHA_KMS_CALL(fd,request,data);
    } while (result<0 && (errno==EINTR || errno==EAGAIN));
    return result;
}

static bool same_display(int fd,const struct drm_mode_crtc *wanted,
                         const struct drm_mode_crtc *active)
{
    if (!active->mode_valid || !active->fb_id || active->x || active->y ||
        wanted->mode.flags!=active->mode.flags ||
        memcmp(&wanted->mode,&active->mode,offsetof(struct drm_mode_modeinfo,vrefresh)))
        return false;

    /* The CHA has one HDMI connector and one active display pipeline. Use
       the unchanged mode only if we can confirm that exact output. */
    uint32_t connector=0, crtc=0;
    struct drm_mode_card_res resources={
        .connector_id_ptr=(uintptr_t)&connector,.count_connectors=1,
        .crtc_id_ptr=(uintptr_t)&crtc,.count_crtcs=1
    };
    if (kms_ioctl(fd,DRM_IOCTL_MODE_GETRESOURCES,&resources) ||
        resources.count_connectors!=1 || resources.count_crtcs!=1 ||
        !connector || crtc!=wanted->crtc_id)
        return false;
    const uint32_t *requested_connector=(const void *)(uintptr_t)wanted->set_connectors_ptr;
    return connector==*requested_connector;
}

static bool active_mode_matches(int fd,const struct drm_mode_crtc *wanted,
                                struct drm_mode_crtc *active)
{
    if (!wanted || !wanted->mode_valid || !wanted->fb_id || wanted->x || wanted->y ||
        wanted->count_connectors!=1 || !wanted->set_connectors_ptr) {
        cha_handoff_note("KMS request cannot use a flip");
        return false;
    }
    *active=(struct drm_mode_crtc){.crtc_id=wanted->crtc_id};
    if (kms_ioctl(fd,DRM_IOCTL_MODE_GETCRTC,active) || !active->mode_valid || !active->fb_id) {
        cha_handoff_note("KMS has no active framebuffer to flip");
        return false;
    }
    if (!same_display(fd,wanted,active)) {
        cha_handoff_note("KMS timing or output does not match");
        return false;
    }
    return true;
}

static bool flip_rendered_frame(int fd,const struct drm_mode_crtc *wanted)
{
    struct drm_mode_crtc active;
    if (!active_mode_matches(fd,wanted,&active)) return false;
    if (active.fb_id==wanted->fb_id) return true;
    struct drm_mode_crtc_page_flip flip={.crtc_id=wanted->crtc_id,.fb_id=wanted->fb_id};
    if (kms_ioctl(fd,DRM_IOCTL_MODE_PAGE_FLIP,&flip)) {
        char message[64];
        snprintf(message,sizeof(message),"KMS flip rejected errno=%d",errno);
        cha_handoff_note(message);
        return false;
    }

    /* SDL's no-vsync path calls SETCRTC again for the actual drawn frame.
       It does not own a page-flip event for that request. */
    union drm_wait_vblank wait={.request={.type=_DRM_VBLANK_RELATIVE,.sequence=1}};
    cha_handoff_note(kms_ioctl(fd,DRM_IOCTL_WAIT_VBLANK,&wait) ?
                     "KMS flip queued but refresh wait failed" : "KMS flip succeeded at refresh");
    return true;
}

static struct {
    bool tried, waiting;
    int fd;
    uint32_t connector;
    struct drm_mode_crtc mode;
} handoff;

int drmIoctl(int fd,unsigned long request,void *data)
{
    if (!handoff.tried && request==DRM_IOCTL_MODE_SETCRTC) {
        handoff.tried=true;
        cha_handoff_note("SDL requested initial KMS mode update");
        struct drm_mode_crtc active;
        const struct drm_mode_crtc *asked=data;
        if (active_mode_matches(fd,asked,&active) && active.fb_id!=asked->fb_id) {
            /* SDL 2.0.9 swaps a second time for initial setup, then queues
               the earlier buffer with the contents it actually rendered. */
            handoff.fd=fd;
            handoff.mode=*asked;
            handoff.connector=*(const uint32_t *)(uintptr_t)asked->set_connectors_ptr;
            handoff.mode.set_connectors_ptr=(uintptr_t)&handoff.connector;
            handoff.waiting=true;
            cha_handoff_note("KMS held loading frame during SDL setup");
            return 0;
        }
        cha_handoff_note("SDL using its usual modeset");
    } else if (handoff.waiting && fd==handoff.fd && data) {
        if (request==DRM_IOCTL_MODE_PAGE_FLIP) {
            const struct drm_mode_crtc_page_flip *flip=data;
            if (flip->crtc_id==handoff.mode.crtc_id) {
                handoff.waiting=false;
                if (!kms_ioctl(fd,request,data)) {
                    cha_handoff_note("KMS queued SDL rendered frame without modeset");
                    return 0;
                }
                cha_handoff_note("KMS rendered frame rejected, restoring SDL setup");
                handoff.mode.fb_id=flip->fb_id;
                int setup=kms_ioctl(fd,DRM_IOCTL_MODE_SETCRTC,&handoff.mode);
                if (setup) return setup;
                return kms_ioctl(fd,request,data);
            }
        } else if (request==DRM_IOCTL_MODE_SETCRTC) {
            const struct drm_mode_crtc *asked=data;
            if (asked->crtc_id==handoff.mode.crtc_id) {
                handoff.waiting=false;
                if (flip_rendered_frame(fd,asked)) return 0;
            }
        }
    }
    return kms_ioctl(fd,request,data);
}

__attribute__((constructor)) static void handoff_init(void)
{
    cha_handoff_note("KMS handoff library loaded");
}
