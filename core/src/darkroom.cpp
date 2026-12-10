// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
//
// The arithmetic follows NumPy's: float32 where a step works in float32, float64 where it is
// promoted, and a fixed order of operations, so that a frame develops to the same bits on every
// computer and phone.
// Build with -ffp-contract=off (no fused multiply-add), as numpy's own loops are.
#include "darkroom.h"

#include <algorithm>
#include <cmath>
#include <cstdint>

#include "nprandom.h"
#include "params.h"
#include "pil.h"

namespace mf {

using pil::BILINEAR;
using pil::BICUBIC;
using pil::BOX;

// lin @ LUMA as numpy (reference BLAS sgemv) computes it
static inline float dot3(const float* p, const float* L) { return (p[0] * L[0] + p[1] * L[1]) + p[2] * L[2]; }

static void check(const Progress& progress, double f, const char* stage) {
  if (progress && !progress(f, stage)) throw Cancelled();
}

// ------------------------------------------------------------------ sizes

void print_size(int w, int h, int& pw, int& ph) {
  double s = std::max((double)w / P::PRINT_W, (double)h / P::PRINT_H);
  pw = (int)std::max(1L, pyround(w / s));
  ph = (int)std::max(1L, pyround(h / s));
}

RGBf shrink(const RGBf& img, int w, int h) {
  RGBf out(w, h);
  for (int c = 0; c < 3; c++) {
    Plane p = pil::resize_channel(img, c, w, h, BOX);
    for (size_t i = 0; i < p.size(); i++) out.d[i * 3 + c] = p.d[i];
  }
  return out;
}

// ------------------------------------------------------------------ step 5: the scanner

double scanner_ev(const RGBf& small, const Film& film) {
  if (film.slide) return 1.0;
  int sh = (small.h + P::SCAN_SUB - 1) / P::SCAN_SUB, sw = (small.w + P::SCAN_SUB - 1) / P::SCAN_SUB;
  std::vector<float> lg((size_t)sw * sh);
  for (int y = 0; y < sh; y++)
    for (int x = 0; x < sw; x++) {
      const float* p = small.row(y * P::SCAN_SUB) + (size_t)x * P::SCAN_SUB * 3;
      float l = std::min(dot3(p, P::LUMA_I), 1.0f);
      lg[(size_t)y * sw + x] = std::log(l + P::SCAN_EPS);
    }
  float m = np_mean_f32(lg.data(), lg.size());
  double key = (double)std::exp(m);
  double ev = std::log2(P::SCAN_KEY / key);
  return std::min(std::max(ev, P::SCAN_EV_MIN), P::SCAN_EV_MAX);
}

// ------------------------------------------------------------------ blurs

static std::vector<float> kernel(double sigma, int& r) {
  r = std::max(1, (int)std::ceil(3 * sigma));
  std::vector<float> k(2 * r + 1);
  float den = (float)(2 * sigma * sigma);
  for (int i = 0; i <= 2 * r; i++) {
    float x = (float)(i - r);
    k[i] = std::exp((-x * x) / den);
  }
  float s = np_sum_f32(k.data(), k.size());
  for (auto& v : k) v /= s;
  return k;
}

// _gauss_here on a strided channel: in(x, y) = in[(y * w + x) * is], out likewise; in and
// out may be the same memory.
static void gauss_here_s(const float* in, int is, float* out, int os, int w, int h, double sigma) {
  if (sigma < P::GAUSS_MIN_SIGMA) {
    if (in != out || is != os)
      for (size_t i = 0; i < (size_t)w * h; i++) out[i * os] = in[i * is];
    return;
  }
  int r;
  std::vector<float> k = kernel(sigma, r);
  int n = 2 * r + 1;
  Plane t(w, h);
  parallel_for(h, [&](int y0, int y1) {
    std::vector<float> pad(w + 2 * r);
    for (int y = y0; y < y1; y++) {
      const float* src = in + (size_t)y * w * is;
      for (int i = 0; i < w + 2 * r; i++) pad[i] = src[(size_t)std::min(std::max(i - r, 0), w - 1) * is];
      float* o = t.row(y);
      for (int x = 0; x < w; x++) o[x] = pad[x] * k[0];
      for (int i = 1; i < n; i++) {
        const float* p = pad.data() + i;
        float ki = k[i];
        for (int x = 0; x < w; x++) o[x] += p[x] * ki;
      }
    }
  }, 4);
  parallel_for(h, [&](int y0, int y1) {
    std::vector<float> acc(w);
    for (int y = y0; y < y1; y++) {
      const float* p0 = t.row(std::min(std::max(y - r, 0), h - 1));
      for (int x = 0; x < w; x++) acc[x] = p0[x] * k[0];
      for (int i = 1; i < n; i++) {
        const float* p = t.row(std::min(std::max(y - r + i, 0), h - 1));
        float ki = k[i];
        for (int x = 0; x < w; x++) acc[x] += p[x] * ki;
      }
      float* o = out + (size_t)y * w * os;
      if (os == 1) std::memcpy(o, acc.data(), sizeof(float) * w);
      else for (int x = 0; x < w; x++) o[(size_t)x * os] = acc[x];
    }
  }, 4);
}

Plane gauss_here(const Plane& a, double sigma) {
  Plane out(a.w, a.h);
  gauss_here_s(a.d.data(), 1, out.d.data(), 1, a.w, a.h, sigma);
  return out;
}

// darkroom.gauss(); step < 1 means the default
static Plane gauss(const Plane& a, double sigma, int step = 0) {
  if (step < 1) step = std::max(1, (int)(sigma / P::GAUSS_STEP_DIV));
  if (step == 1) return gauss_here(a, sigma);
  int w = a.w, h = a.h;
  int sw = (int)std::max(1L, pyround((double)w / step)), sh = (int)std::max(1L, pyround((double)h / step));
  Plane small = pil::resize(a, sw, sh, BOX);
  Plane g = gauss_here(small, sigma * sw / w);
  small.release();
  return pil::resize(g, w, h, BILINEAR);
}

// ------------------------------------------------------------------ steps 6a-6c

// numpy.quantile(v, q) (method "linear") of float32 values at a float64 q, on v sorted:
// float64 index (n - 1) * q, float32 b - a, float64 lerp (numpy's _lerp)
static double np_quantile_sorted_f64(const std::vector<float>& v, double q) {
  const size_t n = v.size();
  const double vi = (double)(n - 1) * q;
  size_t pi, ni;
  if (vi >= (double)(n - 1)) pi = ni = n - 1;
  else if (vi < 0) pi = ni = 0;
  else { pi = (size_t)std::floor(vi); ni = pi + 1; }
  const double g = vi - std::floor(vi);
  const float a = v[pi], b = v[ni];
  const float diff = b - a;
  return g >= 0.5 ? (double)b - (double)diff * (1.0 - g) : (double)a + (double)diff * g;
}

// numpy.percentile(v, q) of float32 values (q / float32(100) is float32, and so is everything
// after it); v is reordered
static float np_percentile_f32(std::vector<float>& v, int q) {
  const size_t n = v.size();
  const float qf = (float)q / 100.0f;
  const float vi = (float)(n - 1) * qf;
  size_t pi, ni;
  if (vi >= (float)(n - 1)) pi = ni = n - 1;
  else if (vi < 0) pi = ni = 0;
  else { pi = (size_t)std::floor(vi); ni = pi + 1; }
  const float g = vi - std::floor(vi);
  std::nth_element(v.begin(), v.begin() + pi, v.end());
  const float a = v[pi];
  const float b = ni == pi ? a : *std::min_element(v.begin() + ni, v.end());
  const float diff = b - a;
  return g >= 0.5f ? b - diff * (1.0f - g) : a + diff * g;
}

// step 6a: the sensor's luminance noise taken away at three sizes (a Wiener gain on each band
// of y), the noise's level read from the frame itself: per brightness bin, the quiet end (8th
// percentile) of the band's local energy. The luminance delta goes to all three channels.
static void sensor_quiet(RGBf& lin, double scale, const Knobs& kn) {
  if (kn.sensor_quiet <= 0) return;
  constexpr int NB = P::SENSOR_BINS;
  const int w = lin.w, h = lin.h;
  const size_t N = (size_t)w * h;
  Plane y(w, h);
  parallel_for(h, [&](int a, int b) {
    for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) y.d[i] = dot3(&lin.d[i * 3], P::LUMA);
  });
  double sig[P::SENSOR_NSIGMAS];
  for (int k = 0; k < P::SENSOR_NSIGMAS; k++) sig[k] = P::SENSOR_SIGMAS[k] * scale;

