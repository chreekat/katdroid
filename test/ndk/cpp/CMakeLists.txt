cmake_minimum_required(VERSION 3.22)
project(ndk LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_EXTENSIONS OFF)
add_compile_options(-Wall -Werror)
find_package(Threads REQUIRED)

add_library(answer answer.cpp)
add_executable(program program.cpp)
target_link_libraries(program PRIVATE answer Threads::Threads)

# What links with each library of Android's own, as games and players do.
add_library(android-api SHARED android-api.cpp)
target_link_libraries(android-api PRIVATE
  EGL GLESv3 OpenSLES aaudio amidi android camera2ndk jnigraphics log
  mediandk nativewindow vulkan z)
