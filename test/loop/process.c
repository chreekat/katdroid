/* Stands for the app's process: loads a development build, lets GHCi in and
   tells the app's Haskell of an event many times a second. */
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

int main(int count, char **arguments) {
    void *library = dlopen("libapp.so", RTLD_LOCAL | RTLD_NOW);
    if (!library) {
        puts(dlerror());
        return 1;
    }
    void (*init)(void) = dlsym(library, "readydroid_init");
    void (*serve)(const char *, const char *) = dlsym(library, "readydroid_serve");
    int64_t (*event)(void *, void *, int64_t, int32_t, void *, void *) =
        dlsym(library, "Java_readydroid_Haskell_event");
    init();
    serve(arguments[1], arguments[2]);
    for (int64_t state = 0;; usleep(50000)) state = event(0, 0, state, 4, 0, 0);
}