  // each pixel's brightness bin (np.digitize on quantiles of a sample of log2 of the blurred y)
  std::vector<uint8_t> idx(N);
  {
    Plane lm = gauss(y, P::SENSOR_LEVEL_SIGMA * scale);
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) lm.d[i] = std::log2(std::max(lm.d[i], P::SENSOR_LEVEL_FLOOR));
    });
    std::vector<float> s;
    s.reserve((size_t)((h + P::SENSOR_LEVEL_SUB - 1) / P::SENSOR_LEVEL_SUB) * ((w + P::SENSOR_LEVEL_SUB - 1) / P::SENSOR_LEVEL_SUB));
    for (int r = 0; r < h; r += P::SENSOR_LEVEL_SUB)
      for (int c = 0; c < w; c += P::SENSOR_LEVEL_SUB) s.push_back(lm.d[(size_t)r * w + c]);
    std::sort(s.begin(), s.end());
    double edges[NB + 1];
    const double step = (P::SENSOR_Q_HI - P::SENSOR_Q_LO) / NB;   // np.linspace
    for (int i = 0; i <= NB; i++) edges[i] = np_quantile_sorted_f64(s, i == NB ? P::SENSOR_Q_HI : (double)i * step + P::SENSOR_Q_LO);
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) {
        long j = (long)(std::upper_bound(edges, edges + NB + 1, (double)lm.d[i]) - edges) - 1;
        idx[i] = (uint8_t)std::min(std::max(j, 0L), (long)NB - 1);
      }
    });
  }

  // lows = [y, gauss(y, sig0), gauss(y, sig1), gauss(y, sig2)], two at a time; out starts as
  // the last (worked out again for the last band rather than kept: a plane less at the peak)
  Plane out = gauss(y, sig[P::SENSOR_NSIGMAS - 1]);
  Plane held;                       // lows[k] when it is not y
  for (int k = 0; k < P::SENSOR_NSIGMAS; k++) {
    Plane nxt = gauss(y, sig[k]);   // lows[k + 1]
    const Plane& lo = k == 0 ? y : held;
    Plane d(w, h);
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) d.d[i] = lo.d[i] - nxt.d[i];
    });
    if (k < P::SENSOR_NSIGMAS - 1) held = std::move(nxt);
    else { held.release(); nxt.release(); }
    Plane e(w, h);                  // gauss(d * d, 2 * sig[k])
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) e.d[i] = d.d[i] * d.d[i];
    });
    const double es = P::SENSOR_E_SIGMA * sig[k];
    if (std::max(1, (int)(es / P::GAUSS_STEP_DIV)) == 1) gauss_here_s(e.d.data(), 1, e.d.data(), 1, w, h, es);
    else e = gauss(e, es);

    std::vector<float> per[NB];
    for (int r = 0; r < h; r += P::SENSOR_E_SUB)
      for (int c = 0; c < w; c += P::SENSOR_E_SUB) {
        size_t i = (size_t)r * w + c;
        per[idx[i]].push_back(e.d[i]);
      }
    float noise[NB];
    bool ok[NB];
    int nok = 0;
    for (int b = 0; b < NB; b++) {
      ok[b] = per[b].size() > P::SENSOR_MIN_SAMPLES;
      if (ok[b]) { noise[b] = np_percentile_f32(per[b], P::SENSOR_QUIET_Q); nok++; }
      std::vector<float>().swap(per[b]);
    }
    if (nok == 0) {
      parallel_for(h, [&](int a, int b) {
        for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) out.d[i] += d.d[i];
      });
      continue;
    }
    // np.interp(arange(NB), flatnonzero(ok), noise[ok]) in float64, then float32
    if (nok < NB) {
      std::vector<double> xp, fp;
      for (int b = 0; b < NB; b++) if (ok[b]) { xp.push_back(b); fp.push_back(noise[b]); }
      float full[NB];
      for (int b = 0; b < NB; b++) {
        double x = b, r;
        if (x > xp.back()) r = fp.back();
        else if (x < xp.front()) r = fp.front();
        else {
          size_t j = (size_t)(std::upper_bound(xp.begin(), xp.end(), x) - xp.begin()) - 1;
          if (xp[j] == x) r = fp[j];
          else r = (fp[j + 1] - fp[j]) / (xp[j + 1] - xp[j]) * (x - xp[j]) + fp[j];
        }
        full[b] = (float)r;
      }
      std::copy(full, full + NB, noise);
    }
    float nq[NB];
    for (int b = 0; b < NB; b++) nq[b] = (float)kn.sensor_quiet * noise[b];
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) {
        float g = 1.0f - nq[idx[i]] / std::max(e.d[i], P::SENSOR_E_FLOOR);
        g = std::min(std::max(g, 0.0f), 1.0f);
        out.d[i] += g * d.d[i];
      }
    });
  }
  parallel_for(h, [&](int a, int b) {
    for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) {
      const float o = out.d[i] - y.d[i];
      float* p = &lin.d[i * 3];
      for (int c = 0; c < 3; c++) p[c] = std::max(p[c] + o, 0.0f);
    }
  });
}

