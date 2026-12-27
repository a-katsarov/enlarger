// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The grain of a film's layers: see grain.h.
#include "grain.h"

#include <algorithm>
#include <cmath>
#include <stdexcept>

#include "common.h"
#include "json.h"
#include "lut.h"
#include "nprandom.h"
#include "params.h"

namespace mf {

// ------------------------------------------------------------------ data/grain.json

[[noreturn]] static void bad(const std::string& what) { throw std::runtime_error("grain.json: " + what); }

// what a number may be. Every one of the file is there, finite and of a size that makes sense: one that is not would
// go on as a NaN, or as a black picture
struct Range { double lo, hi; };
static const Range DENSITY{-5, 10}, LEVEL{0, 255};

static double number(const Json& j, Range r, const std::string& what) {
  if (j.type != Json::Number || !(j.num >= r.lo && j.num <= r.hi)) bad(what);
  return j.num;
}

template <size_t N>
static void row_of(const Json& j, std::array<double, N>& v, size_t n, const std::array<Range, N>& r, const std::string& what) {
  if (j.type != Json::Array || j.arr.size() != n) bad(what);
  for (size_t i = 0; i < std::min(n, N); i++) v[i] = number(j.arr[i], r[i], what);
}

// rows of numbers, at least two, the first number rising from row to row
template <size_t N>
static void rising(const Json& j, std::vector<std::array<double, N>>& out, size_t n, const std::array<Range, N>& r, const std::string& what) {
  if (j.type != Json::Array || j.arr.size() < 2) bad(what);
  for (const Json& e : j.arr) {
    std::array<double, N> v{};
    row_of(e, v, n, r, what);
    if (!out.empty() && v[0] - out.back()[0] < P::GRAIN_RISE) bad(what + " not rising");
    out.push_back(v);
  }
}

// the matrix turned round, into un; returns its determinant (when that is 0, un cannot be used)
static double inverse(const double (&m)[3][3], int n, double (&un)[3][3]) {
  if (n == 1) {
    un[0][0] = 1 / m[0][0];
    return m[0][0];
  }
  double det = 0;
  for (int i = 0; i < 3; i++) det += m[0][i] * (m[1][(i + 1) % 3] * m[2][(i + 2) % 3] - m[1][(i + 2) % 3] * m[2][(i + 1) % 3]);
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) {
      const int r0 = (j + 1) % 3, r1 = (j + 2) % 3, c0 = (i + 1) % 3, c1 = (i + 2) % 3;
      un[i][j] = (m[r0][c0] * m[r1][c1] - m[r0][c1] * m[r1][c0]) / det;
    }
  return det;
}

