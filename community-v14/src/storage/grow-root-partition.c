#define _FILE_OFFSET_BITS 64

#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <linux/fs.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

enum {
    SECTOR_SIZE = 512,
    DISK_SECTORS = 7405568,
    FIRST_PARTITION = 446,
    ENTRY_SIZE = 16,
    BOOT_START = 2048,
    BOOT_SECTORS = 20480,
    ROOT_START = BOOT_START + BOOT_SECTORS,
    FACTORY_ROOT_SECTORS = 1048576,
    EXPANDED_ROOT_SECTORS = DISK_SECTORS - ROOT_START,
};

static uint32_t load_word(const unsigned char *word)
{
    return word[0] | (uint32_t)word[1] << 8 |
           (uint32_t)word[2] << 16 | (uint32_t)word[3] << 24;
}

static void store_word(unsigned char *word, uint32_t value)
{
    for (int i = 0; i < 4; ++i) {
        word[i] = value & 0xff;
        value >>= 8;
    }
}

static int fail(const char *message)
{
    fprintf(stderr, "%s\n", message);
    return 1;
}

int main(int argc, char **argv)
{
    if (argc != 3 || (strcmp(argv[1], "check") && strcmp(argv[1], "grow"))) {
        return fail("Usage: grow-root-partition check|grow /dev/<whole-disk>");
    }

    int grow = !strcmp(argv[1], "grow");
    int disk = open(argv[2], (grow ? O_RDWR | O_EXCL : O_RDONLY) | O_NOFOLLOW);
    if (disk < 0) {
        perror("Opening the unmounted CHA disk");
        return 1;
    }
    struct stat info;
    uint64_t capacity;
    int sector_size;
    if (fstat(disk, &info) != 0 || !S_ISBLK(info.st_mode) ||
        ioctl(disk, BLKGETSIZE64, &capacity) != 0 ||
        ioctl(disk, BLKSSZGET, &sector_size) != 0 ||
        capacity != (uint64_t)DISK_SECTORS * SECTOR_SIZE || sector_size != SECTOR_SIZE) {
        return fail("Unexpected disk capacity or sector size.");
    }

    unsigned char sector[SECTOR_SIZE], empty[ENTRY_SIZE * 2] = {0};
    if (pread(disk, sector, sizeof sector, 0) != sizeof sector) {
        return fail("Could not read the CHA partition table.");
    }
    const unsigned char *boot = sector + FIRST_PARTITION;
    unsigned char *root = sector + FIRST_PARTITION + ENTRY_SIZE;
    uint32_t root_size = load_word(root + 12);
    if (sector[510] != 0x55 || sector[511] != 0xaa ||
        boot[0] != 0x80 || boot[4] != 0x0c ||
        load_word(boot + 8) != BOOT_START || load_word(boot + 12) != BOOT_SECTORS ||
        root[0] != 0 || root[4] != 0x83 || load_word(root + 8) != ROOT_START ||
        (root_size != FACTORY_ROOT_SECTORS && root_size != EXPANDED_ROOT_SECTORS) ||
        memcmp(root + ENTRY_SIZE, empty, sizeof empty) != 0) {
        return fail("Unexpected CHA partition table.");
    }
    if (!grow) {
        printf("%" PRIu32 "\n", root_size);
        return 0;
    }
    if (root_size == FACTORY_ROOT_SECTORS) {
        /* Use the MBR saturated CHS value. Linux uses the LBA sector fields. */
        root[5] = 0xfe;
        root[6] = 0xff;
        root[7] = 0xff;
        store_word(root + 12, EXPANDED_ROOT_SECTORS);
        unsigned char verify[SECTOR_SIZE];
        if (pwrite(disk, sector, sizeof sector, 0) != sizeof sector || fsync(disk) ||
            pread(disk, verify, sizeof verify, 0) != sizeof verify ||
            memcmp(sector, verify, sizeof sector) != 0) {
            return fail("Partition table write could not be verified.");
        }
    }
    if (close(disk) != 0) {
        return fail("Could not close the verified partition table.");
    }
    disk = open(argv[2], O_RDONLY | O_NOFOLLOW);
    if (disk < 0) {
        perror("Reopening the CHA disk");
        return 1;
    }
    unsigned retries = 20;
    while (ioctl(disk, BLKRRPART) != 0) {
        if (errno != EBUSY || --retries == 0) {
            perror("Reloading the partition table");
            return 1;
        }
        usleep(250000);
    }
    return close(disk) != 0;
}
