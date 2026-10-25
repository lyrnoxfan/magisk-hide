cmake_minimum_required(VERSION 3.22.1)
project(folderhide)
add_library(folderhide SHARED native.cpp)
target_link_libraries(folderhide dl log)

# NDK 27: support 16-KiB Android page-size devices as well as 4-KiB.
target_link_options(folderhide PRIVATE "-Wl,-z,max-page-size=16384")
