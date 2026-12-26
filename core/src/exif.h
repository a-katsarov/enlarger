// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A small TIFF reader for the RAW's own tags (a CR2 is a TIFF) and the EXIF block the JPEG
// gets, with the content develop.py's exif_for() gives it.
#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace mf {

struct TiffEntry {
  uint16_t type = 0;
  uint32_t count = 0;
  std::vector<uint8_t> data;  // the value's bytes, in the file's byte order
};

struct TiffDir {
  std::map<uint16_t, TiffEntry> e;
  bool has(uint16_t t) const { return e.count(t) > 0; }
  std::string ascii(uint16_t t) const;             // ASCII value without trailing NULs
  bool first_uint(uint16_t t, uint32_t& v, bool little) const;
};

struct RawTags {
  bool ok = false;
  bool little = true;
  TiffDir ifd0, exif, gps;
};

// IFD0, its Exif and GPS directories (empty if the file is not a TIFF)
RawTags read_raw_tags(const std::string& path);

// develop.py exif_for() + the pixel size: "Exif\0\0" + a TIFF, ready for an APP1 marker.
// description = what the print is like (engine.cpp); when_fallback "YYYY-MM-DD HH:MM:SS"
// (the RAW's mtime) is used when the RAW has no DateTime.
std::vector<uint8_t> make_exif(const RawTags& src, const std::string& description,
                               const std::string& software, const std::string& when_fallback,
                               int width, int height);

// gui_api.embedded_jpeg(): the big JPEG Canon keeps in IFD0 of a CR2 (or empty)
std::vector<uint8_t> embedded_jpeg(const std::string& path, int* orientation = nullptr);

// a JPEG a viewer can show (baseline, extended or progressive; not lossless, as some RAWs keep
// the frame itself)
bool viewable_jpeg(const uint8_t* p, size_t n);

// the RAW's capture time as "YYYY-MM-DD HH:MM:SS" (DateTimeOriginal, else DateTime), or ""
std::string capture_time(const RawTags& t);

// the file's mtime in local time, "YYYY-MM-DD HH:MM:SS"
std::string file_mtime_local(const std::string& path);

}  // namespace mf
