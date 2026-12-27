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
#include <array>
#include <cmath>
#include <cstdint>
#include <memory>

#include "fileio.h"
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

static Plane brightness(const RGBf& lin) {
  Plane y(lin.w, lin.h);
  parallel_for(lin.h, [&](int a, int b) {
    for (size_t i = (size_t)a * lin.w; i < (size_t)b * lin.w; i++) y.d[i] = dot3(&lin.d[i * 3], P::LUMA);
  });
  return y;
}

// each pixel's brightness bin (np.digitize on quantiles of a sample of log2 of the blurred y)
static std::vector<uint8_t> brightness_bins(const Plane& y, double scale) {
  constexpr int NB = P::SENSOR_BINS;
  const int w = y.w, h = y.h;
  std::vector<uint8_t> idx((size_t)w * h);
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
  return idx;
}

// a plane with the sensor's noise taken away at three sizes (a Wiener gain on each band), the noise's level read from
// the frame itself: per brightness bin (idx), the quiet end (8th percentile) of the band's local energy. An edge has more
// energy than the noise, so it stays. much: how many times that level counts as noise
static Plane quieted(const Plane& y, const std::vector<uint8_t>& idx, const double (&sigmas)[P::SENSOR_NSIGMAS], double scale, double much) {
  constexpr int NB = P::SENSOR_BINS;
  const int w = y.w, h = y.h;
  double sig[P::SENSOR_NSIGMAS];
  for (int k = 0; k < P::SENSOR_NSIGMAS; k++) sig[k] = sigmas[k] * scale;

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
    for (int b = 0; b < NB; b++) nq[b] = (float)much * noise[b];
    parallel_for(h, [&](int a, int b) {
      for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) {
        float g = 1.0f - nq[idx[i]] / std::max(e.d[i], P::SENSOR_E_FLOOR);
        g = std::min(std::max(g, 0.0f), 1.0f);
        out.d[i] += g * d.d[i];
      }
    });
  }
  return out;
}

// step 6a: the sensor's luminance noise taken away. The luminance delta goes to all three channels. bins: the pixels'
// brightness bins, kept for colour_filter() when it comes next
static void sensor_quiet(RGBf& lin, double scale, const Knobs& kn, std::vector<uint8_t>* bins = nullptr) {
  if (kn.sensor_quiet <= 0) return;
  const int w = lin.w, h = lin.h;
  const Plane y = brightness(lin);
  std::vector<uint8_t> idx = brightness_bins(y, scale);
  const Plane out = quieted(y, idx, P::SENSOR_SIGMAS, scale, kn.sensor_quiet);
  if (bins) *bins = std::move(idx);
  parallel_for(h, [&](int a, int b) {
    for (size_t i = (size_t)a * w; i < (size_t)b * w; i++) {
      const float o = out.d[i] - y.d[i];
      float* p = &lin.d[i * 3];
      for (int c = 0; c < 3; c++) p[c] = std::max(p[c] + o, 0.0f);
    }
  });
}

