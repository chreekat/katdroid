/* What JNI.hs needs of JNI: a table of functions that Haskell cannot call by
   name. */
#include "readydroid.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static JavaVM *vm;
static jclass haskell;

JNIEXPORT jint JNI_OnLoad(JavaVM *machine, void *reserved) {
    JNIEnv *env;
    (*machine)->GetEnv(machine, (void **)&env, JNI_VERSION_1_6);
    /* Here, as a thread that Java did not start finds only Android's classes. */
    jclass class = (*env)->FindClass(env, "readydroid/Haskell");
    if (!class) return JNI_ERR;
    haskell = (*env)->NewGlobalRef(env, class);
    vm = machine;
    readydroid_init();
    return JNI_VERSION_1_6;
}

bool readydroid_tell_java(const char *name, const char *signature, jlong argument) {
    if (!vm) return false;
    JNIEnv *env;
    int known = (*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) == JNI_OK;
    if (!known) (*vm)->AttachCurrentThread(vm, (void *)&env, NULL);
    (*env)->CallStaticVoidMethod(env, haskell, (*env)->GetStaticMethodID(env, haskell, name, signature), argument);
    /* Android ends an app if a thread ends that Java still knows. */
    if (!known) (*vm)->DetachCurrentThread(vm);
    return true;
}

/* See Application.onMain. */
void readydroid_post(void *action) {
    readydroid_tell_java("post", "(J)V", (jlong)(intptr_t)action);
}

/* The pending exception as text, for the caller to free; it is no longer
   pending. */
static char *thrown(JNIEnv *env) {
    jthrowable exception = (*env)->ExceptionOccurred(env);
    if (!exception) return NULL;
    (*env)->ExceptionClear(env);
    jclass class = (*env)->GetObjectClass(env, exception);
    jmethodID describe = (*env)->GetMethodID(env, class, "toString", "()Ljava/lang/String;");
    jstring text = (*env)->CallObjectMethod(env, exception, describe);
    if ((*env)->ExceptionCheck(env) || !text) {
        (*env)->ExceptionClear(env);
        return strdup("an exception that does not describe itself");
    }
    const char *characters = (*env)->GetStringUTFChars(env, text, NULL);
    char *copy = strdup(characters);
    (*env)->ReleaseStringUTFChars(env, text, characters);
    return copy;
}

#define CALL(FIELD, TYPE)                                                                    \
    result->FIELD = object                                                                   \
        ? (*env)->Call##TYPE##MethodA(env, object, method, arguments)                        \
        : (*env)->CallStatic##TYPE##MethodA(env, class, method, arguments);                  \
    break

/* Calls a method of the object, or one of the named class if the object is
   null: a constructor or a static method. Returns what it threw, as text to
   free, or null. */
char *readydroid_call(JNIEnv *env, const char *class_name, jobject object, const char *name,
                    const char *signature, const jvalue *arguments, jvalue *result) {
    jclass class = object ? (*env)->GetObjectClass(env, object) : (*env)->FindClass(env, class_name);
    if (!class) return thrown(env);
    int constructor = !strcmp(name, "<init>");
    jmethodID method = object || constructor
        ? (*env)->GetMethodID(env, class, name, signature)
        : (*env)->GetStaticMethodID(env, class, name, signature);
    if (!method) return thrown(env);
    if (constructor) {
        result->l = (*env)->NewObjectA(env, class, method, arguments);
        return thrown(env);
    }
    switch (strchr(signature, ')')[1]) {
        case 'V':
            if (object) (*env)->CallVoidMethodA(env, object, method, arguments);
            else (*env)->CallStaticVoidMethodA(env, class, method, arguments);
            break;
        case 'Z': CALL(z, Boolean);
        case 'I': CALL(i, Int);
        case 'J': CALL(j, Long);
        case 'F': CALL(f, Float);
        case 'D': CALL(d, Double);
        case 'L':
        case '[': CALL(l, Object);
        default: return strdup("a method that returns a type JNI.hs does not know");
    }
    return thrown(env);
}

jstring readydroid_new_string(JNIEnv *env, const jchar *characters, jsize length) {
    return (*env)->NewString(env, characters, length);
}

jsize readydroid_string_length(JNIEnv *env, jstring string) {
    return (*env)->GetStringLength(env, string);
}

void readydroid_get_string(JNIEnv *env, jstring string, jsize length, jchar *characters) {
    (*env)->GetStringRegion(env, string, 0, length, characters);
}

jobjectArray readydroid_new_array(JNIEnv *env, const char *class_name, jsize length) {
    return (*env)->NewObjectArray(env, length, (*env)->FindClass(env, class_name), NULL);
}

void readydroid_set_element(JNIEnv *env, jobjectArray array, jsize index, jobject element) {
    (*env)->SetObjectArrayElement(env, array, index, element);
}

jdoubleArray readydroid_new_doubles(JNIEnv *env, const jdouble *numbers, jsize length) {
    jdoubleArray array = (*env)->NewDoubleArray(env, length);
    if (array) (*env)->SetDoubleArrayRegion(env, array, 0, length, numbers);
    return array;
}

jsize readydroid_array_length(JNIEnv *env, jarray array) {
    return (*env)->GetArrayLength(env, array);
}

void readydroid_get_doubles(JNIEnv *env, jdoubleArray array, jsize length, jdouble *numbers) {
    (*env)->GetDoubleArrayRegion(env, array, 0, length, numbers);
}

jobject readydroid_keep(JNIEnv *env, jobject object) {
    return (*env)->NewGlobalRef(env, object);
}

void readydroid_release(JNIEnv *env, jobject object) {
    (*env)->DeleteGlobalRef(env, object);
}

/* Negative if there is no such class. */
int readydroid_instance_of(JNIEnv *env, jobject object, const char *class_name) {
    jclass class = (*env)->FindClass(env, class_name);
    if (!class) {
        (*env)->ExceptionClear(env);
        return -1;
    }
    return (*env)->IsInstanceOf(env, object, class);
}

int readydroid_same(JNIEnv *env, jobject a, jobject b) {
    return (*env)->IsSameObject(env, a, b);
}
