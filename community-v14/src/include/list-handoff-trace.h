#ifndef CHA_LIST_HANDOFF_TRACE_H
#define CHA_LIST_HANDOFF_TRACE_H

#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* The explicit USB trace session supplies this path. Avoid synchronous
   writes while measuring the display handoff. */
static inline void cha_handoff_note(const char *event)
{
    const char *path=getenv("CHA_HANDOFF_TRACE"), *trial=getenv("CHA_HANDOFF_CASE");
    if (!path || !trial) return;
    FILE *clock=fopen("/proc/uptime","r");
    if (!clock) return;
    char uptime[64];
    bool have_time=fgets(uptime,sizeof(uptime),clock)!=NULL;
    fclose(clock);
    if (!have_time) return;
    uptime[strcspn(uptime," \t\n")]=0;

    char line[256];
    int length=snprintf(line,sizeof(line),"%s switch=%s %s\n",uptime,trial,event);
    if (length<=0 || length>=(int)sizeof(line)) return;
    int fd=open(path,O_WRONLY|O_APPEND|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0600);
    if (fd>=0) {
        ssize_t written=write(fd,line,(size_t)length);
        (void)written;
        close(fd);
    }
}

#endif