static void chroma_quiet(RGBf& lin, double scale, const Knobs& kn) {
  int w = lin.w, h = lin.h;
  size_t N = (size_t)w * h;
  Plane y(w, h);
  parallel_for(h, [&](int a, int b) {
    for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) y.d[i] = dot3(&lin.d[i * 3], P::LUMA);
  });
  for (int c : {0, 2}) {
    Plane d(w, h);
    for (size_t i = 0; i < N; i++) d.d[i] = lin.d[i * 3 + c] - y.d[i];
    Plane g = gauss(d, kn.chroma_sigma * scale, P::CHROMA_STEP);
    d.release();
    for (size_t i = 0; i < N; i++) lin.d[i * 3 + c] = y.d[i] + g.d[i];
  }
  parallel_for(h, [&](int a, int b) {
    for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) {
      float* p = &lin.d[i * 3];
      p[1] = ((y.d[i] - P::LUMA[0] * p[0]) - P::LUMA[2] * p[2]) / P::LUMA[1];
      for (int c = 0; c < 3; c++) p[c] = std::max(p[c], 0.0f);
    }
  });
}

static void soften(RGBf& lin, const Film& film, double scale) {
  if (film.soft <= 0) return;
  for (int c = 0; c < 3; c++) {
    double s = film.soft * scale * (film.mono ? 1.0 : P::SOFT_RGB[c]);
    gauss_here_s(lin.d.data() + c, 3, lin.d.data() + c, 3, lin.w, lin.h, s);
  }
}

static void edge_effect(RGBf& lin, const Film& film, double scale) {
  if (film.edge <= 0) return;
  int w = lin.w, h = lin.h;
  Plane ly(w, h);
  parallel_for(h, [&](int a, int b) {
    for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) ly.d[i] = std::log(dot3(&lin.d[i * 3], P::LUMA) + P::EDGE_EPS);
  });
  Plane g = gauss(ly, P::EDGE_SIGMA * scale);
  const float e = (float)film.edge;
  parallel_for(h, [&](int a, int b) {
    for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) {
      float d = ly.d[i] - g.d[i];
      d = std::min(std::max(d, -P::EDGE_CLIP), P::EDGE_CLIP);
      float m = std::exp(e * d);
      float* p = &lin.d[i * 3];
      p[0] *= m; p[1] *= m; p[2] *= m;
    }
  });
}

// ------------------------------------------------------------------ step 7: halation

