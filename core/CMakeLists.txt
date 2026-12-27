# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# The developing core: LibRaw + libjpeg-turbo + the darkroom's steps.
#   Android (from android/app/build.gradle.kts): libmfdev.so for each ABI
#   host (cli/CMakeLists.txt adds this directory): libmfdev.so for the desktop app, the mfdev tool
cmake_minimum_required(VERSION 3.22)
project(mfdev C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

set(TP ${CMAKE_CURRENT_SOURCE_DIR}/third_party)
# no fused multiply-add anywhere: numpy and the x86-64 LibRaw that rawpy ships do not fuse,
# and clang on arm64 would otherwise, changing last bits
set(MF_FP_FLAGS -ffp-contract=off -fno-fast-math)
# optimised even in a debug build of the app (Gradle's debug variant asks for -O0): the pixel
# loops are many times slower without it
list(APPEND MF_FP_FLAGS -O2)

# ------------------------------------------------------------------ libjpeg-turbo (its own build)
include(ExternalProject)
set(JPEG_PREFIX ${CMAKE_CURRENT_BINARY_DIR}/jpeg-turbo)
set(JPEG_ARGS
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_INSTALL_PREFIX=${JPEG_PREFIX}
  -DCMAKE_INSTALL_LIBDIR=lib
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON
  -DENABLE_SHARED=OFF -DENABLE_STATIC=ON
  -DWITH_TURBOJPEG=OFF -DWITH_TOOLS=OFF -DWITH_TESTS=OFF -DWITH_JAVA=OFF
  -DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}
  -DCMAKE_C_FLAGS=-ffp-contract=off
  -DCMAKE_MAKE_PROGRAM=${CMAKE_MAKE_PROGRAM})
if(ANDROID)
  list(APPEND JPEG_ARGS
    -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
    -DANDROID_ABI=${ANDROID_ABI}
    -DANDROID_PLATFORM=${ANDROID_PLATFORM}
    -DANDROID_NDK=${ANDROID_NDK})
endif()
if(CMAKE_SYSTEM_PROCESSOR MATCHES "x86_64|AMD64|i686" OR ANDROID_ABI MATCHES "x86")
  # the x86 SIMD code needs nasm, which is not installed; the C code gives the same bytes
  list(APPEND JPEG_ARGS -DWITH_SIMD=OFF)
endif()
ExternalProject_Add(jpegturbo_ext
  SOURCE_DIR ${TP}/libjpeg-turbo
  BINARY_DIR ${CMAKE_CURRENT_BINARY_DIR}/jpeg-turbo-build
  CMAKE_ARGS ${JPEG_ARGS}
  BUILD_BYPRODUCTS ${JPEG_PREFIX}/lib/libjpeg.a
  INSTALL_DIR ${JPEG_PREFIX})
file(MAKE_DIRECTORY ${JPEG_PREFIX}/include)
add_library(jpeg_static STATIC IMPORTED GLOBAL)
set_target_properties(jpeg_static PROPERTIES
  IMPORTED_LOCATION ${JPEG_PREFIX}/lib/libjpeg.a
  INTERFACE_INCLUDE_DIRECTORIES ${JPEG_PREFIX}/include)
add_dependencies(jpeg_static jpegturbo_ext)

# ------------------------------------------------------------------ OpenMP (LibRaw's demosaicing)
if(ANDROID)
  set(MF_OMP_COMPILE -fopenmp)
  set(MF_OMP_LINK -fopenmp -static-openmp)
else()
  find_package(OpenMP)
  if(OpenMP_CXX_FOUND)
    set(MF_OMP_COMPILE ${OpenMP_CXX_FLAGS})
    set(MF_OMP_LINK OpenMP::OpenMP_CXX)
  endif()
endif()

# ------------------------------------------------------------------ LibRaw (as rawpy builds it: libraw_r)
file(GLOB LIBRAW_SRC ${TP}/LibRaw/src/*.cpp ${TP}/LibRaw/src/*/*.cpp)
# without the *_ph.cpp placeholders (the empty stand-ins for a LibRaw without postprocessing): they define
# dcraw_process() and the rest a second time, which GNU ld lets pass but Apple's ld refuses (duplicate symbol)
list(FILTER LIBRAW_SRC EXCLUDE REGEX "_ph\\.cpp$")
add_library(raw_r STATIC ${LIBRAW_SRC})
target_include_directories(raw_r PUBLIC ${TP}/LibRaw)
target_compile_definitions(raw_r PUBLIC LIBRAW_NODLL PRIVATE USE_X3FTOOLS USE_6BY9RPI USE_JPEG)
target_compile_options(raw_r PRIVATE -w ${MF_FP_FLAGS} ${MF_OMP_COMPILE})
target_link_libraries(raw_r PRIVATE jpeg_static)
# zlib only reads deflate-compressed DNGs (not CR2): used when it is there (always on Android),
# otherwise LibRaw is built without it (a computer without zlib1g-dev)
find_package(ZLIB)
if(ZLIB_FOUND)
  target_compile_definitions(raw_r PRIVATE USE_ZLIB)
  target_link_libraries(raw_r PUBLIC ZLIB::ZLIB)
else()
  message(STATUS "zlib not found: LibRaw without deflate DNG support")
endif()
add_dependencies(raw_r jpegturbo_ext)

# ------------------------------------------------------------------ the port
set(MF_SRC
  src/common.cpp src/json.cpp src/films.cpp src/pil.cpp src/nprandom.cpp
  src/raw.cpp src/darkroom.cpp src/exif.cpp src/jpeg.cpp src/lut.cpp src/profile.cpp src/paper.cpp src/filter.cpp src/grain.cpp src/fileio.cpp)
add_library(mfcore STATIC ${MF_SRC})
target_include_directories(mfcore PUBLIC src include)
target_compile_options(mfcore PRIVATE -Wall ${MF_FP_FLAGS})
target_link_libraries(mfcore PUBLIC raw_r jpeg_static ${MF_OMP_LINK})
find_package(Threads REQUIRED)
target_link_libraries(mfcore PUBLIC Threads::Threads)

if(ANDROID)
  add_library(mfdev SHARED src/engine.cpp)
  target_compile_options(mfdev PRIVATE -Wall ${MF_FP_FLAGS})
  target_link_libraries(mfdev PRIVATE mfcore log)
  target_link_options(mfdev PRIVATE
    -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384   # Android 15+ 16 KB pages
    -Wl,--gc-sections -Wl,--exclude-libs,ALL ${MF_OMP_LINK})
  set_target_properties(mfdev PROPERTIES CXX_VISIBILITY_PRESET hidden)
endif()
