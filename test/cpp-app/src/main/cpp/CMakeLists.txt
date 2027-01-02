cmake_minimum_required(VERSION 3.22)
project(answer LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
add_library(answer SHARED answer.cpp)
target_link_libraries(answer PRIVATE android log)
