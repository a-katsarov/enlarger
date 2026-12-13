# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Host build of the developing core: the mfdev command line tool, libmfdev.so (the desktop app's
# core and the Dart tests on the host) and mfdev_stress:
#   core/tools/build_host.sh   (or: cmake -S core/cli -B core/build/host -G Ninja && ninja -C core/build/host)
cmake_minimum_required(VERSION 3.22)
project(mfdev_host C CXX)
# -DMF_SANITIZE=address or thread: everything (LibRaw too) built with that sanitizer
set(MF_SANITIZE "" CACHE STRING "address / thread / empty")
if(MF_SANITIZE)
  add_compile_options(-fsanitize=${MF_SANITIZE} -fno-omit-frame-pointer -g)
  add_link_options(-fsanitize=${MF_SANITIZE})
endif()
# -DMF_NO_RAW_THREAD=ON: LibRaw called on the caller's thread, as before the fix in raw.cpp
# (only to reproduce the OpenMP teardown crash with mfdev_stress on a device)
option(MF_NO_RAW_THREAD "LibRaw on the calling thread" OFF)
if(MF_NO_RAW_THREAD)
  add_compile_definitions(MF_NO_RAW_THREAD)
endif()
add_subdirectory(.. core)

# the C API under load from many short-lived threads (tools/stress_host.sh; on a device
# tools/build_android_stress.sh)
add_executable(mfdev_stress mfdev_stress.cpp ../src/engine.cpp)
target_compile_options(mfdev_stress PRIVATE -Wall -ffp-contract=off)
target_link_libraries(mfdev_stress PRIVATE mfcore)
if(ANDROID)
  target_link_libraries(mfdev_stress PRIVATE log)
endif()

# a malformed grain fingerprint and a crop out of its frame (tools/stress_host.sh runs it)
add_executable(mfdev_fp_test mfdev_fp_test.cpp ../src/engine.cpp)
target_compile_options(mfdev_fp_test PRIVATE -Wall -ffp-contract=off)
target_link_libraries(mfdev_fp_test PRIVATE mfcore)
if(ANDROID)
  target_link_libraries(mfdev_fp_test PRIVATE log)
endif()

# on Android only mfdev_stress: core/CMakeLists.txt makes libmfdev.so there itself
if(NOT ANDROID)
add_executable(mfdev mfdev_cli.cpp ../src/engine.cpp)
target_compile_options(mfdev PRIVATE -Wall -ffp-contract=off)
target_link_libraries(mfdev PRIVATE mfcore)

# libmfdev.so for this computer, so the Dart side (lib/engine/native_engine.dart) can be tested
# with `flutter test` on the host: mobile/test_native/native_engine_test.dart
add_library(mfdev_so SHARED ../src/engine.cpp)
set_target_properties(mfdev_so PROPERTIES OUTPUT_NAME mfdev)
target_compile_options(mfdev_so PRIVATE -Wall -ffp-contract=off)
target_link_libraries(mfdev_so PRIVATE mfcore)

# the core's own checks without a RAW (tools/test_host.sh)
add_executable(mfdev_test mfdev_test.cpp ../src/engine.cpp)
target_compile_options(mfdev_test PRIVATE -Wall -ffp-contract=off)
target_link_libraries(mfdev_test PRIVATE mfcore)
if(WIN32)
  target_link_libraries(mfdev PRIVATE psapi)       # peak_rss.h: GetProcessMemoryInfo
  target_link_libraries(mfdev_test PRIVATE psapi)
endif()
endif()
