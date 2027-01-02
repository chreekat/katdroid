// Something of each library that Android gives native code.
#include <EGL/egl.h>
#include <GLES3/gl3.h>
#include <SLES/OpenSLES_Android.h>
#include <aaudio/AAudio.h>
#include <amidi/AMidi.h>
#include <android/bitmap.h>
#include <android/hardware_buffer.h>
#include <android/log.h>
#include <android/looper.h>
#include <camera/NdkCameraManager.h>
#include <media/NdkMediaCodec.h>
#include <vulkan/vulkan.h>
#include <zlib.h>

extern "C" const void *const android_api[] = {
    reinterpret_cast<const void *>(eglGetDisplay),
    reinterpret_cast<const void *>(glDrawArraysInstanced),
    reinterpret_cast<const void *>(slCreateEngine),
    reinterpret_cast<const void *>(AAudio_createStreamBuilder),
    reinterpret_cast<const void *>(AMidiDevice_getType),
    reinterpret_cast<const void *>(AndroidBitmap_getInfo),
    reinterpret_cast<const void *>(AHardwareBuffer_allocate),
    reinterpret_cast<const void *>(__android_log_write),
    reinterpret_cast<const void *>(ALooper_prepare),
    reinterpret_cast<const void *>(ACameraManager_create),
    reinterpret_cast<const void *>(AMediaCodec_createDecoderByType),
    reinterpret_cast<const void *>(vkCreateInstance),
    reinterpret_cast<const void *>(deflate),
};
