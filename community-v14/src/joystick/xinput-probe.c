#define _GNU_SOURCE
#include <dirent.h>
#include <endian.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include "raw_gadget.h"
#include "xinput-packet.h"

/* Wired Xbox 360 USB layout. The prototype services the gamepad interface.
 * The other descriptors occupy the positions expected by the Windows driver.
 * Reference: Flexlug/decky-controller, deckgadget/profiles/xbox360.py. */
static const uint8_t device[] = {
    18, USB_DT_DEVICE, 0, 2, 255, 255, 255, 64,
    0x5e, 0x04, 0x8e, 0x02, 0x14, 0x01, 1, 2, 3, 1,
};
static const uint8_t config[] = {
    9, USB_DT_CONFIG, 0x99, 0, 4, 1, 0, 0x80, 50,
    9, USB_DT_INTERFACE, 0, 0, 2, 255, 0x5d, 1, 0,
    0x11, 0x21, 0, 1, 1, 0x25, 0x81, 20, 0, 0, 0, 0, 0x13, 1, 8, 0, 0,
    7, USB_DT_ENDPOINT, 0x81, 3, 32, 0, 4,
    7, USB_DT_ENDPOINT, 0x01, 3, 32, 0, 8,
    9, USB_DT_INTERFACE, 1, 0, 4, 255, 0x5d, 3, 0,
    0x1b, 0x21, 0, 1, 1, 1, 0x82, 0x40, 1, 2, 0x20, 0x16, 0x83, 0, 0, 0,
    0, 0, 0x16, 3, 0, 0, 0, 0, 0, 0, 0,
    7, USB_DT_ENDPOINT, 0x82, 3, 32, 0, 2,
    7, USB_DT_ENDPOINT, 0x02, 3, 32, 0, 4,
    7, USB_DT_ENDPOINT, 0x83, 3, 32, 0, 0x40,
    7, USB_DT_ENDPOINT, 0x03, 3, 32, 0, 0x10,
    9, USB_DT_INTERFACE, 2, 0, 1, 255, 0x5d, 2, 0,
    9, 0x21, 0, 1, 1, 0x22, 0x84, 7, 0,
    7, USB_DT_ENDPOINT, 0x84, 3, 32, 0, 0x10,
    9, USB_DT_INTERFACE, 3, 0, 0, 255, 0xfd, 0x13, 4,
    6, 0x41, 0, 1, 1, 3,
};
_Static_assert(sizeof(config) == 0x99, "configuration descriptor length");

static const uint8_t dual_device[] = {
    18, USB_DT_DEVICE, 0, 2, 0, 0, 0, 64,
    0x6b, 0x1d, 0x04, 0x01, 0x10, 0x03, 1, 2, 3, 1,
};
enum {
    PLAYER_1_STRING = 5,
    PLAYER_2_STRING,
};
static const uint8_t dual_config[] = {
    9, USB_DT_CONFIG, 89, 0, 2, 1, 0, 0x80, 50,
    9, USB_DT_INTERFACE, 0, 0, 2, 255, 0x5d, 1, PLAYER_1_STRING,
    0x11, 0x21, 0, 1, 1, 0x25, 0x81, 20, 0, 0, 0, 0, 0x13, 1, 8, 0, 0,
    7, USB_DT_ENDPOINT, 0x81, 3, 32, 0, 4,
    7, USB_DT_ENDPOINT, 0x01, 3, 32, 0, 8,
    9, USB_DT_INTERFACE, 1, 0, 2, 255, 0x5d, 1, PLAYER_2_STRING,
    0x11, 0x21, 0, 1, 1, 0x25, 0x82, 20, 0, 0, 0, 0, 0x13, 2, 8, 0, 0,
    7, USB_DT_ENDPOINT, 0x82, 3, 32, 0, 4,
    7, USB_DT_ENDPOINT, 0x02, 3, 32, 0, 8,
};
_Static_assert(sizeof(dual_config) == 89, "dual configuration descriptor length");
static const uint8_t os_string[] = {
    18, USB_DT_STRING, 'M', 0, 'S', 0, 'F', 0, 'T', 0, '1', 0, '0', 0, '0', 0, 0x20, 0,
};
static const uint8_t os_compatible[] = {
    64, 0, 0, 0, 0, 1, 4, 0, 2, 0, 0, 0, 0, 0, 0, 0,
    0, 1, 'X', 'U', 'S', 'B', '1', '0', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    1, 1, 'X', 'U', 'S', 'B', '1', '0', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
};
_Static_assert(sizeof(os_compatible) == 64, "Microsoft compatible ID length");

struct Transfer {
    uint16_t endpoint;
    uint16_t flags;
    uint32_t length;
    uint8_t data[256];
};

