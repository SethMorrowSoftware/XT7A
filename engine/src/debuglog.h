#ifndef DEBUGLOG_H
#define DEBUGLOG_H

#include <stdio.h>
#include <stdarg.h>

// Set to 0 to disable debug logging at compile time (keeps code for future use)
#define MC_DEBUG_LOG 0

#if MC_DEBUG_LOG

static inline void dbglog(const char* msg)
{
    static FILE* s_log = NULL;
    if (s_log == NULL)
        s_log = fopen("livecode-debug.log", "a");
    if (s_log != NULL)
    {
        fprintf(s_log, "%s\n", msg);
        fflush(s_log);
    }
}

static inline void dbglogf(const char* fmt, ...)
{
    char buf[512];
    va_list args;
    va_start(args, fmt);
    vsnprintf(buf, sizeof(buf), fmt, args);
    va_end(args);
    dbglog(buf);
}

#else

#define dbglog(msg) ((void)0)
#define dbglogf(...) ((void)0)

#endif

#endif
