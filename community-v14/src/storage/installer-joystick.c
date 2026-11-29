#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int player_one(void)
{
    for (unsigned i = 0; i < 32; ++i) {
        char name[32];
        snprintf(name, sizeof name, "/dev/input/event%u", i);
        int fd = open(name, O_RDONLY | O_NONBLOCK);
        if (fd < 0)
            continue;
        struct input_id id;
        if (!ioctl(fd, EVIOCGID, &id) && id.bustype == BUS_USB &&
            id.vendor == 0x1c5a && id.product == 0x0024)
            return fd;
        close(fd);
    }
    return -1;
}

static char selection(const struct input_event *event)
{
    if (event->type == EV_KEY && event->value == 1 &&
        event->code >= BTN_JOYSTICK && event->code < BTN_JOYSTICK + 6)
        return '0' + event->code - BTN_JOYSTICK;
    if (event->type == EV_ABS && event->code == ABS_X)
        return event->value == 0 ? 'L' : event->value == 255 ? 'R' : 0;
    if (event->type == EV_ABS && event->code == ABS_Y)
        return event->value == 0 ? 'U' : event->value == 255 ? 'D' : 0;
    return 0;
}

static long elapsed_ms(const struct timespec *start)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (now.tv_sec - start->tv_sec) * 1000 + (now.tv_nsec - start->tv_nsec) / 1000000;
}

int main(void)
{
    int fd = player_one();
    if (fd < 0) {
        struct timespec delay = {1, 0};
        nanosleep(&delay, NULL);
        return 0;
    }
    struct timespec start;
    clock_gettime(CLOCK_MONOTONIC, &start);
    struct pollfd input = {.fd = fd, .events = POLLIN};
    for (;;) {
        long remaining = 1000 - elapsed_ms(&start);
        if (remaining <= 0)
            break;
        int ready = poll(&input, 1, (int)remaining);
        if (ready < 0 && errno == EINTR)
            continue;
        if (ready <= 0 || !(input.revents & POLLIN))
            break;
        struct input_event event;
        if (read(fd, &event, sizeof event) != sizeof event)
            break;
        char key = selection(&event);
        if (key) {
            putchar(key);
            break;
        }
    }
    close(fd);
    return 0;
}