bool grain_table_for(const std::string& data_dir, const Film& film, GrainTable& out, const Table* lut) {
  if (film.grain_table.empty() || !(film.grain > 0)) return false;
  const std::string& key = film.grain_table;
  const Json j = Json::parse(read_file(data_dir + "/grain.json"));
  const Json& f = j["films"][key];
  if (f.type != Json::Object) bad("no film " + key);
  const Json& k = j["kinds"][f.string("kind", "")];
  if (k.type != Json::Object) bad(key + ": no kind " + f.string("kind", ""));
  const Json& scan = j["scan"];              // the same for every kind
  GrainTable t;
  t.n = (int)f["layers"].arr.size();
  if (t.n != 1 && t.n != 3) bad(key + ": one layer or three");
  const size_t n = (size_t)t.n;
  std::array<double, 3> v{};
  const Range share{-3, 3}, strength{0, 10};
  row_of(k["layers"], v, n, {strength, strength, strength}, "the kind's layers");
  for (size_t i = 0; i < n; i++) t.own[i] = v[i];
  if (k["mix"].arr.size() != n) bad("the kind's mix");
  for (size_t i = 0; i < n; i++) {
    row_of(k["mix"].arr[i], v, n, {share, share, share}, "the kind's mix");
    for (size_t c = 0; c < n; c++) t.mix[i][c] = v[c];
  }
  double un[3][3];
  if (!(std::fabs(inverse(t.mix, t.n, un)) >= P::GRAIN_DET_MIN)) bad("the kind's mix cannot be undone");
  t.reader = number(k["reader"], {0, 1}, "the kind's reader");
  t.strength = number(scan["strength"], strength, "the scan's strength");
  t.spread_um = number(scan["spread_um"], {0.1, 100}, "the scan's spread_um");
  t.px_per_mm = number(scan["px_per_mm"], {10, 2000}, "the scan's px_per_mm");
  rising(scan["tone"], t.tone, 2, {LEVEL, strength}, "the scan's tone");
  row_of(f["base"], v, n, {DENSITY, DENSITY, DENSITY}, key + ": base");
  for (size_t i = 0; i < n; i++) t.base[i] = v[i];
  rising(f["print"], t.print, n + 1, {LEVEL, DENSITY, DENSITY, DENSITY}, key + ": print");
  for (size_t i = 1; i < t.print.size(); i++)
    for (size_t c = 1; c <= n; c++)
      if (t.print[i][c] - t.print[i - 1][c] < P::GRAIN_RISE) bad(key + ": print not rising");
  for (size_t i = 0; i < n; i++) {
    const Json& l = f["layers"].arr[i];
    std::vector<std::array<double, 3>>& tones = t.layer[i].tones;
    t.layer[i].neighbour = number(l["neighbour"], {0, 0.7}, key + ": neighbour");
    rising(l["tones"], tones, 3, {DENSITY, {0, 1}, {-10, 10}}, key + ": tones");
    if (tones.back()[0] - tones.front()[0] < P::GRAIN_SPAN) bad(key + ": tones too close");
  }
  if (lut && n == 3) {                       // an own LUT: what it leaves of the colour of the film's own table
    t.colour = lut_colour(*lut, load_table(table_path(data_dir, film)));
  }
  out = std::move(t);
  return true;
}

// ------------------------------------------------------------------ one size of picture

// the curve through (x, y) at an x, flat beyond its ends
template <size_t N>
static double through(const std::vector<std::array<double, N>>& a, size_t x, size_t y, double at) {
  if (at <= a.front()[x]) return a.front()[y];
  for (size_t i = 1; i < a.size(); i++)
    if (at <= a[i][x]) return a[i - 1][y] + (at - a[i - 1][x]) / (a[i][x] - a[i - 1][x]) * (a[i][y] - a[i - 1][y]);
  return a.back()[y];
}

static double gauss_cdf(double x) { return 0.5 * std::erfc(-x / std::sqrt(2.0)); }

static double gauss(double x, double s) { return std::exp(-x * x / (2 * s * s)) / (s * std::sqrt(2 * M_PI)); }

// How pixels of p um see a layer's grain, along one axis (the other is the same). The grain that the strength was
// set at, in pixels of a um: white noise, each pixel like its neighbour by [side middle side], spread by a
// gaussian of s um. A larger pixel averages it over a width b, b^2 = p^2 - a^2: its own width less the one that
// the table's numbers have in them already.
struct Seen {
  double a, s, b, middle, side;
  Seen(double p, double a_, double s_, double neighbour) : a(a_), s(s_), b(p > a_ ? std::sqrt(p * p - a_ * a_) : 0) {
    const double q = neighbour < 1e-4 ? 0 : (1 - std::sqrt(1 - 2 * neighbour * neighbour)) / (2 * neighbour);
    middle = 1 / std::sqrt(1 + 2 * q * q), side = q * middle;   // of unit variance together
  }
  bool averages() const { return b > 0.02 * s; }
  // the covariance of two pixels d um apart, in units of the variance in the table's pixel
  double covariance(double d) const {
    const double t = std::sqrt(2.0) * s;             // the spread of both
    auto twice = [&](double x) { return x * gauss_cdf(x / t) + t * t * gauss(x, t); };   // the gaussian integrated twice
    auto one = [&](double x) {
      return averages() ? (twice(x + b) - 2 * twice(x) + twice(x - b)) / (b * b) : gauss(x, t);
    };
    return a * (one(d) + 2 * middle * side * (one(d - a) + one(d + a)) + side * side * (one(d - 2 * a) + one(d + 2 * a)));
  }
  // how much of the skewness in the table's pixel is left: the third moments of the noise's pixels add up
  double skewness() const {
    auto one = [&](double x) {
      return averages() ? (gauss_cdf((x + b / 2) / s) - gauss_cdf((x - b / 2) / s)) / b : gauss(x, s);
    };
    const double end = 6 * s + b + a;
    const int n = 2000;
    double square = 0, cube = 0;
    for (int i = 0; i <= n; i++) {
      const double x = -end + 2 * end * i / n, k = middle * one(x) + side * (one(x - a) + one(x + a));
      square += k * k, cube += k * k * k;
    }
    const double dx = 2 * end / n, axis = a * a * cube * dx / std::pow(a * square * dx, 1.5),
                 pixel = middle * middle * middle + 2 * side * side * side;
    return axis * axis / (pixel * pixel);
  }
};

