// SPDX-License-Identifier: GPL-3.0-or-later AND BSD-3-Clause
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// The pairwise sum is ported from NumPy 2.2.4: Copyright (c) 2005-2024, NumPy Developers,
// BSD-3-Clause (core/third_party/NUMPY_LICENSE.txt).
#include "common.h"

namespace mf {

static std::atomic<int> g_threads{0};

int num_threads() {
  int n = g_threads.load();
  if (n > 0) return n;
  unsigned hc = std::thread::hardware_concurrency();
  return hc ? (int)std::min(hc, 8u) : 4;
}

void set_num_threads(int n) { g_threads.store(n); }

void parallel_for(int n, const std::function<void(int, int)>& fn, int min_chunk) {
  if (n <= 0) return;
  int t = std::min(num_threads(), std::max(1, n / std::max(1, min_chunk)));
  if (t <= 1) {
    fn(0, n);
    return;
  }
  std::vector<std::thread> th;
  th.reserve(t - 1);
  int per = (n + t - 1) / t;
  for (int i = 1; i < t; i++) {
    int b = i * per, e = std::min(n, b + per);
    if (b >= e) break;
    th.emplace_back([&fn, b, e] { fn(b, e); });
  }
  fn(0, std::min(n, per));
  for (auto& x : th) x.join();
}

// numpy/_core/src/umath/loops_utils.h.src pairwise_sum, float flavour
static float pairwise(const float* a, size_t n) {
  if (n < 8) {
    float res = 0.f;
    for (size_t i = 0; i < n; i++) res += a[i];
    return res;
  } else if (n <= 128) {
    float r[8];
    for (int j = 0; j < 8; j++) r[j] = a[j];
    size_t i;
    for (i = 8; i < n - (n % 8); i += 8)
      for (int j = 0; j < 8; j++) r[j] += a[i + j];
    float res = ((r[0] + r[1]) + (r[2] + r[3])) + ((r[4] + r[5]) + (r[6] + r[7]));
    for (; i < n; i++) res += a[i];
    return res;
  } else {
    size_t n2 = n / 2;
    n2 -= n2 % 8;
    return pairwise(a, n2) + pairwise(a + n2, n - n2);
  }
}

float np_sum_f32(const float* a, size_t n) {
  float s = 0.f;
  for (size_t i = 0; i < n; i += 8192) s += pairwise(a + i, std::min<size_t>(8192, n - i));
  return s;
}

float np_mean_f32(const float* a, size_t n) { return np_sum_f32(a, n) / (float)n; }

float np_std_f32(const float* a, size_t n) {
  float mean = np_sum_f32(a, n) / (float)n;
  // x = (a - mean)**2 summed the same way, in blocks so no full copy is needed: block
  // boundaries are the same 8192 elements numpy uses
  float s = 0.f;
  float buf[8192];
  for (size_t i = 0; i < n; i += 8192) {
    size_t m = std::min<size_t>(8192, n - i);
    for (size_t j = 0; j < m; j++) {
      float x = a[i + j] - mean;
      buf[j] = x * x;
    }
    s += pairwise(buf, m);
  }
  return std::sqrt(s / (float)n);
}

uint16_t f32_to_f16(float f) {
  uint32_t x;
  std::memcpy(&x, &f, 4);
  uint32_t sign = (x >> 16) & 0x8000;
  uint32_t ax = x & 0x7fffffff;
  if (ax >= 0x7f800000) return (uint16_t)(sign | 0x7c00 | (ax > 0x7f800000 ? 0x200 : 0));
  if (ax >= 0x477ff000) return (uint16_t)(sign | 0x7c00);  // overflow -> inf
  if (ax < 0x38800000) {                                   // subnormal half or zero
    if (ax < 0x33000000) return (uint16_t)sign;
    uint32_t e = ax >> 23;
    uint32_t m = (ax & 0x7fffff) | 0x800000;
    // value = m * 2^(e-150); the half's subnormal unit is 2^-24, so h = m * 2^(e-126)
    uint32_t sh = 126 - e;
    uint32_t h = m >> sh;
    uint32_t rem = m & ((1u << sh) - 1);
    uint32_t half = 1u << (sh - 1);
    if (rem > half || (rem == half && (h & 1))) h++;
    return (uint16_t)(sign | h);
  }
  uint32_t h = ((ax - 0x38000000) >> 13);
  uint32_t rem = ax & 0x1fff;
  if (rem > 0x1000 || (rem == 0x1000 && (h & 1))) h++;
  return (uint16_t)(sign | h);
}

float f16_to_f32(uint16_t h) {
  uint32_t sign = (uint32_t)(h & 0x8000) << 16;
  uint32_t e = (h >> 10) & 0x1f, m = h & 0x3ff;
  uint32_t x;
  if (e == 0) {
    if (m == 0) {
      x = sign;
    } else {
      e = 127 - 15 + 1;
      while (!(m & 0x400)) { m <<= 1; e--; }
      m &= 0x3ff;
      x = sign | (e << 23) | (m << 13);
    }
  } else if (e == 31) {
    x = sign | 0x7f800000 | (m << 13);
  } else {
    x = sign | ((e + 127 - 15) << 23) | (m << 13);
  }
  float f;
  std::memcpy(&f, &x, 4);
  return f;
}

bool inv3(const double m[3][3], double r[3][3]) {
  double d = m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
             m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
  if (!(std::fabs(d) > 1e-12)) return false;
  r[0][0] = (m[1][1] * m[2][2] - m[1][2] * m[2][1]) / d;
  r[0][1] = (m[0][2] * m[2][1] - m[0][1] * m[2][2]) / d;
  r[0][2] = (m[0][1] * m[1][2] - m[0][2] * m[1][1]) / d;
  r[1][0] = (m[1][2] * m[2][0] - m[1][0] * m[2][2]) / d;
  r[1][1] = (m[0][0] * m[2][2] - m[0][2] * m[2][0]) / d;
  r[1][2] = (m[0][2] * m[1][0] - m[0][0] * m[1][2]) / d;
  r[2][0] = (m[1][0] * m[2][1] - m[1][1] * m[2][0]) / d;
  r[2][1] = (m[0][1] * m[2][0] - m[0][0] * m[2][1]) / d;
  r[2][2] = (m[0][0] * m[1][1] - m[0][1] * m[1][0]) / d;
  return true;
}

}  // namespace mf