// glow_map() and the line after it: the glow with each highlight's own taken away
static Plane glow_map(const RGBf& L, const Film& film, double scale) {
  int W = L.w, H = L.h;
  Plane over(W, H);
  const float thr = (float)film.hal_thr;
  parallel_for(H, [&](int a, int b) {
    for (size_t i = (size_t)a * W; i < (size_t)b * W; i++)
      over.d[i] = std::max(dot3(&L.d[i * 3], P::LUMA_I) - thr, 0.0f);
  });
  int sw = (int)std::max((long)P::GLOW_MIN_SIZE, pyround(W / (P::GLOW_SHRINK * scale)));
  int sh = (int)std::max((long)P::GLOW_MIN_SIZE, pyround(H / (P::GLOW_SHRINK * scale)));
  Plane small = pil::resize(over, sw, sh, BOX);
  double k = (double)sw / W;
  Plane g1 = gauss_here(small, P::GLOW_S1 * scale * k);
  Plane g2 = gauss_here(small, P::GLOW_S2 * scale * k);
  const float w1 = (float)P::GLOW_W1, w2 = (float)P::GLOW_W2;
  for (size_t i = 0; i < g1.size(); i++) g1.d[i] = w1 * g1.d[i] + w2 * g2.d[i];
  Plane glow = pil::resize(g1, W, H, BILINEAR);
  parallel_for(H, [&](int a, int b) {
    for (size_t i = (size_t)a * W; i < (size_t)b * W; i++)
      if (over.d[i] > 0) glow.d[i] = std::max(glow.d[i] - over.d[i], 0.0f);
  });
  return glow;
}

// ------------------------------------------------------------------ step 8: the film's table

static inline float cineon_pos(float v) {
  float x = std::max(v, 0.0f) * (float)(1 - P::CIN_BLACK) + (float)P::CIN_BLACK;
  float p = (685.0f + 300.0f * std::log10(x)) / 1023.0f;
  return std::min(std::max(p, 0.0f), 1.0f) * (float)(P::GRID - 1);
}

// lut_apply() for one point (fos_dev.c tetrahedral)
static inline void lut_apply1(const float* lut, const float* pos, float* out) {
  const int G = P::GRID;
  int ir = std::min((int)pos[0], G - 2), ig = std::min((int)pos[1], G - 2), ib = std::min((int)pos[2], G - 2);
  float fr = pos[0] - ir, fg = pos[1] - ig, fb = pos[2] - ib;
  int base = (ib * G + ig) * G + ir;
  const int R = 1, Gs = G, B = G * G;
  int o1, o2;
  float w0, w1, w2, w3;
  if (fr >= fg) {
    if (fg >= fb) { o1 = R; o2 = R + Gs; w0 = 1 - fr; w1 = fr - fg; w2 = fg - fb; w3 = fb; }
    else if (fr >= fb) { o1 = R; o2 = R + B; w0 = 1 - fr; w1 = fr - fb; w2 = fb - fg; w3 = fg; }
    else { o1 = B; o2 = R + B; w0 = 1 - fb; w1 = fb - fr; w2 = fr - fg; w3 = fg; }
  } else {
    if (fb >= fg) { o1 = B; o2 = Gs + B; w0 = 1 - fb; w1 = fb - fg; w2 = fg - fr; w3 = fr; }
    else if (fb >= fr) { o1 = Gs; o2 = Gs + B; w0 = 1 - fg; w1 = fg - fb; w2 = fb - fr; w3 = fr; }
    else { o1 = Gs; o2 = R + Gs; w0 = 1 - fg; w1 = fg - fr; w2 = fr - fb; w3 = fb; }
  }
  const float* a = lut + (size_t)base * 3;
  const float* b1 = lut + (size_t)(base + o1) * 3;
  const float* b2 = lut + (size_t)(base + o2) * 3;
  const float* b3 = lut + (size_t)(base + R + Gs + B) * 3;
  for (int c = 0; c < 3; c++) out[c] = ((w0 * a[c] + w1 * b1[c]) + w2 * b2[c]) + w3 * b3[c];
}

// ------------------------------------------------------------------ step 8a: grain

// _field(): h x w of clumps cell pixels across
static Plane field(NpRng& rng, int h, int w, double cell, const Knobs& kn, const Film& film) {
  Plane out(w, h);
  std::vector<P::GrainScale> scales = kn.grain_scales;
  if (!film.grain_scales.empty()) {
    scales.clear();
    for (const auto& e : film.grain_scales) scales.push_back({e.first, e.second});
  }
  for (const auto& gsc : scales) {
    double sigma = gsc.share * cell;
    int step = std::max(1, (int)(sigma / P::GRAIN_STEP_DIV));
    int sh = (h + step - 1) / step, sw = (w + step - 1) / step;
    Plane n(sw, sh);
    for (auto& v : n.d) v = rng.standard_normal_f();
    n = gauss_here(n, sigma / step);
    if (step > 1) n = pil::resize(n, w, h, BICUBIC);
    float sd = np_std_f32(n.d.data(), n.size());
    const float wt = (float)gsc.weight;
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) out.d[i] += wt * (n.d[i] / sd);
    });
  }
  // a sharpened scan: out + amount * (out - blur(out)), the coarse clumps weaker than the fine
  if (film.grain_sharpen > 0) {
    Plane bl = gauss_here(out, film.grain_sharpen_size * cell);
    const float a = (float)film.grain_sharpen;
    parallel_for(h, [&](int y0, int y1) {
      for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) out.d[i] = (1 + a) * out.d[i] - a * bl.d[i];
    });
  }
  // sparse clumps: sign(f) |f|^p of the field in units of its sd
  if (film.grain_power != 1.0) {
    const float sd = np_std_f32(out.d.data(), out.size());
    const float p = (float)film.grain_power;
    parallel_for(h, [&](int y0, int y1) {
      for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) {
        float v = out.d[i] / sd;
        out.d[i] = std::copysign(std::pow(std::fabs(v), p), v);
      }
    });
  }
  return out;
}

