#include <assert.h>
#include <drm/drm.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

static struct drm_mode_crtc active;
static unsigned sets, flips, waits, last_set;
static bool fail_flip, multiple_outputs;

static int fake_ioctl(int fd,unsigned long request,void *data)
{
    assert(fd==7);
    switch (request) {
    case DRM_IOCTL_MODE_GETCRTC:
        assert(((struct drm_mode_crtc *)data)->crtc_id==active.crtc_id);
        *(struct drm_mode_crtc *)data=active;
        return 0;
    case DRM_IOCTL_MODE_GETRESOURCES: {
        struct drm_mode_card_res *res=data;
        *(uint32_t *)(uintptr_t)res->connector_id_ptr=2;
        *(uint32_t *)(uintptr_t)res->crtc_id_ptr=active.crtc_id;
        res->count_connectors=multiple_outputs?2:1;
        return 0;
    }
    case DRM_IOCTL_MODE_PAGE_FLIP: {
        const struct drm_mode_crtc_page_flip *flip=data;
        assert(flip->crtc_id==active.crtc_id && flip->fb_id==5);
        ++flips;
        if (fail_flip) {
            fail_flip=false;
            errno=EINVAL;
            return -1;
        }
        active.fb_id=flip->fb_id;
        return 0;
    }
    case DRM_IOCTL_WAIT_VBLANK:
        assert(((union drm_wait_vblank *)data)->request.sequence==1);
        ++waits;
        return 0;
    case DRM_IOCTL_MODE_SETCRTC:
        last_set=((struct drm_mode_crtc *)data)->fb_id;
        active.fb_id=last_set;
        ++sets;
        return 0;
    default:
        return 12;
    }
}

#define CHA_KMS_CALL fake_ioctl
#include "../src/frontend/kms-handoff.c"

int main(void)
{
    uint32_t connector=2;
    struct drm_mode_crtc request={
        .crtc_id=1,.fb_id=4,.mode_valid=1,.count_connectors=1,
        .set_connectors_ptr=(uintptr_t)&connector,
        .mode={.clock=148500,.hdisplay=1920,.vdisplay=1080}
    };
    active=request;
    active.fb_id=3;
    struct drm_mode_crtc seen;
    assert(drmIoctl(7,0,NULL)==12);
    active.mode.clock=74250;
    assert(!active_mode_matches(7,&request,&seen));
    active.mode=request.mode;
    active.mode_valid=0;
    assert(!active_mode_matches(7,&request,&seen));
    active.mode_valid=1;
    connector=3;
    assert(!active_mode_matches(7,&request,&seen));
    connector=2;
    multiple_outputs=true;
    assert(!active_mode_matches(7,&request,&seen));
    multiple_outputs=false;
    assert(!flips && !waits);
    struct drm_mode_crtc_page_flip frame={.crtc_id=1,.fb_id=5,.flags=DRM_MODE_PAGE_FLIP_EVENT};
    assert(drmIoctl(7,DRM_IOCTL_MODE_SETCRTC,&request)==0);
    assert(!sets && !flips && active.fb_id==3);
    assert(drmIoctl(7,DRM_IOCTL_MODE_PAGE_FLIP,&frame)==0);
    assert(!sets && flips==1 && active.fb_id==5 && !waits);

    active.fb_id=3;
    memset(&handoff,0,sizeof(handoff));
    assert(drmIoctl(7,DRM_IOCTL_MODE_SETCRTC,&request)==0);
    fail_flip=true;
    assert(drmIoctl(7,DRM_IOCTL_MODE_PAGE_FLIP,&frame)==0);
    assert(sets==1 && last_set==5 && flips==3 && active.fb_id==5);

    active.fb_id=3;
    memset(&handoff,0,sizeof(handoff));
    assert(drmIoctl(7,DRM_IOCTL_MODE_SETCRTC,&request)==0);
    request.fb_id=5;
    assert(drmIoctl(7,DRM_IOCTL_MODE_SETCRTC,&request)==0);
    assert(sets==1 && flips==4 && waits==1 && active.fb_id==5);
    puts("PASS the loading framebuffer stays until SDL flips its rendered frame, with modeset fallback");
}
