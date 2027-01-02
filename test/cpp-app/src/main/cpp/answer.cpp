// Answers by way of what the C++ library and the unwinder do on a phone.
#include <android/log.h>
#include <jni.h>

#include <sstream>
#include <stdexcept>
#include <thread>

static int answer(int question) {
    if (question == 0) throw std::invalid_argument("42");
    return question;
}

extern "C" JNIEXPORT jstring JNICALL Java_readydroid_cpp_MainActivity_answer(JNIEnv *env, jclass, jint question) {
    std::ostringstream text;
    std::thread([&] {
        try {
            answer(question);
        } catch (const std::logic_error &error) {
            text << "readydroid_answer(" << question << ") = " << std::stoi(error.what());
        }
    }).join();
    __android_log_write(ANDROID_LOG_INFO, "readydroid", text.str().c_str());
    return env->NewStringUTF(text.str().c_str());
}
