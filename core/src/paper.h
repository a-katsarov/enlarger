// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Photographic papers (data/papers.json): the print on another paper than the one the film's table
// already prints on.
//
// A film's table is the finished print on one paper, the reference of its kind: ILFORD MULTIGRADE IV RC
// for black and white, KODAK PORTRA ENDURA for a colour negative. Another paper is a second step after
// the table, for each colour alone: the print's tone goes back through the reference's own characteristic
// curve to the light the paper got, and that light through the other paper's curve. Both are put
// together at the grey of 18 % (density 0.745), which stays where it is, as a printer times each paper
// for the same mid grey. The white is the paper's white, and the black as deep as the other paper's
// density says against the reference's: shallower comes out lighter, deeper darker. Last comes the
// paper's own colour (its tint; it fades towards black).
//
// The grain is the negative's, so it goes through the paper's slope: the share of it before the table
// passes through the curve with the picture, the share added after the table is multiplied by the slope.
//
// The reference paper is no step at all: the print is, bit for bit, the one without a paper. Slides
// have no paper: the film itself is the picture.
#pragma once

#include <string>
#include <utility>
#include <vector>

#include "films.h"

namespace mf {

struct Paper {
  std::string key, kind, brand, name;   // kind: "bw" or "colour"
  bool reference = false;               // the paper the tables of this kind are printed on
  std::vector<std::pair<double, double>> curve[3];  // [log exposure, density above the white] of each colour
  double tint_grey[2] = {0, 0}, tint_white[2] = {0, 0};  // CIELAB a*, b* of a mid grey and of the white
};

// the print's tones (0..255, each colour alone) on the reference paper -> on another paper
struct PaperTones {
  static constexpr int PER_LEVEL = 4;               // samples a level, straight lines between them
  static constexpr int N = 255 * PER_LEVEL + 1;
  std::vector<float> tone[3], slope[3];             // N of each; slope: levels of this paper a level of the reference's

  float at(int c, float t) const { return read(tone[c], t); }
  float slope_at(int c, float t) const { return read(slope[c], t); }

 private:
  static float read(const std::vector<float>& v, float t) {
    const float x = (t < 0 ? 0.0f : t > 255 ? 255.0f : t) * PER_LEVEL;
    const int i = (int)x < N - 2 ? (int)x : N - 2;
    return v[i] + (x - i) * (v[i + 1] - v[i]);
  }
};

// every paper of data_dir/papers.json, in its order; throws when the file cannot be used
std::vector<Paper> load_papers(const std::string& data_dir);

// "bw", "colour", or "" for a slide (no paper)
std::string paper_kind(const Film& film);

// the tones of a film's print on this paper; table: the film's own table (or an own LUT's), whose
// darkest and lightest are the reference paper's black and white
PaperTones paper_tones(const Paper& paper, const Paper& reference, const Table& table);

// the paper to print on: false when it is no step at all (key empty, or the reference of the film's
// kind). Throws when there is no such paper or it is not of the film's kind. title: its maker and name.
bool paper_for(const std::string& data_dir, const std::string& key, const Film& film, const Table& table,
               PaperTones& out, std::string* title = nullptr);

// for the apps' choice of paper: the tones of every paper of the film's kind, so a finished picture on
// the reference paper can be shown on the others: {"kind": "bw", "papers": {KEY: [[256], [256], [256]]}}
// (numbers 0..255); {"kind": "", "papers": {}} for a slide
std::string papers_json(const std::string& data_dir, const Film& film, const Table& table);

}  // namespace mf
