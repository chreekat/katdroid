/* Uses what an app's native code does of the C library and of the compiler's
   own, and calls the library named first as Java would. */
#include <android/api-level.h>
#include <dlfcn.h>
#include <jni.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static _Thread_local int own = 1;
static atomic_int sum;

static void expect(int holds, const char *what) {
    if (holds) return;
    fprintf(stderr, "not so: %s\n", what);
    exit(1);
}

static void *add(void *i) {
    own += *(int *)i;
    sum += own;
    return NULL;
}

int main(int count, char **arguments) {
    expect(count == 2, "one argument");

    pthread_t threads[4];
    int numbers[4];
    for (int i = 0; i < 4; i++) {
        numbers[i] = i;
        expect(!pthread_create(&threads[i], NULL, add, &numbers[i]), "a thread starts");
    }
    for (int i = 0; i < 4; i++) pthread_join(threads[i], NULL);
    expect(sum == 10 && own == 1, "each thread has its own variable");

    /* The processor has no such numbers: compiler-rt calculates. */
    volatile long double third = 1.0L / 3;
    expect(third != (double)third && fabsl(third * 3 - 1) < 1e-30L, "long double has 113 bits");

    char text[32];
    snprintf(text, sizeof text, "%.3f", sin(atof("0.5")));
    expect(!strcmp(text, "0.479"), "numbers from text and to text");

    void *library = dlopen(arguments[1], RTLD_NOW);
    if (!library) fprintf(stderr, "%s\n", dlerror());
    expect(library != NULL, "the library loads");
    jint (*answer)(JNIEnv *, jclass, jint) =
        (jint (*)(JNIEnv *, jclass, jint))dlsym(library, "Java_readydroid_Answer_answer");
    expect(answer && answer(NULL, NULL, 0) == 42, "the library answers");
    printf("C runs, for API %d\n", __ANDROID_API__);
    return 0;
}