LayerGrain::LayerGrain(const GrainTable& t, double px_per_mm, double size, double amount, uint64_t seed)
    : n_(t.n), colour_((float)t.colour), seed_(seed) {
  const int n = n_;
  // the film enlarged: the same as finer pixels on it
  const double p = 1000 / px_per_mm / std::max(size, 1e-3), a = 1000 / t.px_per_mm;
  double keep[3], round[3];
  for (int j = 0; j < n; j++) {
    const Seen seen(p, a, t.spread_um, t.layer[j].neighbour);
    keep[j] = seen.covariance(0);          // the variance left along each axis: over both, the deviation left
    round[j] = seen.skewness();
    // the filter whose spectrum is the root of the grain's, with every frequency the pixels fold in
    std::vector<double> cov{1.0};
    while (cov.size() < (size_t)P::GRAIN_REACH && cov.back() > 1e-7) cov.push_back(seen.covariance(cov.size() * p) / keep[j]);
    const int m = 1024;
    std::vector<double> root(m + 1), k;
    for (int i = 0; i <= m; i++) {
      double v = 1;
      for (size_t d = 1; d < cov.size(); d++) v += 2 * cov[d] * std::cos(M_PI * i * (double)d / m);
      root[i] = std::sqrt(std::max(v, 0.0));
    }
    double sum = 0;
    for (int d = 0; d < P::GRAIN_REACH; d++) {
      double v = 0;
      for (int i = 0; i <= m; i++) v += (i == 0 || i == m ? 0.5 : 1.0) * root[i] * std::cos(M_PI * i * (double)d / m) / m;
      if (d > 0 && std::fabs(v) < P::GRAIN_REACH_MIN * k[0]) break;
      k.push_back(v);
      sum += (d ? 2 : 1) * v * v;
    }
    for (double v : k) k_[j].push_back((float)(v / std::sqrt(sum)));   // unit variance
    r_ = std::max(r_, (int)k.size() - 1);
  }
  for (int j = 0; j < n; j++) k_[j].resize(r_ + 1, 0.0f);

  // the matrices: density of the layers -> of the negative, back, and the layers' grain -> the colours' grain
  double un[3][3] = {};
  inverse(t.mix, n, un);
  double see[3][3] = {};
  for (int c = 0; c < n; c++) {
    double w[3] = {}, all = 0;              // the reader takes a share of the neighbouring colours
    for (int i = 0; i < n; i++) w[i] = i == c ? 1 : std::abs(i - c) == 1 ? t.reader : 0, all += w[i];
    for (int j = 0; j < n; j++)
      for (int i = 0; i < n; i++) see[c][j] += w[i] / all * t.mix[i][j] * t.own[j] * t.strength * amount;
  }
  for (int c = 0; c < 3; c++) {
    base_[c] = (float)t.base[c];
    for (int j = 0; j < 3; j++) mix_[c][j] = (float)t.mix[c][j], unmix_[c][j] = (float)un[c][j], see_[c][j] = (float)see[c][j];
  }

  // the tables: each layer's grain by its density, the print both ways
  const int N = P::GRAIN_STEPS;
  for (int j = 0; j < n; j++) {
    const auto& q = t.layer[j].tones;
    lo_[j] = (float)q.front()[0], hi_[j] = (float)q.back()[0];
    const double step = (q.back()[0] - q.front()[0]) / (N - 1);
    per_[j] = (float)(1 / step);
    for (int i = 0; i < N; i++) {
      const double d = q.front()[0] + i * step;
      tone_[j].push_back({(float)(through(q, 0, 1, d) * keep[j]), (float)(through(q, 0, 2, d) * round[j] / 6)});
    }
  }
  auto sampled = [](double from, double to, int count, auto f) {
    Read r;
    r.from = (float)from, r.per = (float)((count - 1) / (to - from));
    for (int i = 0; i < count; i++) r.v.push_back((float)f(from + (to - from) * i / (count - 1)));
    return r;
  };
  for (int c = 0; c < n; c++) {
    density_[c] = sampled(0, 255, 255 * 4 + 1, [&](double v) { return through(t.print, 0, c + 1, v); });
    level_[c] = sampled(t.print.front()[c + 1], t.print.back()[c + 1], N, [&](double d) { return through(t.print, c + 1, 0, d); });
  }
  dark_ = sampled(0, 255, 255 * 2 + 1, [&](double v) { return through(t.tone, 0, 1, v); });

  // the mean: the paper's curve makes of grain with no mean a little light or dark. Worked out on greys (the
  // grain's own distribution through the curve) and kept as levels a unit of the grain's variance
  for (int c = 0; c < n; c++)
    lift_[c] = sampled(0, 255, 256, [&](double v) {
      double d[3], l[3], var = 0, third = 0, neg = t.base[c];
      for (int i = 0; i < n; i++) d[i] = through(t.print, 0, i + 1, v) - t.base[i];
      for (int j = 0; j < n; j++) {
        const auto& q = t.layer[j].tones;
        l[j] = 0;
        for (int i = 0; i < n; i++) l[j] += un[j][i] * d[i];
        l[j] = std::min(std::max(l[j], q.front()[0]), q.back()[0]);
        const double s = see[c][j] * through(q, 0, 1, l[j]) * keep[j];
        var += s * s, third += s * s * s * through(q, 0, 2, l[j]) * round[j];
        neg += t.mix[c][j] * l[j];
      }
      if (var <= 0) return 0.0;
      const double s = std::sqrt(var), k = third / (s * s * s) / 6;
      double sum = 0, all = 0;
      for (int i = -60; i <= 60; i++) {
        const double z = i / 12.0, w = std::exp(-z * z / 2);
        sum += w * through(t.print, c + 1, 0, neg + s * (z + k * (z * z - 1))), all += w;
      }
      return (sum / all - through(t.print, c + 1, 0, neg)) / var;
    });
}