// the light on the film through a colour filter (filter.h). What a filter does goes by the scene's colour, and the sensor's
// noise in the colours is none of it: taken as it is, it would come out as a grain that no film has. So the colour is
// quieted as the brightness has been (its red and blue against the brightness, FILTER_SIGMAS: colour noise is coarser),
// and the picture itself is only multiplied. A blur in its place would draw a line round every coloured edge
static void colour_filter(RGBf& lin, double scale, const FilterTable& t, const LinearInfo& info, double top, const Knobs& kn,
                          const std::vector<uint8_t>& bins) {
  Plane diff[2];                                       // red and blue less the brightness
  if (kn.sensor_quiet > 0)
    for (int k = 0; k < 2; k++) {
      Plane d(lin.w, lin.h);
      parallel_for(lin.h, [&](int a, int b) {
        for (size_t i = (size_t)a * lin.w; i < (size_t)b * lin.w; i++) d.d[i] = lin.d[i * 3 + 2 * k] - dot3(&lin.d[i * 3], P::LUMA);
      });
      diff[k] = quieted(d, bins, P::FILTER_SIGMAS, scale, kn.sensor_quiet);
    }
  through_filter(lin, t, info, top, kn.sensor_quiet > 0 ? diff : nullptr);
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
                                                       const Knobs& kn, int frame_w = 0) {
  const int fw = frame_w > 0 ? frame_w : w;   // a crop: sizes as for its whole frame
  double cell = (double)fw / P::GRAIN_REF_W * film.grain_size;
  int rw = fw == w ? P::GRAIN_REF_W : (int)std::max(1L, pyround((double)w * P::GRAIN_REF_W / fw));
  int rh = (int)std::max(1L, pyround((double)h * P::GRAIN_REF_W / fw));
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

// ---- the grain fingerprint (grain_fp): the film's grain as measured from scans --------------------
// Band j is G(sigma_j) - G(sigma_j+1) of one white noise (a difference of gaussians). A band with a large
// sigma is made on a smaller copy of the same noise (2 x 2 means, a pyramid) and read back bilinearly,
// so the cost stays a few passes over the picture. The bands are weighted per pixel by the measured
// amplitudes at the pixel's tone, the sum is brought to unit sd at that tone (the bands' covariances,
// from the same procedure on a small patch), and its values are mapped to the measured distribution.
// (Random-phase textures: Galerne, Gousseau, Morel, IEEE TIP 20(1), 2011; matching a texture's band
// spectrum and histogram: Heeger, Bergen, SIGGRAPH 1995.)
static inline double phi_inv(double p) {   // the standard normal quantile (Acklam's rational approximation)
  static const double a[6] = {-3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02,
                              1.383577518672690e+02, -3.066479806614716e+01, 2.506628277459239e+00};
  static const double b[5] = {-5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02,
                              6.680131188771972e+01, -1.328068155288572e+01};
  static const double c[6] = {-7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00,
                              -2.549732539343734e+00, 4.374664141464968e+00, 2.938163982698783e+00};
  static const double d[4] = {7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00,
                              3.754408661907416e+00};
  p = std::min(std::max(p, 1e-9), 1 - 1e-9);
  if (p < 0.02425) {
    const double q = std::sqrt(-2 * std::log(p));
    return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  if (p > 1 - 0.02425) {
    const double q = std::sqrt(-2 * std::log(1 - p));
    return -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  const double q = p - 0.5, r = q * q;
  return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q /
         (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
}

// the bands of one noise field: band j is made on pyramid level lev[j] (where its sigma is >= 0.8 level
// pixels), handed to `use(j, g0, g1, step)` (the band is g0 - g1); consecutive bands on one level share
// their blurs
static int fp_level(double sig) {
  int l = 0;
  while (sig / (1 << (l + 1)) >= 0.8 && l < 5) l++;
  return l;
}
template <class F>
static void fp_bands(const Plane& noise, const double* sig_full, int nb, F use, int j_from = 0) {
  std::vector<Plane> pyr;   // levels 1, 2, ...; level 0 is the noise itself, not copied
  auto level = [&](int l) -> const Plane& { return l == 0 ? noise : pyr[l - 1]; };
  Plane prev;
  int prev_l = -1, prev_j = -2;
  for (int j = j_from; j < nb; j++) {
    const int l = fp_level(sig_full[j]);
    while ((int)pyr.size() < l) {   // 2 x 2 means x 2: the same noise, unit sd, half the size
      const Plane& a = level((int)pyr.size());
      Plane b(std::max(1, a.w / 2), std::max(1, a.h / 2));
      parallel_for(b.h, [&](int ya, int yb) {
        for (int y = ya; y < yb; y++)
          for (int x = 0; x < b.w; x++) {
            const int x0 = std::min(2 * x, a.w - 1), x1 = std::min(2 * x + 1, a.w - 1);
            const int y0 = std::min(2 * y, a.h - 1), y1 = std::min(2 * y + 1, a.h - 1);
            b.at(x, y) = 0.5f * (a.at(x0, y0) + a.at(x1, y0) + a.at(x0, y1) + a.at(x1, y1));
          }
      });
      pyr.push_back(std::move(b));
    }
    const double st = (double)(1 << l);
    Plane g0 = (prev_l == l && prev_j == j - 1) ? std::move(prev) : gauss_here(level(l), sig_full[j] / st);
    Plane g1 = gauss_here(level(l), sig_full[j + 1] / st);
    use(j, g0, g1, 1 << l);   // the band is g0 - g1
    prev = std::move(g1), prev_l = l, prev_j = j;
  }
}

// bilinear read of a level plane (step s) at full-scale pixel (x, y)
static inline float fp_read(const Plane& p, int s, int x, int y) {
  if (s == 1) return p.d[(size_t)y * p.w + x];
  const float gx = (x + 0.5f) / s - 0.5f, gy = (y + 0.5f) / s - 0.5f;
  int x0 = (int)std::floor(gx), y0 = (int)std::floor(gy);
  const float ux = gx - x0, uy = gy - y0;
  const int xa = std::min(std::max(x0, 0), p.w - 1), xb = std::min(std::max(x0 + 1, 0), p.w - 1);
  const int ya = std::min(std::max(y0, 0), p.h - 1), yb = std::min(std::max(y0 + 1, 0), p.h - 1);
  return (1 - uy) * ((1 - ux) * p.at(xa, ya) + ux * p.at(xb, ya)) + uy * ((1 - ux) * p.at(xa, yb) + ux * p.at(xb, yb));
}

// fp_fields(): each colour's grain from the film's fingerprint, h x w, float16, unit sd at every tone
// frame_long: the long side of the whole frame (a crop's frame, or the picture itself), as measured
static std::vector<std::vector<uint16_t>> fp_fields(const Film& film, int h, int w, NpRng& rng, int frame_long,
                                                    const std::vector<uint8_t>& tone) {
  const Film::Fp& F = film.fp;
  const int nb = F.nb, nq = F.nq;
  const double scale = (double)frame_long / P::FP_SIDE * F.size;
  double sf[17];
  for (int j = 0; j <= nb; j++) sf[j] = F.sigma[j] * scale;
  // the bands' covariances, from the same procedure on a 384 x 384 patch of its own noise
  std::vector<std::vector<double>> C(nb, std::vector<double>(nb, 0.0));
  {
    const int n = 384;
    NpRng r0(12345);
    Plane z(n, n);
    for (auto& v : z.d) v = r0.standard_normal_f();
    std::vector<std::vector<float>> B(nb, std::vector<float>((size_t)n * n));
    fp_bands(z, sf, nb, [&](int j, const Plane& g0, const Plane& g1, int s) {
      Plane p(g0.w, g0.h);
      for (size_t i = 0; i < p.d.size(); i++) p.d[i] = g0.d[i] - g1.d[i];
      for (int y = 0; y < n; y++)
        for (int x = 0; x < n; x++) B[j][(size_t)y * n + x] = fp_read(p, s, x, y);
    });
    const int m = n / 8;   // away from the edges
    for (int a = 0; a < nb; a++)
      for (int b = a; b < nb; b++) {
        double acc = 0;
        size_t cnt = 0;
        for (int y = m; y < n - m; y++)
          for (int x = m; x < n - m; x++) acc += (double)B[a][(size_t)y * n + x] * B[b][(size_t)y * n + x], cnt++;
        C[a][b] = C[b][a] = acc / cnt;
      }
  }
  // per tone: the band weights (target amplitude over the band's own sd), the sum's sd, the value map
  auto at4 = [](const double* v4, double t) {
    static const double T[4] = {32, 96, 160, 224};
    if (t <= T[0]) return v4[0];
    for (int i = 1; i < 4; i++)
      if (t <= T[i]) return v4[i - 1] + (t - T[i - 1]) / (T[i] - T[i - 1]) * (v4[i] - v4[i - 1]);
    return v4[3];
  };
  std::vector<std::vector<float>> beta(nb, std::vector<float>(256));
  std::vector<float> isd(256);
  std::vector<double> zq(nq);
  for (int i = 0; i < nq; i++) zq[i] = phi_inv(F.p[i]);
  std::vector<std::vector<float>> qmap(256, std::vector<float>(nq));
  for (int t = 0; t < 256; t++) {
    double v[4];
    std::vector<double> bt(nb);
    for (int j = 0; j < nb; j++) {
      for (int a = 0; a < 4; a++) v[a] = F.gain[a][j];
      bt[j] = std::max(at4(v, t), 0.0) / std::sqrt(std::max(C[j][j], 1e-20));
      beta[j][t] = (float)bt[j];
    }
    double var = 0;
    for (int a = 0; a < nb; a++)
      for (int b = 0; b < nb; b++) var += bt[a] * bt[b] * C[a][b];
    isd[t] = (float)(1.0 / std::sqrt(std::max(var, 1e-20)));
    for (int i = 0; i < nq; i++) {
      for (int a = 0; a < 4; a++) v[a] = F.q[a][i];
      qmap[t][i] = (float)at4(v, t);
    }
  }
  auto mapq = [&](float z, const std::vector<float>& q) {   // piecewise linear through (zq, q), straight beyond
    if (z <= zq[0]) return (float)(q[0] + (z - zq[0]) * (q[1] - q[0]) / (zq[1] - zq[0]));
    for (int i = 1; i < nq; i++)
      if (z <= zq[i]) return (float)(q[i - 1] + (z - zq[i - 1]) * (q[i] - q[i - 1]) / (zq[i] - zq[i - 1]));
    return (float)(q[nq - 1] + (z - zq[nq - 1]) * (q[nq - 1] - q[nq - 2]) / (zq[nq - 1] - zq[nq - 2]));
  };
  const size_t N = (size_t)w * h;
  // white noise, in blocks of rows with their own generators so it is made in parallel (deterministic)
  auto make_noise = [&]() {
    Plane z(w, h);
    const int nbk = std::max(1, std::min(h, 64));
    std::vector<uint64_t> seeds(nbk);
    for (auto& v : seeds) v = rng.integers_2_32();
    parallel_for(nbk, [&](int b0, int b1) {
      for (int b = b0; b < b1; b++) {
        NpRng r(seeds[b]);
        const int y0 = (int)((int64_t)h * b / nbk), y1 = (int)((int64_t)h * (b + 1) / nbk);
        for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) z.d[i] = r.standard_normal_f();
      }
    });
    return z;
  };
  // one noise filtered to the fingerprint's bands at each pixel's tone, unit sd at every tone
  // where each level's pixels are read from, per full-scale column and row (bilinear, as fp_read)
  struct Lerp { std::vector<int> i0, i1; std::vector<float> u; };
  auto lerp_for = [](int n_full, int n_lev, int s) {
    Lerp L;
    L.i0.resize(n_full), L.i1.resize(n_full), L.u.resize(n_full);
    for (int x = 0; x < n_full; x++) {
      const float g = (x + 0.5f) / s - 0.5f;
      const int x0 = (int)std::floor(g);
      L.u[x] = g - x0;
      L.i0[x] = std::min(std::max(x0, 0), n_lev - 1), L.i1[x] = std::min(std::max(x0 + 1, 0), n_lev - 1);
    }
    return L;
  };
  // the full-scale bands (pyramid level 0) are made in strips of rows that stay in the cache: every blur
  // of a strip from the noise rows it needs, then their differences weighted at each pixel's tone
  int j0 = 0;
  while (j0 < nb && fp_level(sf[j0]) == 0) j0++;
  std::vector<std::vector<float>> ker(j0 + 1);
  std::vector<int> rad(j0 + 1, 0);
  int R = 0;
  for (int j = 0; j <= j0 && j0 > 0; j++) {
    if (sf[j] < P::GAUSS_MIN_SIGMA) ker[j] = {1.0f}, rad[j] = 0;
    else ker[j] = kernel(sf[j], rad[j]);
    R = std::max(R, rad[j]);
  }
  auto level0 = [&](const Plane& noise, Plane& acc) {
    const int SH = 32;
    const int ns = (h + SH - 1) / SH;
    parallel_for(ns, [&](int s0, int s1) {
      std::vector<float> hb((size_t)(SH + 2 * R) * w), pad(w + 2 * R);
      std::vector<std::vector<float>> g(j0 + 1, std::vector<float>((size_t)SH * w));
      for (int st = s0; st < s1; st++) {
        const int y0 = st * SH, y1 = std::min(h, y0 + SH), ny = y1 - y0;
        for (int j = 0; j <= j0; j++) {
          const int r = rad[j], n = 2 * r + 1;
          const float* k = ker[j].data();
          // horizontal: the rows y0 - r .. y1 + r (clamped), as gauss_here
          for (int yy = 0; yy < ny + 2 * r; yy++) {
            const int ys = std::min(std::max(y0 - r + yy, 0), h - 1);
            const float* src = noise.row(ys);
            float* o = hb.data() + (size_t)yy * w;
            if (r == 0) { std::memcpy(o, src, sizeof(float) * w); continue; }
            for (int i = 0; i < w + 2 * r; i++) pad[i] = src[std::min(std::max(i - r, 0), w - 1)];
            for (int x = 0; x < w; x++) o[x] = pad[x] * k[0];
            for (int i = 1; i < n; i++) {
              const float* p = pad.data() + i;
              const float ki = k[i];
              for (int x = 0; x < w; x++) o[x] += p[x] * ki;
            }
          }
          // vertical
          for (int yy = 0; yy < ny; yy++) {
            float* o = g[j].data() + (size_t)yy * w;
            const float* p0 = hb.data() + (size_t)yy * w;
            for (int x = 0; x < w; x++) o[x] = p0[x] * k[0];
            for (int i = 1; i < n; i++) {
              const float* p = hb.data() + (size_t)(yy + i) * w;
              const float ki = k[i];
              for (int x = 0; x < w; x++) o[x] += p[x] * ki;
            }
          }
        }
        for (int yy = 0; yy < ny; yy++) {
          const uint8_t* tr = tone.data() + (size_t)(y0 + yy) * w;
          float* a = acc.row(y0 + yy);
          for (int j = 0; j < j0; j++) {
            const float* bj = beta[j].data();
            const float *p0 = g[j].data() + (size_t)yy * w, *p1 = g[j + 1].data() + (size_t)yy * w;
            for (int x = 0; x < w; x++) a[x] += bj[tr[x]] * (p0[x] - p1[x]);
          }
        }
      }
    });
  };
  auto filtered = [&](const Plane& noise) {
    std::vector<Plane> lacc(6);
    std::vector<int> lstep(6, 0);
    Plane acc0(w, h);
    if (j0 > 0) level0(noise, acc0);
    fp_bands(noise, sf, nb, [&](int j, const Plane& g0, const Plane& g1, int s) {
      int l = 0;
      while ((1 << l) < s) l++;
      if (lacc[l].d.empty()) lacc[l] = Plane(g0.w, g0.h), lstep[l] = s;
      const float* bj = beta[j].data();
      Plane& A = lacc[l];
      parallel_for(g0.h, [&](int y0, int y1) {
        for (int y = y0; y < y1; y++) {
          const int fy = std::min(y * s + s / 2, h - 1);
          const uint8_t* tr = tone.data() + (size_t)fy * w;
          float* a = A.d.data() + (size_t)y * g0.w;
          const float *p0 = g0.d.data() + (size_t)y * g0.w, *p1 = g1.d.data() + (size_t)y * g0.w;
          if (s == 1)
            for (int x = 0; x < g0.w; x++) a[x] += bj[tr[x]] * (p0[x] - p1[x]);
          else
            for (int x = 0; x < g0.w; x++) a[x] += bj[tr[std::min(x * s + s / 2, w - 1)]] * (p0[x] - p1[x]);
        }
      });
    }, j0);
    // every level read up and summed in one pass (index tables, no per-pixel arithmetic for where to
    // read), brought to unit sd at the pixel's tone
    Plane acc = std::move(acc0);
    std::vector<int> lev;
    std::vector<Lerp> LX(6), LY(6);
    for (int l = 1; l < 6; l++)
      if (!lacc[l].d.empty()) lev.push_back(l), LX[l] = lerp_for(w, lacc[l].w, lstep[l]), LY[l] = lerp_for(h, lacc[l].h, lstep[l]);
    parallel_for(h, [&](int y0, int y1) {
      for (int y = y0; y < y1; y++) {
        float* a = acc.d.data() + (size_t)y * w;
        const uint8_t* tr = tone.data() + (size_t)y * w;
        for (int l : lev) {
          const Plane& P = lacc[l];
          const float uy = LY[l].u[y];
          const float *ra = P.d.data() + (size_t)LY[l].i0[y] * P.w, *rb = P.d.data() + (size_t)LY[l].i1[y] * P.w;
          const int *xi0 = LX[l].i0.data(), *xi1 = LX[l].i1.data();
          const float* ux = LX[l].u.data();
          for (int x = 0; x < w; x++) {
            const float top = (1 - ux[x]) * ra[xi0[x]] + ux[x] * ra[xi1[x]];
            const float bot = (1 - ux[x]) * rb[xi0[x]] + ux[x] * rb[xi1[x]];
            a[x] += (1 - uy) * top + uy * bot;
          }
        }
        for (int x = 0; x < w; x++) a[x] *= isd[tr[x]];
      }
    });
    return acc;
  };
  // per tone: how much the colours share, and each colour's strength
  std::vector<float> kt(256), kb(256);
  std::vector<std::array<float, 3>> rgbt(256);
  for (int t = 0; t < 256; t++) {
    double v[4];
    for (int a = 0; a < 4; a++) v[a] = F.k[a];
    const double k = std::min(std::max(at4(v, t), 0.0), 1.0);
    kt[t] = (float)k, kb[t] = (float)std::sqrt(1 - k * k);
    for (int c = 0; c < 3; c++) {
      for (int a = 0; a < 4; a++) v[a] = F.rgb[a][c];
      rgbt[t][c] = (float)at4(v, t);
    }
  }
  // the value map, on the grain blurred by lp (the finest detail added back as it is): a per-pixel map
  // would turn soft peaks into sharp specks
  // the low-pass per tone: two blurs (the smallest and largest sigma) blended by the pixel's tone
  double lpmin = 1e9, lpmax = 0;
  for (int a = 0; a < 4; a++) lpmin = std::min(lpmin, F.lp[a]), lpmax = std::max(lpmax, F.lp[a]);
  std::vector<float> lpu(256, 0.0f);
  for (int t = 0; t < 256; t++) {
    double v[4] = {F.lp[0], F.lp[1], F.lp[2], F.lp[3]};
    lpu[t] = lpmax > lpmin + 1e-6 ? (float)((at4(v, t) - lpmin) / (lpmax - lpmin)) : 0.0f;
  }
  std::vector<float> lsd(256, 1.0f);
  auto mapped = [&](Plane& z) {
    if (lpmax * scale <= 0.05) {
      parallel_for(h, [&](int y0, int y1) {
        for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) z.d[i] = mapq(z.d[i], qmap[tone[i]]);
      });
      return;
    }
    Plane zl = gauss_here(z, std::max(lpmin * scale, 0.05));
    if (lpmax > lpmin + 1e-6) {
      Plane z2 = gauss_here(z, lpmax * scale);
      parallel_for(h, [&](int y0, int y1) {
        for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) {
          const float u = lpu[tone[i]];
          zl.d[i] = (1 - u) * zl.d[i] + u * z2.d[i];
        }
      });
    }
    std::vector<double> s2(256, 0.0), cnt(256, 0.0);
    {   // per block of rows, then summed (in block order: the same result every run)
      const int nbk = std::max(1, std::min(h, 64));
      std::vector<std::vector<double>> bs(nbk, std::vector<double>(512, 0.0));
      parallel_for(nbk, [&](int b0, int b1) {
        for (int b = b0; b < b1; b++) {
          const size_t i0 = (size_t)((int64_t)h * b / nbk) * w, i1 = (size_t)((int64_t)h * (b + 1) / nbk) * w;
          for (size_t i = i0; i < i1; i++) bs[b][tone[i]] += (double)zl.d[i] * zl.d[i], bs[b][256 + tone[i]] += 1;
        }
      });
      for (int b = 0; b < nbk; b++)
        for (int t = 0; t < 256; t++) s2[t] += bs[b][t], cnt[t] += bs[b][256 + t];
    }
    for (int t = 0; t < 256; t++) {   // the blurred grain's sd per tone, smoothed over +-8 tones
      double a = 0, b = 0;
      for (int u = std::max(0, t - 8); u <= std::min(255, t + 8); u++) a += s2[u], b += cnt[u];
      lsd[t] = (float)(b > 0 ? std::sqrt(a / b) : 1.0);
    }
    parallel_for(h, [&](int y0, int y1) {
      for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) {
        const float sl = std::max(lsd[tone[i]], 1e-3f);
        z.d[i] = mapq(zl.d[i] / sl, qmap[tone[i]]) * sl + (z.d[i] - zl.d[i]);
      }
    });
  };
  std::vector<std::vector<uint16_t>> out;
  if (film.mono) {   // black and white: one field, the same for the three colours
    Plane S = filtered(make_noise());
    mapped(S);
    std::vector<uint16_t> g(N);
    parallel_for(h, [&](int y0, int y1) {
      for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) g[i] = f32_to_f16(S.d[i]);
    });
    out.assign(3, g);
    return out;
  }
  // each colour's noise: k(t) shared + sqrt(1 - k(t)^2) its own, mixed per pixel before the filtering
  const Plane S = make_noise();
  for (int c = 0; c < 3; c++) {
    Plane O;
    {   // the colour's own noise is let go as soon as it is filtered
      Plane n = make_noise();
      parallel_for(h, [&](int y0, int y1) {
        for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) n.d[i] = kt[tone[i]] * S.d[i] + kb[tone[i]] * n.d[i];
      });
      O = filtered(n);
    }
    mapped(O);
    std::vector<uint16_t> g(N);
    parallel_for(h, [&](int y0, int y1) {
      for (size_t i = (size_t)y0 * w; i < (size_t)y1 * w; i++) g[i] = f32_to_f16(O.d[i] * rgbt[tone[i]][c]);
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

int border_width(double scale) { return (int)pyround(P::BORDER_W * scale); }

static RGB8 add_border(const RGB8& img, double scale, NpRng& rng, const PaperTones* paper) {
  int H = img.h, W = img.w;
  int b = border_width(scale);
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
  float black[3];                          // the film's bare edge, as black as the paper prints it
  for (int c = 0; c < 3; c++) black[c] = paper ? paper->at(c, (float)P::BORDER_BLACK) : (float)P::BORDER_BLACK;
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
          float v = in ? (float)img.row(y - b)[(x - b) * 3 + c] : black[c];
          o[x * 3 + c] = (uint8_t)(v * a + black[c] * (1.0f - a));
        }
      }
    }
  });
  return out;
}

