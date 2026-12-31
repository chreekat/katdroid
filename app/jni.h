#include <jni.h>
#include <stdbool.h>

/* Starts GHC's runtime. A release and a development build each have their own. */
void katdroid_init(void);

/* Calls a static method of katdroid.Haskell that returns nothing, from any
   thread. False if there is no Java: a C program has loaded the library. */
bool katdroid_tell_java(const char *name, const char *signature, jlong argument);
