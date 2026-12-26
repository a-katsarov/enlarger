// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The print on another photographic paper: see paper.h.
#include "paper.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <stdexcept>

#include "json.h"
#include "params.h"

namespace mf {

namespace {

double srgb_to_linear(double t) {   // 0..255 -> 0..1
  t /= 255;
  return t <= 0.04045 ? t / 12.92 : std::pow((t + 0.055) / 1.055, 2.4);
}

double linear_to_srgb(double v) {   // 0..1 -> 0..255
  return 255 * (v <= 0.0031308 ? 12.92 * v : 1.055 * std::pow(v, 1 / 2.4) - 0.055);
}

// a characteristic curve that can be read both ways: the density made strictly increasing
struct Curve {
  std::vector<double> h, d;
  explicit Curve(const std::vector<std::pair<double, double>>& pts) {
    double top = 0;
    for (size_t i = 0; i < pts.size(); i++) {
      top = std::max(top, pts[i].second);
      h.push_back(pts[i].first);
      d.push_back(top + i * 1e-7);
    }
  }
  static double read(const std::vector<double>& x, const std::vector<double>& y, double v) {   // flat beyond the ends
    if (v <= x.front()) return y.front();
    if (v >= x.back()) return y.back();
    const size_t i = std::upper_bound(x.begin(), x.end(), v) - x.begin();
    return y[i - 1] + (v - x[i - 1]) / (x[i] - x[i - 1]) * (y[i] - y[i - 1]);
  }
  double density(double e) const { return read(h, d, e); }
  double exposure(double dens) const { return read(d, h, dens); }
  double dmax() const { return d.back(); }
};

// CIELAB (D65) of an sRGB print -> 0..255
void lab_to_srgb(double L, double a, double b, double out[3]) {
  const double fy = (L + 16) / 116, f[3] = {fy + a / 500, fy, fy - b / 200}, white[3] = {0.9505, 1.0, 1.089};
  double x[3];
  for (int i = 0; i < 3; i++) x[i] = (f[i] > 6.0 / 29 ? f[i] * f[i] * f[i] : (f[i] - 16.0 / 116) / 7.787) * white[i];
  static const double M[3][3] = {{3.2406, -1.5372, -0.4986}, {-0.9689, 1.8758, 0.0415}, {0.0557, -0.2040, 1.0570}};
  for (int c = 0; c < 3; c++) {
    const double v = M[c][0] * x[0] + M[c][1] * x[1] + M[c][2] * x[2];
    out[c] = linear_to_srgb(std::min(std::max(v, 0.0), 1.0));
  }
}

bool finite_pair(const Json& j, double& a, double& b) {
  if (j.type != Json::Array || j.arr.size() != 2) return false;
  for (const Json& e : j.arr)
    if (e.type != Json::Number || !std::isfinite(e.num)) return false;
  a = j.arr[0].num, b = j.arr[1].num;
  return true;
}

Paper paper_of(const Json& j) {
  Paper p;
  p.key = j.string("key", "");
  const auto bad = [&](const char* what) { return std::runtime_error("papers.json: " + p.key + ": " + what); };
  p.kind = j.string("kind", "");
  p.brand = j.string("brand", "");
  p.name = j.string("name", "");
  p.reference = j.boolean("reference", false);
  if (p.key.empty() || (p.kind != "bw" && p.kind != "colour")) throw bad("key or kind");
  const Json& cs = j["curves"];
  if (cs.type != Json::Array || (cs.arr.size() != 1 && cs.arr.size() != 3)) throw bad("one curve or three");
  for (int c = 0; c < 3; c++) {
    const Json& q = cs.arr[cs.arr.size() == 1 ? 0 : c];
    for (const Json& e : q.arr) {
      double h, d;
      if (!finite_pair(e, h, d) || (!p.curve[c].empty() && h <= p.curve[c].back().first)) throw bad("a curve's points");
      p.curve[c].push_back({h, d});
    }
    if (p.curve[c].size() < 2 || p.curve[c].back().second < P::PAPER_GREY_D + 0.1) throw bad("a curve that does not reach mid grey");
  }
  const Json& t = j["tint"];
  if (t.type == Json::Object && (!finite_pair(t["grey"], p.tint_grey[0], p.tint_grey[1]) ||
                                 !finite_pair(t["white"], p.tint_white[0], p.tint_white[1])))
    throw bad("tint");
  return p;
}

const Paper& reference_of(const std::vector<Paper>& all, const std::string& kind) {
  for (const Paper& p : all)
    if (p.reference && p.kind == kind) return p;
  throw std::runtime_error("papers.json: no reference paper for " + kind);
}

}  // namespace

std::vector<Paper> load_papers(const std::string& data_dir) {
  const Json j = Json::parse(read_file(data_dir + "/papers.json"));
  std::vector<Paper> out;
  for (const Json& p : j["papers"].arr) out.push_back(paper_of(p));
  return out;
}

std::string paper_kind(const Film& film) { return film.slide ? "" : film.mono ? "bw" : "colour"; }

PaperTones paper_tones(const Paper& paper, const Paper& ref, const Table& table) {
  // the reference's black and white in this table. Its white is the lightest of all it holds, one for the three
  // colours: the papers' white is neutral, and a table's own lightest greys are not always. Its black is the
  // darkest it holds; in a colour table the darkest of its greys, each colour's own (a pure colour goes darker
  // than the black in one of the three, and would tint the black)
  const bool colour = paper.kind == "colour";
  const size_t G = P::GRID;
  double lo[3] = {255, 255, 255}, hi = 0;
  for (float v : table.v) hi = std::max(hi, (double)v);
  for (size_t i = 0; i < table.v.size() / 3; i += colour ? G * G + G + 1 : 1)
    for (int c = 0; c < 3; c++) lo[c] = std::min(lo[c], (double)table.v[i * 3 + c]);
  // how much darker or lighter the paper's deepest black is, one for the three colours: the black stays as
  // neutral as it was
  double deep_a = 0, deep_b = 0;
  for (int c = 0; c < 3; c++) deep_a += Curve(ref.curve[c]).dmax() / 3, deep_b += Curve(paper.curve[c]).dmax() / 3;
  const double black_a = std::pow(10, -deep_a), black_b = std::pow(10, -deep_b);
  const int N = PaperTones::N;
  const double step = 1.0 / PaperTones::PER_LEVEL;
  std::vector<double> t[3];
  for (int c = 0; c < 3; c++) {
    const Curve a(ref.curve[c]), b(paper.curve[c]);
    const double tlo = std::min(lo[c], hi - 1), l0 = srgb_to_linear(tlo), l1 = srgb_to_linear(hi);
    const double ra = std::pow(10, -a.dmax()), rb = std::pow(10, -b.dmax());
    // the black: as much light more or less as the two papers' deepest densities say
    const double black = black_b > black_a ? l0 + (l1 - l0) * (black_b - black_a) / (1 - black_a) : l0 * black_b / black_a;
    const double shift = b.exposure(P::PAPER_GREY_D) - a.exposure(P::PAPER_GREY_D);
    const double veil = b.density(a.exposure(0) + shift);   // what the other paper has where the reference is still white
    t[c].resize(N);
    for (int i = 0; i < N; i++) {
      const double x = std::min(std::max((srgb_to_linear(i * step) - l0) / (l1 - l0), 0.0), 1.0);
      const double da = -std::log10(ra + (1 - ra) * x);
      double db = b.density(a.exposure(da) + shift);
      // colour: the three curves' toes differ, so the white is brought to the paper's own
      if (colour) db = std::max(db - veil * std::min(std::max(1 - da / P::PAPER_VEIL_D, 0.0), 1.0), 0.0);
      const double r = std::pow(10, -db);
      t[c][i] = linear_to_srgb(black + (l1 - black) * std::min(std::max((r - rb) / (1 - rb), 0.0), 1.0));
    }
    // at both ends the reference is flat, so a small step there is a wide range of light: no steeper than
    // PAPER_SLOPE_MAX levels a level, from the ends inwards
    const int i0 = (int)std::ceil(tlo / step), i1 = (int)std::floor(hi / step);
    for (int i = i0 + 1; i < N; i++) t[c][i] = std::min(t[c][i], t[c][i - 1] + P::PAPER_SLOPE_MAX * step);
    t[c][i1] = hi;                                         // the bare paper
    for (int i = i1 - 1; i >= i0; i--) t[c][i] = std::max(t[c][i], t[c][i + 1] - P::PAPER_SLOPE_MAX * step);
    // beyond the table's own ends (a finished picture's grain goes there): level for level
    for (int i = i0 - 1; i >= 0; i--) t[c][i] = t[c][i0] - (i0 - i) * step;
    for (int i = i1 + 1; i < N; i++) t[c][i] = t[c][i1] + (i - i1) * step;
  }
  const bool tinted = paper.tint_grey[0] != 0 || paper.tint_grey[1] != 0 || paper.tint_white[0] != 0 || paper.tint_white[1] != 0;
  PaperTones out;
  for (int c = 0; c < 3; c++) {
    out.tone[c].resize(N);
    out.slope[c].resize(N);
    for (int i = 0; i < N; i++) {
      double v = std::min(std::max(t[c][i], 0.0), 255.0);
      if (tinted) {
        // the grey of this lightness in the paper's colour: the silver's in the greys, the base's towards white
        const double y = srgb_to_linear(v), L = y > 0.008856 ? 116 * std::cbrt(y) - 16 : 903.3 * y;
        const double w = std::pow(std::min(L / 95, 1.0), 2), q = std::min(L / 14, 1.0);
        double rgb[3];
        lab_to_srgb(L, (paper.tint_grey[0] * (1 - w) + paper.tint_white[0] * w) * q,
                    (paper.tint_grey[1] * (1 - w) + paper.tint_white[1] * w) * q, rgb);
        v = rgb[c];
      }
      out.tone[c][i] = (float)v;
    }
    // the slope over a level to each side
    const int k = PaperTones::PER_LEVEL;
    for (int i = 0; i < N; i++) {
      const int i0 = std::max(i - k, 0), i1 = std::min(i + k, N - 1);
      out.slope[c][i] = std::max((out.tone[c][i1] - out.tone[c][i0]) / (float)((i1 - i0) * step), 0.0f);
    }
  }
  return out;
}

bool paper_for(const std::string& data_dir, const std::string& key, const Film& film, const Table& table,
               PaperTones& out, std::string* title) {
  if (key.empty()) return false;
  const std::string kind = paper_kind(film);
  if (kind.empty()) throw std::runtime_error("a slide is not printed on paper: " + key);
  const std::vector<Paper> all = load_papers(data_dir);
  for (const Paper& p : all)
    if (p.key == key) {
      if (p.kind != kind) throw std::runtime_error("the paper " + key + " is not for this kind of film");
      if (p.reference) return false;
      out = paper_tones(p, reference_of(all, kind), table);
      if (title) *title = p.brand + " " + p.name;
      return true;
    }
  throw std::runtime_error("no paper " + key);
}

std::string papers_json(const std::string& data_dir, const Film& film, const Table& table) {
  const std::string kind = paper_kind(film);
  std::string s = "{\"kind\": \"" + kind + "\", \"papers\": {";
  if (kind.empty()) return s + "}}";
  const std::vector<Paper> all = load_papers(data_dir);
  const Paper& ref = reference_of(all, kind);
  bool first = true;
  char b[32];
  for (const Paper& p : all) {
    if (p.kind != kind) continue;
    PaperTones t;
    if (!p.reference) t = paper_tones(p, ref, table);
    s += std::string(first ? "" : ", ") + "\"" + json_escape(p.key) + "\": [";
    first = false;
    for (int c = 0; c < 3; c++) {
      s += c ? ", [" : "[";
      for (int i = 0; i < 256; i++) {
        std::snprintf(b, sizeof b, "%s%.2f", i ? ", " : "", p.reference ? (double)i : (double)t.at(c, (float)i));
        s += b;
      }
      s += "]";
    }
    s += "]";
  }
  return s + "}}";
}

}  // namespace mf
