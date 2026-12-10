// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#include "films.h"

#include <cstdio>
#include <stdexcept>

#include "params.h"

namespace mf {

double edge_for(const std::string& process, int mono) {
  if (process == "C-41" && !mono) return P::EDGE_C41_COLOUR;
  if (process == "E-6" || process == "K-14" || process == "X-PRO") return P::EDGE_SLIDE;
  return P::EDGE_OTHER;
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
  return f;
}

std::string read_file(const std::string& path) {
  FILE* fp = std::fopen(path.c_str(), "rb");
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
