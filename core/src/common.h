// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Small shared helpers: planes, a thread pool-less parallel_for, numpy-exact reductions.
#pragma once

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <functional>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

namespace mf {

// One channel, row-major float32 (a numpy (h, w) float32 array).
struct Plane {
  int w = 0, h = 0;
  std::vector<float> d;
  Plane() = default;
  Plane(int w_, int h_) : w(w_), h(h_), d((size_t)w_ * h_) {}
  float* row(int y) { return d.data() + (size_t)y * w; }
  const float* row(int y) const { return d.data() + (size_t)y * w; }
  float& at(int x, int y) { return d[(size_t)y * w + x]; }
  float at(int x, int y) const { return d[(size_t)y * w + x]; }
  size_t size() const { return d.size(); }
  void release() { std::vector<float>().swap(d); w = h = 0; }
};

// H x W x 3 interleaved float32 (the numpy lin array).
struct RGBf {
  int w = 0, h = 0;
  std::vector<float> d;
  RGBf() = default;
  RGBf(int w_, int h_) : w(w_), h(h_), d((size_t)w_ * h_ * 3) {}
  float* row(int y) { return d.data() + (size_t)y * w * 3; }
  const float* row(int y) const { return d.data() + (size_t)y * w * 3; }
  void release() { std::vector<float>().swap(d); w = h = 0; }
};

struct RGB8 {
  int w = 0, h = 0;
  std::vector<uint8_t> d;
  RGB8() = default;
  RGB8(int w_, int h_) : w(w_), h(h_), d((size_t)w_ * h_ * 3) {}
  uint8_t* row(int y) { return d.data() + (size_t)y * w * 3; }
  const uint8_t* row(int y) const { return d.data() + (size_t)y * w * 3; }
};

int num_threads();
void set_num_threads(int n);

// fn(begin, end) over [0, n) split into contiguous chunks, one per thread.
void parallel_for(int n, const std::function<void(int, int)>& fn, int min_chunk = 1);

// Round half to even (as Python's round()) for the sizes the darkroom rounds.
inline long pyround(double x) { return (long)std::nearbyint(x); }

// numpy's float32 sum: pairwise within blocks of 8192 (the iterator's buffer), the blocks
// added in order onto 0. Bit-exact with np.add.reduce on a contiguous float32 array.
float np_sum_f32(const float* a, size_t n);
// np.std(a) of a contiguous float32 array (ddof 0), as numpy computes it in float32.
float np_std_f32(const float* a, size_t n);
float np_mean_f32(const float* a, size_t n);

// float32 <-> IEEE half, round to nearest even (numpy's astype(np.float16)).
uint16_t f32_to_f16(float f);
float f16_to_f32(uint16_t h);

// the inverse of a 3 x 3 matrix, into r; false when it has none (r is not touched then)
bool inv3(const double m[3][3], double r[3][3]);

struct Cancelled : std::runtime_error {
  Cancelled() : std::runtime_error("cancelled") {}
};

}  // namespace mf