struct Gamepad {
    int usb, input, in_endpoint, out_endpoint;
    int discover_player;
    pthread_t sender, receiver;
};

struct Probe {
    int usb, configured;
    unsigned players;
    struct Gamepad gamepads[2];
};

static volatile sig_atomic_t stopping;

static void stop(int sig)
{
    (void)sig;
    stopping = 1;
}

static int sample_input(int fd, uint8_t packet[XINPUT_PACKET_SIZE])
{
    unsigned char keys[(KEY_MAX + 8) / 8] = {0};
    struct input_absinfo x, y;
    if (ioctl(fd, EVIOCGABS(ABS_X), &x) < 0 ||
        ioctl(fd, EVIOCGABS(ABS_Y), &y) < 0 ||
        ioctl(fd, EVIOCGKEY(sizeof(keys)), keys) < 0)
        return -1;

    unsigned buttons = 0;
    for (unsigned i = 0; i < 8; i++) {
        unsigned code = BTN_JOYSTICK + i;
        if (keys[code / 8] & (1u << (code % 8)))
            buttons |= 1u << i;
    }
    xinput_packet(packet, x.value, y.value, buttons);
    return 0;
}

static int open_player(unsigned player)
{
    DIR *directory = opendir("/dev/input");
    if (!directory)
        return -1;
    struct dirent *entry;
    int input = -1;
    while ((entry = readdir(directory)) != NULL) {
        if (strncmp(entry->d_name, "event", 5) != 0)
            continue;
        char path[sizeof(entry->d_name) + sizeof("/dev/input/")];
        snprintf(path, sizeof(path), "/dev/input/%s", entry->d_name);
        int fd = open(path, O_RDONLY | O_CLOEXEC);
        if (fd < 0)
            continue;
        struct input_id id;
        if (ioctl(fd, EVIOCGID, &id) == 0 && id.bustype == BUS_USB &&
            id.vendor == (player == 1 ? 0x1c5a : 0x1c5b) &&
            id.product == (player == 1 ? 0x0024 : 0x0025)) {
            printf("Found Player %u at %s\n", player, path);
            input = fd;
            break;
        }
        close(fd);
    }
    closedir(directory);
    return input;
}

static void *send_input(void *data)
{
    struct Gamepad *probe = data;
    struct Transfer io = {.endpoint = probe->in_endpoint, .length = XINPUT_PACKET_SIZE};
    uint8_t previous[XINPUT_PACKET_SIZE] = {0};
    unsigned retry = 0;
    unsigned refresh = 0;
    while (!stopping) {
        if (probe->input < 0 && retry++ % 250u == 0)
            probe->input = open_player((unsigned)probe->discover_player);
        if (probe->input >= 0 && sample_input(probe->input, io.data) < 0) {
            perror("Read CHA controls");
            if (!probe->discover_player)
                exit(1);
            close(probe->input);
            probe->input = -1;
        }
        if (probe->input < 0)
            xinput_packet(io.data, 127, 127, 0);
        if (++refresh >= 50 || memcmp(previous, io.data, sizeof(previous)) != 0) {
            int result = ioctl(probe->usb, USB_RAW_IOCTL_EP_WRITE, &io);
            if (result == XINPUT_PACKET_SIZE) {
                memcpy(previous, io.data, sizeof(previous));
                refresh = 0;
            }
        }
        usleep(4000);
    }
    return NULL;
}

static void *read_feedback(void *data)
{
    struct Gamepad *probe = data;
    struct Transfer io = {.endpoint = probe->out_endpoint, .length = 32};
    while (!stopping) {
        /* Windows sends LED and vibration reports. The CHA has no motors. */
        if (ioctl(probe->usb, USB_RAW_IOCTL_EP_READ, &io) < 0)
            usleep(10000);
    }
    return NULL;
}

static int enable_gamepad(struct Gamepad *pad, unsigned endpoint)
{
    struct usb_endpoint_descriptor in = {
        .bLength = USB_DT_ENDPOINT_SIZE, .bDescriptorType = USB_DT_ENDPOINT,
        .bEndpointAddress = 0x80 | endpoint, .bmAttributes = USB_ENDPOINT_XFER_INT,
        .wMaxPacketSize = htole16(32), .bInterval = 4,
    };
    struct usb_endpoint_descriptor out = in;
    out.bEndpointAddress = endpoint;
    out.bInterval = 8;
    pad->in_endpoint = ioctl(pad->usb, USB_RAW_IOCTL_EP_ENABLE, &in);
    if (pad->in_endpoint < 0) {
        perror("Enable gamepad IN endpoint");
        return -1;
    }
    pad->out_endpoint = ioctl(pad->usb, USB_RAW_IOCTL_EP_ENABLE, &out);
    if (pad->out_endpoint < 0) {
        perror("Enable gamepad OUT endpoint");
        return -1;
    }
    return 0;
}

