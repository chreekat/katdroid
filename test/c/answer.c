#include <jni.h>

JNIEXPORT jint JNICALL Java_readydroid_Answer_answer(JNIEnv *env, jclass class, jint question) {
    return question + 42;
}
