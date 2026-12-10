// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Film stocks (data/films.json) and their colour tables (data/tables/LOOKnn.LUT), read at
// runtime: nothing about a film is compiled in.
#pragma once

#include <string>
#include <utility>
#include <vector>

#include "json.h"

namespace mf {

struct Film {
  int index = 0;
  std::string key, brand, name, shortname, process;
  int slide = 0, mono = 0;
  double ev = 0, halation = 0, hal_thr = 1, grain = 0;
  double hal_tint[3] = {1, 1, 1};
  double grain_size = 1.0, soft = 0.7, edge = 0.0;
  bool has_grain_shared = false;
  double grain_shared = 0;
  std::vector<std::pair<double, double>> grain_scales;  // the film's own [share, weight] of each size (else the darkroom's)
  bool has_grain_rgb = false;     // the film's own weights of each colour's own grain (else the darkroom's)
  double grain_rgb[3] = {1, 1, 1};
  double grain_own_size = 1.0;    // each colour's own grain this many times the shared one's size (colour noise in coarser clumps)
  double grain_sharpen = 0.0;     // the grain unsharp-masked like a sharpened scan: amount ...
  double grain_sharpen_size = 1.0;  // ... and the mask's sigma, in cells
  double grain_power = 1.0;       // the grain raised to this power, sign kept: above 1, sparser and stronger clumps

  std::string title() const { return brand + " " + name; }
  static Film of(const Json& d);  // darkroom.Film.of
};

double edge_for(const std::string& process, int mono);

// 33^3 entries, red fastest, as float32 (load_table)
struct Table {
  std::vector<float> v;  // GRID^3 * 3
};

std::string read_file(const std::string& path);
Table load_table(const std::string& path);

// films.json in dir/films.json, the film with this key (throws if missing)
Film load_film(const std::string& data_dir, const std::string& key);
std::string table_path(const std::string& data_dir, const Film& f);

}  // namespace mf
