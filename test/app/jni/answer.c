#include <jni.h>

void hs_init(int *argc, char ***argv);
int katdroid_answer(int question);

JNIEXPORT jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    hs_init(0, 0);
    return JNI_VERSION_1_6;
}

JNIEXPORT jint JNICALL Java_katdroid_answer_MainActivity_answer(JNIEnv *env, jclass class, jint question) {
    return katdroid_answer(question);
}