static int configure(struct Probe *probe)
{
    for (unsigned i = 0; i < probe->players; i++)
        if (enable_gamepad(&probe->gamepads[i], i + 1) < 0)
            return -1;
    if (ioctl(probe->usb, USB_RAW_IOCTL_CONFIGURE, 0) < 0) {
        perror("Configure Raw Gadget");
        return -1;
    }
    probe->configured = 1;
    return 0;
}

static size_t descriptor(unsigned type, unsigned index, unsigned players, uint8_t *out)
{
    static const uint8_t language[] = {4, USB_DT_STRING, 9, 4};
    static const uint8_t qualifier[] = {10, USB_DT_DEVICE_QUALIFIER, 0, 2, 255, 255, 255, 64, 1, 0};
    static const char *const strings[] = {
        "", "CHA Community", "Capcom Home Arcade (XInput)", "CHA-XINPUT-PROBE", "Xbox Security Method 3",
        [PLAYER_1_STRING] = "Capcom Home Arcade - Player 1",
        [PLAYER_2_STRING] = "Capcom Home Arcade - Player 2",
    };
    if (type == USB_DT_DEVICE && index == 0) {
        memcpy(out, players == 2 ? dual_device : device, sizeof(device));
        return sizeof(device);
    }
    if (type == USB_DT_DEVICE_QUALIFIER && index == 0) {
        memcpy(out, qualifier, sizeof(qualifier));
        if (players == 2)
            out[4] = out[5] = out[6] = 0;
        return sizeof(qualifier);
    }
    if ((type == USB_DT_CONFIG || type == USB_DT_OTHER_SPEED_CONFIG) && index == 0) {
        size_t length = players == 2 ? sizeof(dual_config) : sizeof(config);
        memcpy(out, players == 2 ? dual_config : config, length);
        out[1] = (uint8_t)type;
        return length;
    }
    if (players == 2 && type == USB_DT_STRING && index == 0xee) {
        memcpy(out, os_string, sizeof(os_string));
        return sizeof(os_string);
    }
    if (type != USB_DT_STRING || index >= sizeof(strings) / sizeof(strings[0]))
        return 0;
    if (!index) {
        memcpy(out, language, sizeof(language));
        return sizeof(language);
    }
    const char *value = players == 2 && index == 3 ? "CHA-XINPUT-DUAL" : strings[index];
    size_t size = strlen(value) * 2 + 2;
    out[0] = (uint8_t)size;
    out[1] = USB_DT_STRING;
    for (size_t i = 0; value[i]; i++)
        out[2 + i * 2] = (uint8_t)value[i];
    return size;
}

static int control(struct Probe *probe, const struct usb_ctrlrequest *setup)
{
    unsigned value = le16toh(setup->wValue);
    unsigned length = le16toh(setup->wLength);
    unsigned direction = setup->bRequestType & USB_DIR_IN;
    unsigned type = setup->bRequestType & USB_TYPE_MASK;
    struct Transfer io = {0};
    int start_inputs = 0;
    int end_session = 0;

    if (type == USB_TYPE_STANDARD) {
        switch (setup->bRequest) {
        case USB_REQ_GET_DESCRIPTOR:
            io.length = descriptor(value >> 8, value & 255, probe->players, io.data);
            if (!direction || !io.length)
                goto stall;
            break;
        case USB_REQ_GET_CONFIGURATION:
            io.data[0] = probe->configured;
            io.length = 1;
            break;
        case USB_REQ_GET_STATUS:
            io.length = 2;
            break;
        case USB_REQ_GET_INTERFACE:
            io.length = 1;
            break;
        case USB_REQ_SET_INTERFACE:
            if (value != 0)
                goto stall;
            break;
        case USB_REQ_SET_CONFIGURATION:
            if (value > 1 || direction || length)
                goto stall;
            if (value && !probe->configured) {
                if (configure(probe) < 0)
                    return -1;
                start_inputs = 1;
            } else if (!value && probe->configured) {
                end_session = 1;
            }
            break;
        default:
            goto stall;
        }
    } else if (type == USB_TYPE_VENDOR || type == USB_TYPE_CLASS) {
        if (probe->players == 2 && setup->bRequestType == 0xc0 &&
            setup->bRequest == 0x20 && le16toh(setup->wIndex) == 4 && !value) {
            memcpy(io.data, os_compatible, sizeof(os_compatible));
            io.length = sizeof(os_compatible);
        } else if (!direction) {
            io.length = length;
        }
    } else {
        goto stall;
    }

    if (io.length > length)
        io.length = length;
    if (io.length > sizeof(io.data))
        goto stall;
    if (ioctl(probe->usb, direction && length ? USB_RAW_IOCTL_EP0_WRITE :
              USB_RAW_IOCTL_EP0_READ, &io) < 0)
        return -1;
    if (start_inputs) {
        for (unsigned i = 0; i < probe->players; i++) {
            struct Gamepad *pad = &probe->gamepads[i];
            if (pthread_create(&pad->sender, NULL, send_input, pad) ||
                pthread_create(&pad->receiver, NULL, read_feedback, pad)) {
                fputs("Could not start USB endpoint threads\n", stderr);
                exit(1);
            }
        }
        puts("XInput gamepad configured");
    }
    if (end_session)
        stopping = 1;
    return 0;
stall:
    return ioctl(probe->usb, USB_RAW_IOCTL_EP0_STALL, 0);
}

