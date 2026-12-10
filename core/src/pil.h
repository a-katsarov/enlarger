// SPDX-License-Identifier: GPL-3.0-or-later AND MIT-CMU
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Portions ported from Pillow 11.1.0: Copyright (c) 1997-2011 Secret Labs AB,
// Copyright (c) 1995-2011 Fredrik Lundh and contributors, Copyright (c) 2010 Jeffrey A. Clark
// and contributors; MIT-CMU (core/third_party/PILLOW_LICENSE.txt).
//
// The few Pillow 11.1 operations the darkroom relies on, ported so their results are the
// same: Image.resize of a float ("F") image (BOX, BILINEAR, BICUBIC), Image.reduce(2) of
// an RGB image, ImageFilter.GaussianBlur and ImageDraw ellipse/line on an "L" image.
#pragma once

#include "common.h"

namespace mf {
namespace pil {

enum Filter { BOX, BILINEAR, BICUBIC };

// Image.fromarray(a, "F").resize((w, h), filter)
Plane resize(const Plane& in, int w, int h, Filter f);
// the same on channel c of an interleaved H x W x 3 image (img[..., c])
Plane resize_channel(const RGBf& in, int c, int w, int h, Filter f);

// Image.reduce(2) of an RGB image
RGB8 reduce2(const RGB8& in);

// An 8-bit single channel image ("L")
struct L8 {
  int w = 0, h = 0;
  std::vector<uint8_t> d;
  L8(int w_, int h_) : w(w_), h(h_), d((size_t)w_ * h_, 0) {}
};

// ImageDraw.Draw(m).ellipse([x0, y0, x1, y1], fill=ink)
void draw_ellipse(L8& im, double x0, double y0, double x1, double y1, int ink);
// ImageDraw.Draw(m).line(pts, fill=ink, width=width)
void draw_line(L8& im, const std::vector<std::pair<double, double>>& pts, int ink, int width);
// m.filter(ImageFilter.GaussianBlur(radius))
void gaussian_blur(L8& im, float radius);

}  // namespace pil
}  // namespace mf
