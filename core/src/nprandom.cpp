// SPDX-License-Identifier: GPL-3.0-or-later AND BSD-3-Clause
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Portions ported from NumPy 2.2.4: Copyright (c) 2005-2024, NumPy Developers,
// BSD-3-Clause (core/third_party/NUMPY_LICENSE.txt); PCG64 by Melissa O'Neill, MIT.
#include "nprandom.h"

#include <cmath>
#include <vector>

#include "ziggurat_constants.h"

namespace mf {

// ------------------------------------------------------------------ SeedSequence

static const uint32_t INIT_A = 0x43b0d7e5, MULT_A = 0x931e8875, INIT_B = 0x8b51f9dd,
                      MULT_B = 0x58f38ded, MIX_MULT_L = 0xca01f9dd, MIX_MULT_R = 0x4973f715;
static const int XSHIFT = 16;

static uint32_t hashmix(uint32_t value, uint32_t* hash_const) {
  value ^= *hash_const;
  *hash_const *= MULT_A;
  value *= *hash_const;
  value ^= value >> XSHIFT;
  return value;
}

static uint32_t mix(uint32_t x, uint32_t y) {
  uint32_t r = (MIX_MULT_L * x - MIX_MULT_R * y);
  r ^= r >> XSHIFT;
  return r;
}

// SeedSequence(seed).generate_state(4, np.uint64)
static void seed_state(uint64_t seed, uint64_t out[4]) {
  std::vector<uint32_t> entropy;
  if (seed == 0) entropy.push_back(0);
  while (seed > 0) {
    entropy.push_back((uint32_t)(seed & 0xffffffffu));
    seed >>= 32;
  }
  const size_t pool_size = 4;
  uint32_t pool[pool_size];
  uint32_t hc = INIT_A;
  for (size_t i = 0; i < pool_size; i++)
    pool[i] = i < entropy.size() ? hashmix(entropy[i], &hc) : hashmix(0, &hc);
  for (size_t s = 0; s < pool_size; s++)
    for (size_t d = 0; d < pool_size; d++)
      if (s != d) pool[d] = mix(pool[d], hashmix(pool[s], &hc));
  for (size_t s = pool_size; s < entropy.size(); s++)
    for (size_t d = 0; d < pool_size; d++) pool[d] = mix(pool[d], hashmix(entropy[s], &hc));
  uint32_t words[8];
  uint32_t hb = INIT_B;
  for (int i = 0; i < 8; i++) {
    uint32_t v = pool[i % pool_size];
    v ^= hb;
    hb *= MULT_B;
    v *= hb;
    v ^= v >> XSHIFT;
    words[i] = v;
  }
  for (int i = 0; i < 4; i++) out[i] = (uint64_t)words[2 * i] | ((uint64_t)words[2 * i + 1] << 32);
}

// ------------------------------------------------------------------ PCG64 (XSL-RR 128/64)

static const unsigned __int128 PCG_MULT =
    ((unsigned __int128)2549297995355413924ULL << 64) | 4865540595714422341ULL;

NpRng::NpRng(uint64_t seed) {
  uint64_t v[4];
  seed_state(seed, v);
  unsigned __int128 s = ((unsigned __int128)v[0] << 64) | v[1];
  unsigned __int128 i = ((unsigned __int128)v[2] << 64) | v[3];
  state_ = 0;
  inc_ = (i << 1u) | 1u;
  state_ = state_ * PCG_MULT + inc_;
  state_ += s;
  state_ = state_ * PCG_MULT + inc_;
}

uint64_t NpRng::next_uint64() {
  state_ = state_ * PCG_MULT + inc_;
  uint64_t hi = (uint64_t)(state_ >> 64), lo = (uint64_t)state_;
  unsigned rot = (unsigned)(state_ >> 122u);
  uint64_t x = hi ^ lo;
  return (x >> rot) | (x << ((-rot) & 63));
}

uint32_t NpRng::next_uint32() {
  if (has_uint32_) {
    has_uint32_ = false;
    return uinteger_;
  }
  uint64_t n = next_uint64();
  has_uint32_ = true;
  uinteger_ = (uint32_t)(n >> 32);
  return (uint32_t)(n & 0xffffffffu);
}

double NpRng::next_double() { return (next_uint64() >> 11) * (1.0 / 9007199254740992.0); }
float NpRng::next_float() { return (next_uint32() >> 8) * (1.0f / 16777216.0f); }

// ------------------------------------------------------------------ distributions.c

float NpRng::standard_normal_f() {
  using namespace zig;
  for (;;) {
    uint32_t r = next_uint32();
    int idx = r & 0xff;
    int sign = (r >> 8) & 0x1;
    uint32_t rabs = (r >> 9) & 0x0007fffff;
    float x = rabs * wi_float[idx];
    if (sign & 0x1) x = -x;
    if (rabs < ki_float[idx]) return x;
    if (idx == 0) {
      for (;;) {
        float xx = -ziggurat_nor_inv_r_f * log1pf(-next_float());
        float yy = -log1pf(-next_float());
        if (yy + yy > xx * xx)
          return ((rabs >> 8) & 0x1) ? -(ziggurat_nor_r_f + xx) : ziggurat_nor_r_f + xx;
      }
    } else {
      if (((fi_float[idx - 1] - fi_float[idx]) * next_float() + fi_float[idx]) <
          std::exp(-0.5 * x * x))
        return x;
    }
  }
}

double NpRng::standard_normal() {
  using namespace zig;
  for (;;) {
    uint64_t r = next_uint64();
    int idx = r & 0xff;
    r >>= 8;
    int sign = r & 0x1;
    uint64_t rabs = (r >> 1) & 0x000fffffffffffffULL;
    double x = rabs * wi_double[idx];
    if (sign & 0x1) x = -x;
    if (rabs < ki_double[idx]) return x;
    if (idx == 0) {
      for (;;) {
        double xx = -ziggurat_nor_inv_r * std::log1p(-next_double());
        double yy = -std::log1p(-next_double());
        if (yy + yy > xx * xx)
          return ((rabs >> 8) & 0x1) ? -(ziggurat_nor_r + xx) : ziggurat_nor_r + xx;
      }
    } else {
      if (((fi_double[idx - 1] - fi_double[idx]) * next_double() + fi_double[idx]) <
          std::exp(-0.5 * x * x))
        return x;
    }
  }
}

double NpRng::lognormal(double mean, double sigma) { return std::exp(normal(mean, sigma)); }

static double random_loggam(double x) {
  static const double a[10] = {8.333333333333333e-02, -2.777777777777778e-03,
                               7.936507936507937e-04, -5.952380952380952e-04,
                               8.417508417508418e-04, -1.917526917526918e-03,
                               6.410256410256410e-03, -2.955065359477124e-02,
                               1.796443723688307e-01, -1.39243221690590e+00};
  if ((x == 1.0) || (x == 2.0)) return 0.0;
  int64_t n = x < 7.0 ? (int64_t)(7 - x) : 0;
  double x0 = x + n;
  double x2 = (1.0 / x0) * (1.0 / x0);
  double lg2pi = 1.8378770664093453e+00;
  double gl0 = a[9];
  for (int k = 8; k >= 0; k--) {
    gl0 *= x2;
    gl0 += a[k];
  }
  double gl = gl0 / x0 + 0.5 * lg2pi + (x0 - 0.5) * std::log(x0) - x0;
  if (x < 7.0)
    for (int64_t k = 1; k <= n; k++) {
      gl -= std::log(x0 - 1.0);
      x0 -= 1.0;
    }
  return gl;
}

int64_t NpRng::poisson(double lam) {
  if (lam >= 10) {
    double slam = std::sqrt(lam), loglam = std::log(lam);
    double b = 0.931 + 2.53 * slam;
    double a = -0.059 + 0.02483 * b;
    double invalpha = 1.1239 + 1.1328 / (b - 3.4);
    double vr = 0.9277 - 3.6224 / (b - 2);
    for (;;) {
      double U = next_double() - 0.5;
      double V = next_double();
      double us = 0.5 - std::fabs(U);
      int64_t k = (int64_t)std::floor((2 * a / us + b) * U + lam + 0.43);
      if ((us >= 0.07) && (V <= vr)) return k;
      if ((k < 0) || ((us < 0.013) && (V > us))) continue;
      if ((std::log(V) + std::log(invalpha) - std::log(a / (us * us) + b)) <=
          (-lam + k * loglam - random_loggam(k + 1)))
        return k;
    }
  } else if (lam == 0) {
    return 0;
  }
  double enlam = std::exp(-lam), prod = 1.0;
  int64_t X = 0;
  for (;;) {
    prod *= next_double();
    if (prod > enlam) X += 1;
    else return X;
  }
}

uint64_t NpRng::integers_2_32() { return (uint64_t)next_uint32(); }

}  // namespace mf