// double -> half, rounded once to nearest even (numpy's float64.astype(float16))
static uint16_t f64_to_f16(double v) {
  uint64_t x;
  std::memcpy(&x, &v, 8);
  uint16_t sign = (uint16_t)((x >> 48) & 0x8000);
  uint64_t ax = x & 0x7fffffffffffffffULL;
  if (ax >= 0x7ff0000000000000ULL) return (uint16_t)(sign | 0x7c00 | (ax > 0x7ff0000000000000ULL ? 0x200 : 0));
  int e = (int)(ax >> 52) - 1023;
  uint64_t m = (ax & ((1ULL << 52) - 1)) | (1ULL << 52);
  if (e >= 16) return (uint16_t)(sign | 0x7c00);
  if (e >= -14) {
    uint64_t hm = m >> 42, rem = m & ((1ULL << 42) - 1), half = 1ULL << 41;
    if (rem > half || (rem == half && (hm & 1))) hm++;
    uint32_t h = ((uint32_t)(e + 15) << 10) + (uint32_t)hm - 0x400;
    if (h >= 0x7c00) h = 0x7c00;
    return (uint16_t)(sign | h);
  }
  if ((ax >> 52) == 0) return sign;  // a double subnormal is far below a half's
  int sh = 28 - e;
  if (sh > 53) return sign;
  uint64_t hm = m >> sh, rem = m & ((1ULL << sh) - 1), half = 1ULL << (sh - 1);
  if (rem > half || (rem == half && (hm & 1))) hm++;
  return (uint16_t)(sign | hm);
}

// grain_fields(): each colour's grain, h x w, float16
static std::vector<std::vector<uint16_t>> grain_fields(const Film& film, int h, int w, NpRng& rng,
                                                       const Knobs& kn) {
  double cell = (double)w / P::GRAIN_REF_W * film.grain_size;
  int rw = P::GRAIN_REF_W, rh = (int)std::max(1L, pyround((double)h * P::GRAIN_REF_W / w));
  size_t N = (size_t)w * h;
  Plane shared = field(rng, h, w, cell, kn, film);
  std::vector<std::vector<uint16_t>> out;
  if (film.mono) {
    float sd;
    {
      Plane r = pil::resize(shared, rw, rh, BOX);
      sd = np_std_f32(r.d.data(), r.size());
    }
    std::vector<uint16_t> g(N);
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) g[i] = f32_to_f16(shared.d[i] / sd);
    });
    out.assign(3, g);  // [shared] * 3 (the same field for each colour)
    return out;
  }
  double kd = film.has_grain_shared ? film.grain_shared : kn.grain_shared;
  const float k = (float)kd;
  const double b = std::sqrt(1 - kd * kd);
  for (int c = 0; c < 3; c++) {
    Plane own = field(rng, h, w, cell * film.grain_own_size, kn, film);
    // f = k * shared + b * own: float32 * float32, then float64 (b is a numpy float64)
    Plane f32(w, h);
    parallel_for(h, [&](int a, int e) {
      for (size_t i = (size_t)a * w; i < (size_t)e * w; i++)
        f32.d[i] = (float)((double)(k * shared.d[i]) + b * (double)own.d[i]);
    });
    float sd;
    {
      Plane r = pil::resize(f32, rw, rh, BOX);
      sd = np_std_f32(r.d.data(), r.size());
    }
    f32.release();
    std::vector<uint16_t> g(N);
    const double rgb = film.has_grain_rgb ? film.grain_rgb[c] : kn.grain_rgb[c];
    parallel_for(h, [&](int a, int e) {
      for (size_t i = (size_t)a * w; i < (size_t)e * w; i++) {
        double f = (double)(k * shared.d[i]) + b * (double)own.d[i];
        g[i] = f64_to_f16((f / (double)sd) * rgb);
      }
    });
    out.push_back(std::move(g));
  }
  return out;
}

static double mid_slope(const Table& lut) {
  const int n = P::MID_N;
  std::vector<float> p(n), out(n), s(n);
  double step = (double)(P::GRID - 2 - 2) / (n - 1);
  for (int i = 0; i < n; i++) p[i] = (float)(i * step + 2);
  p[n - 1] = (float)(P::GRID - 2);
  for (int i = 0; i < n; i++) {
    float pos[3] = {p[i], p[i], p[i]}, rgb[3];
    lut_apply1(lut.v.data(), pos, rgb);
    out[i] = dot3(rgb, P::MID_W);
  }
  // np.gradient(out, p): float32, second order inside, first order at the ends
  std::vector<float> dx(n - 1);
  bool uniform = true;
  for (int i = 0; i < n - 1; i++) {
    dx[i] = p[i + 1] - p[i];
    if (dx[i] != dx[0]) uniform = false;
  }
  if (uniform) {
    for (int i = 1; i < n - 1; i++) s[i] = (out[i + 1] - out[i - 1]) / (2.0f * dx[0]);
    s[0] = (out[1] - out[0]) / dx[0];
    s[n - 1] = (out[n - 1] - out[n - 2]) / dx[0];
  } else {
    for (int i = 1; i < n - 1; i++) {
      float dx1 = dx[i - 1], dx2 = dx[i];
      float a = -(dx2) / (dx1 * (dx1 + dx2));
      float b = (dx2 - dx1) / (dx1 * dx2);
      float c = dx1 / (dx2 * (dx1 + dx2));
      s[i] = (a * out[i - 1] + b * out[i]) + c * out[i + 1];
    }
    s[0] = (out[1] - out[0]) / dx[0];
    s[n - 1] = (out[n - 1] - out[n - 2]) / dx[n - 2];
  }
  int best = 0;
  float bd = std::fabs(out[0] - (float)P::MID_GREY);
  for (int i = 1; i < n; i++) {
    float d = std::fabs(out[i] - (float)P::MID_GREY);
    if (d < bd) { bd = d; best = i; }
  }
  int a = std::max(best - P::MID_HALF, 0), b = std::min(n, best + P::MID_HALF + 1);
  float m = np_mean_f32(s.data() + a, b - a);
  return std::max((double)m, 1.0);
}

