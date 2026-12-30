/* What JNI.hs needs of JNI: a table of functions that Haskell cannot call by
   name. */
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

void hs_init(int *argc, char ***argv);

JNIEXPORT jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    hs_init(0, 0);
    return JNI_VERSION_1_6;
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
char *katdroid_call(JNIEnv *env, const char *class_name, jobject object, const char *name,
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

jstring katdroid_new_string(JNIEnv *env, const jchar *characters, jsize length) {
    return (*env)->NewString(env, characters, length);
}

jsize katdroid_string_length(JNIEnv *env, jstring string) {
    return (*env)->GetStringLength(env, string);
}

void katdroid_get_string(JNIEnv *env, jstring string, jsize length, jchar *characters) {
    (*env)->GetStringRegion(env, string, 0, length, characters);
}

jobjectArray katdroid_new_array(JNIEnv *env, const char *class_name, jsize length) {
    return (*env)->NewObjectArray(env, length, (*env)->FindClass(env, class_name), NULL);
}

void katdroid_set_element(JNIEnv *env, jobjectArray array, jsize index, jobject element) {
    (*env)->SetObjectArrayElement(env, array, index, element);
}

jobject katdroid_keep(JNIEnv *env, jobject object) {
    return (*env)->NewGlobalRef(env, object);
}

void katdroid_release(JNIEnv *env, jobject object) {
    (*env)->DeleteGlobalRef(env, object);
}
