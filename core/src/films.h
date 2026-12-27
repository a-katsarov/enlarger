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
  double kelvin = 0;  // the light the film is balanced for (K); the camera's white balance on M-Film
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
  // grain_fp: the grain as measured from scans of the film (its fingerprint, desktop/filmcheck/grain),
  // instead of the parametric grain: band-pass layers of one noise (differences of gaussians at
  // sigma[0..nb], in pixels of a frame 3068 px wide), their amplitudes gain[anchor][band] at the tones
  // 32/96/160/224, the value distribution (quantiles q[anchor][i] of the grain over its sd at the
  // probabilities p[i], mapped on the grain blurred by lp[anchor]), colour: each colour
  // k * shared + sqrt(1 - k^2) * own noise, times rgb[anchor][c]; the strength per tone is the film's
  // grain_tone_gain (tone_gain), or, for a film measured from its black to its white, its grain_tone_curve:
  // [[tone, strength], ...] of the print, straight lines between them, flat beyond
  struct Fp {
    int nb = 0, nq = 0;
    double sigma[17] = {}, gain[4][16] = {}, p[33] = {}, q[4][33] = {};
    double k[4] = {1, 1, 1, 1}, rgb[4][3] = {{1, 1, 1}, {1, 1, 1}, {1, 1, 1}, {1, 1, 1}};
    double lp[4] = {0, 0, 0, 0};
    double tone_gain[4] = {1, 1, 1, 1};
    std::vector<double> curve_tone, curve_gain;   // grain_tone_curve; empty: tone_gain
    double size = 1;   // an own profile's grain_size: every band's sigma (and the value map's blur) times this
  };
  bool has_fp = false;
  Fp fp;
  // grain_table: the film's entry of data/grain.json, the grain of its layers (grain.h), in place of all the
  // grain above (grain > 0 still says that there is any); an own profile's grain_size and grain_amount for it
  std::string grain_table;
  double table_size = 1, table_amount = 1;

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