double grain_strength(const Film& film, const Table& lut) {
  double levels = film.grain * 255 * P::GRAIN_LEVEL_K / std::sqrt(3.0);
  if (!film.mono) levels *= std::sqrt(P::GRAIN_COLOUR_NUM) / P::GRAIN_COLOUR_DEN;
  return levels / mid_slope(lut);
}

// ------------------------------------------------------------------ extras

// scale: the frame's width over the 5184-wide RAW, for lengths; ts (DUST_THICK times it) for sizes
// across, so the dust is as coarse as the grain.
static pil::L8 dust_mask(int h, int w, NpRng& rng, double scale) {
  const double ts = scale * P::DUST_THICK;
  pil::L8 m(w, h);
  int64_t n1 = P::DUST_SPECKS + rng.poisson(P::DUST_SPECKS_LAM);
  for (int64_t i = 0; i < n1; i++) {
    double x = rng.uniform(0, w), y = rng.uniform(0, h);
    double r = std::min(std::max(rng.lognormal(0.0, P::DUST_R_SIGMA), P::DUST_R_MIN), P::DUST_R_MAX) * scale * P::DUST_SPECK_THICK;
    double rx = r * rng.uniform(P::DUST_ELL_MIN, P::DUST_ELL_MAX);
    double ry = r * rng.uniform(P::DUST_ELL_MIN, P::DUST_ELL_MAX);
    int fill = (int)rng.uniform(P::DUST_FILL_MIN, P::DUST_FILL_MAX);
    pil::draw_ellipse(m, x - rx, y - ry, x + rx, y + ry, fill);
    // lobes around it make the outline uneven, as a real speck's is
    int64_t lobes = P::DUST_LOBES_MIN + (int64_t)rng.uniform(0, P::DUST_LOBES_MAX - P::DUST_LOBES_MIN + 1);
    for (int64_t k = 0; k < lobes; k++) {
      double a = rng.uniform(0, 2 * M_PI), d = r * rng.uniform(0, P::DUST_LOBE_OFF);
      double lr = r * rng.uniform(P::DUST_LOBE_R_MIN, P::DUST_LOBE_R_MAX);
      double lx = x + d * std::cos(a), ly = y + d * std::sin(a);
      pil::draw_ellipse(m, lx - lr, ly - lr, lx + lr, ly + lr, fill);
    }
  }
  int64_t n2 = P::DUST_HAIRS + rng.poisson(P::DUST_HAIRS_LAM);
  for (int64_t i = 0; i < n2; i++) {
    double x = rng.uniform(0, w), y = rng.uniform(0, h);
    double a = rng.uniform(0, 2 * M_PI);
    double len = rng.uniform(P::HAIR_LEN_MIN, P::HAIR_LEN_MAX) * scale;
    const double step = P::HAIR_STEP * scale;  // so a hair bends the same on any frame size
    std::vector<std::pair<double, double>> pts;
    long cnt = std::max(2L, (long)std::floor(len / step));
    for (long j = 0; j < cnt; j++) {
      pts.emplace_back(x, y);
      a += rng.normal(0, P::HAIR_TURN);
      x += step * std::cos(a);
      y += step * std::sin(a);
    }
    int fill = (int)rng.uniform(P::HAIR_FILL_MIN, P::HAIR_FILL_MAX);
    pil::draw_line(m, pts, fill, (int)std::max(1L, pyround(P::HAIR_WIDTH * ts)));
  }
  pil::gaussian_blur(m, (float)(P::DUST_BLUR * ts));
  return m;
}

static RGB8 add_border(const RGB8& img, double scale, NpRng& rng) {
  int H = img.h, W = img.w;
  int b = (int)pyround(P::BORDER_W * scale);
  int OH = H + 2 * b, OW = W + 2 * b;
  auto wobble = [&](int n) {
    std::vector<float> t(n), out(n, 0.0f);
    double step = n > 1 ? 1.0 / (n - 1) : 0.0;
    for (int i = 0; i < n; i++) t[i] = (float)(i * step);
    if (n > 1) t[n - 1] = 1.0f;
    const float twopi = (float)(2 * M_PI);
    for (int k : {1, 3, 7}) {
      float amp = (float)(rng.uniform(0.3, 1.0) * scale);
      float ph = (float)rng.uniform(0, 1);
      for (int i = 0; i < n; i++) out[i] += amp * std::sin(twopi * ((float)k * t[i] + ph));
    }
    return out;
  };
  std::vector<float> top = wobble(OW), bottom = wobble(OW), left = wobble(OH), right = wobble(OH);
  const float rc = (float)(P::BORDER_CORNER * scale);
  const float div = (float)std::max(1.0, scale);
  const float black = (float)P::BORDER_BLACK;
  RGB8 out(OW, OH);
  parallel_for(OH, [&](int y0, int y1) {
    for (int y = y0; y < y1; y++) {
      float yy = (float)y;
      float al = (float)b + std::fabs(left[y]), ar = (float)(b + W) - std::fabs(right[y]);
      uint8_t* o = out.row(y);
      for (int x = 0; x < OW; x++) {
        float xx = (float)x;
        float dx = std::min(xx - al, ar - xx);
        float dy = std::min(yy - ((float)b + std::fabs(top[x])), ((float)(b + H) - std::fabs(bottom[x])) - yy);
        float cx = std::max(rc - dx, 0.0f), cy = std::max(rc - dy, 0.0f);
        float inside = (dx < rc && dy < rc) ? rc - std::sqrt(cx * cx + cy * cy) : std::min(dx, dy);
        float a = std::min(std::max(inside / div + 0.5f, 0.0f), 1.0f);
        bool in = y >= b && y < b + H && x >= b && x < b + W;
        for (int c = 0; c < 3; c++) {
          float v = in ? (float)img.row(y - b)[(x - b) * 3 + c] : black;
          o[x * 3 + c] = (uint8_t)(v * a + black * (1.0f - a));
        }
      }
    }
  });
  return out;
}

