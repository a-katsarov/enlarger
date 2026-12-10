// SPDX-License-Identifier: GPL-3.0-or-later AND BSD-3-Clause
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Portions ported from NumPy 2.2.4: Copyright (c) 2005-2024, NumPy Developers,
// BSD-3-Clause (core/third_party/NUMPY_LICENSE.txt); PCG64 by Melissa O'Neill, MIT.
//
// numpy.random.default_rng(seed) reproduced: SeedSequence -> PCG64 -> the Generator's
// distributions the darkroom draws from. The same seed gives the same numbers as NumPy 2.x,
// so the grain, the dust and the border's wobble are the same on every platform.
// Ported from NumPy 2.2.4 (BSD-3-Clause) and the PCG64 reference (Apache-2.0 / MIT).
#pragma once

#include <cstdint>

namespace mf {

class NpRng {
 public:
  explicit NpRng(uint64_t seed);  // np.random.default_rng(seed), seed < 2**64

  uint64_t next_uint64();
  uint32_t next_uint32();
  double next_double();
  float next_float();

  float standard_normal_f();          // standard_normal(dtype=np.float32)
  double standard_normal();           // standard_normal()
  double normal(double loc, double scale) { return loc + scale * standard_normal(); }
  double uniform(double lo, double hi) { return lo + (hi - lo) * next_double(); }
  double lognormal(double mean, double sigma);
  int64_t poisson(double lam);
  double random() { return next_double(); }
  uint64_t integers_2_32();           // integers(1 << 32)

 private:
  unsigned __int128 state_, inc_;
  bool has_uint32_ = false;
  uint32_t uinteger_ = 0;
};

}  // namespace mf
