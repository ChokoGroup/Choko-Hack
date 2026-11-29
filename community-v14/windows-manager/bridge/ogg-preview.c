#include <stdint.h>
#include <stdio.h>
#include <wchar.h>
#include "stb_vorbis.c"

/* Stream preview audio to a conventional PCM WAV for Windows SoundPlayer. */
int wmain(int argc, wchar_t **argv)
{
    if (argc != 3)
        return 2;
    FILE *input = _wfopen(argv[1], L"rb");
    if (!input)
        return 1;
    int error = 0;
    stb_vorbis *decoder = stb_vorbis_open_file(input, 1, &error, NULL);
    if (!decoder)
        return 1;
    stb_vorbis_info info = stb_vorbis_get_info(decoder);
    if (info.channels < 1 || info.channels > 2 || info.sample_rate < 8000 || info.sample_rate > 96000) {
        stb_vorbis_close(decoder);
        return 1;
    }
    FILE *output = _wfopen(argv[2], L"wb");
    if (!output) {
        stb_vorbis_close(decoder);
        return 1;
    }
    uint16_t channels = (uint16_t)info.channels, alignment = channels * 2, pcm = 1, bits = 16;
    uint32_t rate = info.sample_rate, byte_rate = rate * alignment, format_length = 16, empty = 0;
    fwrite("RIFF", 1, 4, output);
    fwrite(&empty, 4, 1, output);
    fwrite("WAVEfmt ", 1, 8, output);
    fwrite(&format_length, 4, 1, output);
    fwrite(&pcm, 2, 1, output);
    fwrite(&channels, 2, 1, output);
    fwrite(&rate, 4, 1, output);
    fwrite(&byte_rate, 4, 1, output);
    fwrite(&alignment, 2, 1, output);
    fwrite(&bits, 2, 1, output);
    fwrite("data", 1, 4, output);
    fwrite(&empty, 4, 1, output);

    short buffer[4096];
    uint32_t frames = 0, limit = rate * 120;
    while (frames < limit) {
        uint32_t room = limit - frames;
        int capacity = sizeof(buffer) / sizeof(buffer[0]);
        if (room * channels < (uint32_t)capacity)
            capacity = (int)(room * channels);
        int amount = stb_vorbis_get_samples_short_interleaved(decoder, channels, buffer, capacity);
        if (amount <= 0)
            break;
        if (fwrite(buffer, alignment, (size_t)amount, output) != (size_t)amount)
            break;
        frames += (uint32_t)amount;
    }
    stb_vorbis_close(decoder);
    uint32_t data_size = frames * alignment, riff_size = data_size + 36;
    int ok = frames && !ferror(output) && !fseek(output, 4, SEEK_SET) &&
        fwrite(&riff_size, 4, 1, output) == 1 && !fseek(output, 40, SEEK_SET) &&
        fwrite(&data_size, 4, 1, output) == 1;
    if (fclose(output))
        ok = 0;
    return ok ? 0 : 1;
}
