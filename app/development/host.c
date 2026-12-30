/* The C of a development build. Java loads it or, in a check without Java, a C
   program. */
#define _GNU_SOURCE
#include <Rts.h>
#include <dlfcn.h>
#include <jni.h>
#include <malloc.h>
#include <pthread.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int64_t katdroid_dispatch(void *handler, bool serves, void *env, void *this, int64_t state, int32_t event, void *argument);

/* Handlers: see Host.hs. */
static void *current, *_Atomic pending;
static JavaVM *vm;
static jclass activity_class;

/* The memory that GHC's loader puts code in, kept from everything else in the
   process. Code calls what is in this library with 32-bit offsets, so it is
   near the library. The loader's own way is to ask the kernel for memory
   there each time, and it gives up when something else has taken it. */
static struct {
    char *start;
    size_t page, pages, next;
    /* One for each page. */
    unsigned char *used;
} room;

static void find_room(void *code) {
    const intptr_t size = 1 << 29, step = 1 << 27, reach = 0x7f000000;
    /* The nearest that is free, below or above. All of it must be in reach. */
    for (intptr_t away = step; away <= reach && !room.start; away += step) {
        const intptr_t offsets[] = { -away - size, away };
        for (int i = 0; i < 2 && !room.start; i++) {
            if (offsets[i] < -reach || offsets[i] + size > reach) continue;
            void *wanted = (void *)(((intptr_t)code + offsets[i]) & ~(intptr_t)0xffff);
            void *got = mmap(wanted, size, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
            if (got == wanted) room.start = got;
            else if (got != MAP_FAILED) munmap(got, size);
        }
    }
    if (!room.start) {
        fprintf(stderr, "katdroid: no room for GHC's loader near %p\n", code);
        abort();
    }
    room.page = sysconf(_SC_PAGESIZE);
    room.pages = size / room.page;
    room.used = calloc(room.pages, 1);
}

static size_t in_pages(size_t bytes) { return (bytes + room.page - 1) / room.page; }

/* These three take the place of the loader's functions. It holds a lock when
   it calls them, and makes code executable only once it is written. */
void *__wrap_mmapForLinker(size_t bytes, int access, uint32_t flags, int fd, int offset) {
    /* MEM_READ_ONLY in GHC's rts/linker/MMap.h. */
    int protection = access == 1 ? PROT_READ : PROT_READ | PROT_WRITE;
    size_t wanted = in_pages(bytes);
    for (size_t tried = 0, found = 0; tried < 2 * room.pages; tried++) {
        if (room.next == room.pages) room.next = found = 0;
        found = room.used[room.next++] ? 0 : found + 1;
        if (found < wanted) continue;
        size_t first = room.next - wanted;
        void *address = room.start + first * room.page;
        if (mmap(address, wanted * room.page, protection, flags | MAP_PRIVATE | MAP_FIXED, fd, offset) == MAP_FAILED) {
            perror("katdroid: memory for GHC's loader");
            return NULL;
        }
        memset(room.used + first, 1, wanted);
        return address;
    }
    fprintf(stderr, "katdroid: GHC's loader has used all its room\n");
    return NULL;
}

void *__wrap_mmapAnonForLinker(size_t bytes) {
    return __wrap_mmapForLinker(bytes, 2, MAP_ANONYMOUS, -1, 0);
}

void __wrap_munmapForLinker(void *address, size_t bytes, const char *caller) {
    /* The runtime also gives back pages here that it got elsewhere. */
    if ((char *)address < room.start || (char *)address >= room.start + room.pages * room.page) {
        munmap(address, bytes);
        return;
    }
    mmap(address, in_pages(bytes) * room.page, PROT_NONE,
        MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | MAP_FIXED, -1, 0);
    memset(room.used + ((char *)address - room.start) / room.page, 0, in_pages(bytes));
}

void *__real_loadNativeObj(char *path, char **error);

/* GHCi names libraries by their paths on the workstation, where libc and its
   like are stubs without code. The phone's own, and those in the app, go by
   the same names. */
void *__wrap_loadNativeObj(char *path, char **error) {
    char *slash = strrchr(path, '/');
    void *own = slash ? __real_loadNativeObj(slash + 1, error) : NULL;
    return own ? own : __real_loadNativeObj(path, error);
}

/* Arithmetic on long double, which SQLite has and the processor does not.
   It is in every library that needs it and exported by none, so the loader
   must be told where it is. */
#define LONG_DOUBLE(X) \
    X(__addtf3) X(__divtf3) X(__eqtf2) X(__extenddftf2) X(__extendsftf2) X(__fixtfdi) \
    X(__fixtfsi) X(__fixunstfdi) X(__fixunstfsi) X(__floatditf) X(__floatsitf) \
    X(__floatunditf) X(__floatunsitf) X(__getf2) X(__gttf2) X(__letf2) X(__lttf2) \
    X(__multf3) X(__netf2) X(__subtf3) X(__trunctfdf2) X(__trunctfsf2) X(__unordtf2)

#define DECLARE(NAME) void NAME(void);
LONG_DOUBLE(DECLARE)

static void insert_long_double(void) {
#define INSERT(NAME) insertSymbol("long double", #NAME, (void *)NAME);
    LONG_DOUBLE(INSERT)
}

/* See iserv-loader.c. */
void katdroid_init(void) {
    mallopt(M_BIONIC_SET_HEAP_TAGGING_LEVEL, M_HEAP_TAGGING_LEVEL_NONE);
    RtsConfig config = defaultRtsConfig;
    config.keep_cafs = true;
    hs_init_ghc(0, 0, config);
    RtsFlags.MiscFlags.linkerAlwaysPic = false;
    find_room((void *)&stg_upd_frame_info);
    /* Java loads this library so that only it sees its symbols; the code
       GHCi sends looks for them too. */
    Dl_info self;
    dladdr((void *)katdroid_init, &self);
    initLinker_(1);
    insert_long_double();
    const char *error = addDLL(self.dli_fname);
    if (error) { fprintf(stderr, "katdroid: %s\n", error); abort(); }
}

JNIEXPORT jlong Java_katdroid_HaskellActivity_event(
    JNIEnv *env, jobject this, jlong state, jint event, jobject argument) {
    static int served;
    /* Only here: the state of an activity is for the code that made it. */
    if (event == 0 && pending) current = pending;
    return katdroid_dispatch(current, event == 0 && !served++, env, this, state, event, argument);
}

/* On the interpreter's thread. The change is for the app's own thread, if Java
   is there to have one. */
void katdroid_install(void *handler) {
    if (!vm) {
        current = handler;
        return;
    }
    pending = handler;
    JNIEnv *env;
    (*vm)->AttachCurrentThread(vm, &env, NULL);
    (*env)->CallStaticVoidMethod(env, activity_class,
        (*env)->GetStaticMethodID(env, activity_class, "restart", "()V"));
}

/* The names under which adb reaches this process, as `adb forward` takes them
   after "localabstract:": katdroid-PID-ghci, and the same for stdout and
   stderr. Unlike a port they need no permission and tell who connects. Were
   one taken by another app, that app would be taken for this one. */
static int listen_as(const char *what) {
    struct sockaddr_un address = { .sun_family = AF_UNIX };
    int length = snprintf(address.sun_path + 1, sizeof address.sun_path - 1, "katdroid-%d-%s", getpid(), what);
    int listening = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (bind(listening, (struct sockaddr *)&address, offsetof(struct sockaddr_un, sun_path) + 1 + length)
        || listen(listening, 1)) {
        perror("katdroid: a name for adb");
        abort();
    }
    return listening;
}

/* Takes one connection, then no more: only one GHCi can use the process, as
   what the loader holds for one is in the way of the next. Any app may
   connect, so all but adb, which is root or Android's user "shell", and this
   app itself are turned away. */
int katdroid_accept(int listening) {
    for (;;) {
        int connected = accept4(listening, NULL, NULL, SOCK_CLOEXEC);
        if (connected < 0) continue;
        struct ucred peer;
        socklen_t size = sizeof peer;
        if (!getsockopt(connected, SOL_SOCKET, SO_PEERCRED, &peer, &size)
            && (peer.uid == 0 || peer.uid == 2000 || peer.uid == getuid())) {
            close(listening);
            return connected;
        }
        close(connected);
    }
}

/* Sends what the process prints on file descriptor 1 or 2 to whoever connects.
   ghcid needs that: it has the code print a mark to each to know that a
   command is done. */
struct output { int descriptor, listening; };

static void *print_to_socket(void *argument) {
    const struct output *output = argument;
    int connected = katdroid_accept(output->listening);
    dup2(connected, output->descriptor);
    close(connected);
    return NULL;
}

/* Returns what to accept GHCi on. */
int katdroid_listen(void) {
    static struct output outputs[2];
    signal(SIGPIPE, SIG_IGN);
    int listening = listen_as("ghci");
    outputs[0] = (struct output){ .descriptor = 1, .listening = listen_as("stdout") };
    outputs[1] = (struct output){ .descriptor = 2, .listening = listen_as("stderr") };
    for (int i = 0; i < 2; i++) {
        pthread_t thread;
        pthread_create(&thread, NULL, print_to_socket, &outputs[i]);
    }
    return listening;
}

JNIEXPORT jint JNI_OnLoad(JavaVM *machine, void *reserved) {
    JNIEnv *env;
    (*machine)->GetEnv(machine, (void **)&env, JNI_VERSION_1_6);
    /* Here, as the interpreter's thread finds only Android's classes. */
    jclass class = (*env)->FindClass(env, "katdroid/HaskellActivity");
    if (!class) return JNI_ERR;
    activity_class = (*env)->NewGlobalRef(env, class);
    vm = machine;
    katdroid_init();
    return JNI_VERSION_1_6;
}
