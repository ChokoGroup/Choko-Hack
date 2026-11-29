#ifndef CHA_FEL_SHORTCUT_H
#define CHA_FEL_SHORTCUT_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>

static inline socklen_t fel_socket_address(struct sockaddr_un *address)
{
    static const char name[] = "cha-fel-confirm-v1";
    memset(address, 0, sizeof(*address));
    address->sun_family = AF_UNIX;
    memcpy(address->sun_path + 1, name, sizeof(name) - 1);
    return offsetof(struct sockaddr_un, sun_path) + sizeof(name);
}

static inline uint32_t fel_monotonic_ms(void)
{
    struct timespec time;
    if (clock_gettime(CLOCK_MONOTONIC, &time))
        return 0;
    return (uint32_t)time.tv_sec * 1000u + (uint32_t)(time.tv_nsec / 1000000);
}
#endif