// The digits YYMMDD of when, "YYYY-MM-DD ..." (a roll log may have it with : or / too); false when it is no day of the calendar
static bool date_digits(const std::string& when, char (&text)[6]) {
  if (when.size() < 10) return false;
  int n[3] = {0, 0, 0};                                          // the year, the month, the day
  for (int i = 0, part = 0; i < 10; i++) {
    const bool digit = when[i] >= '0' && when[i] <= '9';
    if (digit == (i == 4 || i == 7)) return false;
    if (digit) n[part] = n[part] * 10 + when[i] - '0';
    else part++;
  }
  static const int DAYS[12] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
  const bool leap = n[0] % 4 == 0 && (n[0] % 100 != 0 || n[0] % 400 == 0);
  if (n[1] < 1 || n[1] > 12 || n[2] < 1 || n[2] > DAYS[n[1] - 1] + (n[1] == 2 && leap)) return false;
  const int at[6] = {2, 3, 5, 6, 8, 9};
  for (int i = 0; i < 6; i++) text[i] = when[at[i]];
  return true;
}

// The date's shape on the film as it lies in the camera, the frame W x H pixels at ppm a mm: how strong the glow and how
// solid the digits are, 0..1, in the w x h pixels at (x0, y0). Seven-segment digits, 'YY MM DD, a leading 0 of the month
// and the day left empty. w 0: when is no date, or the digits would be less than a pixel high.
struct DateShape {
  int x0 = 0, y0 = 0, w = 0, h = 0;
  Plane glow, digits;
};