static const int DIGITS[10] = {0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F};

static void add_stamp(RGB8& img, const std::string& when) {
  int H = img.h, W = img.w;
  int s = std::max(1, (std::min(W, H) + 120) / 240);
  if (when.size() < 10) return;
  std::string text = "'" + when.substr(2, 2) + " " + when.substr(5, 2) + " " + when.substr(8, 2);
  int dw = 6 * s, dh = 11 * s, t = (3 * s + 1) / 2;
  int total = -2 * s;
  for (char c : text) total += c == ' ' ? 4 * s : c == '\'' ? 3 * s : dw + 2 * s;
  std::vector<uint8_t> m((size_t)dh * total, 0);
  auto fill = [&](int y0, int y1, int x0, int x1) {  // numpy slice semantics: clipped
    y0 = std::max(0, y0); x0 = std::max(0, x0);
    y1 = std::min(dh, y1); x1 = std::min(total, x1);
    for (int y = y0; y < y1; y++)
      for (int x = x0; x < x1; x++) m[(size_t)y * total + x] = 1;
  };
  int x = 0;
  for (char c : text) {
    if (c == ' ') { x += 4 * s; continue; }
    if (c == '\'') { fill(0, 3 * s, x, x + t); x += 3 * s; continue; }
    int bits = (c >= '0' && c <= '9') ? DIGITS[c - '0'] : 0;
    int seg[7][4] = {{t / 2, 0, dw - 2 * (t / 2), t}, {dw - t, 0, t, dh / 2 + t / 2},
                     {dw - t, dh / 2 - t / 2, t, dh - (dh / 2 - t / 2)}, {t / 2, dh - t, dw - 2 * (t / 2), t},
                     {0, dh / 2 - t / 2, t, dh - (dh / 2 - t / 2)}, {0, 0, t, dh / 2 + t / 2},
                     {t / 2, (dh - t) / 2, dw - 2 * (t / 2), t}};
    for (int k = 0; k < 7; k++)
      if (bits >> k & 1) fill(seg[k][1], seg[k][1] + seg[k][3], x + seg[k][0], x + seg[k][0] + seg[k][2]);
    x += dw + 2 * s;
  }
  int margin = std::min(W, H) / 20;
  int x0 = W - margin - total, y0 = H - margin - dh;
  if (x0 >= 0 && y0 >= 0)
    for (int y = 0; y < dh; y++)
      for (int xx = 0; xx < total; xx++)
        if (m[(size_t)y * total + xx]) {
          uint8_t* p = img.row(y0 + y) + (size_t)(x0 + xx) * 3;
          p[0] = P::STAMP_RGB[0]; p[1] = P::STAMP_RGB[1]; p[2] = P::STAMP_RGB[2];
        }
}

// ------------------------------------------------------------------ the whole frame

