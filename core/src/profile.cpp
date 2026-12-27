// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Own profiles on a stock film: see profile.h.
#include "profile.h"

#include <cstdio>
#include <stdexcept>

namespace mf {

const ProfileLimit PROFILE_LIMITS[5] = {
    {"grain_size", 0.25, 4}, {"grain_amount", 0, 4}, {"halation", 0, 4}, {"softness", 0, 4}, {"kelvin", 2000, 12000}};

static double checked(const Json& j, const ProfileLimit& l, double def) {
  const Json& v = j[l.key];
  if (v.type == Json::Null) return def;
  if (v.type != Json::Number || !(v.num >= l.lo && v.num <= l.hi)) {
    char b[160];
    std::snprintf(b, sizeof b, "profile: %s must be a number from %g to %g", l.key, l.lo, l.hi);
    throw std::runtime_error(b);
  }
  return v.num;
}

Profile profile_from_json(const Json& j) {
  Profile p;
  if (j.type != Json::Object) return p;
  p.grain_size = checked(j, PROFILE_LIMITS[0], 1);
  p.grain_amount = checked(j, PROFILE_LIMITS[1], 1);
  p.halation = checked(j, PROFILE_LIMITS[2], 1);
  p.softness = checked(j, PROFILE_LIMITS[3], 1);
  p.kelvin = checked(j, PROFILE_LIMITS[4], 0);
  p.no_grain = j.boolean("no_grain", false);
  p.film_wb = j.boolean("film_wb", false);
  p.paper = j.string("paper", "");
  p.filter = j.string("filter", "");
  return p;
}

void apply_profile(Film& f, const Profile& p) {
  if (p.grain_size != 1) f.grain_size *= p.grain_size, f.fp.size *= p.grain_size;   // fp: the fingerprint's grain
  if (p.grain_amount != 1) f.grain *= p.grain_amount;
  f.table_size *= p.grain_size, f.table_amount *= p.grain_amount;                   // the grain of its layers
  if (p.halation != 1) f.halation *= p.halation;
  if (p.softness != 1) f.soft *= p.softness;
  if (p.no_grain) f.grain = 0;
}

double profile_kelvin(const Profile& p, const Film& base) {
  if (p.kelvin > 0) return p.kelvin;
  if (p.film_wb && base.kelvin > 0) return base.kelvin;
  return 0;
}

std::string profile_limits_json() {
  std::string s = "{";
  char b[96];
  for (int i = 0; i < 5; i++) {
    std::snprintf(b, sizeof b, "%s\"%s\": [%g, %g]", i ? ", " : "", PROFILE_LIMITS[i].key, PROFILE_LIMITS[i].lo,
                  PROFILE_LIMITS[i].hi);
    s += b;
  }
  return s + "}";
}

}  // namespace mf
