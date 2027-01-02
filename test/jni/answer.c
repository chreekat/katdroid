#include <jni.h>

void hs_init(int *argc, char ***argv);
int readydroid_answer(int question);

JNIEXPORT jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    hs_init(0, 0);
    return JNI_VERSION_1_6;
}

JNIEXPORT jint JNICALL Java_readydroid_Answer_answer(JNIEnv *env, jclass class, jint question) {
    return readydroid_answer(question);
}
