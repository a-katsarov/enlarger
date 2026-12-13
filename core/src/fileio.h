// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Files named by UTF-8 paths, on every system. The core gets its paths in UTF-8 (Python's ctypes, Dart's FFI,
// the command line); Linux, macOS and Android open those bytes as they are, but Windows' narrow calls (fopen,
// stat, rename, LibRaw's open_file(const char*)) read them in the ANSI code page, so a path with Cyrillic in it
// (a user named "Тони") would not open there. On Windows each helper turns the path into UTF-16 and calls the
// wide function; elsewhere it is the narrow call it replaces.
#pragma once

#include <cstdio>
#include <string>

class LibRaw;

namespace mf {

// std::fopen
FILE* open_file(const std::string& path, const char* mode);

// what stat() says of a file: whether it is there, a regular file, its size and its time of change
struct FileInfo {
  bool ok = false;
  bool regular = false;
  long long size = 0;
  long long mtime = 0;
};
FileInfo file_info(const std::string& path);

// the file's size in bytes, as fopen, fseek to the end and ftell give it; -1 when it does not open
long long file_size(const std::string& path);

// std::rename, replacing a file already at to (as rename does on POSIX; Windows' rename refuses)
bool rename_file(const std::string& from, const std::string& to);

// std::remove
bool remove_file(const std::string& path);

// LibRaw::open_file
int libraw_open(LibRaw& lr, const std::string& path);

// what ends a folder in a path: Windows takes both slashes (as in C:\Users\Тони), elsewhere only "/" (a
// backslash is a character of a file's name there)
#ifdef _WIN32
constexpr const char* PATH_SEPARATORS = "/\\";
std::wstring widen(const std::string& utf8);
#else
constexpr const char* PATH_SEPARATORS = "/";
#endif

}  // namespace mf
