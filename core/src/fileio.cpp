// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>

#include "fileio.h"

#include <sys/stat.h>
#include <sys/types.h>

#include "libraw/libraw.h"   // before windows.h: it brings winsock2.h, which must come first

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

namespace mf {

#ifdef _WIN32

std::wstring widen(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8.data(), (int)utf8.size(), nullptr, 0);
  if (n <= 0) {   // not UTF-8: as the ANSI code page reads it, as the narrow calls did
    n = MultiByteToWideChar(CP_ACP, 0, utf8.data(), (int)utf8.size(), nullptr, 0);
    std::wstring w(n > 0 ? n : 0, L'\0');
    if (n > 0) MultiByteToWideChar(CP_ACP, 0, utf8.data(), (int)utf8.size(), &w[0], n);
    return w;
  }
  std::wstring w(n, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8.data(), (int)utf8.size(), &w[0], n);
  return w;
}

FILE* open_file(const std::string& path, const char* mode) {
  return _wfopen(widen(path).c_str(), widen(mode).c_str());
}

FileInfo file_info(const std::string& path) {
  FileInfo fi;
  struct _stat64 st;
  if (_wstat64(widen(path).c_str(), &st) != 0) return fi;
  fi.ok = true;
  fi.regular = (st.st_mode & _S_IFMT) == _S_IFREG;
  fi.size = (long long)st.st_size;
  fi.mtime = (long long)st.st_mtime;
  return fi;
}

bool rename_file(const std::string& from, const std::string& to) {
  return MoveFileExW(widen(from).c_str(), widen(to).c_str(), MOVEFILE_REPLACE_EXISTING) != 0;
}

bool remove_file(const std::string& path) { return _wremove(widen(path).c_str()) == 0; }

int libraw_open(LibRaw& lr, const std::string& path) {
#ifdef LIBRAW_WIN32_UNICODEPATHS
  return lr.open_file(widen(path).c_str());
#else
#error "LibRaw is built without wchar_t paths: a path with Cyrillic in it would not open on Windows"
#endif
}

#else

FILE* open_file(const std::string& path, const char* mode) { return std::fopen(path.c_str(), mode); }

FileInfo file_info(const std::string& path) {
  FileInfo fi;
  struct stat st;
  if (stat(path.c_str(), &st) != 0) return fi;
  fi.ok = true;
  fi.regular = S_ISREG(st.st_mode);
  fi.size = (long long)st.st_size;
  fi.mtime = (long long)st.st_mtime;
  return fi;
}

bool rename_file(const std::string& from, const std::string& to) {
  return std::rename(from.c_str(), to.c_str()) == 0;
}

bool remove_file(const std::string& path) { return std::remove(path.c_str()) == 0; }

int libraw_open(LibRaw& lr, const std::string& path) { return lr.open_file(path.c_str()); }

#endif

long long file_size(const std::string& path) {
  FILE* f = open_file(path, "rb");
  if (!f) return -1;
  long long size = -1;
#ifdef _WIN32
  if (_fseeki64(f, 0, SEEK_END) == 0) size = _ftelli64(f);
#else
  if (std::fseek(f, 0, SEEK_END) == 0) size = std::ftell(f);
#endif
  std::fclose(f);
  return size;
}

}  // namespace mf
