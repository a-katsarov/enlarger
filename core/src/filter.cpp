// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The colour filters for black-and-white film: see filter.h.
#include "filter.h"

#include <algorithm>
#include <cfloat>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <stdexcept>

#include "fileio.h"
#include "json.h"
#include "params.h"

namespace mf {

namespace {

[[noreturn]] void bad(const std::string& what) { throw std::runtime_error("filters.json: " + what); }

// a number that is there, finite and of a size that makes sense
double number(const Json& j, double lo, double hi, const std::string& what) {
  if (j.type != Json::Number || !(j.num >= lo && j.num <= hi)) bad(what);
  return j.num;
}

// data_dir/filters.json, and the place of this film's group in it (-1: none)
Json read_about(const std::string& data_dir, const Film& film, int& group) {
  Json j = Json::parse(read_file(data_dir + "/filters.json"));
  if (j.number("format", 0) != 1) bad("format");
  if (j["groups"].arr.empty() || j["filters"].arr.empty()) bad("groups or filters");
  group = -1;
  const Json& g = j["films"][film.key];
  if (g.type == Json::Null) return j;
  for (size_t i = 0; i < j["groups"].arr.size(); i++)
    if (g.type == Json::String && j["groups"].arr[i].str == g.str) group = (int)i;
  if (group < 0) bad(film.key + ": no such group");
  return j;
}

Filter filter_of(const Json& j) {
  Filter f;
  f.key = j.string("key", "");
  f.name = j.string("name", "");
  if (f.key.empty() || f.name.empty()) bad("a filter's key or name");
  f.factor = number(j["factor"], 1, 1000, f.key + ": factor");
  return f;
}

// 2^x, |x| < 64, to the last bit or two of a float: by plain arithmetic, so every system gives the same
inline float exp2_f(float x) {
  const int r = (int)(x + 64.5f) - 64;
  const float f = x - (float)r;                       // -0.5 .. 0.5
  const float p = 1.0f + f * (0.693147181f + f * (0.240226507f + f * (0.0555041087f + f * (0.00961812911f +
                  f * (0.00133335581f + f * 0.000154035304f)))));
  int32_t b;
  std::memcpy(&b, &p, 4);
  b += r * (1 << 23);
  float out;
  std::memcpy(&out, &b, 4);
  return out;
}

// v from lo to hi, by value: std::min and std::max choose between references, which keeps a loop from being vectorised
inline float within(float v, float lo, float hi) {
  v = v > lo ? v : lo;
  return v < hi ? v : hi;
}

inline float smooth(float t) {                         // 0 at 0, 1 at 1, flat at both and beyond
  t = within(t, 0, 1);
  return t * t * (3.0f - 2.0f * t);
}

}  // namespace

bool takes_filter(const Film& film) { return film.mono && !film.slide; }

std::vector<Filter> load_filters(const std::string& data_dir, const Film& film) {
  std::vector<Filter> out;
  if (!takes_filter(film)) return out;
  int group;
  const Json j = read_about(data_dir, film, group);
  if (group >= 0)
    for (const Json& f : j["filters"].arr) out.push_back(filter_of(f));
  return out;
}

bool filter_for(const std::string& data_dir, const std::string& key, const Film& film, FilterTable& out, Filter* about) {
  if (key.empty() || key == "none" || !takes_filter(film)) return false;
  int group;
  const Json j = read_about(data_dir, film, group);
  const std::vector<Json>& all = j["filters"].arr;
  size_t at = 0;
  while (at < all.size() && all[at].string("key", "") != key) at++;
  if (at == all.size()) throw std::runtime_error("no filter " + key);
  if (group < 0) throw std::runtime_error("no filters for the film " + film.key);
  const Filter f = filter_of(all[at]);
  if (about) *about = f;

  FilterTable t;
  t.n = (int)number(j["n"], 2, 1025, "n");
  t.dark = number(j["dark"], 1e-9, 1, "dark");
  const double scale = number(j["scale"], 1, 32768, "scale");
  const Json& d = j["domain"];
  t.u0 = number(d["u_min"], 0, 1, "domain"), t.u1 = number(d["u_max"], 0, 1, "domain");
  t.v0 = number(d["v_min"], 0, 1, "domain"), t.v1 = number(d["v_max"], 0, 1, "domain");
  if (!(t.u1 - t.u0 > 0.01 && t.v1 - t.v0 > 0.01)) bad("domain");
  const Json& b = j["basis"];
  if (b.arr.size() != 3) bad("basis");
  for (int r = 0; r < 3; r++) {
    if (b.arr[r].arr.size() != 3) bad("basis");
    for (int c = 0; c < 3; c++) t.basis[r][c] = number(b.arr[r].arr[c], -10, 10, "basis");
  }
  for (const Json& l : j["lights"].arr) {
    t.kelvin.push_back(number(l["kelvin"], 1000, 40000, "lights"));
    if (t.kelvin.size() > 1 && !(t.kelvin.back() > t.kelvin[t.kelvin.size() - 2])) bad("lights not rising");
  }
  const size_t nl = t.kelvin.size(), nf = all.size(), n2 = (size_t)t.n * t.n, one = nl * n2 * nf * 2;
  if (nl == 0) bad("lights");

  // the table: int16, little-endian, by group, light, u, v, filter. Only this film's group is read
  const std::string path = data_dir + "/filters.bin";
  const long long size = file_size(path);
  if (size < 0) throw std::runtime_error("cannot open " + path);
  if (size != (long long)(one * j["groups"].arr.size())) throw std::runtime_error("filters.bin: not the size that filters.json says");
  std::vector<uint8_t> raw(one);
  {
    std::unique_ptr<FILE, int (*)(FILE*)> fp(open_file(path, "rb"), std::fclose);
    if (!fp || std::fseek(fp.get(), (long)(one * group), SEEK_SET) != 0 || std::fread(raw.data(), 1, one, fp.get()) != one)
      throw std::runtime_error("cannot read " + path);
  }
  for (size_t l = 0; l < nl; l++) {
    std::vector<float> s(n2);
    for (size_t i = 0; i < n2; i++) {
      const uint8_t* p = raw.data() + ((l * n2 + i) * nf + at) * 2;
      s[i] = (float)((int16_t)(uint16_t)(p[0] | p[1] << 8) / scale);
      if (std::fabs(s[i]) > P::FILTER_STOPS_MAX) throw std::runtime_error("filters.bin: a filter of more than 16 stops");
    }
    t.stops.push_back(std::move(s));
  }
  out = std::move(t);
  return true;
}

std::vector<float> filter_stops(const FilterTable& t, double kelvin) {
  if (!(kelvin > 0)) kelvin = P::FILTER_LIGHT_K;
  size_t i = 0;
  while (i + 1 < t.kelvin.size() && t.kelvin[i + 1] < kelvin) i++;
  if (i + 1 == t.kelvin.size()) return t.stops[i];
  const double a = 1e6 / t.kelvin[i], b = 1e6 / t.kelvin[i + 1];
  const float w = (float)std::min(std::max((a - 1e6 / kelvin) / (a - b), 0.0), 1.0);
  std::vector<float> s(t.stops[i].size());
  for (size_t k = 0; k < s.size(); k++) s[k] = t.stops[i][k] + w * (t.stops[i + 1][k] - t.stops[i][k]);
  return s;
}

void through_filter(RGBf& lin, const FilterTable& t, const LinearInfo& info, double top, const Plane* diff) {
  const std::vector<float> stops = filter_stops(t, info.light);
  float m[3][3];                                       // basis x to_light
  for (int r = 0; r < 3; r++)
    for (int c = 0; c < 3; c++) {
      double v = 0;
      for (int k = 0; k < 3; k++) v += t.basis[r][k] * info.to_light[k][c];
      m[r][c] = (float)v;
    }
  const int n = t.n, w = lin.w;
  const float dark = (float)t.dark, u0 = (float)t.u0, v0 = (float)t.v0, last = (float)(n - 1);
  const float per_u = (float)((n - 1) / (t.u1 - t.u0)), per_v = (float)((n - 1) / (t.v1 - t.v0));
  // what is burnt out was cut where the picture is white in ITS balance, and to_light makes a colour of that white. So a
  // channel that is cut counts as what a white of the scene, as bright as the channels left say, would have there
  double back[3][3];
  float white[3] = {1, 1, 1};                          // in the picture's own balance
  bool moved = false;
  for (int r = 0; r < 3; r++)
    for (int c = 0; c < 3; c++) moved = moved || info.to_light[r][c] != (r == c);
  if (moved && (moved = inv3(info.to_light, back)))
    for (int r = 0; r < 3; r++) {
      white[r] = (float)(back[r][0] + back[r][1] + back[r][2]);
      moved = moved && white[r] > 0;
    }
  const float all_cut = (float)(top / std::min(std::min(white[0], white[1]), white[2]));
  const float from = (float)(P::FILTER_CUT_FROM * top), per = (float)(1 / ((P::FILTER_CUT_TO - P::FILTER_CUT_FROM) * top));
  const float* s = stops.data();
  // in blocks of a fixed length, a step at a time: that is what a compiler can work out several pixels at once of
  constexpr int B = 64;
  parallel_for(lin.h, [&](int y0, int y1) {
    float red[B] = {}, green[B] = {}, blue[B] = {}, fu[B], fv[B], l[B], ratio[B];
    int32_t row[B], col[B];
    for (int y = y0; y < y1; y++)
      for (int x0 = 0; x0 < w; x0 += B) {
        float* p = lin.row(y) + (size_t)x0 * 3;
        const int have = std::min(B, w - x0);          // the rest of a last, shorter block is worked out for nothing
        for (int x = 0; x < have; x++) red[x] = p[x * 3], green[x] = p[x * 3 + 1], blue[x] = p[x * 3 + 2];
        if (diff) {                                    // the pixel's own brightness with the colour given
          const float *dr = diff[0].row(y) + x0, *db = diff[1].row(y) + x0;
          for (int x = 0; x < have; x++) {
            const float v = (red[x] * P::LUMA[0] + green[x] * P::LUMA[1]) + blue[x] * P::LUMA[2];
            const float r = v + dr[x], b = v + db[x];
            red[x] = within(r, 0, FLT_MAX), blue[x] = within(b, 0, FLT_MAX);
            green[x] = within(((v - P::LUMA[0] * r) - P::LUMA[2] * b) / P::LUMA[1], 0, FLT_MAX);
          }
        }
        for (int x = 0; moved && x < B; x++) {
          const float r = red[x], g = green[x], b = blue[x];
          const float cr = smooth((r - from) * per), cg = smooth((g - from) * per), cb = smooth((b - from) * per);
          const float wr = 1.0f - cr, wg = 1.0f - cg, wb = 1.0f - cb;
          const float light = (((wr * r / white[0] + wg * g / white[1]) + wb * b / white[2]) + 1e-3f * all_cut) / (((wr + wg) + wb) + 1e-3f);
          red[x] = r + cr * within(light * white[0] - r, 0, FLT_MAX);
          green[x] = g + cg * within(light * white[1] - g, 0, FLT_MAX);
          blue[x] = b + cb * within(light * white[2] - b, 0, FLT_MAX);
        }
        for (int x = 0; x < B; x++) {
          const float r = red[x], g = green[x], b = blue[x];
          const float c0 = within((m[0][0] * r + m[0][1] * g) + m[0][2] * b, 0, FLT_MAX) + dark;
          const float c1 = within((m[1][0] * r + m[1][1] * g) + m[1][2] * b, 0, FLT_MAX) + dark;
          const float c2 = within((m[2][0] * r + m[2][1] * g) + m[2][2] * b, 0, FLT_MAX) + dark;
          const float one = 1.0f / ((c0 + c1) + c2);
          const float u = within((c0 * one - u0) * per_u, 0, last), v = within((c2 * one - v0) * per_v, 0, last);
          const int32_t i = (int32_t)within(u, 0, last - 1), j = (int32_t)within(v, 0, last - 1);
          row[x] = i, col[x] = j;
          fu[x] = u - (float)i, fv[x] = v - (float)j;
        }
        for (int x = 0; x < B; x++) {
          const float *a = s + (size_t)row[x] * n + col[x], *b = a + n;
          const float la = a[0] + fv[x] * (a[1] - a[0]), lb = b[0] + fv[x] * (b[1] - b[0]);
          l[x] = la + fu[x] * (lb - la);
        }
        for (int x = 0; x < B; x++) ratio[x] = exp2_f(l[x]);
        for (int x = 0; x < have; x++) p[x * 3] *= ratio[x], p[x * 3 + 1] *= ratio[x], p[x * 3 + 2] *= ratio[x];
      }
  });
}

std::string filter_note(const Filter& f) {
  if (f.number().empty()) return " like " + f.name;
  return (std::strchr("aeiou", f.name[0]) ? " through an " : " through a ") + f.name + " filter";
}

std::string filters_json(const std::string& data_dir, const Film& film) {
  std::string s = "{\"filters\": [";
  char b[32];
  bool first = true;
  for (const Filter& f : load_filters(data_dir, film)) {
    std::snprintf(b, sizeof b, "%g", f.factor);
    s += std::string(first ? "" : ", ") + "{\"key\": \"" + json_escape(f.key) + "\", \"name\": \"" + json_escape(f.name) +
         "\", \"number\": \"" + json_escape(f.number()) + "\", \"factor\": " + b + "}";
    first = false;
  }
  return s + "]}";
}

}  // namespace mf