int main(int argc, char **argv)
{
    /* The CHA's MUSB controller rejects gadget drivers capped below high speed. */
    struct usb_raw_init init = {.speed = USB_SPEED_HIGH};
    struct Probe probe = {.players = 1};
    struct sigaction signals = {.sa_handler = stop};
    uint8_t report[XINPUT_PACKET_SIZE];
    if (argc != 4 || strlen(argv[1]) >= sizeof(init.driver_name) ||
        strlen(argv[2]) >= sizeof(init.device_name)) {
        fprintf(stderr, "Usage: %s GADGET_DRIVER UDC auto-p1|auto-dual|auto-dual-swap|/dev/input/eventN\n", argv[0]);
        return 2;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    int swapped = strcmp(argv[3], "auto-dual-swap") == 0;
    probe.players = swapped || strcmp(argv[3], "auto-dual") == 0 ? 2 : 1;
    int discover = probe.players == 2 || strcmp(argv[3], "auto-p1") == 0;
    probe.gamepads[0].input = -1;
    if (!discover) {
        probe.gamepads[0].input = open(argv[3], O_RDONLY | O_CLOEXEC);
        if (probe.gamepads[0].input < 0 || sample_input(probe.gamepads[0].input, report) < 0) {
            perror(argv[3]);
            return 1;
        }
    }
    probe.usb = open("/dev/raw-gadget", O_RDWR | O_CLOEXEC);
    if (probe.usb < 0) {
        perror("/dev/raw-gadget");
        return 1;
    }
    for (unsigned i = 0; i < probe.players; i++) {
        probe.gamepads[i].usb = probe.usb;
        if (discover) {
            probe.gamepads[i].input = -1;
            probe.gamepads[i].discover_player = swapped ? 2 - (int)i : (int)i + 1;
        }
    }
    strcpy((char *)init.driver_name, argv[1]);
    strcpy((char *)init.device_name, argv[2]);
    sigemptyset(&signals.sa_mask);
    /* Keep process-directed SIGTERM on the event thread. */
    sigset_t mask;
    sigemptyset(&mask);
    sigaddset(&mask, SIGTERM);
    sigaddset(&mask, SIGINT);
    sigaction(SIGTERM, &signals, NULL);
    sigaction(SIGINT, &signals, NULL);
    if (ioctl(probe.usb, USB_RAW_IOCTL_INIT, &init) < 0) {
        perror("Initialize Raw Gadget");
        return 1;
    }
    if (ioctl(probe.usb, USB_RAW_IOCTL_RUN, 0) < 0) {
        int error = errno;
        perror("Bind Raw Gadget");
        return error < 100 ? 100 + error : 1;
    }

    while (!stopping) {
        struct {
            uint32_t type, length;
            struct usb_ctrlrequest setup;
        } event = {.length = sizeof(event.setup)};
        if (ioctl(probe.usb, USB_RAW_IOCTL_EVENT_FETCH, &event) < 0) {
            if (stopping)
                break;
            perror("Fetch USB event");
            return 1;
        }
        if (event.type == USB_RAW_EVENT_CONNECT)
            puts("USB controller bound");
        if (event.type == USB_RAW_EVENT_CONTROL) {
            pthread_sigmask(SIG_BLOCK, &mask, NULL);
            int result = control(&probe, &event.setup);
            pthread_sigmask(SIG_UNBLOCK, &mask, NULL);
            if (result < 0) {
                fprintf(stderr, "USB control request %02x/%02x value %04x length %u: %s\n",
                        event.setup.bRequestType, event.setup.bRequest,
                        le16toh(event.setup.wValue), le16toh(event.setup.wLength), strerror(errno));
                return 1;
            }
        }
    }
    return 0;
}
