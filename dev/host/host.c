/* Loaded by Java or, in a test without Java, by a C program. */
#include <Rts.h>
#include <dlfcn.h>
#include <jni.h>
#include <stdint.h>
#ifdef __ANDROID__
#include <malloc.h>
#include <sys/mman.h>
#endif

void katdroid_serve(int32_t port, char *directory);
int64_t katdroid_dispatch(void *handler, void *env, void *this, int64_t state, int32_t event, void *argument);

static void *current, *pending;
static JavaVM *vm;
static jclass activity_class;

#ifdef __ANDROID__
/* Free addresses that code in this library reaches with a 32-bit offset, for
   GHC's loader to fill from the start: it only ever tries addresses above
   the one it is given, and those above a library are taken. */
static uintptr_t room_near(void *code) {
    const size_t room = (size_t)1 << 29;
    uintptr_t image = (uintptr_t)code & ~(room - 1);
    for (int i = 1; i < 6; i++) {
        void *wanted = (void *)(image - i * room);
        void *got = mmap(wanted, room, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
        if (got == MAP_FAILED) continue;
        munmap(got, room);
        if (got == wanted) return (uintptr_t)got;
    }
    fprintf(stderr, "katdroid: no room for GHC's loader near %p\n", code);
    abort();
}
#endif

/* See iserv-loader.c. */
void katdroid_init(void) {
#ifdef __ANDROID__
    mallopt(M_BIONIC_SET_HEAP_TAGGING_LEVEL, M_HEAP_TAGGING_LEVEL_NONE);
#endif
    RtsConfig config = defaultRtsConfig;
    config.keep_cafs = true;
    hs_init_ghc(0, 0, config);
#ifdef __ANDROID__
    RtsFlags.MiscFlags.linkerAlwaysPic = false;
    RtsFlags.MiscFlags.linkerMemBase = room_near((void *)katdroid_init);
    /* Java loads this library so that only it sees its symbols; the code
       GHCi sends looks for them too. */
    Dl_info self;
    dladdr((void *)katdroid_init, &self);
    initLinker_(1);
    const char *error = addDLL(self.dli_fname);
    if (error) { fprintf(stderr, "katdroid: %s\n", error); abort(); }
#endif
}

int64_t katdroid_event(void *env, void *this, int64_t state, int32_t event, void *argument) {
    return katdroid_dispatch(current, env, this, state, event, argument);
}

/* On the interpreter's thread. The change itself is for the app's own thread:
   see katdroid_swap. */
void katdroid_install(void *handler) {
    pending = handler;
    if (!vm) { current = handler; return; }
    JNIEnv *env;
    (*vm)->AttachCurrentThread(vm, (void *)&env, NULL);
    (*env)->CallStaticVoidMethod(env, activity_class,
        (*env)->GetStaticMethodID(env, activity_class, "reload", "()V"));
}

static jlong event(JNIEnv *env, jobject this, jlong state, jint number, jobject argument) {
    return katdroid_event(env, this, state, number, argument);
}

static void swap(JNIEnv *env, jclass class) { current = pending; }

static void serve(JNIEnv *env, jclass class, jint port, jstring directory) {
    const char *path = (*env)->GetStringUTFChars(env, directory, NULL);
    katdroid_serve(port, (char *)path);
}

jint katdroid_register(JavaVM *machine) {
    JNIEnv *env;
    (*machine)->GetEnv(machine, (void **)&env, JNI_VERSION_1_6);
    jclass class = (*env)->FindClass(env, "katdroid/dev/MainActivity");
    if (!class) return JNI_ERR;
    activity_class = (*env)->NewGlobalRef(env, class);
    const JNINativeMethod methods[] = {
        {"event", "(JILjava/lang/Object;)J", (void *)event},
        {"swap", "()V", (void *)swap},
        {"serve", "(ILjava/lang/String;)V", (void *)serve},
    };
    if ((*env)->RegisterNatives(env, class, methods, 3)) return JNI_ERR;
    vm = machine;
    return JNI_VERSION_1_6;
}

JNIEXPORT jint JNI_OnLoad(JavaVM *machine, void *reserved) {
    katdroid_init();
    return katdroid_register(machine);
}
