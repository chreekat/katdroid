/* Settings for the program that runs Template Haskell's splices. GHC's loader
   of object files takes the distance between two addresses to fit in 32
   bits. Android's malloc marks pointers in their top byte, and gives out
   memory far from what mmap does; with linkerAlwaysPic the loader leaves
   zeroed data in it. */
#include <Rts.h>
#include <malloc.h>

void FlagDefaultsHook(void) {
  mallopt(M_BIONIC_SET_HEAP_TAGGING_LEVEL, M_HEAP_TAGGING_LEVEL_NONE);
  RtsFlags.MiscFlags.linkerAlwaysPic = false;
}