// ------------------------------------------------------------------ the rows

LayerGrain::Rows::Rows(const LayerGrain& g, int x0, int w) : g_(g), x0_(x0), w_(w) {
  for (int j = 0; j < g_.n_; j++) {
    ring_[j].resize((size_t)(2 * g_.r_ + 1) * w);
    raw_[j].resize(w + 2 * g_.r_);
    z_[j].resize(w);
  }
}

// the noise's generators: one for every run of GRAIN_RUN pixels of a row, from the frame's seed and the run's
// place (the finaliser of SplitMix64, Steele et al., OOPSLA 2014)
static uint64_t run_seed(uint64_t seed, int64_t y, int64_t run) {
  uint64_t v = 0;
  for (uint64_t part : {seed, (uint64_t)y, (uint64_t)run}) {
    v += 0x9e3779b97f4a7c15ULL + part;
    v = (v ^ (v >> 30)) * 0xbf58476d1ce4e5b9ULL;
    v = (v ^ (v >> 27)) * 0x94d049bb133111ebULL;
    v ^= v >> 31;
  }
  return v;
}

void LayerGrain::Rows::noise(int y) {
  const int r = g_.r_, wide = w_ + 2 * r, first = x0_ - r, L = P::GRAIN_RUN;
  auto run_of = [&](int x) { return x >= 0 ? x / L : -((L - 1 - x) / L); };
  for (int q = run_of(first); q <= run_of(first + wide - 1); q++) {
    NpRng rng(run_seed(g_.seed_, y, q));
    const int at = q * L - first, from = std::max(0, -at), to = std::min(L, wide - at);
    for (int j = 0; j < g_.n_; j++) {
      float* o = raw_[j].data();
      for (int i = 0; i < L; i++) {
        const float v = rng.standard_normal_f();
        if (i >= from && i < to) o[at + i] = v;
      }
    }
  }
  const int m = 2 * r + 1;
  for (int j = 0; j < g_.n_; j++) {
    const float *p = raw_[j].data() + r, *k = g_.k_[j].data();
    float* o = ring_[j].data() + (size_t)(((y % m) + m) % m) * w_;
    for (int x = 0; x < w_; x++) o[x] = p[x] * k[0];
    for (int i = 1; i <= r; i++) {
      const float *a = p - i, *b = p + i;
      const float ki = k[i];
      for (int x = 0; x < w_; x++) o[x] += (a[x] + b[x]) * ki;
    }
  }
}

