// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Own LUTs (.cube) in place of a film's colour table: see lut.h.
//
// Sources of the formulas:
//   .cube         Adobe, "Cube LUT Specification", version 1.0 (2013): TITLE, LUT_1D_SIZE (2..65536),
//                 LUT_3D_SIZE (2..256), DOMAIN_MIN / DOMAIN_MAX (default 0 and 1), red fastest.
//                 Read line by line: a 256^3 file (some 400 MB of text) needs only its 201 MB of floats.
//                 LUT_1D_INPUT_RANGE / LUT_3D_INPUT_RANGE (DaVinci Resolve's) are read as the domain.
//   logc3         ARRI, "ALEXA Log C Curve - Usage in VFX" (H. Brendel, 2017-03-09), appendix:
//                 exposure-value parameters for EI 800, and ALEXA Wide Gamut RGB's primaries.
//   slog3         Sony, "Technical Summary for S-Gamut3.Cine/S-Log3 and S-Gamut3/S-Log3" (V1.00):
//                 the S-Log3 curve, S-Gamut3.Cine's and S-Gamut3's primaries.
//   cineon        Kodak Cineon 10-bit printing density, 300 code values a decade, reference white
//                 at 685, black at 95: the darkroom's own cineon_pos() (darkroom.cpp).
//   rec709        ITU-R BT.709-6 (06/2015), item 1.2: the opto-electronic transfer characteristic.
//   srgb          IEC 61966-2-1:1999, the sRGB encoding (linear below 0.0031308).
#include "lut.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <list>
#include <mutex>

#include "fileio.h"
#include "params.h"

