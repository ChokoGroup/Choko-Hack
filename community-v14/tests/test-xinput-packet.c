#include <assert.h>
#include <stdio.h>
#include "xinput-packet.h"

static void check(int x, int y, unsigned keys, unsigned expected, unsigned right_trigger)
{
    uint8_t report[XINPUT_PACKET_SIZE];
    xinput_packet(report, x, y, keys);
    assert(report[0] == 0 && report[1] == XINPUT_PACKET_SIZE);
    assert((unsigned)(report[2] | (report[3] << 8)) == expected);
    assert(report[4] == 0 && report[5] == right_trigger);
    for (unsigned i = 6; i < XINPUT_PACKET_SIZE; i++)
        assert(report[i] == 0);
}

int main(void)
{
    check(127, 127, 0, 0, 0);
    check(128, 128, 0, 0, 0);
    check(0, 0, 0, 0x0005, 0);
    check(255, 0, 0, 0x0009, 0);
    check(0, 255, 0, 0x0006, 0);
    check(255, 255, 0, 0x000a, 0);
    const unsigned mappings[] = {0x4000, 0x8000, 0x0200, 0x1000, 0x2000, 0, 0x0010, 0x0020};
    for (unsigned i = 0; i < 8; i++)
        check(127, 127, 1u << i, mappings[i], i == 5 ? 255 : 0);
    check(255, 0, 255, 0xf239, 255);
    check(255, 0, 255u & ~(1u << 5), 0xf239, 0);
    puts("PASS directions, all controls, right-trigger release, and simultaneous inputs");
    return 0;
}