void LayerGrain::Rows::add(int y, float* rgb) {
  const int r = g_.r_, m = 2 * r + 1;
  if (!begun_ || y != next_)                 // the rows above it
    for (int i = -r; i < r; i++) noise(y + i);
  noise(y + r);
  begun_ = true, next_ = y + 1;
  const float* z[3] = {};
  for (int j = 0; j < g_.n_; j++) {
    auto line = [&](int i) { return ring_[j].data() + (size_t)((((y + i) % m) + m) % m) * w_; };
    const float *p = line(0), *k = g_.k_[j].data();
    float* o = z_[j].data();
    for (int x = 0; x < w_; x++) o[x] = p[x] * k[0];
    for (int i = 1; i <= r; i++) {
      const float *a = line(-i), *b = line(i);
      const float ki = k[i];
      for (int x = 0; x < w_; x++) o[x] += (a[x] + b[x]) * ki;
    }
    z[j] = o;
  }
  if (g_.n_ == 3) onto<3>(z, rgb);
  else onto<1>(z, rgb);
}

// N layers: three, or one (black and white) whose grain is the same in the three colours; its level is the
// brightness of the pixel, which an own LUT may have toned
template <int N>
void LayerGrain::Rows::onto(const float* const* z, float* rgb) const {
  const LayerGrain& g = g_;
  for (int x = 0; x < w_; x++) {
    float* o = rgb + (size_t)x * 3;
    float v[N], d[N], neg[N], moved[N], var[N];
    for (int c = 0; c < N; c++) {
      v[c] = N == 1 ? o[0] * P::LUMA[0] + o[1] * P::LUMA[1] + o[2] * P::LUMA[2] : o[c];
      d[c] = g.density_[c].at(v[c]) - g.base_[c];
      neg[c] = g.base_[c], moved[c] = 0, var[c] = 0;
    }
    for (int j = 0; j < N; j++) {
      float l = 0;                         // the layer's density, no lower and no higher than it was looked at
      for (int c = 0; c < N; c++) l += g.unmix_[j][c] * d[c];
      l = std::min(std::max(l, g.lo_[j]), g.hi_[j]);
      const Tone& t = g.tone_[j][(int)((l - g.lo_[j]) * g.per_[j] + 0.5f)];
      const float n = z[j][x], grain = t.sd * (n + t.skew * (n * n - 1.0f));
      for (int c = 0; c < N; c++) {
        const float s = g.see_[c][j];
        neg[c] += g.mix_[c][j] * l;
        moved[c] += s * grain;
        var[c] += s * s * t.sd * t.sd;
      }
    }
    float add[N];
    for (int c = 0; c < N; c++)     // as strong as a scan shows it, by this colour's own level (grain.h)
      add[c] = g.dark_.at(v[c]) * (g.level_[c].at(neg[c] + moved[c]) - g.level_[c].at(neg[c]) - g.lift_[c].at(v[c]) * var[c]);
    if (N == 3 && g.colour_ < 1) {         // an own LUT with less colour than the film's table
      const float y = add[0] * P::LUMA[0] + add[1 % N] * P::LUMA[1] + add[2 % N] * P::LUMA[2];
      for (int c = 0; c < N; c++) add[c] = y + g.colour_ * (add[c] - y);
    }
    for (int c = 0; c < 3; c++) o[c] += add[N == 1 ? 0 : c];
  }
}

}  // namespace mf
