// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
//
// The darkroom's develop(): steps 5-9 on the linear frame from raw.h.
#pragma once

#include <functional>
#include <string>

#include "common.h"
#include "films.h"
#include "filter.h"
#include "grain.h"
#include "paper.h"
#include "params.h"
#include "raw.h"

namespace mf {

// The darkroom's constants that tools/filmcheck.py tries other values of (its "knobs"); the
// defaults are params.h's, so a develop without knobs is the one both apps make.
struct Knobs {
  double sensor_quiet = P::SENSOR_QUIET;
  double chroma_sigma = P::CHROMA_SIGMA;
  double grain_shared = P::GRAIN_SHARED;     // a film's own grain_shared still wins
  double grain_post = P::GRAIN_POST;
  double grain_rgb[3] = {P::GRAIN_RGB[0], P::GRAIN_RGB[1], P::GRAIN_RGB[2]};
  std::vector<P::GrainScale> grain_scales{std::begin(P::GRAIN_SCALES), std::end(P::GRAIN_SCALES)};
};

struct DevelopParams {
  double ev_offset = 0.0;
  bool dust = false, border = false;
  std::string when;  // the date to expose on the film ("YYYY-MM-DD ..."); empty = none
  double date_colour = 1;  // how much of its colour the date keeps on colour film: what an own LUT leaves (lut_colour)
  bool has_seed = false;
  uint64_t seed = 0;
  Knobs knobs;
  const FilterTable* filter = nullptr;  // a colour filter before the film (filter.h); none: no filter
  const PaperTones* paper = nullptr;  // the print on another paper (paper.h); none: the paper of the film's table
  const GrainTable* grain = nullptr;  // the grain of the film's layers (grain.h); none: the film's own other grain
  // for measuring only (filmcheck): the image is a crop at (crop_x, crop_y) of a frame_w x frame_h
  // frame, and the grain, its size, the softening and the vignette are made as for the whole frame.
  // 0 = the image is the whole frame (the apps never set these).
  int frame_w = 0, frame_h = 0, crop_x = 0, crop_y = 0;
};

struct DevelopResult {
  double ev = 0;  // what the scanner judged (info["ev"])
};

// fraction 0..1 of this function's work and a short stage id; return false to cancel
using Progress = std::function<bool(double, const char*)>;
// for the host comparison tool: called with each step's result
struct Dumper {
  std::function<void(const char*, const RGBf&)> rgb;
  std::function<void(const char*, const Plane&)> plane;
  std::function<void(const char*, const RGB8&)> rgb8;
};

// darkroom.develop(path, film, lut, ..., linear_image=(lin, info)); lin is used up.
// path names the frame: its grain comes from it (frame_seed).
RGB8 develop(const std::string& path, RGBf& lin, const LinearInfo& info, const Film& film,
             const Table& lut, const DevelopParams& opt, DevelopResult& res,
             const Progress& progress = {}, const Dumper* dump = nullptr);

uint32_t frame_seed(const std::string& path);
// the same with the frame's own name (the file at path may be a copy named otherwise)
uint32_t frame_seed(const std::string& path, const std::string& name);
uint32_t crc32(const void* data, size_t n);

// pieces exposed for the preview path and the tests
RGBf shrink(const RGBf& img, int w, int h);
void print_size(int w, int h, int& pw, int& ph);
// the film border's width (develop's "border") on a print scale times FULL_W wide, on each side
int border_width(double scale);
double grain_strength(const Film& film, const Table& lut);
double scanner_ev(const RGBf& small, const Film& film);
// darkroom._gauss_here on one plane (tools/filmcheck.py measures with it)
Plane gauss_here(const Plane& a, double sigma);

}  // namespace mf
