// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
//
// develop.py's develop_frame() and gui_api.py's preview()/embedded_jpeg() on top of darkroom.h.
#pragma once

#include <string>
#include <vector>

#include "darkroom.h"

namespace mf {

struct FrameOptions {
  std::string film;            // films.json key
  std::string data_dir;        // films.json + tables/
  std::string demosaic = "AHD";
  double ev = 0;
  bool half = false, dust = false, border = false, date = false;
  int quality = 95;
  std::string when;            // the date to stamp; empty = the RAW's capture time
  std::string film_note;       // EXIF description; empty = the film's title (develop.py)
  std::string frame_name;      // the RAW's own name when raw is a copy named otherwise (grain seed)
  bool has_seed = false;
  uint64_t seed = 0;
  bool has_film_def = false;   // film_def: a films.json entry in place of film's
  Film film_def;
};

// a "knobs" object ({"GRAIN_SHARED": ..., ...}) onto the darkroom's defaults
Knobs knobs_from_json(const Json& j);

FrameOptions frame_options_from_json(const std::string& json, const std::string& default_data_dir);

// returns develop_frame's dict as JSON ({"w", "h", "secs", "clip", "ev", ...})
std::string develop_frame(const std::string& raw, const std::string& out_jpg, const FrameOptions& o,
                          const Progress& progress = {}, const Dumper* dump = nullptr,
                          RGB8* out_pixels = nullptr);

std::vector<uint8_t> preview_jpeg(const std::string& raw, const std::string& film_key, double ev,
                                  int long_edge, const std::string& data_dir,
                                  const Progress& progress = {}, RGB8* out_pixels = nullptr);

}  // namespace mf
