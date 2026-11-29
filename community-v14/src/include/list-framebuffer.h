#ifndef CHA_LIST_FRAMEBUFFER_H
#define CHA_LIST_FRAMEBUFFER_H

#include <fcntl.h>
#include <linux/fb.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#if defined(__arm__)
extern int cha_frame_ioctl(int, unsigned long, ...);
__asm__(".symver cha_frame_ioctl,ioctl@GLIBC_2.4");
#else
#define cha_frame_ioctl ioctl
#endif

struct ChaListFrame {
    uint32_t width, height;
    uint32_t pixels[];
};

static inline size_t cha_frame_size(uint32_t w,uint32_t h)
{
    if (w<320 || w>1920 || h<190 || h>1080) return 0;
    return sizeof(struct ChaListFrame)+(size_t)w*h*sizeof(uint32_t);
}

static inline const struct ChaListFrame *cha_frame_open(const char *path,size_t *length)
{
    int fd=open(path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
    if (fd<0) return NULL;
    struct ChaListFrame size;
    ssize_t got=read(fd,&size,sizeof(size));
    size_t expected=got==sizeof(size)?cha_frame_size(size.width,size.height):0;
    const struct ChaListFrame *frame=NULL;
    if (expected && lseek(fd,0,SEEK_END)==(off_t)expected) {
        void *map=mmap(NULL,expected,PROT_READ,MAP_SHARED,fd,0);
        if (map!=MAP_FAILED) {
            frame=map;
            *length=expected;
        }
    }
    close(fd);
    return frame;
}

static inline bool cha_fb_field(struct fb_bitfield field,unsigned bits)
{
    return !field.msb_right && field.length<=8 && field.offset<=bits &&
           field.length<=bits-field.offset;
}

static inline uint32_t cha_fb_channel(unsigned value,struct fb_bitfield field)
{
    return field.length ? ((value*((1u<<field.length)-1u)+127)/255)<<field.offset : 0;
}

static inline bool cha_fb_copy(void *dst,const struct fb_fix_screeninfo *fixed,
                               const struct fb_var_screeninfo *var,const struct ChaListFrame *frame)
{
    unsigned w=frame->width,h=frame->height;
    unsigned depth=var->bits_per_pixel, pixel_bytes=depth/8;
    if (!cha_frame_size(w,h) || w!=var->xres || h!=var->yres || var->nonstd ||
        (depth!=16 && depth!=32) || fixed->type!=FB_TYPE_PACKED_PIXELS ||
        fixed->visual!=FB_VISUAL_TRUECOLOR || fixed->line_length%pixel_bytes ||
        !var->red.length || !var->green.length || !var->blue.length ||
        !cha_fb_field(var->red,depth) || !cha_fb_field(var->green,depth) ||
        !cha_fb_field(var->blue,depth) || !cha_fb_field(var->transp,depth))
        return false;
    uint64_t start=(uint64_t)var->yoffset*fixed->line_length+(uint64_t)var->xoffset*pixel_bytes;
    if (((uint64_t)var->xoffset+w)*pixel_bytes>fixed->line_length ||
        start+(uint64_t)(h-1)*fixed->line_length+(size_t)w*pixel_bytes>fixed->smem_len)
        return false;

    unsigned char *row=(unsigned char *)dst+start;
    bool xrgb=depth==32 && !var->transp.length &&
        var->red.offset==16 && var->red.length==8 && var->green.offset==8 &&
        var->green.length==8 && var->blue.offset==0 && var->blue.length==8;
    for (unsigned y=0;y<h;++y,row+=fixed->line_length) {
        const uint32_t *src=frame->pixels+(size_t)y*w;
        if (xrgb) {
            memcpy(row,src,(size_t)w*4);
            continue;
        }
        for (unsigned x=0;x<w;++x) {
            uint32_t pixel=src[x];
            uint32_t packed=cha_fb_channel((pixel>>16)&255,var->red) |
                            cha_fb_channel((pixel>>8)&255,var->green) |
                            cha_fb_channel(pixel&255,var->blue) |
                            cha_fb_channel(255,var->transp);
            if (depth==32) ((uint32_t *)row)[x]=packed;
            else ((uint16_t *)row)[x]=(uint16_t)packed;
        }
    }
    return true;
}

static inline bool cha_fb_show(const struct ChaListFrame *frame)
{
    int fd=open("/dev/fb0",O_RDWR|O_CLOEXEC);
    if (fd<0) return false;
    struct fb_fix_screeninfo fixed;
    struct fb_var_screeninfo var;
    bool displayed=false;
    if (!cha_frame_ioctl(fd,FBIOGET_FSCREENINFO,&fixed) &&
        !cha_frame_ioctl(fd,FBIOGET_VSCREENINFO,&var) &&
        fixed.smem_len && fixed.smem_len<=64*1024*1024) {
        void *map=mmap(NULL,fixed.smem_len,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
        if (map!=MAP_FAILED) {
            displayed=cha_fb_copy(map,&fixed,&var,frame);
            munmap(map,fixed.smem_len);
        }
    }
    close(fd);
    return displayed;
}

#endif
