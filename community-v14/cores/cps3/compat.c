/* Bridge new cross-toolchain symbols to the CHA's older glibc. */
#define _GNU_SOURCE
#include <stdarg.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/random.h>

unsigned char __libc_single_threaded = 0;
extern long old_strtol(const char *, char **, int);
extern unsigned long old_strtoul(const char *, char **, int);
extern int old_ioctl(int, unsigned long, ...);
__asm__(".symver old_strtol,strtol@GLIBC_2.4");
__asm__(".symver old_strtoul,strtoul@GLIBC_2.4");
__asm__(".symver old_ioctl,ioctl@GLIBC_2.4");

long __isoc23_strtol(const char *text, char **end, int base)
{
    return old_strtol(text, end, base);
}

unsigned long __isoc23_strtoul(const char *text, char **end, int base)
{
    return old_strtoul(text, end, base);
}

uint32_t arc4random(void)
{
    uint32_t result;
    ssize_t bytes = getrandom(&result, sizeof(result), 0);
    if (bytes != (ssize_t)sizeof(result)) abort();
    return result;
}

int __ioctl_time64(int fd, unsigned long request, ...)
{
    va_list args;
    va_start(args, request);
    void *argument = va_arg(args, void *);
    va_end(args);
    return old_ioctl(fd, request, argument);
}
