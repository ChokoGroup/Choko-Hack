/* SPDX-License-Identifier: MIT
 * Old ARM glibc exposes stat through its versioned __xstat entry point.
 * Build with the 32-bit time ABI; __xstat version 3 is ARM's matching layout.
 */
#define _TIME_BITS 32
#include <sys/stat.h>
extern int __xstat(int, const char *, struct stat *);
int stat(const char *path, struct stat *buffer)
{
    return __xstat(3, path, buffer);
}
