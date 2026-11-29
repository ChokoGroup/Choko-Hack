/* Clear retained menu pixels without changing the display mode. */
#undef _TIME_BITS
#define _TIME_BITS 32
#include <fcntl.h>
#include <linux/fb.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

extern int old_ioctl(int, unsigned long, ...);
__asm__(".symver old_ioctl,ioctl@GLIBC_2.4");

int main(int argc, char **argv)
{
    int screen = open("/dev/fb0", O_RDWR);
    if (screen < 0)
        return 1;

    struct fb_fix_screeninfo info;
    if (old_ioctl(screen, FBIOGET_FSCREENINFO, &info) < 0 ||
        !info.smem_len || info.smem_len > 64 * 1024 * 1024) {
        close(screen);
        return 1;
    }

    void *pixels = mmap(NULL, info.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, screen, 0);
    if (pixels == MAP_FAILED) {
        close(screen);
        return 1;
    }
    memset(pixels, 0, info.smem_len);
    munmap(pixels, info.smem_len);
    if (argc == 2 && strcmp(argv[1], "--blank") == 0)
        old_ioctl(screen, FBIOBLANK, FB_BLANK_POWERDOWN);
    close(screen);
    return 0;
}