static DateShape date_shape(const std::string& when, int W, int H, double ppm) {
  static const int DIGITS[10] = {0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F};
  const P::DateLook& k = P::DATE_LOOK;
  DateShape out;
  char text[6];
  if (P::DATE_HEIGHT * ppm < 1 || !date_digits(when, text)) return out;
  double at[6], x = k.apostrophe;                                // where each digit begins
  for (int i = 0; i < 6; i++) {
    at[i] = x;
    x += k.pitch + (i % 2 ? k.space - (k.pitch - k.width) : 0);
  }
  const double wide = at[5] + k.width + k.lean, reach = 3 * std::max(k.glow_spread, k.digit_light + k.digit_soft) * ppm + 1;
  const double right = W - P::DATE_RIGHT * ppm, bottom = H - P::DATE_BOTTOM * ppm;
  const double left = right - wide * P::DATE_HEIGHT * ppm, top = bottom - P::DATE_HEIGHT * ppm;
  out.x0 = (int)std::floor(left - reach), out.w = (int)std::ceil(right + reach) - out.x0;
  out.y0 = (int)std::floor(top - reach), out.h = (int)std::ceil(bottom + reach) - out.y0;
  out.w += out.w % 2, out.h += out.h % 2;                        // whole steps of the glow's blur

  // the digits' slots, this wide, on a grid of n x n points a pixel
  const int n = std::max(1, (int)std::ceil(P::DATE_GRID / ppm));
  const double u = P::DATE_HEIGHT * ppm * n;
  auto slots = [&](double slot) {
    Plane light(out.w * n, out.h * n);
    using Outline = std::vector<std::array<double, 2>>;          // convex, clockwise; x to the right, y down
    auto fill = [&](Outline p) {
      double x0 = light.w, x1 = 0, y0 = light.h, y1 = 0;
      for (auto& v : p) {
        v = {(left - out.x0) * n + (v[0] + k.lean * (1 - v[1])) * u, (top - out.y0) * n + v[1] * u};
        x0 = std::min(x0, v[0]), x1 = std::max(x1, v[0]), y0 = std::min(y0, v[1]), y1 = std::max(y1, v[1]);
      }
      std::vector<std::array<double, 3>> edge;                   // how far a point is out of each: x e[0] + y e[1] + e[2]
      for (size_t i = 0; i < p.size(); i++) {
        const auto &a = p[i], &b = p[(i + 1) % p.size()];
        const double l = std::hypot(b[0] - a[0], b[1] - a[1]), ex = (b[0] - a[0]) / l, ey = (b[1] - a[1]) / l;
        edge.push_back({ey, -ex, (0.5 - a[0]) * ey - (0.5 - a[1]) * ex});
      }
      for (int y = std::max(0, (int)y0 - 1); y < std::min(light.h, (int)y1 + 2); y++)
        for (int x = std::max(0, (int)x0 - 1); x < std::min(light.w, (int)x1 + 2); x++) {
          double out_by = -1e9;
          for (const auto& e : edge) out_by = std::max(out_by, x * e[0] + y * e[1] + e[2]);
          light.at(x, y) = std::max(light.at(x, y), (float)std::min(std::max(0.5 - out_by, 0.0), 1.0));
        }
    };
    const double t = slot / 2, w = k.width;
    for (int i = 0; i < 6; i++) {
      if (i % 2 == 0 && i > 0 && text[i] == '0') continue;
      auto across = [&](double y) {
        const double a = at[i] + t + k.gap, b = at[i] + w - t - k.gap;
        return Outline{{a, y}, {a + t, y - t}, {b - t, y - t}, {b, y}, {b - t, y + t}, {a + t, y + t}};
      };
      auto down = [&](double x, double y0, double y1) {
        const double a = y0 + k.gap, b = y1 - k.gap;
        x += at[i];
        return Outline{{x, a}, {x + t, a + t}, {x + t, b - t}, {x, b}, {x - t, b - t}, {x - t, a + t}};
      };
      const Outline segment[7] = {across(t), down(w - t, t, 0.5), down(w - t, 0.5, 1 - t), across(1 - t),
                                  down(t, 0.5, 1 - t), down(t, t, 0.5), across(0.5)};
      for (int s = 0; s < 7; s++)
        if (DIGITS[text[i] - '0'] >> s & 1) fill(segment[s]);
    }
    const double a = 0.04, b = a + 2.3 * t;                      // the apostrophe: a short bar with a tail to the left
    fill({{a, 0}, {b, 0}, {b, 0.14}, {a, 0.13}});
    fill({{a + 0.9 * t, 0.13}, {b, 0.10}, {b, 0.14}, {0.02 + 0.6 * t, 0.27}, {0.02, 0.25}});
    return light;
  };
  const double spread = k.glow_spread * ppm * n;
  const Plane glow = gauss(slots(k.glow_slot), spread, spread > 8 ? 2 : 1);                // gauss's own, longer step shows
  Plane digits = gauss_here(slots(k.digit_slot), k.digit_light * ppm * n);
  const double full = std::erf(k.digit_slot * P::DATE_HEIGHT / 2 / (k.digit_light * std::sqrt(2.0)));   // in the middle of a slot
  const float from = (float)(k.digit_from * full), to = (float)(k.digit_to * full);
  for (float& v : digits.d) {
    const float s = std::min(std::max((v - from) / (to - from), 0.0f), 1.0f);
    v = s * s * (3 - 2 * s);
  }
  digits = gauss_here(digits, k.digit_soft * ppm * n);
  out.glow = Plane(out.w, out.h), out.digits = Plane(out.w, out.h);
  for (int y = 0; y < glow.h; y++)
    for (int x = 0; x < glow.w; x++) {
      out.glow.at(x / n, y / n) += std::min(glow.at(x, y) / (float)k.glow_full, 1.0f) / (float)(n * n);
      out.digits.at(x / n, y / n) += digits.at(x, y) / (float)(n * n);
    }
  return out;
}

