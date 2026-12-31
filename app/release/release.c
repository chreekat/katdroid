/* For chartta's map trial, not for merging: the RTS takes its options from a
   system property, which adb can set, and each collection is logged. */
#include <stdio.h>
#include <sys/system_properties.h>
#include <time.h>
#include <unistd.h>

#include "Rts.h"

static FILE *collections;

static void collected(const struct GCDetails_ *gc) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    /* When it ended, how long it and the wait before it took, in ns, the
       generation, the bytes copied and live, and whether Java's main thread
       did it. */
    fprintf(collections, "%lld %lld %lld %u %llu %llu %d\n", t.tv_sec * 1000000000LL + t.tv_nsec,
            (long long)gc->elapsed_ns, (long long)gc->sync_elapsed_ns, gc->gen,
            (unsigned long long)gc->copied_bytes, (unsigned long long)gc->live_bytes, gettid() == getpid());
    fflush(collections);
}

void katdroid_init(void) {
    static char options[PROP_VALUE_MAX], log[PROP_VALUE_MAX];
    RtsConfig config = defaultRtsConfig;
    config.rts_opts_enabled = RtsOptsAll;
    if (__system_property_get("debug.katdroid.rts", options) > 0) config.rts_opts = options;
    if (__system_property_get("debug.katdroid.gc", log) > 0 && (collections = fopen(log, "w"))) config.gcDoneHook = collected;
    hs_init_ghc(0, 0, config);
}
