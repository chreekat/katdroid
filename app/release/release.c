#include <jni.h>

void hs_init(int *argc, char ***argv);

JNIEXPORT jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    hs_init(0, 0);
    return JNI_VERSION_1_6;
}