uint32_t crc32(const void* data, size_t n) {
  static uint32_t table[256];
  static bool init = false;
  if (!init) {
    for (uint32_t i = 0; i < 256; i++) {
      uint32_t c = i;
      for (int k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
      table[i] = c;
    }
    init = true;
  }
  uint32_t c = 0xFFFFFFFFu;
  const uint8_t* p = (const uint8_t*)data;
  for (size_t i = 0; i < n; i++) c = table[(c ^ p[i]) & 0xff] ^ (c >> 8);
  return c ^ 0xFFFFFFFFu;
}

uint32_t frame_seed(const std::string& path) {
  size_t slash = path.find_last_of('/');
  return frame_seed(path, slash == std::string::npos ? path : path.substr(slash + 1));
}

uint32_t frame_seed(const std::string& path, const std::string& base) {
  long long size = 0;
  if (FILE* f = std::fopen(path.c_str(), "rb")) {
    std::fseek(f, 0, SEEK_END);
    size = std::ftell(f);
    std::fclose(f);
  }
  std::string s = base + ":" + std::to_string(size);
  return crc32(s.data(), s.size());
}

RGB8 develop(const std::string& path, RGBf& lin, const LinearInfo& info, const Film& film,
             const Table& lut, const DevelopParams& opt, DevelopResult& res,
             const Progress& progress, const Dumper* dump) {
  (void)info;
  const int H = lin.h, W = lin.w;
  const double scale = W / P::FULL_W;
  if (dump && dump->rgb) dump->rgb("linear", lin);
  int pw, ph;
  print_size(W, H, pw, ph);
  double ev;
  {
    RGBf small = shrink(lin, pw, ph);
    ev = scanner_ev(small, film);
  }
  res.ev = ev;
  const float k = (float)std::pow(2.0, ev + film.ev + opt.ev_offset);
  parallel_for(H, [&](int a, int b) {
    for (size_t i = (size_t)a * W * 3; i < (size_t)b * W * 3; i++) lin.d[i] = std::min(lin.d[i] * k, P::LIN_MAX);
  });
  if (dump && dump->rgb) dump->rgb("exposed", lin);
  check(progress, 0.05, "chroma");
  sensor_quiet(lin, scale, opt.knobs);                                      // step 6a
  if (dump && dump->rgb) dump->rgb("sensor", lin);
  check(progress, 0.15, "chroma");
  chroma_quiet(lin, scale, opt.knobs);
  if (dump && dump->rgb) dump->rgb("chroma", lin);
  check(progress, 0.20, "soften");
  soften(lin, film, scale);                                      // step 6b
  if (dump && dump->rgb) dump->rgb("soften", lin);
  check(progress, 0.30, "edge");
  edge_effect(lin, film, scale);                                 // step 6c
  if (dump && dump->rgb) dump->rgb("edge", lin);
  check(progress, 0.40, "glow");

  const bool halo = film.halation > 0;
  Plane glow;
  float tint[3] = {0, 0, 0};
  if (halo) {                                                    // step 7
    glow = glow_map(lin, film, scale);
    for (int c = 0; c < 3; c++) tint[c] = (float)film.halation * (float)film.hal_tint[c];
    if (dump && dump->plane) dump->plane("glow", glow);
  }
  std::vector<float> vx(W), vy(H);
  for (int x = 0; x < W; x++) {
    float t = 2.0f * (float)x / (float)(W - 1) - 1.0f;
    vx[x] = P::VIGNETTE * (t * t);
  }
  for (int y = 0; y < H; y++) {
    float t = 2.0f * (float)y / (float)(H - 1) - 1.0f;
    vy[y] = P::VIGNETTE * (t * t);
  }

  check(progress, 0.50, "grain");
  NpRng rng(opt.has_seed ? opt.seed : frame_seed(path));
  std::vector<std::vector<uint16_t>> grains;
  if (film.grain > 0) grains = grain_fields(film, H, W, rng, opt.knobs);
  if (dump && dump->plane && !grains.empty())
    for (int c = 0; c < 3; c++) {
      Plane g(W, H);
      for (size_t i = 0; i < g.size(); i++) g.d[i] = f16_to_f32(grains[c][i]);
      const char* nm[3] = {"grain0", "grain1", "grain2"};
      dump->plane(nm[c], g);
    }
  const double gs = grain_strength(film, lut);
  // a share of the grain goes on after the table, at the size it has in mid grey (gs * the table's
  // mid-grey slope), so the table's toe and shoulder do not take it away
  const double gpost = std::min(std::max(opt.knobs.grain_post, 0.0), 1.0);
  const double gs_pre = gs * (1.0 - gpost), gs_post = gs * gpost * mid_slope(lut);
  std::vector<uint8_t> specks;
  double dust_depth = 0;
  if (opt.dust) {
    NpRng drng(rng.integers_2_32());
    pil::L8 m = dust_mask(H, W, drng, scale);
    specks = std::move(m.d);
    dust_depth = (film.slide ? -1 : 1) * P::DUST_DEPTH;
  }

  check(progress, 0.80, "print");
  RGB8 out(W, H);
  const float* L = lut.v.data();
  const float pmax = (float)(P::GRID - 1);
  parallel_for(H, [&](int y0, int y1) {
    for (int y = y0; y < y1; y++) {
      const float* src = lin.row(y);
      uint8_t* o = out.row(y);
      const float fy = 1.0f - vy[y];
      for (int x = 0; x < W; x++) {
        size_t i = (size_t)y * W + x;
        const float f = fy - vx[x];
        float pos[3];
        for (int c = 0; c < 3; c++) {
          float light = src[x * 3 + c] * f;
          if (halo) light += glow.d[i] * tint[c];
          pos[c] = cineon_pos(light);
        }
        if (!grains.empty())
          for (int c = 0; c < 3; c++) pos[c] = (float)((double)pos[c] + (double)f16_to_f32(grains[c][i]) * gs_pre);
        if (opt.dust) {
          float dd = (float)((double)specks[i] * dust_depth);
          for (int c = 0; c < 3; c++) pos[c] += dd;
        }
        for (int c = 0; c < 3; c++) pos[c] = std::min(std::max(pos[c], 0.0f), pmax);
        float rgb[3];
        lut_apply1(L, pos, rgb);
        if (gs_post > 0 && !grains.empty())
          for (int c = 0; c < 3; c++) rgb[c] = (float)((double)rgb[c] + (double)f16_to_f32(grains[c][i]) * gs_post);
        for (int c = 0; c < 3; c++) {
          float v = std::floor(rgb[c] + 0.5f);
          o[x * 3 + c] = (uint8_t)std::min(std::max(v, 0.0f), 255.0f);
        }
      }
    }
  });
  if (dump && dump->rgb8) dump->rgb8("print", out);
  check(progress, 0.95, "extras");
  if (!opt.when.empty()) add_stamp(out, opt.when);
  if (opt.border) {
    NpRng brng(rng.integers_2_32());
    out = add_border(out, scale, brng);
  }
  return out;
}

}  // namespace mf
