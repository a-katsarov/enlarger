// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Own profiles: a stock film (data/films.json, never changed) as the base, with an own LUT
// (lut.h) in place of its table and the base's grain, halation and softness scaled, the grain
// switched off, or the white balance of another colour temperature. Given as keys of the options
// JSON of mfdev_develop, mfdev_develop_linear and mfdev_preview_opts:
//
//   key           unit                         range         absent
//   grain_size    x the base's grain_size      0.25 .. 4     1 (the base's)
//   grain_amount  x the base's grain           0 .. 4        1
//   halation      x the base's halation        0 .. 4        1
//   softness      x the base's soft            0 .. 4        1
//   no_grain      true: no grain at all        true / false  false
//   film_wb       true: the base film's kelvin true / false  false (the camera's balance)
//   kelvin        white balance, K             2000 .. 12000 none (film_wb or the camera's)
//   paper         key of data/papers.json      of the film's none (the paper of the film's
//                 (paper.h): the print on it   kind          table: paper.h's reference)
//   filter        key of data/filters.json     black and     none ("none" too); any other
//                 (filter.h): shot through it  white film    film does without it
//
// With none of them the base film develops exactly as itself.
#pragma once

#include <string>

#include "films.h"
#include "json.h"

namespace mf {

struct ProfileLimit {
  const char* key;
  double lo, hi;
};
extern const ProfileLimit PROFILE_LIMITS[5];  // grain_size, grain_amount, halation, softness, kelvin

struct Profile {
  double grain_size = 1, grain_amount = 1, halation = 1, softness = 1;
  bool no_grain = false;
  bool film_wb = false;
  double kelvin = 0;  // 0: none given
  std::string paper;  // empty: none given
  std::string filter; // empty or "none": none
};

// the profile keys of an options object; throws std::runtime_error naming a key out of its range
Profile profile_from_json(const Json& j);

// the base film with the profile's scales (nothing changes when they are absent)
void apply_profile(Film& f, const Profile& p);

// the white balance to read the RAW with: "kelvin", else the base film's own with "film_wb",
// else 0 (the camera's)
double profile_kelvin(const Profile& p, const Film& base);

// {"grain_size": [0.25, 4], ...} as JSON, for the apps' sliders
std::string profile_limits_json();

}  // namespace mf
