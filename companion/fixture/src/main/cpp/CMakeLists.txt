cmake_minimum_required(VERSION 3.22.1)
project(fhprobe)
add_library(fhprobe SHARED probe.cpp)

# NDK 27: support 16-KiB Android page-size devices as well as 4-KiB.
target_link_options(fhprobe PRIVATE "-Wl,-z,max-page-size=16384")
