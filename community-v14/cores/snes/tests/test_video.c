/* SPDX-License-Identifier: MIT */
#include <assert.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#define RETRO_LOG_ERROR 3
static unsigned calls, duplicates;
static uint16_t result[256 * 224];
static void (*log_cb)(int, const char *, ...) = NULL;
static void video_cb(const void *data, unsigned w, unsigned h, size_t pitch)
{
    assert(w == 256 && h == 224 && pitch == 512);
    calls++;
    if (data) memcpy(result, data, sizeof(result));
    else duplicates++;
}
#include "../src/cha_video.h"

static uint16_t reference_average(uint16_t a, uint16_t b)
{
    return ((((a >> 11) + (b >> 11)) / 2) << 11)
        | (((((a >> 5) & 63) + ((b >> 5) & 63)) / 2) << 5)
        | (((a & 31) + (b & 31)) / 2);
}
int main(void)
{
    unsigned x, y, i;
    uint16_t *input = malloc(512 * 512 * sizeof(uint16_t));
    assert(input);
    for (i = 0; i < 65536; i++)
        assert(cha_average_rgb565(i, (i * 351 + 345) & 65535)
               == reference_average(i, (i * 351 + 345) & 65535));
    for (i = 0; i < 512 * 512; i++) input[i] = (uint16_t)(i * 47);
    cha_video_refresh(input, 256, 224, 512);
    assert(!memcmp(result, input, sizeof(result)));
    cha_video_refresh(input, 256, 224, 1024);
    for (y = 0; y < 224; y++)
        assert(!memcmp(result + y * 256, input + y * 512, 512));
    cha_video_refresh(input, 512, 448, 1024);
    for (y = 0; y < 224; y++) for (x = 0; x < 256; x++)
        assert(result[y * 256 + x]
               == reference_average(input[y * 2 * 512 + x * 2],
                                    input[y * 2 * 512 + x * 2 + 1]));
    cha_video_refresh(input, 256, 239, 1024);
    for (y = 0; y < 224; y++)
        assert(!memcmp(result + y * 256, input + (y * 239 / 224) * 512, 512));
    cha_video_refresh(NULL, 512, 448, 1024);
    cha_video_refresh(input, 513, 224, 1026);
    cha_video_refresh(input, 256, 513, 512);
    cha_video_refresh(input, 256, 224, 511);
    cha_video_refresh(input, 0, 224, 512);
    assert(duplicates == 5 && calls == 9);
    free(input);
    return 0;
}
