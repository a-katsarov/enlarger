// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#include "films.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <stdexcept>

#include "fileio.h"
#include "params.h"

namespace mf {

double edge_for(const std::string& process, int mono) {
  if (process == "C-41" && !mono) return P::EDGE_C41_COLOUR;
  if (process == "E-6" || process == "K-14" || process == "X-PRO") return P::EDGE_SLIDE;
  return P::EDGE_OTHER;
}

// grain_fp (and grain_tone_gain, grain_tone_curve) of a films.json entry, only when every part of it can be used: numbers
// that are finite, sigma strictly increasing within (0, FP_SIGMA_MAX], p strictly increasing within (0, 1)
// with gaps the value map can divide by, every row as long as sigma and p say; otherwise the film keeps its
// parametric grain
static bool fp_of(const Json& d, Film::Fp& out) {
  const Json& fp = d["grain_fp"];
  if (fp.type != Json::Object) return false;
  auto num = [](const Json& j, double& v) {
    if (j.type != Json::Number || !std::isfinite(j.num)) return false;
    v = j.num;
    return true;
  };
  auto row = [&](const Json& j, int n, double* v) {   // exactly n finite numbers
    if (j.type != Json::Array || (int)j.arr.size() != n) return false;
    for (int i = 0; i < n; i++)
      if (!num(j.arr[i], v[i])) return false;
    return true;
  };
  // one number for every anchor, or one per anchor
  auto per_anchor = [&](const Json& j, double* v4, double dflt) {
    if (j.type == Json::Null) {
      for (int a = 0; a < 4; a++) v4[a] = dflt;
      return true;
    }
    if (j.type == Json::Number) {
      if (!num(j, v4[0])) return false;
      for (int a = 1; a < 4; a++) v4[a] = v4[0];
      return true;
    }
    return row(j, 4, v4);
  };
  Film::Fp F;
  const Json &sg = fp["sigma"], &gn = fp["gain"], &pp = fp["p"], &qq = fp["q"];
  if (sg.type != Json::Array || pp.type != Json::Array) return false;
  const int nb = (int)sg.arr.size() - 1, nq = (int)pp.arr.size();
  if (nb < 1 || nb > 16 || nq < 2 || nq > 33) return false;
  F.nb = nb, F.nq = nq;
  if (!row(sg, nb + 1, F.sigma) || !row(pp, nq, F.p)) return false;
  for (int j = 0; j <= nb; j++)
    if (F.sigma[j] <= 0 || F.sigma[j] > P::FP_SIGMA_MAX || (j > 0 && F.sigma[j] <= F.sigma[j - 1])) return false;
  for (int i = 0; i < nq; i++)
    if (F.p[i] < P::FP_P_GAP || F.p[i] > 1 - P::FP_P_GAP || (i > 0 && F.p[i] - F.p[i - 1] < P::FP_P_GAP)) return false;
  if (gn.type != Json::Array || gn.arr.size() != 4 || qq.type != Json::Array || qq.arr.size() != 4) return false;
  for (int a = 0; a < 4; a++) {
    if (!row(gn.arr[a], nb, F.gain[a]) || !row(qq.arr[a], nq, F.q[a])) return false;
    for (int j = 0; j < nb; j++)
      if (F.gain[a][j] < 0) return false;
  }
  if (!per_anchor(fp["shared"], F.k, 1.0)) return false;
  for (int a = 0; a < 4; a++) F.k[a] = std::min(std::max(F.k[a], 0.0), 1.0);
  const Json& rg = fp["rgb"];      // [r, g, b], or one [r, g, b] per tone anchor
  if (rg.type == Json::Array && rg.arr.size() == 3) {
    if (!row(rg, 3, F.rgb[0])) return false;
    for (int a = 1; a < 4; a++)
      for (int c = 0; c < 3; c++) F.rgb[a][c] = F.rgb[0][c];
  } else if (rg.type == Json::Array && rg.arr.size() == 4) {
    for (int a = 0; a < 4; a++)
      if (!row(rg.arr[a], 3, F.rgb[a])) return false;
  } else if (rg.type != Json::Null) {
    return false;
  }
  if (!per_anchor(fp["lp"], F.lp, 0.0)) return false;
  for (int a = 0; a < 4; a++) {
    if (F.lp[a] > P::FP_SIGMA_MAX) return false;
    F.lp[a] = std::max(F.lp[a], 0.0);
  }
  const Json& tg = d["grain_tone_gain"];   // the strength per tone anchor
  if (tg.type != Json::Null) {
    if (!row(tg, 4, F.tone_gain)) return false;
    for (int a = 0; a < 4; a++)
      if (F.tone_gain[a] < 0) return false;
  }
  const Json& tc = d["grain_tone_curve"];  // the strength tone by tone, in place of the four anchors
  if (tc.type != Json::Null) {
    if (tc.type != Json::Array || tc.arr.size() < 2 || tc.arr.size() > 256) return false;
    for (const Json& e : tc.arr) {
      double v[2];
      if (!row(e, 2, v) || v[0] < 0 || v[0] > 255 || v[1] < 0) return false;
      if (!F.curve_tone.empty() && v[0] <= F.curve_tone.back()) return false;
      F.curve_tone.push_back(v[0]);
      F.curve_gain.push_back(v[1]);
    }
  }
  out = F;
  return true;
}

Film Film::of(const Json& d) {
  Film f;
  f.index = (int)d.number("index", 0);
  f.key = d.string("key", "");
  f.brand = d.string("brand", "");
  f.name = d.string("name", "");
  f.shortname = d.string("shortname", "");
  f.process = d.string("process", "");
  f.slide = (int)d.number("slide", 0);
  f.mono = (int)d.number("mono", 0);
  f.ev = d.number("ev", 0);
  f.kelvin = d.number("kelvin", 0);
  f.halation = d.number("halation", 0);
  f.hal_thr = d.number("hal_thr", 1);
  f.grain = d.number("grain", 0);
  const Json& t = d["hal_tint"];
  for (int c = 0; c < 3; c++) f.hal_tint[c] = c < (int)t.arr.size() ? t.arr[c].num : 1.0;
  f.grain_size = d.number("grain_size", P::GRAIN_SIZE_DEFAULT);
  f.soft = d.number("soft", P::SOFT_DEFAULT);
  f.edge = d.has("edge") ? d.number("edge", 0) : edge_for(f.process, f.mono);
  const Json& gs = d["grain_shared"];
  if (gs.type == Json::Number) {
    f.has_grain_shared = true;
    f.grain_shared = gs.num;
  }
  const Json& sc = d["grain_scales"];
  if (sc.type == Json::Array)
    for (const Json& e : sc.arr)
      if (e.type == Json::Array && e.arr.size() == 2) f.grain_scales.push_back({e.arr[0].num, e.arr[1].num});
  const Json& gr = d["grain_rgb"];
  if (gr.type == Json::Array && gr.arr.size() == 3) {
    f.has_grain_rgb = true;
    for (int c = 0; c < 3; c++) f.grain_rgb[c] = gr.arr[c].num;
  }
  f.grain_own_size = d.number("grain_own_size", 1.0);
  const Json& sh = d["grain_sharpen"];
  if (sh.type == Json::Array && sh.arr.size() == 2) {
    f.grain_sharpen = sh.arr[0].num;
    f.grain_sharpen_size = sh.arr[1].num;
  }
  f.grain_power = d.number("grain_power", 1.0);
  f.has_fp = fp_of(d, f.fp);
  f.grain_table = d.string("grain_table", "");
  return f;
}

std::string read_file(const std::string& path) {
  FILE* fp = open_file(path, "rb");
  if (!fp) throw std::runtime_error("cannot open " + path);
  std::string s;
  char buf[65536];
  size_t n;
  while ((n = std::fread(buf, 1, sizeof buf, fp)) > 0) s.append(buf, n);
  std::fclose(fp);
  return s;
}

Table load_table(const std::string& path) {
  std::string data = read_file(path);
  const size_t n = (size_t)P::GRID * P::GRID * P::GRID * 3;
  if (data.size() != 8 + n || data.compare(0, 4, "FOL1") != 0)
    throw std::runtime_error(path + ": not a film table");
  Table t;
  t.v.resize(n);
  for (size_t i = 0; i < n; i++) t.v[i] = (float)(uint8_t)data[8 + i];
  return t;
}

Film load_film(const std::string& data_dir, const std::string& key) {
  Json j = Json::parse(read_file(data_dir + "/films.json"));
  for (const Json& f : j["films"].arr)
    if (f.string("key", "") == key) return Film::of(f);
  throw std::runtime_error("no film stock " + key);
}

std::string table_path(const std::string& data_dir, const Film& f) {
  char name[32];
  std::snprintf(name, sizeof name, "/tables/LOOK%02d.LUT", f.index);
  return data_dir + name;
}

}  // namespace mf