namespace mf {

const char* const LUT_INPUT_NAMES[LUT_NINPUTS] = {"logc3", "slog3", "slog3sg3", "cineon", "rec709", "srgb", "linear"};

bool lut_input_from_name(const std::string& name, LutInput& out) {
  std::string n;
  for (char c : name) n += (char)((c >= 'A' && c <= 'Z') ? c - 'A' + 'a' : c);
  for (int i = 0; i < LUT_NINPUTS; i++)
    if (n == LUT_INPUT_NAMES[i]) {
      out = (LutInput)i;
      return true;
    }
  return false;
}

const char* lut_input_name(LutInput in) { return LUT_INPUT_NAMES[(int)in]; }

// ------------------------------------------------------------------ reading a .cube

namespace {

// a number as C's strtod reads it in the "C" locale, but never in the user's (a comma there)
bool parse_number(const char* s, size_t n, double& out) {
  size_t i = 0;
  bool neg = false;
  if (i < n && (s[i] == '+' || s[i] == '-')) neg = s[i++] == '-';
  uint64_t mant = 0;
  int exp10 = 0, digits = 0, sig = 0;
  while (i < n && s[i] >= '0' && s[i] <= '9') {
    if (sig < 19) {
      mant = mant * 10 + (uint64_t)(s[i] - '0');
      if (mant) sig++;
    } else {
      exp10++;
    }
    i++;
    digits++;
  }
  if (i < n && s[i] == '.') {
    i++;
    while (i < n && s[i] >= '0' && s[i] <= '9') {
      if (sig < 19) {
        mant = mant * 10 + (uint64_t)(s[i] - '0');
        if (mant) sig++;
        exp10--;
      }
      i++;
      digits++;
    }
  }
  if (!digits) return false;
  if (i < n && (s[i] == 'e' || s[i] == 'E')) {
    i++;
    bool eneg = false;
    if (i < n && (s[i] == '+' || s[i] == '-')) eneg = s[i++] == '-';
    int e = 0, ed = 0;
    while (i < n && s[i] >= '0' && s[i] <= '9') {
      if (e < 10000) e = e * 10 + (s[i] - '0');
      i++;
      ed++;
    }
    if (!ed) return false;
    exp10 += eneg ? -e : e;
  }
  if (i != n) return false;
  double v = (double)mant;
  if (exp10 > 0) v *= std::pow(10.0, exp10);
  else if (exp10 < 0) v /= std::pow(10.0, -exp10);
  if (!std::isfinite(v)) return false;
  out = neg ? -v : v;
  return true;
}

struct Tok {
  const char* p;
  size_t n;
};

void split(const char* a, const char* b, std::vector<Tok>& out) {
  out.clear();
  while (a < b) {
    while (a < b && (*a == ' ' || *a == '\t')) a++;
    const char* s = a;
    while (a < b && *a != ' ' && *a != '\t') a++;
    if (a > s) out.push_back({s, (size_t)(a - s)});
  }
}

bool is(const Tok& t, const char* k) { return t.n == std::strlen(k) && std::memcmp(t.p, k, t.n) == 0; }

std::string str(const Tok& t) { return std::string(t.p, t.n); }

std::string at(int line) { return "line " + std::to_string(line) + ": "; }

}  // namespace

namespace {

// the file's lines, one at a time: a whole 256^3 .cube is some 400 MB of text, never held at once
struct Lines {
  virtual ~Lines() = default;
  virtual bool next(std::string& line) = 0;
};

struct StringLines : Lines {
  const std::string& s;
  size_t pos = 0;
  explicit StringLines(const std::string& s_) : s(s_) {}
  bool next(std::string& line) override {
    if (pos >= s.size()) return false;
    size_t e = s.find('\n', pos);
    if (e == std::string::npos) e = s.size();
    line.assign(s, pos, e - pos);
    pos = e + 1;
    return true;
  }
};

struct FileLines : Lines {
  FILE* f;
  char buf[1 << 16];
  size_t n = 0, at = 0;
  bool eof = false;
  explicit FileLines(FILE* f_) : f(f_) {}
  bool next(std::string& line) override {
    line.clear();
    for (;;) {
      if (at >= n) {
        if (eof) return !line.empty();
        n = std::fread(buf, 1, sizeof buf, f);
        at = 0;
        if (n == 0) {
          eof = true;
          return !line.empty();
        }
      }
      const char* p = (const char*)std::memchr(buf + at, '\n', n - at);
      if (p) {
        line.append(buf + at, (size_t)(p - (buf + at)));
        at = (size_t)(p - buf) + 1;
        return true;
      }
      line.append(buf + at, n - at);
      at = n;
      if (line.size() > 4096) throw CubeError("number", 0, "a line longer than 4096 characters: not a .cube LUT");
    }
  }
};

// store false: everything is read and checked, but the entries are not kept (the check before
// a big .cube is loaded: its size and memory are known without taking the memory)
Cube parse(Lines& in, int max3d, bool store) {
  Cube c;
  int size1 = 0, size3 = 0, lineno = 0;
  bool data = false;
  size_t want = 0, got = 0;
  std::vector<Tok> t;
  std::string ln;
  while (in.next(ln)) {
    const char* p = ln.data();
    const char* le = p + ln.size();
    if (lineno == 0 && ln.size() >= 3 && (uint8_t)p[0] == 0xEF && (uint8_t)p[1] == 0xBB && (uint8_t)p[2] == 0xBF) p += 3;
    if (le > p && le[-1] == '\r') le--;
    lineno++;
    split(p, le, t);
    if (t.empty() || t[0].p[0] == '#') continue;
    double v[3];
    const bool numeric = t.size() == 3 && parse_number(t[0].p, t[0].n, v[0]);
    if (numeric) {
      if (!data) {
        if (size1 && size3) throw CubeError("both_sizes", lineno, at(lineno) + "both LUT_1D_SIZE and LUT_3D_SIZE: one table only");
        if (!size1 && !size3) throw CubeError("size_missing", lineno, at(lineno) + "data before LUT_1D_SIZE or LUT_3D_SIZE");
        c.is3d = size3 > 0;
        c.size = c.is3d ? size3 : size1;
        want = c.is3d ? (size_t)size3 * size3 * size3 : (size_t)size1;
        if (store) {
          try {
            c.v.resize(want * 3);
          } catch (const std::bad_alloc&) {
            throw CubeError("no_memory", 0, "not enough memory for a " + std::to_string(c.size) + "-point LUT");
          }
        }
        data = true;
      }
      if (!parse_number(t[1].p, t[1].n, v[1]) || !parse_number(t[2].p, t[2].n, v[2]))
        throw CubeError("number", lineno, at(lineno) + "not three numbers");
      if (got >= want)
        throw CubeError("data_count", lineno, at(lineno) + "more than the " + std::to_string(want) + " entries the size gives");
      if (store)
        for (int k = 0; k < 3; k++) c.v[got * 3 + k] = (float)v[k];
      got++;
      continue;
    }
    // a keyword
    const Tok& k = t[0];
    bool known = is(k, "TITLE") || is(k, "LUT_1D_SIZE") || is(k, "LUT_3D_SIZE") || is(k, "DOMAIN_MIN") ||
                 is(k, "DOMAIN_MAX") || is(k, "LUT_1D_INPUT_RANGE") || is(k, "LUT_3D_INPUT_RANGE");
    if (data) {
      if (known || (k.p[0] >= 'A' && k.p[0] <= 'Z'))
        throw CubeError("keyword_after_data", lineno, at(lineno) + str(k) + " after the table's data");
      throw CubeError("number", lineno, at(lineno) + "not three numbers");
    }
    if (!known) {
      // other programs' own keywords (e.g. Resolve's LUT_IN_VIDEO_RANGE): an upper-case word
      bool word = true;
      for (size_t i = 0; i < k.n; i++) {
        char ch = k.p[i];
        if (!((ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '_')) word = false;
      }
      if (word && k.p[0] >= 'A' && k.p[0] <= 'Z') continue;
      throw CubeError(t.size() == 3 || (k.p[0] == '-' || k.p[0] == '.' || (k.p[0] >= '0' && k.p[0] <= '9')) ? "number" : "unknown_keyword",
                      lineno, at(lineno) + "cannot read \"" + str(k) + "\"");
    }
    if (is(k, "TITLE")) {
      const char* q1 = (const char*)std::memchr(k.p, '"', (size_t)(le - k.p));
      const char* q2 = q1 ? (const char*)std::memchr(q1 + 1, '"', (size_t)(le - q1 - 1)) : nullptr;
      c.title = q1 && q2 ? std::string(q1 + 1, q2) : std::string(k.p + k.n, le);
      while (!c.title.empty() && (c.title[0] == ' ' || c.title[0] == '\t')) c.title.erase(0, 1);
      continue;
    }
    if (is(k, "LUT_1D_SIZE") || is(k, "LUT_3D_SIZE")) {
      double n;
      if (t.size() != 2 || !parse_number(t[1].p, t[1].n, n) || n != std::floor(n))
        throw CubeError("size_range", lineno, at(lineno) + str(k) + " needs one whole number");
      bool three = is(k, "LUT_3D_SIZE");
      int lo = 2, hi = three ? CUBE_MAX_3D : CUBE_MAX_1D;
      if (n < lo || n > hi)
        throw CubeError("size_range", lineno, at(lineno) + str(k) + " must be " + std::to_string(lo) + ".." + std::to_string(hi));
      if (three && n > max3d)
        throw CubeError("too_big", lineno, at(lineno) + "a " + std::to_string((int)n) + "-point LUT, more than the " +
                                               std::to_string(max3d) + " allowed here");
      (three ? size3 : size1) = (int)n;
      continue;
    }
    if (is(k, "DOMAIN_MIN") || is(k, "DOMAIN_MAX")) {
      double* d = is(k, "DOMAIN_MIN") ? c.dmin : c.dmax;
      if (t.size() != 4) throw CubeError("domain", lineno, at(lineno) + str(k) + " needs three numbers");
      for (int i = 0; i < 3; i++)
        if (!parse_number(t[1 + i].p, t[1 + i].n, d[i])) throw CubeError("domain", lineno, at(lineno) + str(k) + " needs three numbers");
      continue;
    }
    // LUT_nD_INPUT_RANGE min max
    double lo, hi;
    if (t.size() != 3 || !parse_number(t[1].p, t[1].n, lo) || !parse_number(t[2].p, t[2].n, hi))
      throw CubeError("domain", lineno, at(lineno) + str(k) + " needs two numbers");
    for (int i = 0; i < 3; i++) {
      c.dmin[i] = lo;
      c.dmax[i] = hi;
    }
  }
  if (!data) {
    if (!size1 && !size3) throw CubeError("size_missing", 0, "no LUT_1D_SIZE or LUT_3D_SIZE: not a .cube LUT");
    throw CubeError("data_count", 0, "the table has no entries");
  }
  if (got != want)
    throw CubeError("data_count", 0, "the table has " + std::to_string(got) + " entries, the size gives " + std::to_string(want));
  for (int i = 0; i < 3; i++)
    if (!(c.dmax[i] > c.dmin[i])) throw CubeError("domain", 0, "DOMAIN_MAX must be above DOMAIN_MIN");
  return c;
}

}  // namespace

Cube parse_cube(const std::string& text, int max_size) {
  StringLines in(text);
  return parse(in, max_size, true);
}

Cube load_cube(const std::string& path, int max_size, bool store) {
  FileInfo st = file_info(path);
  if (!st.ok || !st.regular) throw CubeError("open", 0, "cannot open " + path);
  if (st.size > CUBE_MAX_FILE) throw CubeError("too_big", 0, "the file is too big for a LUT");
  FILE* f = open_file(path, "rb");
  if (!f) throw CubeError("open", 0, "cannot open " + path);
  try {
    FileLines in(f);
    Cube c = parse(in, max_size, store);
    std::fclose(f);
    return c;
  } catch (...) {
    std::fclose(f);
    throw;
  }
}

long long cube_bytes(const Cube& c) {
  long long n = c.is3d ? (long long)c.size * c.size * c.size : (long long)c.size;
  return n * 3 * (long long)sizeof(float) + (long long)P::GRID * P::GRID * P::GRID * 3 * (long long)sizeof(float);
}

// ------------------------------------------------------------------ applying it

void cube_apply(const Cube& c, const double in[3], double out[3]) {
  const int N = c.size;
  double pos[3];
  for (int k = 0; k < 3; k++) {
    double t = (in[k] - c.dmin[k]) / (c.dmax[k] - c.dmin[k]);
    if (!(t > 0)) t = 0;  // NaN too
    if (t > 1) t = 1;
    pos[k] = t * (N - 1);
  }
  const float* L = c.v.data();
  if (!c.is3d) {
    for (int k = 0; k < 3; k++) {
      int i = std::min((int)pos[k], N - 2);
      double f = pos[k] - i;
      out[k] = (1 - f) * L[i * 3 + k] + f * L[(i + 1) * 3 + k];
    }
    return;
  }
  // tetrahedral, as the darkroom's lut_apply1()
  int ir = std::min((int)pos[0], N - 2), ig = std::min((int)pos[1], N - 2), ib = std::min((int)pos[2], N - 2);
  double fr = pos[0] - ir, fg = pos[1] - ig, fb = pos[2] - ib;
  size_t base = ((size_t)ib * N + ig) * N + ir;
  const size_t R = 1, G = (size_t)N, B = (size_t)N * N;
  size_t o1, o2;
  double w0, w1, w2, w3;
  if (fr >= fg) {
    if (fg >= fb) { o1 = R; o2 = R + G; w0 = 1 - fr; w1 = fr - fg; w2 = fg - fb; w3 = fb; }
    else if (fr >= fb) { o1 = R; o2 = R + B; w0 = 1 - fr; w1 = fr - fb; w2 = fb - fg; w3 = fg; }
    else { o1 = B; o2 = R + B; w0 = 1 - fb; w1 = fb - fr; w2 = fr - fg; w3 = fg; }
  } else {
    if (fb >= fg) { o1 = B; o2 = G + B; w0 = 1 - fb; w1 = fb - fg; w2 = fg - fr; w3 = fr; }
    else if (fb >= fr) { o1 = G; o2 = G + B; w0 = 1 - fg; w1 = fg - fb; w2 = fb - fr; w3 = fr; }
    else { o1 = G; o2 = R + G; w0 = 1 - fg; w1 = fg - fr; w2 = fr - fb; w3 = fb; }
  }
  const float* a = L + base * 3;
  const float* b1 = L + (base + o1) * 3;
  const float* b2 = L + (base + o2) * 3;
  const float* b3 = L + (base + R + G + B) * 3;
  for (int k = 0; k < 3; k++) out[k] = ((w0 * a[k] + w1 * b1[k]) + w2 * b2[k]) + w3 * b3[k];
}

// ------------------------------------------------------------------ the input encodings

namespace {

struct M3 {
  double m[3][3];
};

M3 mul(const M3& a, const M3& b) {
  M3 r{};
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++)
      for (int k = 0; k < 3; k++) r.m[i][j] += a.m[i][k] * b.m[k][j];
  return r;
}

M3 inv(const M3& a) {
  const auto& m = a.m;
  double d = m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
             m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
  M3 r;
  r.m[0][0] = (m[1][1] * m[2][2] - m[1][2] * m[2][1]) / d;
  r.m[0][1] = (m[0][2] * m[2][1] - m[0][1] * m[2][2]) / d;
  r.m[0][2] = (m[0][1] * m[1][2] - m[0][2] * m[1][1]) / d;
  r.m[1][0] = (m[1][2] * m[2][0] - m[1][0] * m[2][2]) / d;
  r.m[1][1] = (m[0][0] * m[2][2] - m[0][2] * m[2][0]) / d;
  r.m[1][2] = (m[0][2] * m[1][0] - m[0][0] * m[1][2]) / d;
  r.m[2][0] = (m[1][0] * m[2][1] - m[1][1] * m[2][0]) / d;
  r.m[2][1] = (m[0][1] * m[2][0] - m[0][0] * m[2][1]) / d;
  r.m[2][2] = (m[0][0] * m[1][1] - m[0][1] * m[1][0]) / d;
  return r;
}

// RGB -> XYZ of a colour space from its primaries' and white's xy (SMPTE RP 177)
M3 rgb_to_xyz(const double xy[4][2]) {
  M3 p;
  for (int c = 0; c < 3; c++) {
    double x = xy[c][0], y = xy[c][1];
    p.m[0][c] = x / y;
    p.m[1][c] = 1.0;
    p.m[2][c] = (1 - x - y) / y;
  }
  double w[3] = {xy[3][0] / xy[3][1], 1.0, (1 - xy[3][0] - xy[3][1]) / xy[3][1]};
  M3 pi = inv(p);
  double s[3];
  for (int i = 0; i < 3; i++) s[i] = pi.m[i][0] * w[0] + pi.m[i][1] * w[1] + pi.m[i][2] * w[2];
  for (int i = 0; i < 3; i++)
    for (int c = 0; c < 3; c++) p.m[i][c] *= s[c];
  return p;
}

const double XY_709[4][2] = {{0.64, 0.33}, {0.30, 0.60}, {0.15, 0.06}, {0.3127, 0.3290}};
// ALEXA Wide Gamut RGB (ARRI, "ALEXA Log C Curve - Usage in VFX", appendix)
const double XY_AWG3[4][2] = {{0.6840, 0.3130}, {0.2210, 0.8480}, {0.0861, -0.1020}, {0.3127, 0.3290}};
// S-Gamut3.Cine (Sony, Technical Summary for S-Gamut3.Cine/S-Log3 and S-Gamut3/S-Log3)
const double XY_SG3C[4][2] = {{0.766, 0.275}, {0.225, 0.800}, {0.089, -0.087}, {0.3127, 0.3290}};
// S-Gamut3 (the same document; S-Gamut's primaries)
const double XY_SG3[4][2] = {{0.730, 0.280}, {0.140, 0.855}, {0.100, -0.050}, {0.3127, 0.3290}};

const M3& to_awg3() {
  static const M3 m = mul(inv(rgb_to_xyz(XY_AWG3)), rgb_to_xyz(XY_709));
  return m;
}
const M3& to_sg3c() {
  static const M3 m = mul(inv(rgb_to_xyz(XY_SG3C)), rgb_to_xyz(XY_709));
  return m;
}
const M3& to_sg3() {
  static const M3 m = mul(inv(rgb_to_xyz(XY_SG3)), rgb_to_xyz(XY_709));
  return m;
}

double logc3(double x) {  // EI 800, exposure values
  const double cut = 0.010591, a = 5.555556, b = 0.052272, c = 0.247190, d = 0.385537, e = 5.367655, f = 0.092809;
  return x > cut ? c * std::log10(a * x + b) + d : e * x + f;
}

double slog3(double x) {
  return x >= 0.01125000 ? (420.0 + std::log10((x + 0.01) / (0.18 + 0.01)) * 261.5) / 1023.0
                         : (x * (171.2102946929 - 95.0) / 0.01125000 + 95.0) / 1023.0;
}

double cineon(double x) {
  const double b = P::CIN_BLACK;
  return (685.0 + 300.0 * std::log10(std::max(x, 0.0) * (1 - b) + b)) / 1023.0;
}

double rec709(double x) {
  x = std::max(x, 0.0);
  return x < 0.018 ? 4.5 * x : 1.099 * std::pow(x, 0.45) - 0.099;
}

double srgb(double x) {
  x = std::max(x, 0.0);
  return x <= 0.0031308 ? 12.92 * x : 1.055 * std::pow(x, 1.0 / 2.4) - 0.055;
}

}  // namespace

void lut_encode(LutInput in, const double lin[3], double out[3]) {
  double v[3] = {lin[0], lin[1], lin[2]};
  if (in == LutInput::LogC3 || in == LutInput::SLog3 || in == LutInput::SLog3SG3) {
    const M3& m = in == LutInput::LogC3 ? to_awg3() : in == LutInput::SLog3 ? to_sg3c() : to_sg3();
    for (int i = 0; i < 3; i++) v[i] = m.m[i][0] * lin[0] + m.m[i][1] * lin[1] + m.m[i][2] * lin[2];
  }
  for (int i = 0; i < 3; i++) {
    switch (in) {
      case LutInput::LogC3: out[i] = logc3(v[i]); break;
      case LutInput::SLog3:
      case LutInput::SLog3SG3: out[i] = slog3(v[i]); break;
      case LutInput::Cineon: out[i] = cineon(v[i]); break;
      case LutInput::Rec709: out[i] = rec709(v[i]); break;
      case LutInput::SRGB: out[i] = srgb(v[i]); break;
      case LutInput::Linear: out[i] = v[i]; break;
    }
  }
}

Table table_from_cube(const Cube& c, LutInput in) {
  const int G = P::GRID;
  const double b = P::CIN_BLACK;
  // each grid step's Cineon code (0..1 of 1023) and the scene-linear light cineon_pos() takes there
  std::vector<double> code(G), light(G);
  for (int i = 0; i < G; i++) {
    code[i] = (double)i / (G - 1);
    double x = std::pow(10.0, (code[i] * 1023.0 - 685.0) / 300.0);
    light[i] = std::max((x - b) / (1 - b), 0.0);  // below the Cineon black (code 95): no light
  }
  Table t;
  t.v.resize((size_t)G * G * G * 3);
  for (int ib = 0; ib < G; ib++)
    for (int ig = 0; ig < G; ig++)
      for (int ir = 0; ir < G; ir++) {
        double enc[3], out[3];
        if (in == LutInput::Cineon) {
          // the table's own positions: no round trip through the light, so a .cube made from a
          // film's table gives that table back (also below the black)
          enc[0] = code[ir];
          enc[1] = code[ig];
          enc[2] = code[ib];
        } else {
          double lin[3] = {light[ir], light[ig], light[ib]};
          lut_encode(in, lin, enc);
        }
        cube_apply(c, enc, out);
        float* o = &t.v[(((size_t)ib * G + ig) * G + ir) * 3];
        for (int k = 0; k < 3; k++) o[k] = (float)(out[k] * 255.0);
      }
  return t;
}

// ------------------------------------------------------------------ kept tables

namespace {
struct Kept {
  std::string key;
  std::shared_ptr<const Table> table;
};
std::mutex g_mu;
std::list<Kept> g_kept;  // most recent first
const size_t KEEP = 4;
}  // namespace

std::shared_ptr<const Table> lut_table(const std::string& path, const std::string& input, int max_size) {
  LutInput in;
  if (!lut_input_from_name(input, in)) throw CubeError("input", 0, "unknown LUT input \"" + input + "\"");
  FileInfo st = file_info(path);
  if (!st.ok) throw CubeError("open", 0, "cannot open " + path);
  std::string key = path + "|" + std::to_string(st.size) + "|" + std::to_string(st.mtime) +
                    "|" + lut_input_name(in) + "|" + std::to_string(max_size);
  {
    std::lock_guard<std::mutex> g(g_mu);
    for (auto it = g_kept.begin(); it != g_kept.end(); ++it)
      if (it->key == key) {
        g_kept.splice(g_kept.begin(), g_kept, it);
        return g_kept.front().table;
      }
  }
  std::shared_ptr<const Table> t;
  try {
    t = std::make_shared<const Table>(table_from_cube(load_cube(path, max_size), in));
  } catch (const std::bad_alloc&) {
    throw CubeError("no_memory", 0, "not enough memory for the LUT");
  }
  std::lock_guard<std::mutex> g(g_mu);
  g_kept.push_front({key, t});
  while (g_kept.size() > KEEP) g_kept.pop_back();
  return t;
}

Table film_or_lut_table(const std::string& table_path, const std::string& lut, const std::string& lut_input,
                        int max_size) {
  if (lut.empty()) return load_table(table_path);
  return *lut_table(lut, lut_input, max_size);
}

// How much colour a table gives, in levels: how far its entries are, on average, from the colour usual in it for their
// brightness. 0 for a black-and-white one, toned or not
static double colour_of(const Table& t) {
  const size_t n = t.v.size() / 3;
  const double white = (double)P::LUMA[0] + P::LUMA[1] + P::LUMA[2];   // about 1; so a grey is its own brightness
  std::vector<std::array<double, 4>> tone(256, {0, 0, 0, 0});    // by brightness: the colours less it, how many
  auto each = [&](auto f) {
    for (size_t i = 0; i < n; i++) {
      const float* o = &t.v[i * 3];
      const double y = ((double)o[0] * P::LUMA[0] + (double)o[1] * P::LUMA[1] + (double)o[2] * P::LUMA[2]) / white;
      f(tone[(size_t)std::min(std::max(0.0, y), 255.0)], o, y);
    }
  };
  each([](std::array<double, 4>& a, const float* o, double y) {
    for (int c = 0; c < 3; c++) a[c] += o[c] - y;
    a[3]++;
  });
  double sum = 0;
  each([&](std::array<double, 4>& a, const float* o, double y) {
    for (int c = 0; c < 3; c++) sum += std::fabs(o[c] - y - a[c] / a[3]);
  });
  return sum / (3.0 * n);
}

double lut_colour(const Table& lut, const Table& own) {
  const double left = colour_of(lut) / colour_of(own);
  return left < 1 ? left : 1;
}

// ------------------------------------------------------------------ JSON

namespace {
std::string esc(const std::string& s) {
  std::string o = "\"";
  for (unsigned char ch : s) {
    if (ch == '"' || ch == '\\') {
      o += '\\';
      o += (char)ch;
    } else if (ch < 0x20) {
      char b[8];
      std::snprintf(b, sizeof b, "\\u%04x", ch);
      o += b;
    } else {
      o += (char)ch;
    }
  }
  return o + "\"";
}
}  // namespace

std::string cube_info_json(const Cube& c) {
  char b[256];
  std::snprintf(b, sizeof b,
                ", \"kind\": \"%s\", \"size\": %d, \"domain_min\": [%.9g, %.9g, %.9g], \"domain_max\": [%.9g, %.9g, %.9g], "
                "\"bytes\": %lld}",
                c.is3d ? "3d" : "1d", c.size, c.dmin[0], c.dmin[1], c.dmin[2], c.dmax[0], c.dmax[1], c.dmax[2], cube_bytes(c));
  return "{\"title\": " + esc(c.title) + b;
}

std::string lut_inputs_json() {
  std::string s = "[";
  for (int i = 0; i < LUT_NINPUTS; i++) s += std::string(i ? ", \"" : "\"") + LUT_INPUT_NAMES[i] + "\"";
  return s + "]";
}

}  // namespace mf