// The date laid over a pixel of the finished picture, 0..255 a colour: the glow (Screen, then Multiply), over it the
// digits. glow, digits: how much of each is here, 0..1; fine: the picture's grain here. colour: how much of its colour the
// date has, 1 on colour film, 0 on black and white, between them so much of the way from the one to the other. grey: for the
// one on black and white (null when colour is 1), the paper's three colours by the level of its green, 3 x 256: the date is
// one of the paper's own tones. That one is white light alone (DATE_BW_GLOW) and takes nothing from the ground: no pixel is
// darker than without it, nor made lighter than the paper's white, so on a white ground it fades away, as on real film.
static void date_on(uint8_t* o, float glow, float digits, const float* fine, const float* grey, float colour) {
  const P::DateLook& k = P::DATE_LOOK;
  const float tinted = glow * (float)k.glow_opacity, white = glow * (float)P::DATE_BW_GLOW;
  digits *= (float)k.digit_opacity;
  auto laid = [&](float level, float glow, double light, double takes, double colour, float grain) {
    const float under = (255.0f - (255.0f - level) * (1.0f - glow * (float)light)) * (1.0f - glow * (float)takes);
    const float ink = std::min(std::max((float)colour + (float)k.digit_grain * grain, 0.0f), 255.0f);
    return (int)(under * (1.0f - digits) + ink * digits + 0.5f);
  };
  int orange[3];
  for (int c = 0; c < 3; c++) orange[c] = laid(o[c], tinted, k.glow_light[c], k.glow_takes[c], k.digit_colour[c], fine[c]);
  if (!grey) {
    for (int c = 0; c < 3; c++) o[c] = (uint8_t)orange[c];
    return;
  }
  // (the dark of the grain in the digits would take some of a ground that is all but white)
  const int before = o[1], after = std::max(before, laid(o[1], white, 1, 0, 255, fine[1]));
  for (int c = 0; c < 3; c++, grey += 256) {
    const float level = std::min(o[c] + grey[after] - grey[before], std::max((float)o[c], grey[255]));
    o[c] = (uint8_t)(level + colour * ((float)orange[c] - level) + 0.5f);
  }
}

