cmake_minimum_required(VERSION 3.16)
project(MusicCapture)
add_library(capture SHARED capture.cpp)
target_link_libraries(capture PUBLIC libace_napi.z.so libnative_avscreen_capture.so libnative_media_core.so)
