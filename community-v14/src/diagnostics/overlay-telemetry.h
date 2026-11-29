#ifndef CHA_OVERLAY_TELEMETRY_H
#define CHA_OVERLAY_TELEMETRY_H
#include <stdint.h>

struct OverlaySample {
    unsigned valid_speed, speed_percent;
    unsigned longest_frame_ms;
    unsigned valid_audio, min_audio_ms, audio_clears;
};

int overlay_full(void);
struct OverlaySample overlay_sample(uint32_t elapsed_ms);

#endif