// The date on the finished picture, which is the frame opt has (a crop of it: opt.frame_w ...). It is on the film: at the
// bottom right of the frame as it lies in the camera, so it turns with a frame shot with the camera on its side
// (orientation: the EXIF tag; a tall frame without one as 6, as on the real photographs we have), and a crop cuts it.
// colour: how much of its colour it has (date_on). dust: the specks on a slide, dark over the date too (on a negative they are light, as the date is, and it lies over them).
static void add_date(RGB8& img, const std::string& when, int orientation, const DevelopParams& opt, float colour, const uint8_t* dust) {
  const int FW = opt.frame_w > 0 ? opt.frame_w : img.w, FH = opt.frame_h > 0 ? opt.frame_h : img.h;
  if (orientation != 3 && orientation != 8 && FH > FW) orientation = 6;
  const bool side = orientation == 6 || orientation == 8;
  const int W = side ? FH : FW, H = side ? FW : FH;
  const double ppm = std::max(W, H) / P::DATE_FRAME;
  const DateShape s = date_shape(when, W, H, ppm);
  if (!s.w) return;
  // a pixel of the film on the upright picture
  auto across = [&](int x, int y) { return (orientation == 3 ? W - 1 - x : orientation == 6 ? H - 1 - y : orientation == 8 ? y : x) - opt.crop_x; };
  auto down = [&](int x, int y) { return (orientation == 3 ? H - 1 - y : orientation == 6 ? x : orientation == 8 ? W - 1 - x : y) - opt.crop_y; };
  // the part of the picture the date touches, and the grain in it
  const int xa = across(s.x0, s.y0), xb = across(s.x0 + s.w - 1, s.y0 + s.h - 1);
  const int ya = down(s.x0, s.y0), yb = down(s.x0 + s.w - 1, s.y0 + s.h - 1);
  const int x0 = std::max(std::min(xa, xb), 0), x1 = std::min(std::max(xa, xb) + 1, img.w);
  const int y0 = std::max(std::min(ya, yb), 0), y1 = std::min(std::max(ya, yb) + 1, img.h);
  if (x0 >= x1 || y0 >= y1) return;
  Plane fine[3];
  for (int c = 0; c < 3; c++) {
    fine[c] = Plane(x1 - x0, y1 - y0);
    for (int y = y0; y < y1; y++)
      for (int x = x0; x < x1; x++) fine[c].at(x - x0, y - y0) = img.row(y)[x * 3 + c];
    const double soft = P::DATE_LOOK.digit_grain_soft * ppm;
    const Plane smooth = gauss(fine[c], soft, soft > 3 ? 2 : 1);
    for (size_t i = 0; i < smooth.size(); i++) fine[c].d[i] -= smooth.d[i];
  }
  std::vector<float> grey(colour < 1 ? 3 * 256 : 0);             // the paper's colours by its green (date_on)
  for (int g = 0, v = 1; !grey.empty() && g < 256; g++) {
    float at = (float)g;                                         // the tone of the usual paper that gives this green
    if (opt.paper) {
      while (v < 255 && opt.paper->at(1, (float)v) < g) v++;
      const float a = opt.paper->at(1, (float)(v - 1)), b = opt.paper->at(1, (float)v);
      at = (float)(v - 1) + std::min(std::max((g - a) / std::max(b - a, 1e-3f), 0.0f), 1.0f);
    }
    for (int c = 0; c < 3; c++) grey[(size_t)c * 256 + g] = opt.paper ? opt.paper->at(c, at) : at;
  }
  for (int y = 0; y < s.h; y++)
    for (int x = 0; x < s.w; x++) {
      const int px = across(s.x0 + x, s.y0 + y), py = down(s.x0 + x, s.y0 + y);
      if (px < x0 || px >= x1 || py < y0 || py >= y1) continue;
      const float seen = dust ? 1.0f - dust[(size_t)py * img.w + px] / 255.0f : 1.0f;
      const float grain[3] = {fine[0].at(px - x0, py - y0), fine[1].at(px - x0, py - y0), fine[2].at(px - x0, py - y0)};
      date_on(img.row(py) + (size_t)px * 3, s.glow.at(x, y) * seen, s.digits.at(x, y) * seen, grain, grey.empty() ? nullptr : grey.data(), colour);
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
  size_t slash = path.find_last_of(PATH_SEPARATORS);
  return frame_seed(path, slash == std::string::npos ? path : path.substr(slash + 1));
}

uint32_t frame_seed(const std::string& path, const std::string& base) {
  long long size = file_size(path);
  if (size < 0) size = 0;
  std::string s = base + ":" + std::to_string(size);
  return crc32(s.data(), s.size());
}

RGB8 develop(const std::string& path, RGBf& lin, const LinearInfo& info, const Film& film,
             const Table& lut, const DevelopParams& opt, DevelopResult& res,
             const Progress& progress, const Dumper* dump) {
  const int H = lin.h, W = lin.w;
  // a crop of a larger frame (DevelopParams frame_w ...): sizes and the vignette as for the whole frame
  const int FW = opt.frame_w > 0 ? opt.frame_w : W, FH = opt.frame_h > 0 ? opt.frame_h : H;
  const double scale = FW / P::FULL_W;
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
  std::vector<uint8_t> bins;
  sensor_quiet(lin, scale, opt.knobs, opt.filter ? &bins : nullptr);        // step 6a
  if (dump && dump->rgb) dump->rgb("sensor", lin);
  if (opt.filter) {                                              // the light on the film, through the filter
    colour_filter(lin, scale, *opt.filter, info, std::min(k * info.clip, (double)P::LIN_MAX), opt.knobs, bins);
    std::vector<uint8_t>().swap(bins);
    if (dump && dump->rgb) dump->rgb("filter", lin);
  }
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
  // (a frame one pixel wide or high is all middle)
  for (int x = 0; x < W && FW > 1; x++) {
    float t = 2.0f * (float)(x + opt.crop_x) / (float)(FW - 1) - 1.0f;
    vx[x] = P::VIGNETTE * (t * t);
  }
  for (int y = 0; y < H && FH > 1; y++) {
    float t = 2.0f * (float)(y + opt.crop_y) / (float)(FH - 1) - 1.0f;
    vy[y] = P::VIGNETTE * (t * t);
  }

  check(progress, 0.50, "grain");
  NpRng rng(opt.has_seed ? opt.seed : frame_seed(path));
  std::vector<std::vector<uint16_t>> grains;
  // the fingerprint's tone map, kept for its strength per tone (grain_tone_gain) in the print loop
  std::vector<uint8_t> fptone;
  std::vector<float> fpgain;
  // the grain of the film's layers is made row by row on the print, below
  std::unique_ptr<LayerGrain> layers;
  if (film.grain > 0 && opt.grain)
    layers.reset(new LayerGrain(*opt.grain, std::max(FW, FH) / P::FRAME_MM, film.table_size, film.table_amount, rng.integers_2_32()));
  if (film.grain > 0 && !layers && !film.has_fp) grains = grain_fields(film, H, W, rng, opt.knobs, opt.frame_w);
  if (film.grain > 0 && !layers && film.has_fp) {   // the fingerprint: the tone of every pixel first (the table's grey axis)
    std::vector<float> gy(P::GRID);
    for (int i = 0; i < P::GRID; i++) {
      float q[3] = {(float)i, (float)i, (float)i}, o[3];
      lut_apply1(lut.v.data(), q, o);
      gy[i] = dot3(o, P::MID_W);
    }
    std::vector<uint8_t>& tone = fptone;
    tone.resize((size_t)W * H);
    parallel_for(H, [&](int y0, int y1) {
      for (int y = y0; y < y1; y++) {
        const float* src = lin.row(y);
        const float fy = 1.0f - vy[y];
        for (int x = 0; x < W; x++) {
          const size_t i = (size_t)y * W + x;
          const float f = fy - vx[x];
          float q = 0;
          for (int c = 0; c < 3; c++) {
            float light = src[x * 3 + c] * f;
            if (halo) light += glow.d[i] * tint[c];
            q += std::min(std::max(cineon_pos(light), 0.0f), (float)(P::GRID - 1)) * P::MID_W[c];
          }
          q = std::min(std::max(q / (P::MID_W[0] + P::MID_W[1] + P::MID_W[2]), 0.0f), (float)(P::GRID - 1));
          const int qi = std::min((int)q, P::GRID - 2);
          tone[i] = (uint8_t)std::min(std::max((int)(gy[qi] + (q - qi) * (gy[qi + 1] - gy[qi]) + 0.5f), 0), 255);
        }
      }
    });
    grains = fp_fields(film, H, W, rng, std::max(FW, FH), tone);
    fpgain.resize(256);   // the strength per tone: straight lines between the tones 32/96/160/224, flat beyond
    static const double TA[4] = {32, 96, 160, 224};
    for (int t = 0; t < 256; t++) {
      const double* v = film.fp.tone_gain;
      double g = v[3];
      if (t <= TA[0]) g = v[0];
      else
        for (int i = 1; i < 4; i++)
          if (t <= TA[i]) {
            const double u = (t - TA[i - 1]) / (TA[i] - TA[i - 1]);
            g = v[i - 1] + u * (v[i] - v[i - 1]);
            break;
          }
      fpgain[t] = (float)g;
    }
    const auto &ct = film.fp.curve_tone, &cg = film.fp.curve_gain;   // or as measured, tone by tone
    if (!ct.empty())
      for (int t = 0, i = 0; t < 256; t++) {
        while (i + 1 < (int)ct.size() && t > ct[i + 1]) i++;
        double g = t <= ct.front() ? cg.front() : cg.back();
        if (t > ct.front() && t < ct.back()) g = cg[i] + (t - ct[i]) / (ct[i + 1] - ct[i]) * (cg[i + 1] - cg[i]);
        fpgain[t] = (float)g;
      }
  }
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
  const PaperTones* paper = opt.paper;
  parallel_for(H, [&](int y0, int y1) {
    std::unique_ptr<LayerGrain::Rows> rows;
    std::vector<float> bare;                                     // a row of the print before the grain of the layers
    if (layers) rows.reset(new LayerGrain::Rows(*layers, opt.crop_x, W)), bare.resize((size_t)W * 3);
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
        double gv[3];   // the grain here; a fingerprint's times its strength at the pixel's tone
        if (!grains.empty()) {
          if (fpgain.empty())
            for (int c = 0; c < 3; c++) gv[c] = (double)f16_to_f32(grains[c][i]);
          else
            for (int c = 0; c < 3; c++) gv[c] = fpgain[fptone[i]] * (double)f16_to_f32(grains[c][i]);
          for (int c = 0; c < 3; c++) pos[c] = (float)((double)pos[c] + gv[c] * gs_pre);
        }
        if (opt.dust) {
          float dd = (float)((double)specks[i] * dust_depth);
          for (int c = 0; c < 3; c++) pos[c] += dd;
        }
        for (int c = 0; c < 3; c++) pos[c] = std::min(std::max(pos[c], 0.0f), pmax);
        float rgb[3];
        lut_apply1(L, pos, rgb);
        if (layers) {
          for (int c = 0; c < 3; c++) bare[(size_t)x * 3 + c] = rgb[c];
          continue;
        }
        double post[3] = {gs_post, gs_post, gs_post};
        if (paper)                                               // step 9: another paper, and its slope for the grain still to come
          for (int c = 0; c < 3; c++) {
            post[c] *= paper->slope_at(c, rgb[c]);
            rgb[c] = paper->at(c, rgb[c]);
          }
        if (gs_post > 0 && !grains.empty())
          for (int c = 0; c < 3; c++) rgb[c] = (float)((double)rgb[c] + gv[c] * post[c]);
        for (int c = 0; c < 3; c++) {
          float v = std::floor(rgb[c] + 0.5f);
          o[x * 3 + c] = (uint8_t)std::min(std::max(v, 0.0f), 255.0f);
        }
      }
      if (!layers) continue;
      rows->add(y + opt.crop_y, bare.data());                    // on the negative, so before another paper
      for (int x = 0; x < W * 3; x++) {
        const float t = paper ? paper->at(x % 3, bare[x]) : bare[x];
        o[x] = (uint8_t)std::min(std::max(std::floor(t + 0.5f), 0.0f), 255.0f);
      }
    }
  });
  if (dump && dump->rgb8) dump->rgb8("print", out);
  check(progress, 0.95, "extras");
  if (!opt.when.empty()) add_date(out, opt.when, info.orientation, opt, film.mono ? 0 : (float)opt.date_colour, film.slide && opt.dust ? specks.data() : nullptr);
  if (opt.border) {
    NpRng brng(rng.integers_2_32());
    out = add_border(out, scale, brng, opt.paper);
  }
  return out;
}

}  // namespace mf
