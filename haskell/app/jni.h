#include <jni.h>
#include <stdbool.h>

/* Starts GHC's runtime. A release and a development build each have their own. */
void readydroid_init(void);

/* Calls a static method of readydroid.Haskell that returns nothing, from any
   thread. False if there is no Java: a C program has loaded the library. */
bool readydroid_tell_java(const char *name, const char *signature, jlong argument);
