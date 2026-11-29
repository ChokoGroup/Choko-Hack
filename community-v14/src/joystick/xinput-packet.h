#ifndef CHA_XINPUT_PACKET_H
#define CHA_XINPUT_PACKET_H

#include <stdint.h>

enum { XINPUT_PACKET_SIZE = 20 };

static inline void xinput_packet(uint8_t packet[XINPUT_PACKET_SIZE],
                                 int x, int y, unsigned buttons)
{
    /* Input bits are D, E, F, A, B, C, Start, Coin.
     * Physical button 3 (C) is encoded separately as the right trigger. */
    static const uint16_t mapping[] = {
        0x4000, 0x8000, 0x0200, 0x1000, 0x2000, 0, 0x0010, 0x0020,
    };
    uint16_t keys = 0;
    /* The stock input reader uses 0 and 255 for the digital endpoints. */
    if (x == 0) keys |= 0x0004;
    if (x == 255) keys |= 0x0008;
    if (y == 0) keys |= 0x0001;
    if (y == 255) keys |= 0x0002;
    for (unsigned i = 0; i < sizeof(mapping) / sizeof(mapping[0]); i++)
        if (buttons & (1u << i)) keys |= mapping[i];

    for (unsigned i = 0; i < XINPUT_PACKET_SIZE; i++)
        packet[i] = 0;
    packet[1] = XINPUT_PACKET_SIZE;
    packet[2] = (uint8_t)keys;
    packet[3] = (uint8_t)(keys >> 8);
    if (buttons & (1u << 5))
        packet[5] = UINT8_MAX;
}

#endif
