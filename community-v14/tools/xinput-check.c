#include <windows.h>
#include <xinput.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
    unsigned samples = 3000;
    if (argc == 2 && strcmp(argv[1], "--once") == 0)
        samples = 1;
    else if (argc != 1) {
        fputs("Usage: CHA-XInput-Check.exe [--once]\n", stderr);
        return 2;
    }
    DWORD previous[XUSER_MAX_COUNT];
    unsigned long packets[XUSER_MAX_COUNT] = {0};
    unsigned count = 0;
    for (unsigned slot = 0; slot < XUSER_MAX_COUNT; slot++)
        previous[slot] = (DWORD)-1;

    puts("Windows XInput check. Slot numbers are zero-based.");
    if (samples > 1)
        puts("Watching for up to 60 seconds. Press Ctrl+C to stop.");
    for (unsigned sample = 0; sample < samples; sample++) {
        unsigned connected = 0;
        for (unsigned slot = 0; slot < XUSER_MAX_COUNT; slot++) {
            XINPUT_STATE state = {0};
            DWORD result = XInputGetState(slot, &state);
            if (result == ERROR_SUCCESS) {
                connected++;
                if (previous[slot] != result || packets[slot] != state.dwPacketNumber) {
                    printf("Slot %u: buttons=%04x  left=(%d,%d)  right=(%d,%d)  triggers=(%u,%u)\n",
                           slot, (unsigned)state.Gamepad.wButtons,
                           state.Gamepad.sThumbLX, state.Gamepad.sThumbLY,
                           state.Gamepad.sThumbRX, state.Gamepad.sThumbRY,
                           (unsigned)state.Gamepad.bLeftTrigger,
                           (unsigned)state.Gamepad.bRightTrigger);
                    packets[slot] = state.dwPacketNumber;
                }
            } else if (previous[slot] == ERROR_SUCCESS) {
                printf("Slot %u disconnected (code %lu)\n", slot, (unsigned long)result);
            }
            previous[slot] = result;
        }
        if (sample == 0 || count != connected)
            printf("%u XInput controller(s) connected\n", connected);
        count = connected;
        fflush(stdout);
        if (samples > 1)
            Sleep(20);
    }
    return 0;
}
