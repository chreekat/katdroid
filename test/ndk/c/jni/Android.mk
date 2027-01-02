# The sources are those that the compiler alone is checked with.
LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)
LOCAL_MODULE := answer-jni
LOCAL_SRC_FILES := ../../../c/answer.c
include $(BUILD_SHARED_LIBRARY)

include $(CLEAR_VARS)
LOCAL_MODULE := program
LOCAL_SRC_FILES := ../../../native/program.c
LOCAL_CFLAGS := -std=c17 -Wall -Werror
LOCAL_LDLIBS := -ldl -lm
include $(BUILD_EXECUTABLE)
