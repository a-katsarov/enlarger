// SPDX-License-Identifier: GPL-3.0-or-later AND MIT-CMU
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Portions ported from Pillow 11.1.0: Copyright (c) 1997-2011 Secret Labs AB,
// Copyright (c) 1995-2011 Fredrik Lundh and contributors, Copyright (c) 2010 Jeffrey A. Clark
// and contributors; MIT-CMU (core/third_party/PILLOW_LICENSE.txt).
//
// Ported from Pillow 11.1.0 src/libImaging/{Resample,Reduce,BoxBlur,Draw}.c (HPND licence,
// see core/third_party/PILLOW_LICENSE.txt). Only the paths the darkroom uses.
#include "pil.h"

#include <cstdlib>

namespace mf {
namespace pil {

// ------------------------------------------------------------------ Resample.c

static double box_filter(double x) { return (x > -0.5 && x <= 0.5) ? 1.0 : 0.0; }
static double bilinear_filter(double x) {
  if (x < 0.0) x = -x;
  return x < 1.0 ? 1.0 - x : 0.0;
}
static double bicubic_filter(double x) {
  const double a = -0.5;
  if (x < 0.0) x = -x;
  if (x < 1.0) return ((a + 2.0) * x - (a + 3.0)) * x * x + 1;
  if (x < 2.0) return (((x - 5) * x + 8) * x - 4) * a;
  return 0.0;
}

struct Coeffs {
  int ksize = 0;
  std::vector<int> bounds;  // xmin, xmax(count) per output
  std::vector<double> kk;
};

static Coeffs precompute_coeffs(int inSize, float in0, float in1, int outSize, Filter f) {
  double (*filter)(double) = f == BOX ? box_filter : f == BILINEAR ? bilinear_filter : bicubic_filter;
  double fsupport = f == BOX ? 0.5 : f == BILINEAR ? 1.0 : 2.0;
  double scale, filterscale;
  filterscale = scale = (double)(in1 - in0) / outSize;
  if (filterscale < 1.0) filterscale = 1.0;
  double support = fsupport * filterscale;
  Coeffs c;
  c.ksize = (int)std::ceil(support) * 2 + 1;
  c.kk.assign((size_t)outSize * c.ksize, 0.0);
  c.bounds.assign((size_t)outSize * 2, 0);
  for (int xx = 0; xx < outSize; xx++) {
    double center = in0 + (xx + 0.5) * scale;
    double ww = 0.0;
    double ss = 1.0 / filterscale;
    int xmin = (int)(center - support + 0.5);
    if (xmin < 0) xmin = 0;
    int xmax = (int)(center + support + 0.5);
    if (xmax > inSize) xmax = inSize;
    xmax -= xmin;
    double* k = &c.kk[(size_t)xx * c.ksize];
    for (int x = 0; x < xmax; x++) {
      double w = filter((x + xmin - center + 0.5) * ss);
      k[x] = w;
      ww += w;
    }
    for (int x = 0; x < xmax; x++)
      if (ww != 0.0) k[x] /= ww;
    c.bounds[xx * 2 + 0] = xmin;
    c.bounds[xx * 2 + 1] = xmax;
  }
  return c;
}

// src: pixel (x, y) at src[(y * src_w + x) * stride]
static Plane resample(const float* src, int in_w, int in_h, int stride, int w, int h, Filter f) {
  bool need_h = w != in_w, need_v = h != in_h;
  if (!need_h && !need_v) {
    Plane out(w, h);
    for (size_t i = 0; i < out.size(); i++) out.d[i] = src[i * stride];
    return out;
  }
  Coeffs ch = precompute_coeffs(in_w, 0.f, (float)in_w, w, f);
  Coeffs cv = precompute_coeffs(in_h, 0.f, (float)in_h, h, f);
  int yfirst = cv.bounds[0];
  int ylast = cv.bounds[h * 2 - 2] + cv.bounds[h * 2 - 1];

  Plane tmp;
  const float* vsrc = src;
  int vstride = stride, vw = in_w;
  if (need_h) {
    for (int i = 0; i < h; i++) cv.bounds[i * 2] -= yfirst;
    tmp = Plane(w, ylast - yfirst);
    parallel_for(tmp.h, [&](int y0, int y1) {
      for (int yy = y0; yy < y1; yy++) {
        const float* line = src + (size_t)(yy + yfirst) * in_w * stride;
        float* o = tmp.row(yy);
        for (int xx = 0; xx < w; xx++) {
          int xmin = ch.bounds[xx * 2], xmax = ch.bounds[xx * 2 + 1];
          const double* k = &ch.kk[(size_t)xx * ch.ksize];
          double ss = 0.0;
          for (int x = 0; x < xmax; x++) ss += line[(size_t)(x + xmin) * stride] * k[x];
          o[xx] = (float)ss;
        }
      }
    }, 8);
    vsrc = tmp.d.data();
    vstride = 1;
    vw = w;
  }
  if (!need_v) return tmp;
  Plane out(vw, h);
  parallel_for(h, [&](int y0, int y1) {
    for (int yy = y0; yy < y1; yy++) {
      int ymin = cv.bounds[yy * 2], ymax = cv.bounds[yy * 2 + 1];
      const double* k = &cv.kk[(size_t)yy * cv.ksize];
      float* o = out.row(yy);
      for (int xx = 0; xx < vw; xx++) {
        double ss = 0.0;
        for (int y = 0; y < ymax; y++) ss += vsrc[((size_t)(y + ymin) * vw + xx) * vstride] * k[y];
        o[xx] = (float)ss;
      }
    }
  }, 8);
  return out;
}

Plane resize(const Plane& in, int w, int h, Filter f) {
  return resample(in.d.data(), in.w, in.h, 1, w, h, f);
}

Plane resize_channel(const RGBf& in, int c, int w, int h, Filter f) {
  return resample(in.d.data() + c, in.w, in.h, 3, w, h, f);
}

// ------------------------------------------------------------------ Reduce.c (2 x 2, RGB)

static uint32_t division_UINT32(int divider, int result_bits) {
  uint32_t max_dividend = (1u << result_bits) * divider;
  float max_int = (1 << 30) * 4.0f;
  return (uint32_t)(max_int / max_dividend);
}

RGB8 reduce2(const RGB8& in) {
  int bw = in.w, bh = in.h;
  RGB8 out((bw + 1) / 2, (bh + 1) / 2);
  parallel_for(bh / 2, [&](int y0, int y1) {
    for (int y = y0; y < y1; y++) {
      const uint8_t* l0 = in.row(2 * y);
      const uint8_t* l1 = in.row(2 * y + 1);
      uint8_t* o = out.row(y);
      for (int x = 0; x < bw / 2; x++)
        for (int c = 0; c < 3; c++) {
          uint32_t ss = l0[6 * x + c] + l0[6 * x + 3 + c] + l1[6 * x + c] + l1[6 * x + 3 + c];
          o[3 * x + c] = (uint8_t)((ss + 2) >> 2);
        }
    }
  });
  // ImagingReduceCorners: the last column / row of an odd size
  const int xs = 2, ys = 2;
  if (bw % xs) {
    int scale = (bw % xs) * ys;
    uint32_t mul = division_UINT32(scale, 8), amend = scale / 2;
    int x = bw / xs;
    for (int y = 0; y < bh / ys; y++)
      for (int c = 0; c < 3; c++) {
        uint32_t ss = amend;
        for (int yy = y * ys; yy < y * ys + ys; yy++)
          for (int xx = x * xs; xx < bw; xx++) ss += in.row(yy)[3 * xx + c];
        out.row(y)[3 * x + c] = (uint8_t)((ss * mul) >> 24);
      }
  }
  if (bh % ys) {
    int scale = xs * (bh % ys);
    uint32_t mul = division_UINT32(scale, 8), amend = scale / 2;
    int y = bh / ys;
    for (int x = 0; x < bw / xs; x++)
      for (int c = 0; c < 3; c++) {
        uint32_t ss = amend;
        for (int yy = y * ys; yy < bh; yy++)
          for (int xx = x * xs; xx < x * xs + xs; xx++) ss += in.row(yy)[3 * xx + c];
        out.row(y)[3 * x + c] = (uint8_t)((ss * mul) >> 24);
      }
  }
  if (bw % xs && bh % ys) {
    int scale = (bw % xs) * (bh % ys);
    uint32_t mul = division_UINT32(scale, 8), amend = scale / 2;
    int x = bw / xs, y = bh / ys;
    for (int c = 0; c < 3; c++) {
      uint32_t ss = amend;
      for (int yy = y * ys; yy < bh; yy++)
        for (int xx = x * xs; xx < bw; xx++) ss += in.row(yy)[3 * xx + c];
      out.row(y)[3 * x + c] = (uint8_t)((ss * mul) >> 24);
    }
  }
  return out;
}

// ------------------------------------------------------------------ BoxBlur.c (8 bit)

static void line_box_blur8(uint8_t* out, const uint8_t* in, int lastx, int radius, int edgeA,
                           int edgeB, uint32_t ww, uint32_t fw) {
  uint32_t acc, bulk;
#define MOVE_ACC(sub, add) acc += in[add] - in[sub];
#define ADD_FAR(left, right) bulk = (acc * ww) + (in[left] + in[right]) * fw;
#define SAVE(x) out[x] = (uint8_t)((bulk + (1 << 23)) >> 24)
  acc = in[0] * (radius + 1);
  int x;
  for (x = 0; x < edgeA - 1; x++) acc += in[x];
  acc += in[lastx] * (radius - edgeA + 1);
  if (edgeA <= edgeB) {
    for (x = 0; x < edgeA; x++) { MOVE_ACC(0, x + radius); ADD_FAR(0, x + radius + 1); SAVE(x); }
    for (x = edgeA; x < edgeB; x++) {
      MOVE_ACC(x - radius - 1, x + radius); ADD_FAR(x - radius - 1, x + radius + 1); SAVE(x);
    }
    for (x = edgeB; x <= lastx; x++) {
      MOVE_ACC(x - radius - 1, lastx); ADD_FAR(x - radius - 1, lastx); SAVE(x);
    }
  } else {
    for (x = 0; x < edgeB; x++) { MOVE_ACC(0, x + radius); ADD_FAR(0, x + radius + 1); SAVE(x); }
    for (x = edgeB; x < edgeA; x++) { MOVE_ACC(0, lastx); ADD_FAR(0, lastx); SAVE(x); }
    for (x = edgeA; x <= lastx; x++) {
      MOVE_ACC(x - radius - 1, lastx); ADD_FAR(x - radius - 1, lastx); SAVE(x);
    }
  }
#undef MOVE_ACC
#undef ADD_FAR
#undef SAVE
}

// in place, each row of a w x h image
static void horizontal_box_blur(std::vector<uint8_t>& d, int w, int h, float floatRadius) {
  int radius = (int)floatRadius;
  uint32_t ww = (uint32_t)((1 << 24) / (floatRadius * 2 + 1));
  uint32_t fw = ((1 << 24) - (radius * 2 + 1) * ww) / 2;
  int edgeA = std::min(radius + 1, w);
  int edgeB = std::max(w - radius - 1, 0);
  parallel_for(h, [&](int y0, int y1) {
    std::vector<uint8_t> line(w);
    for (int y = y0; y < y1; y++) {
      uint8_t* row = d.data() + (size_t)y * w;
      line_box_blur8(line.data(), row, w - 1, radius, edgeA, edgeB, ww, fw);
      std::memcpy(row, line.data(), w);
    }
  }, 16);
}

static float gaussian_blur_radius(float radius, int passes) {
  float sigma2, L, l, a;
  sigma2 = radius * radius / passes;
  L = (float)std::sqrt(12.0 * sigma2 + 1.0);
  l = (float)std::floor((L - 1.0) / 2.0);
  a = (2 * l + 1) * (l * (l + 1) - 3 * sigma2);
  a /= 6 * (sigma2 - (l + 1) * (l + 1));
  return l + a;
}

void gaussian_blur(L8& im, float radius) {
  if (radius == 0) return;
  const int passes = 3;
  float r = gaussian_blur_radius(radius, passes);
  if (im.w == 0 || im.h == 0) return;
  if (r != 0)
    for (int i = 0; i < passes; i++) horizontal_box_blur(im.d, im.w, im.h, r);
  if (r != 0) {
    std::vector<uint8_t> t((size_t)im.w * im.h);
    for (int y = 0; y < im.h; y++)
      for (int x = 0; x < im.w; x++) t[(size_t)x * im.h + y] = im.d[(size_t)y * im.w + x];
    for (int i = 0; i < passes; i++) horizontal_box_blur(t, im.h, im.w, r);
    for (int y = 0; y < im.h; y++)
      for (int x = 0; x < im.w; x++) im.d[(size_t)y * im.w + x] = t[(size_t)x * im.h + y];
  }
}

// ------------------------------------------------------------------ Draw.c ("L", ink a byte)

#define ROUND_UP(f) ((int)((f) >= 0.0 ? std::floor((f) + 0.5F) : -std::floor(std::fabs(f) + 0.5F)))
#define ROUND_DOWN(f) ((int)((f) >= 0.0 ? std::ceil((f) - 0.5F) : -std::ceil(std::fabs(f) - 0.5F)))

static inline void point8(L8& im, int x, int y, int ink) {
  if (x >= 0 && x < im.w && y >= 0 && y < im.h) im.d[(size_t)y * im.w + x] = (uint8_t)ink;
}

static inline void hline8(L8& im, int x0, int y0, int x1, int ink) {
  if (y0 >= 0 && y0 < im.h) {
    if (x0 < 0) x0 = 0;
    else if (x0 >= im.w) return;
    if (x1 < 0) return;
    else if (x1 >= im.w) x1 = im.w - 1;
    if (x0 <= x1) std::memset(im.d.data() + (size_t)y0 * im.w + x0, (uint8_t)ink, x1 - x0 + 1);
  }
}

static void line8(L8& im, int x0, int y0, int x1, int y1, int ink) {
  int i, n, e, dx, dy, xs, ys;
  dx = x1 - x0;
  if (dx < 0) dx = -dx, xs = -1; else xs = 1;
  dy = y1 - y0;
  if (dy < 0) dy = -dy, ys = -1; else ys = 1;
  n = (dx > dy) ? dx : dy;
  (void)n;
  if (dx == 0) {
    for (i = 0; i < dy; i++) { point8(im, x0, y0, ink); y0 += ys; }
  } else if (dy == 0) {
    for (i = 0; i < dx; i++) { point8(im, x0, y0, ink); x0 += xs; }
  } else if (dx > dy) {
    n = dx; dy += dy; e = dy - dx; dx += dx;
    for (i = 0; i < n; i++) {
      point8(im, x0, y0, ink);
      if (e >= 0) { y0 += ys; e -= dx; }
      e += dy; x0 += xs;
    }
  } else {
    n = dy; dx += dx; e = dx - dy; dy += dy;
    for (i = 0; i < n; i++) {
      point8(im, x0, y0, ink);
      if (e >= 0) { x0 += xs; e -= dy; }
      e += dx; y0 += ys;
    }
  }
}

struct Edge {
  int d, x0, y0, xmin, ymin, xmax, ymax;
  float dx;
};

static void add_edge(Edge* e, int x0, int y0, int x1, int y1) {
  if (x0 <= x1) e->xmin = x0, e->xmax = x1; else e->xmin = x1, e->xmax = x0;
  if (y0 <= y1) e->ymin = y0, e->ymax = y1; else e->ymin = y1, e->ymax = y0;
  if (y0 == y1) {
    e->d = 0;
    e->dx = 0.0;
  } else {
    e->dx = ((float)(x1 - x0)) / (y1 - y0);
    e->d = (y0 == e->ymin) ? 1 : -1;
  }
  e->x0 = x0;
  e->y0 = y0;
}

static int x_cmp(const void* a, const void* b) {
  float diff = *((const float*)a) - *((const float*)b);
  return diff < 0 ? -1 : diff > 0 ? 1 : 0;
}

static void polygon8(L8& im, int n, Edge* e, int ink) {
  std::vector<Edge*> edge_table(n);
  int edge_count = 0, ymin = im.h - 1, ymax = 0, i, j, k;
  float adj, adj_other;
  for (i = 0; i < n; i++) {
    if (ymin > e[i].ymin) ymin = e[i].ymin;
    if (ymax < e[i].ymax) ymax = e[i].ymax;
    if (e[i].ymin == e[i].ymax) {
      hline8(im, e[i].xmin, e[i].ymin, e[i].xmax, ink);
      continue;
    }
    edge_table[edge_count++] = e + i;
  }
  if (ymin < 0) ymin = 0;
  if (ymax > im.h) ymax = im.h;
  std::vector<float> xx(std::max(1, edge_count * 2));
  for (; ymin <= ymax; ymin++) {
    j = 0;
    for (i = 0; i < edge_count; i++) {
      Edge* cur = edge_table[i];
      if (ymin >= cur->ymin && ymin <= cur->ymax) {
        xx[j++] = (ymin - cur->y0) * cur->dx + cur->x0;
        if (ymin == cur->ymax && ymin < ymax) {
          xx[j] = xx[j - 1];
          j++;
        } else if (cur->dx != 0 && j % 2 == 1 && std::roundf(xx[j - 1]) == xx[j - 1]) {
          for (k = 0; k < i; k++) {
            Edge* other = edge_table[k];
            if ((cur->dx > 0 && other->dx <= 0) || (cur->dx < 0 && other->dx >= 0)) continue;
            if (xx[j - 1] == (ymin - other->y0) * other->dx + other->x0) {
              int offset = ymin == ymax ? -1 : 1;
              adj = (ymin + offset - cur->y0) * cur->dx + cur->x0;
              adj_other = (ymin + offset - other->y0) * other->dx + other->x0;
              if (ymin == cur->ymax) {
                xx[k] = cur->dx > 0 ? std::fmax(adj, adj_other) + 1 : std::fmin(adj, adj_other) - 1;
              } else {
                xx[k] = cur->dx > 0 ? std::fmin(adj, adj_other) : std::fmax(adj, adj_other) + 1;
              }
              break;
            }
          }
        }
      }
    }
    std::qsort(xx.data(), j, sizeof(float), x_cmp);
    for (i = 1; i < j; i += 2) hline8(im, ROUND_UP(xx[i - 1]), ymin, ROUND_DOWN(xx[i]), ink);
  }
}

static void wide_line8(L8& im, int x0, int y0, int x1, int y1, int ink, int width) {
  int dx = x1 - x0, dy = y1 - y0;
  if (dx == 0 && dy == 0) {
    point8(im, x0, y0, ink);
    return;
  }
  double big = std::hypot(dx, dy);
  double small = (width - 1) / 2.0;
  double ratio_max = ROUND_UP(small) / big;
  double ratio_min = ROUND_DOWN(small) / big;
  int dxmin = ROUND_DOWN(ratio_min * dy), dxmax = ROUND_DOWN(ratio_max * dy);
  int dymin = ROUND_DOWN(ratio_min * dx), dymax = ROUND_DOWN(ratio_max * dx);
  int v[4][2] = {{x0 - dxmin, y0 + dymax}, {x1 - dxmin, y1 + dymax},
                 {x1 + dxmax, y1 - dymin}, {x0 + dxmax, y0 - dymin}};
  Edge e[4];
  for (int i = 0; i < 4; i++) add_edge(e + i, v[i][0], v[i][1], v[(i + 1) % 4][0], v[(i + 1) % 4][1]);
  polygon8(im, 4, e, ink);
}

struct Quarter {
  int32_t a, b, cx, cy, ex, ey;
  int64_t a2, b2, a2b2;
  int8_t finished;
};

static void quarter_init(Quarter* s, int32_t a, int32_t b) {
  if (a < 0 || b < 0) {
    s->finished = 1;
  } else {
    s->a = a; s->b = b; s->cx = a; s->cy = b % 2; s->ex = a % 2; s->ey = b;
    s->a2 = (int64_t)a * a; s->b2 = (int64_t)b * b; s->a2b2 = s->a2 * s->b2;
    s->finished = 0;
  }
}

static int64_t quarter_delta(Quarter* s, int64_t x, int64_t y) {
  return std::llabs(s->a2 * y * y + s->b2 * x * x - s->a2b2);
}

static int8_t quarter_next(Quarter* s, int32_t* rx, int32_t* ry) {
  if (s->finished) return -1;
  *rx = s->cx;
  *ry = s->cy;
  if (s->cx == s->ex && s->cy == s->ey) {
    s->finished = 1;
  } else {
    int32_t nx = s->cx, ny = s->cy + 2;
    int64_t nd = quarter_delta(s, nx, ny);
    if (nx > 1) {
      int64_t d = quarter_delta(s, s->cx - 2, s->cy + 2);
      if (nd > d) { nx = s->cx - 2; ny = s->cy + 2; nd = d; }
      d = quarter_delta(s, s->cx - 2, s->cy);
      if (nd > d) { nx = s->cx - 2; ny = s->cy; }
    }
    s->cx = nx;
    s->cy = ny;
  }
  return 0;
}

struct EllipseState {
  Quarter st_o, st_i;
  int32_t py, pl, pr;
  int32_t cy[4], cl[4], cr[4];
  int8_t bufcnt, finished, leftmost;
};

static void ellipse_init(EllipseState* s, int32_t a, int32_t b, int32_t w) {
  s->bufcnt = 0;
  s->leftmost = a % 2;
  quarter_init(&s->st_o, a, b);
  if (w < 1 || quarter_next(&s->st_o, &s->pr, &s->py) == -1) {
    s->finished = 1;
  } else {
    s->finished = 0;
    quarter_init(&s->st_i, a - 2 * (w - 1), b - 2 * (w - 1));
    s->pl = s->leftmost;
  }
}

static int8_t ellipse_next(EllipseState* s, int32_t* x0, int32_t* ry, int32_t* x1) {
  if (s->bufcnt == 0) {
    if (s->finished) return -1;
    int32_t y = s->py, l = s->pl, r = s->pr, cx = 0, cy = 0;
    int8_t nr;
    while ((nr = quarter_next(&s->st_o, &cx, &cy)) != -1 && cy <= y) {
    }
    if (nr == -1) {
      s->finished = 1;
    } else {
      s->pr = cx;
      s->py = cy;
    }
    while ((nr = quarter_next(&s->st_i, &cx, &cy)) != -1 && cy <= y) l = cx;
    s->pl = nr == -1 ? s->leftmost : cx;
    if ((l > 0 || l < r) && y > 0) {
      s->cl[s->bufcnt] = l == 0 ? 2 : l; s->cy[s->bufcnt] = y; s->cr[s->bufcnt] = r; ++s->bufcnt;
    }
    if (y > 0) {
      s->cl[s->bufcnt] = -r; s->cy[s->bufcnt] = y; s->cr[s->bufcnt] = -l; ++s->bufcnt;
    }
    if (l > 0 || l < r) {
      s->cl[s->bufcnt] = l == 0 ? 2 : l; s->cy[s->bufcnt] = -y; s->cr[s->bufcnt] = r; ++s->bufcnt;
    }
    s->cl[s->bufcnt] = -r; s->cy[s->bufcnt] = -y; s->cr[s->bufcnt] = -l; ++s->bufcnt;
  }
  --s->bufcnt;
  *x0 = s->cl[s->bufcnt];
  *ry = s->cy[s->bufcnt];
  *x1 = s->cr[s->bufcnt];
  return 0;
}

void draw_ellipse(L8& im, double fx0, double fy0, double fx1, double fy1, int ink) {
  int x0 = (int)fx0, y0 = (int)fy0, x1 = (int)fx1, y1 = (int)fy1;
  int a = x1 - x0, b = y1 - y0;
  if (a < 0 || b < 0) return;
  int width = a + b;  // fill
  EllipseState st;
  ellipse_init(&st, a, b, width);
  int32_t X0, Y, X1;
  while (ellipse_next(&st, &X0, &Y, &X1) != -1)
    hline8(im, x0 + (X0 + a) / 2, y0 + (Y + b) / 2, x0 + (X1 + a) / 2, ink);
}

void draw_line(L8& im, const std::vector<std::pair<double, double>>& pts, int ink, int width) {
  size_t n = pts.size();
  if (width <= 1) {
    const std::pair<double, double>* last = nullptr;
    for (size_t i = 0; i + 1 < n; i++) {
      line8(im, (int)pts[i].first, (int)pts[i].second, (int)pts[i + 1].first,
            (int)pts[i + 1].second, ink);
      last = &pts[i + 1];
    }
    if (last) point8(im, (int)last->first, (int)last->second, ink);
  } else {
    for (size_t i = 0; i + 1 < n; i++)
      wide_line8(im, (int)pts[i].first, (int)pts[i].second, (int)pts[i + 1].first,
                 (int)pts[i + 1].second, ink, width);
  }
}

}  // namespace pil
}  // namespace mf
