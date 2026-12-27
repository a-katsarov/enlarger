// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
//
// develop.py's develop_frame() and gui_api.py's preview()/embedded_jpeg() on top of darkroom.h.
#pragma once

#include <functional>
#include <string>
#include <vector>

#include "darkroom.h"
#include "lut.h"
#include "profile.h"

namespace mf {

struct FrameOptions {
  std::string film;            // films.json key
  std::string data_dir;        // films.json + tables/
  std::string demosaic = "AHD";
  double ev = 0;
  bool half = false, dust = false, border = false, date = false;
  int quality = 95;
  std::string when;            // the date to expose with date; empty = the RAW's capture time
  std::string film_note;       // EXIF description; empty = "Enlarger, like KODAK Portra 400", then the filter and the paper
  std::string frame_name;      // the RAW's own name when raw is a copy named otherwise (grain seed)
  bool has_seed = false;
  uint64_t seed = 0;
  bool has_film_def = false;   // film_def: a films.json entry in place of film's
  Film film_def;
  std::string lut, lut_input;  // own LUT (lut.h): a .cube in place of the film's colour table
  int lut_max_size = CUBE_MAX_3D;  // a bigger 3D .cube is refused (too_big)
  Profile profile;             // own profile (profile.h): the film's grain, halation, softness, white balance
};

// a "knobs" object ({"GRAIN_SHARED": ..., ...}) onto the darkroom's defaults
Knobs knobs_from_json(const Json& j);

FrameOptions frame_options_from_json(const std::string& json, const std::string& default_data_dir);

// returns develop_frame's dict as JSON ({"w", "h", "secs", "clip", "ev", ...})
std::string develop_frame(const std::string& raw, const std::string& out_jpg, const FrameOptions& o,
                          const Progress& progress = {}, const Dumper* dump = nullptr,
                          RGB8* out_pixels = nullptr);

// The exposure preview's picture: the RAW read at half size (linear(..., half)) and box-shrunk to
// long_edge on its longer side (<= 0: PREVIEW_W, as gui_api.preview), LINEAR, at kelvin's
// white balance (0: the camera's). preview_jpeg develops it; the desktop's preview develops the
// same picture (mfdev_preview_linear, then mfdev_develop_linear), so both show the same print.
RGBf preview_linear(const std::string& raw, int long_edge, double kelvin, LinearInfo& info,
                    const std::function<bool(double)>& progress = {});

// The frame read small as preview_jpeg reads it (film_key and profile give the white balance), kept
// in its cache without developing it: the phone reads the frames beside the one on the easel ahead
// (mfdev_preview_prefetch). false: it was kept already.
bool preview_prefetch(const std::string& raw, const std::string& film_key, int long_edge,
                      const std::string& data_dir, const Profile& profile = Profile(),
                      const std::function<bool(double)>& progress = {});

// lut / lut_input: an own LUT (lut.h) in place of the film's colour table; empty = the film's.
// date, when: the date in the corner as in the print (FrameOptions)
std::vector<uint8_t> preview_jpeg(const std::string& raw, const std::string& film_key, double ev,
                                  int long_edge, const std::string& data_dir,
                                  const Progress& progress = {}, RGB8* out_pixels = nullptr,
                                  const std::string& lut = "", const std::string& lut_input = "",
                                  const Profile& profile = Profile(), int lut_max_size = CUBE_MAX_3D,
                                  bool date = false, const std::string& when = "");

}  // namespace mf
