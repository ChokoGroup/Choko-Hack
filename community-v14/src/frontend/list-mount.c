#define _GNU_SOURCE
#include <sched.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <unistd.h>
#include "list-framebuffer.h"

int main(int argc, char **argv)
{
    if (argc < 2)
        return 125;
    if (argc==3 && !strcmp(argv[1],"--show-frame")) {
        size_t length;
        const struct ChaListFrame *frame=cha_frame_open(argv[2],&length);
        if (!frame) return 1;
        bool displayed=cha_fb_show(frame);
        munmap((void *)frame,length);
        return displayed ? 0 : 1;
    }
    if (unshare(CLONE_NEWNS) || mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL)) {
        perror("CHA list mount namespace");
        return 125;
    }
    if (!strcmp(argv[1], "--probe"))
        return 0;
    execv(argv[1], argv + 1);
    perror(argv[1]);
    return 125;
}
