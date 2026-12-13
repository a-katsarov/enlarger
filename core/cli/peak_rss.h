// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The process's peak resident memory in MB, for the tools' reports (mfdev, mfdev_test): getrusage counts
// kilobytes on Linux and bytes on macOS; Windows has no getrusage, its own call gives the peak working set.
#pragma once
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <psapi.h>
#undef near  // windows.h's old 16-bit pointer words, which would take the tools' own names
#undef far
inline double peak_rss_mb() {
  PROCESS_MEMORY_COUNTERS c;
  return GetProcessMemoryInfo(GetCurrentProcess(), &c, sizeof c) ? c.PeakWorkingSetSize / 1048576.0 : 0.0;
}
#else
#include <sys/resource.h>
inline double peak_rss_mb() {
  struct rusage ru;
  getrusage(RUSAGE_SELF, &ru);
#ifdef __APPLE__
  return ru.ru_maxrss / 1048576.0;
#else
  return ru.ru_maxrss / 1024.0;
#endif
}
#endif
