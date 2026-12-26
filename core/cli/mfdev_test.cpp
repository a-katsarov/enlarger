// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// mfdev_test: checks of the core's own pieces that need no RAW (core/tools/test_host.sh):
// reading .cube files, the input encodings against their published values, the table made from a
// .cube, a develop with such a table, the RAW tags of the other makes' TIFF variants, and the
// preview's half-size read on small DNGs written here.
//
//   mfdev_test DATA_DIR [TMP_DIR]
#ifdef __linux__
#include <sys/resource.h>  // the short-of-memory check: a child with its address space capped
#include <sys/wait.h>
#include <unistd.h>
#endif

#include "peak_rss.h"

#include <chrono>

#include <cmath>
#include <functional>
#include <thread>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

#include "darkroom.h"
#include "engine.h"
#include "exif.h"
#include "lut.h"
#include "mfdev.h"
#include "nprandom.h"
#include "paper.h"
#include "profile.h"
#include "raw.h"

using namespace mf;

static int g_pass = 0, g_fail = 0;

#define CHECK(cond, ...)                                  \
  do {                                                    \
    if (cond) {                                           \
      g_pass++;                                           \
    } else {                                              \
      g_fail++;                                           \
      std::printf("FAIL %s:%d: %s  ", __FILE__, __LINE__, #cond); \
      std::printf(__VA_ARGS__);                           \
      std::printf("\n");                                  \
    }                                                     \
  } while (0)

// a string as a JSON value: a Windows path's backslashes and any quote escaped
static std::string json_str(const std::string& v) {
  std::string o = "\"";
  for (char c : v) {
    if (c == '\\' || c == '"') o += '\\';
    o += c;
  }
  return o + "\"";
}

static bool near(double a, double b, double tol) { return std::fabs(a - b) <= tol; }

static std::string cube_error(const std::string& text, int* line = nullptr) {
  try {
    parse_cube(text);
  } catch (const CubeError& e) {
    if (line) *line = e.line;
    return e.code;
  }
  return "";
}

// an N^3 .cube of an affine map out = A in + c, as text
static std::string affine_cube(int n, const double A[3][3], const double c[3], const char* extra = "") {
  std::string s = "# made by mfdev_test\nTITLE \"affine\"\n";
  s += extra;
  s += "LUT_3D_SIZE " + std::to_string(n) + "\n";
  char b[128];
  for (int ib = 0; ib < n; ib++)
    for (int ig = 0; ig < n; ig++)
      for (int ir = 0; ir < n; ir++) {
        double in[3] = {(double)ir / (n - 1), (double)ig / (n - 1), (double)ib / (n - 1)}, o[3];
        for (int i = 0; i < 3; i++) o[i] = A[i][0] * in[0] + A[i][1] * in[1] + A[i][2] * in[2] + c[i];
        std::snprintf(b, sizeof b, "%.9f %.9f %.9f\n", o[0], o[1], o[2]);
        s += b;
      }
  return s;
}

static void test_parse() {
  const double I[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, z[3] = {0, 0, 0};
  // a plain identity, with a BOM, CRLF line ends, comments and blank lines
  std::string id = "\xEF\xBB\xBF# comment\r\nTITLE \"Ident ity\"\r\n\r\nLUT_3D_SIZE 2\r\n"
                   "0 0 0\r\n1 0 0\r\n0 1 0\r\n1 1 0\r\n0 0 1\r\n1 0 1\r\n0 1 1\r\n1 1 1\r\n";
  Cube c = parse_cube(id);
  CHECK(c.is3d && c.size == 2 && c.title == "Ident ity", "is3d %d size %d title '%s'", c.is3d, c.size, c.title.c_str());
  CHECK(c.v.size() == 24 && c.v[3] == 1 && c.v[4] == 0, "v[3] %g", c.v[3]);
  // numbers in every form strtod takes in the "C" locale
  Cube n = parse_cube("LUT_1D_SIZE 2\n-1.5e-1 .5 +2.\n1E2 0.000001 3\n");
  CHECK(!n.is3d && n.v[0] == (float)-0.15 && n.v[1] == 0.5f && n.v[2] == 2.0f && n.v[3] == 100.0f &&
            n.v[4] == (float)1e-6,
        "%g %g %g %g %g", n.v[0], n.v[1], n.v[2], n.v[3], n.v[4]);
  // the domain, and Resolve's input range
  Cube d = parse_cube(affine_cube(3, I, z, "DOMAIN_MIN -0.5 0 0\nDOMAIN_MAX 2 1 4\n"));
  CHECK(d.dmin[0] == -0.5 && d.dmax[0] == 2 && d.dmax[2] == 4, "domain %g %g", d.dmin[0], d.dmax[2]);
  Cube r = parse_cube("LUT_3D_INPUT_RANGE 0.1 0.9\nLUT_IN_VIDEO_RANGE\n" + affine_cube(2, I, z).substr(0));
  CHECK(r.dmin[1] == 0.1 && r.dmax[2] == 0.9, "range %g %g", r.dmin[1], r.dmax[2]);

  // what is refused, and why
  int line = -1;
  CHECK(cube_error("TITLE \"x\"\n0 0 0\n", &line) == "size_missing" && line == 2, "line %d", line);
  CHECK(cube_error("") == "size_missing", "empty");
  CHECK(cube_error("LUT_3D_SIZE 1\n0 0 0\n") == "size_range", "size 1");
  CHECK(cube_error("LUT_3D_SIZE 257\n") == "size_range", "size 257");
  CHECK(cube_error("LUT_3D_SIZE 2.5\n") == "size_range", "size 2.5");
  CHECK(cube_error("LUT_1D_SIZE 65537\n") == "size_range", "1d size");
  CHECK(cube_error("LUT_1D_SIZE 2\nLUT_3D_SIZE 2\n0 0 0\n") == "both_sizes", "both");
  CHECK(cube_error("LUT_1D_SIZE 2\n0 0 0\n") == "data_count", "too few");
  CHECK(cube_error("LUT_1D_SIZE 2\n0 0 0\n1 1 1\n1 1 1\n", &line) == "data_count" && line == 4, "too many, line %d", line);
  CHECK(cube_error("LUT_1D_SIZE 2\n0 0 0\n1 1\n", &line) == "number" && line == 3, "two numbers, line %d", line);
  CHECK(cube_error("LUT_1D_SIZE 2\n0 0 0\n1,0 1 1\n") == "number", "a decimal comma");
  CHECK(cube_error("LUT_1D_SIZE 2\n0 0 0\n1 1 nan\n") == "number", "nan");
  CHECK(cube_error("LUT_1D_SIZE 2\n0 0 0\nTITLE \"late\"\n1 1 1\n") == "keyword_after_data", "late keyword");
  CHECK(cube_error("LUT_1D_SIZE 2\nDOMAIN_MIN 1 0 0\n0 0 0\n1 1 1\n") == "domain", "min = max");
  CHECK(cube_error("LUT_1D_SIZE 2\nDOMAIN_MAX 1 1\n0 0 0\n1 1 1\n") == "domain", "two numbers");
  CHECK(cube_error("<html>\n") == "unknown_keyword", "not a cube");
  try {
    load_cube("/nonexistent/x.cube");
    CHECK(false, "no error");
  } catch (const CubeError& e) {
    CHECK(e.code == "open", "%s", e.code.c_str());
  }
}

static void test_sizes(const std::string& tmp) {
  // a caller's own maximum refuses a bigger table at its size line, before any memory is taken
  int line = -1;
  try {
    parse_cube("TITLE \"x\"\nLUT_3D_SIZE 65\n0 0 0\n", 64);
    CHECK(false, "taken");
  } catch (const CubeError& e) {
    CHECK(e.code == "too_big" && e.line == 2, "%s %d", e.code.c_str(), e.line);
    line = e.line;
  }
  (void)line;
  const double I[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, z[3] = {0, 0, 0};
  std::string path = tmp + "/mfdev_test_33.cube";
  FILE* f = std::fopen(path.c_str(), "wb");
  std::string text = affine_cube(33, I, z);
  std::fwrite(text.data(), 1, text.size(), f);
  std::fclose(f);
  Cube scanned = load_cube(path, CUBE_MAX_3D, false), loaded = load_cube(path);
  CHECK(scanned.v.empty() && scanned.size == 33 && loaded.v.size() == (size_t)33 * 33 * 33 * 3, "scan %zu", scanned.v.size());
  CHECK(cube_bytes(scanned) == 12LL * 33 * 33 * 33 + 12LL * 33 * 33 * 33, "bytes %lld", cube_bytes(scanned));
  CHECK(loaded.v[3] == loaded.v[3] && std::fabs(loaded.v[(size_t)32 * 3] - 1.0f) < 1e-6, "data");
  mfdev_job* job = mfdev_job_new();
  CHECK(mfdev_lut_check(job, path.c_str(), "srgb") == 0 &&
            std::string(mfdev_job_info(job)).find("\"bytes\": 862488}") != std::string::npos,
        "%s", mfdev_job_info(job));
  mfdev_job_free(job);
  std::remove(path.c_str());
  // short of memory: a clear error, not a crash (a child process with its address space capped). Only on
  // Linux: it needs fork, /proc and an RLIMIT_AS the system keeps (macOS does not); the code under test is the same
#ifdef __linux__
  pid_t pid = fork();
  if (pid == 0) {
    std::FILE* st = std::fopen("/proc/self/statm", "r");
    long pages = 0;
    if (st) {
      if (std::fscanf(st, "%ld", &pages) != 1) pages = 0;
      std::fclose(st);
    }
    struct rlimit rl;
    rl.rlim_cur = rl.rlim_max = (rlim_t)pages * (rlim_t)sysconf(_SC_PAGESIZE) + (64u << 20);
    setrlimit(RLIMIT_AS, &rl);
    try {
      parse_cube("LUT_3D_SIZE 256\n0 0 0\n");
    } catch (const CubeError& e) {
      _exit(e.code == "no_memory" ? 0 : 2);
    } catch (...) {
      _exit(3);
    }
    _exit(4);
  }
  int status = 0;
  waitpid(pid, &status, 0);
  CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0, "child: exited %d, code %d", WIFEXITED(status), WEXITSTATUS(status));
#else
  std::printf("short of memory: not checked on this system (Linux only)\n");
#endif

  // MFDEV_TEST_BIG=1: a whole 256^3 .cube on this computer (some 400 MB of text)
  if (std::getenv("MFDEV_TEST_BIG")) {
    std::string big = tmp + "/mfdev_test_256.cube";
    f = std::fopen(big.c_str(), "wb");
    std::fputs("LUT_3D_SIZE 256\n", f);
    for (int b = 0; b < 256; b++)
      for (int g = 0; g < 256; g++)
        for (int r = 0; r < 256; r++) std::fprintf(f, "%.6f %.6f %.6f\n", r / 255.0, g / 255.0, b / 255.0);
    std::fclose(f);
    auto t0 = std::chrono::steady_clock::now();
    job = mfdev_job_new();
    int rc = mfdev_lut_check(job, big.c_str(), "srgb");
    auto t1 = std::chrono::steady_clock::now();
    std::printf("256^3 check: %d %s, %.1f s\n", rc, mfdev_job_info(job), std::chrono::duration<double>(t1 - t0).count());
    CHECK(rc == 0, "%s", mfdev_job_error(job));
    mfdev_job_free(job);
    auto t = lut_table(big, "srgb");
    auto t2 = std::chrono::steady_clock::now();
    std::printf("256^3 load and table: %.1f s, peak RSS %.0f MB\n", std::chrono::duration<double>(t2 - t1).count(), peak_rss_mb());
    // an identity on sRGB input: the table at (20, 20, 20) is the sRGB of its light
    double code = 20.0 / 32 * 1023, x = std::pow(10.0, (code - 685) / 300), lin = (x - 0.0108) / (1 - 0.0108);
    double want = (lin <= 0.0031308 ? 12.92 * lin : 1.055 * std::pow(lin, 1 / 2.4) - 0.055) * 255;
    float got = t->v[(((size_t)20 * 33 + 20) * 33 + 20) * 3];
    CHECK(std::fabs(got - want) < 0.01, "%g vs %g", got, want);
    std::remove(big.c_str());
  }
}

static void test_apply() {
  // tetrahedral interpolation gives an affine map back exactly, anywhere in the cube
  const double A[3][3] = {{0.7, 0.2, 0.1}, {-0.1, 0.9, 0.3}, {0.05, -0.2, 1.1}}, c[3] = {0.01, 0.02, -0.03};
  Cube cube = parse_cube(affine_cube(17, A, c));
  NpRng rng(7);
  double worst = 0;
  for (int i = 0; i < 2000; i++) {
    double in[3] = {rng.random(), rng.random(), rng.random()}, out[3];
    cube_apply(cube, in, out);
    for (int k = 0; k < 3; k++) {
      double want = A[k][0] * in[0] + A[k][1] * in[1] + A[k][2] * in[2] + c[k];
      worst = std::max(worst, std::fabs(out[k] - want));
    }
  }
  CHECK(worst < 1e-6, "worst %g", worst);
  // outside the domain: held at its edge
  double in[3] = {-1, 2, 0.5}, out[3];
  cube_apply(cube, in, out);
  double e0 = A[0][0] * 0 + A[0][1] * 1 + A[0][2] * 0.5 + c[0];
  CHECK(near(out[0], e0, 1e-6), "%g vs %g", out[0], e0);
  // the domain scales the input
  const double I[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, z[3] = {0, 0, 0};
  Cube d = parse_cube(affine_cube(5, I, z, "DOMAIN_MIN 0 0 0\nDOMAIN_MAX 4 4 4\n"));
  double i2[3] = {1, 2, 3}, o2[3];
  cube_apply(d, i2, o2);
  CHECK(near(o2[0], 0.25, 1e-7) && near(o2[1], 0.5, 1e-7) && near(o2[2], 0.75, 1e-7), "%g %g %g", o2[0], o2[1], o2[2]);
  // 1D: each channel on its own, linear between the entries
  Cube one = parse_cube("LUT_1D_SIZE 3\n0 0 1\n0.5 0.25 0.5\n1 1 0\n");
  double i3[3] = {0.25, 0.75, 0.5}, o3[3];
  cube_apply(one, i3, o3);
  CHECK(near(o3[0], 0.25, 1e-7) && near(o3[1], 0.625, 1e-7) && near(o3[2], 0.5, 1e-7), "%g %g %g", o3[0], o3[1], o3[2]);
}

// the encodings' inverses, from the same documents, to check the round trip through ARRI's matrix
static double logc3_dec(double t) {
  const double cut = 0.010591, a = 5.555556, b = 0.052272, c = 0.247190, d = 0.385537, e = 5.367655, f = 0.092809;
  return t > e * cut + f ? (std::pow(10.0, (t - d) / c) - b) / a : (t - f) / e;
}

static void test_encodings() {
  LutInput in;
  CHECK(lut_input_from_name("LogC3", in) && in == LutInput::LogC3, "name");
  CHECK(!lut_input_from_name("logc4", in), "logc4");
  CHECK(lut_inputs_json() == "[\"logc3\", \"slog3\", \"slog3sg3\", \"cineon\", \"rec709\", \"srgb\", \"linear\"]",
        "%s", lut_inputs_json().c_str());
  auto enc0 = [](LutInput i, double v) {
    double l[3] = {v, v, v}, o[3];
    lut_encode(i, l, o);
    return o[0];
  };
  // ARRI: 18 % grey is Log C 0.391 (400/1023) at every EI; the formula's linear part below cut
  CHECK(near(enc0(LutInput::LogC3, 0.18), 0.391007, 2e-6), "%.7f", enc0(LutInput::LogC3, 0.18));
  CHECK(near(enc0(LutInput::LogC3, 0.0), 0.092809, 1e-9), "%.7f", enc0(LutInput::LogC3, 0.0));
  // a grey stays grey through ALEXA Wide Gamut (the same white)
  {
    double l[3] = {0.18, 0.18, 0.18}, o[3];
    lut_encode(LutInput::LogC3, l, o);
    CHECK(near(o[0], o[1], 1e-9) && near(o[1], o[2], 1e-9), "%g %g %g", o[0], o[1], o[2]);
  }
  // Sony: 18 % grey at code 420, 0 at 95, and the two parts meet at 0.01125 (code 171.21)
  CHECK(near(enc0(LutInput::SLog3, 0.18) * 1023, 420.0, 1e-9), "%.6f", enc0(LutInput::SLog3, 0.18) * 1023);
  CHECK(near(enc0(LutInput::SLog3, 0.0) * 1023, 95.0, 1e-9), "%.6f", enc0(LutInput::SLog3, 0.0) * 1023);
  CHECK(near(enc0(LutInput::SLog3, 0.01125) * 1023, 171.2102946929, 1e-6), "%.6f", enc0(LutInput::SLog3, 0.01125) * 1023);
  CHECK(near(enc0(LutInput::SLog3, 0.0112499999) * 1023, 171.2102946929, 1e-5), "below the joint");
  // Cineon: white at 685, the darkroom's black (0.0108) at 685 + 300 log10(0.0108) ~ 94.5
  CHECK(near(enc0(LutInput::Cineon, 1.0) * 1023, 685.0, 1e-9), "%.6f", enc0(LutInput::Cineon, 1.0) * 1023);
  CHECK(near(enc0(LutInput::Cineon, 0.0) * 1023, 685.0 + 300 * std::log10(0.0108), 1e-9), "black");
  // BT.709: 1 -> 1, 0.018 -> 0.081, continuous at the joint
  CHECK(near(enc0(LutInput::Rec709, 1.0), 1.0, 1e-12), "709 white");
  CHECK(near(enc0(LutInput::Rec709, 0.018), 1.099 * std::pow(0.018, 0.45) - 0.099, 1e-12), "709 joint");
  CHECK(near(enc0(LutInput::Rec709, 0.0179999), 0.081, 1e-5), "709 below joint");
  // sRGB: 1 -> 1, 0.0031308 -> 0.04045, 0.18 -> 0.4613561
  CHECK(near(enc0(LutInput::SRGB, 1.0), 1.0, 1e-12), "srgb white");
  CHECK(near(enc0(LutInput::SRGB, 0.0031308), 0.0404500, 1e-6), "%.7f", enc0(LutInput::SRGB, 0.0031308));
  CHECK(near(enc0(LutInput::SRGB, 0.18), 0.4613561, 1e-6), "%.7f", enc0(LutInput::SRGB, 0.18));
  CHECK(enc0(LutInput::Linear, 3.5) == 3.5, "linear");
  // the primaries: Rec.709 -> ALEXA Wide Gamut here, back with ARRI's own published matrix
  // ("Linear Conversion": linear ALEXA wide gamut RGB into ITU Rec. 709 RGB)
  const double awg_to_709[3][3] = {{1.617523, -0.537287, -0.080237}, {-0.070573, 1.334613, -0.26404},
                                   {-0.021102, -0.226954, 1.248056}};
  double worst = 0;
  const double cols[4][3] = {{0.5, 0.1, 0.05}, {0.05, 0.4, 0.1}, {0.1, 0.1, 0.6}, {0.9, 0.8, 0.2}};
  for (const auto& col : cols) {
    double l[3] = {col[0], col[1], col[2]}, o[3], awg[3];
    lut_encode(LutInput::LogC3, l, o);
    for (int k = 0; k < 3; k++) awg[k] = logc3_dec(o[k]);
    for (int k = 0; k < 3; k++) {
      double back = awg_to_709[k][0] * awg[0] + awg_to_709[k][1] * awg[1] + awg_to_709[k][2] * awg[2];
      worst = std::max(worst, std::fabs(back - l[k]));
    }
  }
  CHECK(worst < 2e-5, "worst %g", worst);
  // the primaries: Rec.709 -> S-Gamut3.Cine / S-Gamut3 here, back to XYZ with Sony's own published
  // matrices (S-Gamut3_S-Gamut3Cine_Matrix.xlsx, as colour-science quotes it), against Rec.709's XYZ
  {
    const double sg3c_xyz[3][3] = {{0.5990839208, 0.2489255161, 0.1024464902}, {0.2150758201, 0.8850685017, -0.1001443219},
                                   {-0.0320658495, -0.0276583907, 1.1487819910}};
    const double sg3_xyz[3][3] = {{0.7064827132, 0.1288010498, 0.1151721641}, {0.2709796708, 0.7866064112, -0.0575860820},
                                  {-0.0096778454, 0.0046000375, 1.0941355587}};
    const double r709_xyz[3][3] = {{0.4124564, 0.3575761, 0.1804375}, {0.2126729, 0.7151522, 0.0721750},
                                   {0.0193339, 0.1191920, 0.9503041}};
    auto slog3_dec = [](double t) {
      double cv = t * 1023;
      return cv >= 171.2102946929 ? std::pow(10.0, (cv - 420) / 261.5) * 0.19 - 0.01 : (cv - 95) * 0.01125 / (171.2102946929 - 95);
    };
    for (int g = 0; g < 2; g++) {
      LutInput gi = g ? LutInput::SLog3SG3 : LutInput::SLog3;
      const double (*m)[3] = g ? sg3_xyz : sg3c_xyz;
      double w = 0;
      for (const auto& col : cols) {
        double l[3] = {col[0], col[1], col[2]}, o[3], rgb[3];
        lut_encode(gi, l, o);
        for (int k = 0; k < 3; k++) rgb[k] = slog3_dec(o[k]);
        for (int k = 0; k < 3; k++) {
          double a = m[k][0] * rgb[0] + m[k][1] * rgb[1] + m[k][2] * rgb[2];
          double b = r709_xyz[k][0] * l[0] + r709_xyz[k][1] * l[1] + r709_xyz[k][2] * l[2];
          w = std::max(w, std::fabs(a - b));
        }
      }
      CHECK(w < 5e-4, "%s: worst %g", g ? "S-Gamut3" : "S-Gamut3.Cine", w);
    }
    // the two Sony gamuts are not the same
    double l[3] = {0.5, 0.1, 0.05}, a[3], b[3];
    lut_encode(LutInput::SLog3, l, a);
    lut_encode(LutInput::SLog3SG3, l, b);
    CHECK(std::fabs(a[0] - b[0]) > 1e-3, "%g %g", a[0], b[0]);
  }
  // S-Gamut3.Cine keeps the white
  {
    double l[3] = {0.5, 0.5, 0.5}, o[3];
    lut_encode(LutInput::SLog3, l, o);
    CHECK(near(o[0], o[1], 1e-9) && near(o[1], o[2], 1e-9), "%g %g %g", o[0], o[1], o[2]);
  }
}

// a film's table written out as a .cube over the Cineon code (input cineon)
static std::string film_table_cube(const Table& t) {
  const int G = P::GRID;
  std::string s = "LUT_3D_SIZE " + std::to_string(G) + "\n";
  char b[96];
  for (size_t i = 0; i < (size_t)G * G * G; i++) {
    std::snprintf(b, sizeof b, "%.9g %.9g %.9g\n", t.v[i * 3] / 255.0, t.v[i * 3 + 1] / 255.0, t.v[i * 3 + 2] / 255.0);
    s += b;
  }
  return s;
}

static void test_table(const std::string& data, const std::string& tmp) {
  Film film = load_film(data, "portra400");
  Table ft = load_table(table_path(data, film));
  std::string text = film_table_cube(ft);
  // the film's own table, made back from a cineon .cube of it
  Table back = table_from_cube(parse_cube(text), LutInput::Cineon);
  double worst = 0;
  for (size_t i = 0; i < ft.v.size(); i++) worst = std::max(worst, (double)std::fabs(back.v[i] - ft.v[i]));
  CHECK(worst < 1e-4, "worst %g", worst);
  // an identity .cube on sRGB input gives the sRGB of the light at each point
  const double I[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, z[3] = {0, 0, 0};
  Table s = table_from_cube(parse_cube(affine_cube(2, I, z)), LutInput::SRGB);
  {
    // point (20, 20, 20): Cineon code 20/32 of 1023
    double code = 20.0 / 32 * 1023, x = std::pow(10.0, (code - 685) / 300), lin = (x - 0.0108) / (1 - 0.0108);
    double want = (lin <= 0.0031308 ? 12.92 * lin : 1.055 * std::pow(lin, 1 / 2.4) - 0.055) * 255;
    const int G = P::GRID;
    float got = s.v[(((size_t)20 * G + 20) * G + 20) * 3];
    CHECK(near(got, want, 1e-3), "%g vs %g", got, want);
  }

  // developing with the .cube of the film's own table gives the film's print
  std::string path = tmp + "/mfdev_test_portra400.cube";
  FILE* f = std::fopen(path.c_str(), "wb");
  CHECK(f != nullptr, "cannot write %s", path.c_str());
  if (!f) return;
  std::fwrite(text.data(), 1, text.size(), f);
  std::fclose(f);
  auto kept = lut_table(path, "cineon");
  CHECK(lut_table(path, "CINEON").get() == kept.get(), "kept");
  try {
    lut_table(path, "slog2");
    CHECK(false, "no error");
  } catch (const CubeError& e) {
    CHECK(e.code == "input", "%s", e.code.c_str());
  }
  const int W = 240, H = 160;
  RGBf lin(W, H);
  NpRng rng(11);
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++)
      for (int c = 0; c < 3; c++)
        lin.row(y)[x * 3 + c] = (float)(0.02 + 0.6 * x / W * (c == 0 ? 1.0 : c == 1 ? (double)y / H : 0.5) + 0.01 * rng.random());
  LinearInfo li;
  DevelopParams dp;
  dp.has_seed = true;
  dp.seed = 5;
  DevelopResult r1, r2;
  RGBf l1 = lin, l2 = lin;
  RGB8 a = develop("frame", l1, li, film, ft, dp, r1);
  RGB8 b = develop("frame", l2, li, film, *kept, dp, r2);
  size_t diff = 0;
  int maxd = 0;
  for (size_t i = 0; i < a.d.size(); i++)
    if (a.d[i] != b.d[i]) {
      diff++;
      maxd = std::max(maxd, std::abs((int)a.d[i] - (int)b.d[i]));
    }
  CHECK(maxd <= 1 && diff * 1000 < a.d.size(), "%zu of %zu values differ, at most by %d", diff, a.d.size(), maxd);
  std::printf("develop with the film's table as a .cube: %zu of %zu values differ (at most by %d)\n", diff, a.d.size(), maxd);
  std::remove(path.c_str());

  // the C interface
  mfdev_job* job = mfdev_job_new();
  std::string bad = tmp + "/mfdev_test_bad.cube";
  f = std::fopen(bad.c_str(), "wb");
  std::fputs("LUT_3D_SIZE 2\n0 0 0\n", f);
  std::fclose(f);
  CHECK(mfdev_lut_check(job, bad.c_str(), "srgb") == -1, "bad");
  CHECK(std::string(mfdev_job_info(job)) == "{\"error\": \"data_count\", \"line\": 0}", "%s", mfdev_job_info(job));
  f = std::fopen(bad.c_str(), "wb");
  std::fputs(affine_cube(2, I, z).c_str(), f);
  std::fclose(f);
  CHECK(mfdev_lut_check(job, bad.c_str(), "nope") == -1 &&
            std::string(mfdev_job_info(job)) == "{\"error\": \"input\", \"line\": 0}",
        "%s", mfdev_job_info(job));
  CHECK(mfdev_lut_check(job, bad.c_str(), "") == 0, "%s", mfdev_job_error(job));
  CHECK(std::string(mfdev_job_info(job)).find("\"title\": \"affine\", \"kind\": \"3d\", \"size\": 2") != std::string::npos,
        "%s", mfdev_job_info(job));
  CHECK(std::string(mfdev_lut_inputs()) == lut_inputs_json(), "%s", mfdev_lut_inputs());
  mfdev_job_free(job);
  std::remove(bad.c_str());
}

// a TIFF header with another make's magic, IFD0 with Make and an Exif IFD with DateTimeOriginal
static std::string tiff_like(uint16_t magic) {
  std::string b = "II";
  auto p16 = [&](uint16_t v) { b += (char)(v & 0xff); b += (char)(v >> 8); };
  auto p32 = [&](uint32_t v) { for (int i = 0; i < 4; i++) b += (char)((v >> (8 * i)) & 0xff); };
  p16(magic);
  p32(8);
  // IFD0 at 8: 2 entries -> 8 + 2 + 24 + 4 = 38; "Make" text at 38
  p16(2);
  p16(0x010F); p16(2); p32(6); p32(38);
  p16(0x8769); p16(4); p32(1); p32(44);
  p32(0);
  b += std::string("Maker", 5) + '\0';
  // Exif IFD at 44: 1 entry -> 44 + 2 + 12 + 4 = 62; the date at 62
  p16(1);
  p16(0x9003); p16(2); p32(20); p32(62);
  p32(0);
  b += std::string("2026:12:12 10:11:12", 19) + '\0';
  return b;
}

static void test_tags(const std::string& tmp) {
  struct { uint16_t magic; const char* what; } kinds[] = {{42, "TIFF"}, {0x4F52, "Olympus ORF"}, {0x5352, "Olympus ORF (RS)"},
                                                         {0x55, "Panasonic RW2"}};
  for (auto& k : kinds) {
    std::string path = tmp + "/mfdev_test_tags.raw";
    FILE* f = std::fopen(path.c_str(), "wb");
    std::string b = tiff_like(k.magic);
    std::fwrite(b.data(), 1, b.size(), f);
    std::fclose(f);
    RawTags t = read_raw_tags(path);
    CHECK(t.ok && t.ifd0.ascii(0x010F) == "Maker" && capture_time(t) == "2026-12-12 10:11:12", "%s: ok %d make '%s'",
          k.what, t.ok, t.ifd0.ascii(0x010F).c_str());
    std::remove(path.c_str());
  }
}

static void test_jpegs() {
  // a camera's JPEG (APP0, then a baseline frame) is shown; a DNG's lossless one is the frame itself
  const uint8_t base[] = {0xff, 0xd8, 0xff, 0xe0, 0x00, 0x04, 0x4a, 0x46, 0xff, 0xc0, 0x00, 0x04, 0, 0};
  const uint8_t prog[] = {0xff, 0xd8, 0xff, 0xc4, 0x00, 0x02, 0xff, 0xc2, 0x00, 0x02};
  const uint8_t lossless[] = {0xff, 0xd8, 0xff, 0xc3, 0x00, 0x02, 0x00, 0x00};
  const uint8_t none[] = {0xff, 0xd8, 0xff, 0xda, 0x00, 0x02};
  CHECK(viewable_jpeg(base, sizeof base), "baseline");
  CHECK(viewable_jpeg(prog, sizeof prog), "progressive");
  CHECK(!viewable_jpeg(lossless, sizeof lossless), "lossless");
  CHECK(!viewable_jpeg(none, sizeof none), "no frame");
  CHECK(!viewable_jpeg(base, 1), "short");
  // a RAW with DateTimeOriginal only (RW2, RWL): the print's DateTime is that, not the file's time
  RawTags t;
  t.ok = true;
  TiffEntry e;
  e.type = 2;
  std::string d = "2026:12:12 10:11:12";
  e.data.assign(d.begin(), d.end());
  e.data.push_back(0);
  e.count = (uint32_t)e.data.size();
  t.exif.e[0x9003] = e;
  std::vector<uint8_t> ex = make_exif(t, "film", "sw", "2000-01-01 00:00:00", 10, 10);
  std::string s(ex.begin(), ex.end());
  size_t a = s.find(d), b = a == std::string::npos ? a : s.find(d, a + 1);
  CHECK(a != std::string::npos && b != std::string::npos && s.find("2000:01:01") == std::string::npos, "dates");
}

static void test_film_wb() {
  // CIE illuminant A is a Planckian radiator at 2856 K: x 0.44757, y 0.40745 (CIE 15)
  double xyz[3];
  planck_xyz(2856, xyz);
  double s = xyz[0] + xyz[1] + xyz[2], x = xyz[0] / s, y = xyz[1] / s;
  CHECK(near(x, 0.44757, 1.5e-3) && near(y, 0.40745, 1.5e-3), "A: %.5f %.5f", x, y);
  // the Planckian locus at 6500 K: 0.3135, 0.3237; at 5500 K: 0.3323, 0.3410 (Kim et al., "Design of
  // advanced color temperature control system for HDTV applications", J. Korean Phys. Soc. 41, 2002)
  planck_xyz(6500, xyz);
  s = xyz[0] + xyz[1] + xyz[2];
  CHECK(near(xyz[0] / s, 0.3135, 1.5e-3) && near(xyz[1] / s, 0.3236, 1.5e-3), "6500: %.4f %.4f", xyz[0] / s, xyz[1] / s);
  planck_xyz(5500, xyz);
  s = xyz[0] + xyz[1] + xyz[2];
  CHECK(near(xyz[0] / s, 0.3323, 1.5e-3) && near(xyz[1] / s, 0.3410, 1.5e-3), "5500: %.4f %.4f", xyz[0] / s, xyz[1] / s);

  // a film's white: CIE daylight from 4000 K (D65, D50 and D55 at their nominal 6500, 5000, 5500 K:
  // CIE 15:2004), a Planckian radiator below
  struct { double k, x, y; } wp[] = {{6500, 0.31271, 0.32902}, {5000, 0.34567, 0.35850}, {5500, 0.33242, 0.34743}};
  for (auto& w : wp) {
    film_white_xyz(w.k, xyz);
    s = xyz[0] + xyz[1] + xyz[2];
    CHECK(near(xyz[0] / s, w.x, 2e-4) && near(xyz[1] / s, w.y, 2e-4), "%g K: %.5f %.5f", w.k, xyz[0] / s, xyz[1] / s);
  }
  double p3[3], f3[3];
  planck_xyz(3200, p3);
  film_white_xyz(3200, f3);
  CHECK(p3[0] == f3[0] && p3[2] == f3[2], "3200 K is Planckian");

  // a camera as LibRaw sets it up from its XYZ -> camera matrix (cam_xyz_coeff): rgb_cam the
  // inverse of the normalised camera <- sRGB, pre_mul one over the rows' sums (its D65 balance)
  const double cam_xyz[3][3] = {{0.6602, -0.0841, -0.0939}, {-0.4472, 1.2458, 0.2247}, {-0.0975, 0.2039, 0.6148}};
  const double xyz_rgb[3][3] = {{0.412453, 0.357580, 0.180423}, {0.212671, 0.715160, 0.072169}, {0.019334, 0.119193, 0.950227}};
  double A[3][3] = {}, N[3][3];
  float pre[4], rgb_cam[3][4] = {};
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++)
      for (int k = 0; k < 3; k++) A[i][j] += cam_xyz[i][k] * xyz_rgb[k][j];
  for (int i = 0; i < 3; i++) {
    double sum = A[i][0] + A[i][1] + A[i][2];
    for (int j = 0; j < 3; j++) N[i][j] = A[i][j] / sum;
    pre[i] = (float)(1 / sum);
  }
  pre[3] = pre[1];
  {
    const auto& m = N;
    double d = m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
               m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
    double r[3][3] = {{(m[1][1] * m[2][2] - m[1][2] * m[2][1]) / d, (m[0][2] * m[2][1] - m[0][1] * m[2][2]) / d,
                       (m[0][1] * m[1][2] - m[0][2] * m[1][1]) / d},
                      {(m[1][2] * m[2][0] - m[1][0] * m[2][2]) / d, (m[0][0] * m[2][2] - m[0][2] * m[2][0]) / d,
                       (m[0][2] * m[1][0] - m[0][0] * m[1][2]) / d},
                      {(m[1][0] * m[2][1] - m[1][1] * m[2][0]) / d, (m[0][1] * m[2][0] - m[0][0] * m[2][1]) / d,
                       (m[0][0] * m[1][1] - m[0][1] * m[1][0]) / d}};
    for (int i = 0; i < 3; i++)
      for (int j = 0; j < 3; j++) rgb_cam[i][j] = (float)r[i][j];
  }
  double mul[3];
  // D65 white: LibRaw's own daylight balance
  const double d65[3] = {0.95047, 1.0, 1.08883};
  CHECK(film_wb_mul(rgb_cam, pre, d65, mul), "d65");
  CHECK(near(mul[0], pre[0] / pre[1], 1e-4) && near(mul[2], pre[2] / pre[1], 1e-4) && mul[1] == 1, "%g %g vs %g %g", mul[0],
        mul[2], pre[0] / pre[1], pre[2] / pre[1]);
  // 3200 K light through the camera, balanced: grey
  planck_xyz(3200, xyz);
  CHECK(film_wb_mul(rgb_cam, pre, xyz, mul), "3200");
  double raw[3];
  for (int i = 0; i < 3; i++) raw[i] = (cam_xyz[i][0] * xyz[0] + cam_xyz[i][1] * xyz[1] + cam_xyz[i][2] * xyz[2]) * mul[i];
  CHECK(near(raw[0], raw[1], 1e-4 * raw[1]) && near(raw[2], raw[1], 1e-4 * raw[1]), "%g %g %g", raw[0], raw[1], raw[2]);
  CHECK(mul[2] > pre[2] / pre[1], "tungsten needs more blue: %g", mul[2]);
  float bad[3][4] = {};
  CHECK(!film_wb_mul(bad, pre, xyz, mul), "no matrix");
}

static void test_profile(const std::string& data) {
  auto err = [](const char* js) -> std::string {
    try {
      profile_from_json(Json::parse(js));
    } catch (const std::exception& e) {
      return e.what();
    }
    return "";
  };
  CHECK(err("{}") == "" && err("{\"grain_size\": 0.25, \"kelvin\": 12000}") == "", "in range");
  CHECK(err("{\"grain_size\": 0.2}") == "profile: grain_size must be a number from 0.25 to 4", "%s", err("{\"grain_size\": 0.2}").c_str());
  CHECK(err("{\"grain_amount\": -1}") != "" && err("{\"halation\": 4.5}") != "" && err("{\"softness\": \"x\"}") != "" &&
            err("{\"kelvin\": 1500}") != "",
        "out of range");
  CHECK(profile_limits_json() ==
            "{\"grain_size\": [0.25, 4], \"grain_amount\": [0, 4], \"halation\": [0, 4], \"softness\": [0, 4], \"kelvin\": [2000, 12000]}",
        "%s", profile_limits_json().c_str());
  Film base = load_film(data, "portra400"), f = base;
  apply_profile(f, profile_from_json(Json::parse("{}")));
  CHECK(f.grain == base.grain && f.grain_size == base.grain_size && f.halation == base.halation && f.soft == base.soft, "absent");
  apply_profile(f, profile_from_json(Json::parse("{\"grain_size\": 2, \"grain_amount\": 0.5, \"halation\": 0, \"softness\": 1.5}")));
  CHECK(f.grain_size == base.grain_size * 2 && f.grain == base.grain * 0.5 && f.halation == 0 && f.soft == base.soft * 1.5, "scaled");
  f = base;
  apply_profile(f, profile_from_json(Json::parse("{\"no_grain\": true}")));
  CHECK(f.grain == 0 && f.halation == base.halation, "no grain");
  CHECK(base.kelvin == 5500, "kelvin %g", base.kelvin);
  CHECK(profile_kelvin(profile_from_json(Json::parse("{}")), base) == 0, "camera");
  CHECK(profile_kelvin(profile_from_json(Json::parse("{\"film_wb\": true}")), base) == 5500, "film");
  CHECK(profile_kelvin(profile_from_json(Json::parse("{\"film_wb\": true, \"kelvin\": 3200}")), base) == 3200, "own");
  CHECK(std::string(mfdev_profile_limits()) == profile_limits_json(), "C");
}

// ------------------------------------------------------------------ the photographic papers

static void test_papers(const std::string& data) {
  const std::vector<Paper> all = load_papers(data);
  int refs[2] = {0, 0}, n[2] = {0, 0};
  for (const Paper& p : all) n[p.kind == "colour"]++, refs[p.kind == "colour"] += p.reference;
  CHECK(n[0] == 9 && n[1] == 5 && refs[0] == 1 && refs[1] == 1, "%d and %d papers, %d and %d references", n[0], n[1], refs[0], refs[1]);
  const Film hp5 = load_film(data, "hp5"), portra = load_film(data, "portra400"), slide = load_film(data, "velvia50"),
             xp2 = load_film(data, "xp2");
  CHECK(paper_kind(hp5) == "bw" && paper_kind(xp2) == "bw" && paper_kind(portra) == "colour" && paper_kind(slide).empty(), "the kinds");
  const Table bw = load_table(table_path(data, hp5)), col = load_table(table_path(data, portra));
  PaperTones t;
  // no paper, or the one the table is printed on already: no step at all
  CHECK(!paper_for(data, "", hp5, bw, t) && !paper_for(data, "ilford-multigrade-iv-rc", hp5, bw, t) &&
            !paper_for(data, "kodak-portra-endura", portra, col, t) && !paper_for(data, "", slide, bw, t),
        "the film's own paper");
  auto err = [&](const char* key, const Film& f) -> std::string {
    try {
      paper_for(data, key, f, bw, t);
    } catch (const std::exception& e) {
      return e.what();
    }
    return "";
  };
  CHECK(err("no-such-paper", hp5) == "no paper no-such-paper", "%s", err("no-such-paper", hp5).c_str());
  CHECK(err("kodak-endura-premier", hp5) != "" && err("kodak-azo", portra) != "" && err("kodak-azo", slide) != "", "not for the film");
  std::string title;
  CHECK(paper_for(data, "kodak-ektalure", hp5, bw, t, &title) && title == "KODAK Ektalure", "%s", title.c_str());
  // every paper: a tone never gets darker as the reference's gets lighter, never steeper than PAPER_SLOPE_MAX (a tint
  // adds a little), the mid grey stays where it was and the white is white
  double ektalure = 0, polymax = 255;
  for (const Paper& p : all) {
    if (p.reference) continue;
    const bool c3 = p.kind == "colour";
    const Table& tab = c3 ? col : bw;
    CHECK(paper_for(data, p.key, c3 ? portra : hp5, tab, t), "%s", p.key.c_str());
    for (int c = 0; c < 3; c++) {
      double steepest = 0;
      bool up = true;
      for (int i = 1; i < 256; i++) {
        const double d = t.at(c, (float)i) - t.at(c, (float)(i - 1));
        up = up && d >= -1e-3;
        steepest = std::max(steepest, d);
      }
      CHECK(up && steepest < P::PAPER_SLOPE_MAX * 1.06, "%s, colour %d: steepest %g", p.key.c_str(), c, steepest);
      CHECK(c != 1 || std::fabs(t.at(c, 118) - 118) < 6, "%s: mid grey %g", p.key.c_str(), t.at(c, 118));
      CHECK(c3 || p.tint_white[1] != 0 || std::fabs(t.at(c, 243) - 243) < 1.5, "%s: white %g", p.key.c_str(), t.at(c, 243));
    }
    if (p.key == "kodak-ektalure") {
      ektalure = t.at(1, 8);
      CHECK(t.at(0, 200) > t.at(1, 200) + 2 && t.at(1, 200) > t.at(2, 200) + 4, "a warm paper");
    }
    if (p.key == "ilford-multigrade-rc-cooltone") CHECK(t.at(2, 120) > t.at(0, 120) + 1, "a cool paper");
    if (p.key == "kodak-polymax-fine-art") {
      polymax = t.at(1, 8);
      CHECK(t.at(0, 120) == t.at(1, 120) && t.at(1, 120) == t.at(2, 120), "a neutral paper");
    }
  }
  CHECK(ektalure > 30 && polymax < 7, "the shallow black %g, the deep one %g", ektalure, polymax);
  // in the darkroom: without grain the print is the reference's print through the tones; with it, the grain goes
  // through the paper's slope
  const int W = 240, H = 160;
  RGBf img(W, H);
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++)
      for (int c = 0; c < 3; c++) img.d[(size_t)(y * W + x) * 3 + c] = (float)std::pow(2.0, -9 + 10.0 * x / (W - 1));
  LinearInfo li;
  DevelopResult r;
  auto print = [&](bool grain, const PaperTones* paper, bool border) {
    Film f = hp5;
    if (!grain) f.grain = 0;
    DevelopParams o;
    o.has_seed = true, o.seed = 5, o.paper = paper, o.border = border;
    RGBf a = img;
    return develop("frame", a, li, f, bw, o, r);
  };
  paper_for(data, "ilford-multigrade-fb-classic", hp5, bw, t);
  const RGB8 plain = print(false, nullptr, false), on = print(false, &t, false);
  double worst = 0;
  for (size_t i = 0; i < plain.d.size(); i++) {
    // the reference's print is rounded: its tone is known to half a level
    const double lo = t.at((int)(i % 3), plain.d[i] - 0.5f), hi = t.at((int)(i % 3), plain.d[i] + 0.5f);
    worst = std::max(worst, std::max(lo - 0.51 - on.d[i], on.d[i] - hi - 0.51));
  }
  CHECK(worst <= 0, "off by %g", worst);
  // the spread of the grain where FB Classic is steep, the reference's tones 70 to 90, against the reference's
  const RGB8 ga = print(true, nullptr, false), gb = print(true, &t, false);
  double sa = 0, sb = 0;
  for (size_t i = 1; i < plain.d.size(); i += 3)
    if (plain.d[i] >= 70 && plain.d[i] <= 90) sa += std::pow(ga.d[i] - plain.d[i], 2), sb += std::pow(gb.d[i] - on.d[i], 2);
  CHECK(sa > 0 && std::sqrt(sb / sa) > 1.3 && std::sqrt(sb / sa) < 2.2, "the grain there x%g", std::sqrt(sb / sa));
  // the film's border is as black as the paper
  paper_for(data, "kodak-ektalure", hp5, bw, t);
  const RGB8 e = print(false, &t, true);
  CHECK(e.d[1] == (uint8_t)t.at(1, P::BORDER_BLACK) && e.d[0] > e.d[2], "the border %d", e.d[1]);
  // the options of the C interface, and the tones for the apps' choice
  CHECK(profile_from_json(Json::parse("{\"paper\": \"kodak-azo\"}")).paper == "kodak-azo", "the option");
  const Json j = Json::parse(papers_json(data, hp5, bw));
  CHECK(j.string("kind", "") == "bw" && j["papers"].obj.size() == 9, "%zu papers", j["papers"].obj.size());
  const Json &ref = j["papers"]["ilford-multigrade-iv-rc"], &ek = j["papers"]["kodak-ektalure"];
  CHECK(ref.arr.size() == 3 && ref.arr[0].arr.size() == 256 && ref.arr[0].arr[77].num == 77, "the reference as it is");
  CHECK(near(ek.arr[1].arr[120].num, t.at(1, 120), 0.006), "%g", ek.arr[1].arr[120].num);
  CHECK(papers_json(data, slide, bw) == "{\"kind\": \"\", \"papers\": {}}", "a slide");
}

// ------------------------------------------------------------------ the preview's half-size read

// A small DNG as a camera writes one: uncompressed 16-bit photosites behind an RGGB colour filter
// (or none: mono), W x H with the sensor's margins (ActiveArea: top, left, bottom, right), the
// camera's crop (DefaultCropOrigin x, y and DefaultCropSize w, h, in the active area) and the
// orientation tag. value(x, y) is each photosite, counted from the active area's corner.
static std::string make_dng(int W, int H, const int active[4], const int crop[4], int orientation,
                            const std::function<uint16_t(int, int)>& value, bool mono = false) {
  struct Entry {
    uint16_t tag, type;
    uint32_t count;
    std::string data;  // little-endian, as many bytes as the type and count take
  };
  std::vector<Entry> es;
  auto le = [](uint32_t v, int n) {
    std::string b;
    for (int i = 0; i < n; i++) b += (char)((v >> (8 * i)) & 0xff);
    return b;
  };
  auto shorts = [&](uint16_t tag, std::vector<uint32_t> v) {
    std::string d;
    for (uint32_t x : v) d += le(x, 2);
    es.push_back({tag, 3, (uint32_t)v.size(), d});
  };
  auto longs = [&](uint16_t tag, std::vector<uint32_t> v) {
    std::string d;
    for (uint32_t x : v) d += le(x, 4);
    es.push_back({tag, 4, (uint32_t)v.size(), d});
  };
  auto ascii = [&](uint16_t tag, const std::string& t) { es.push_back({tag, 2, (uint32_t)t.size() + 1, t + '\0'}); };
  auto rationals = [&](uint16_t tag, uint16_t type, std::vector<int32_t> num, int32_t den) {
    std::string d;
    for (int32_t x : num) d += le((uint32_t)x, 4) + le((uint32_t)den, 4);
    es.push_back({tag, type, (uint32_t)num.size(), d});
  };
  std::string pix;
  pix.reserve((size_t)W * H * 2);
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++) pix += le(value(x - active[1], y - active[0]), 2);
  const uint32_t strip = 0;  // filled in below
  longs(254, {0});
  longs(256, {(uint32_t)W});
  longs(257, {(uint32_t)H});
  shorts(258, {16});
  shorts(259, {1});
  shorts(262, {mono ? 34892u : 32803u});
  ascii(271, "Enlarger");
  ascii(272, "Test");
  longs(273, {strip});
  shorts(274, {(uint32_t)orientation});
  shorts(277, {1});
  longs(278, {(uint32_t)H});
  longs(279, {(uint32_t)pix.size()});
  shorts(284, {1});
  if (!mono) {
    shorts(33421, {2, 2});
    es.push_back({33422, 1, 4, std::string("\x00\x01\x01\x02", 4)});
  }
  es.push_back({50706, 1, 4, std::string("\x01\x04\x00\x00", 4)});
  ascii(50708, "Enlarger Test");
  longs(50714, {0});
  longs(50717, {65535});
  longs(50719, {(uint32_t)crop[0], (uint32_t)crop[1]});
  longs(50720, {(uint32_t)crop[2], (uint32_t)crop[3]});
  if (!mono) {
    rationals(50721, 10, {10000, 0, 0, 0, 10000, 0, 0, 0, 10000}, 10000);
    rationals(50728, 5, {1, 1, 1}, 1);
  }
  shorts(50778, {21});
  longs(50829, {(uint32_t)active[0], (uint32_t)active[1], (uint32_t)active[2], (uint32_t)active[3]});
  // IFD at 8; the values that do not fit in 4 bytes after it, then the photosites
  std::string b = "II" + le(42, 2) + le(8, 4);
  uint32_t ifd_end = 8 + 2 + 12 * (uint32_t)es.size() + 4, at = ifd_end;
  std::string extra, ifd = le((uint32_t)es.size(), 2);
  std::vector<uint32_t> where(es.size());
  for (size_t i = 0; i < es.size(); i++)
    if (es[i].data.size() > 4) {
      where[i] = at;
      extra += es[i].data;
      if (extra.size() % 2) extra += '\0';
      at = ifd_end + (uint32_t)extra.size();
    }
  const uint32_t pix_at = at;
  for (size_t i = 0; i < es.size(); i++) {
    Entry& e = es[i];
    if (e.tag == 273) e.data = le(pix_at, 4);
    ifd += le(e.tag, 2) + le(e.type, 2) + le(e.count, 4);
    ifd += e.data.size() > 4 ? le(where[i], 4) : e.data + std::string(4 - e.data.size(), '\0');
  }
  ifd += le(0, 4);
  return b + ifd + extra + pix;
}

static void write_file(const std::string& path, const std::string& bytes) {
  FILE* f = std::fopen(path.c_str(), "wb");
  std::fwrite(bytes.data(), 1, bytes.size(), f);
  std::fclose(f);
}

// the centre of the picture's bright part (green above half its range), in pixels
static void bright_centre(const RGBf& img, double& cx, double& cy) {
  double sx = 0, sy = 0, n = 0;
  for (int y = 0; y < img.h; y++)
    for (int x = 0; x < img.w; x++)
      if (img.row(y)[x * 3 + 1] > 0.5f) {
        sx += x + 0.5;
        sy += y + 0.5;
        n++;
      }
  cx = n ? sx / n : -1;
  cy = n ? sy / n : -1;
}

static double mean_diff(const RGBf& a, const RGBf& b) {
  if (a.w != b.w || a.h != b.h) return 1e9;
  double s = 0;
  for (size_t i = 0; i < a.d.size(); i++) s += std::fabs(a.d[i] - b.d[i]);
  return s / (double)a.d.size();
}

static void test_frame_crop() {
  // the M-Film camera's CR2 (5D Mark II class): the crop is the frame, at half size halved
  FrameCrop c = frame_crop(5496, 3670, 168, 56, 5472, 3648, 156, 44, 0, 0);
  CHECK(c.x0 == 12 && c.y0 == 12 && c.w == 5472 && c.h == 3648, "full %d %d %d %d", c.x0, c.y0, c.w, c.h);
  c = frame_crop(2748, 1835, 168, 56, 5472, 3648, 156, 44, 0, 1);
  CHECK(c.x0 == 6 && c.y0 == 6 && c.w == 2736 && c.h == 1824, "half %d %d %d %d", c.x0, c.y0, c.w, c.h);
  // an odd offset: the block it starts in
  c = frame_crop(100, 80, 13, 9, 150, 120, 0, 0, 0, 1);
  CHECK(c.x0 == 6 && c.y0 == 4 && c.w == 75 && c.h == 60, "odd %d %d %d %d", c.x0, c.y0, c.w, c.h);
  // a crop before the margins or past the picture: the whole picture
  c = frame_crop(100, 80, 2, 2, 150, 120, 4, 4, 0, 1);
  CHECK(c.x0 == 0 && c.y0 == 0 && c.w == 100 && c.h == 80, "before %d %d %d %d", c.x0, c.y0, c.w, c.h);
  c = frame_crop(100, 80, 10, 10, 200, 160, 0, 0, 0, 1);
  CHECK(c.x0 == 0 && c.y0 == 0 && c.w == 100 && c.h == 80, "past %d %d %d %d", c.x0, c.y0, c.w, c.h);
  // turned on its side: the camera's size, turned, in the middle
  c = frame_crop(1835, 2748, 168, 56, 5472, 3648, 156, 44, 6, 1);
  CHECK(c.x0 == 5 && c.y0 == 6 && c.w == 1824 && c.h == 2736, "side %d %d %d %d", c.x0, c.y0, c.w, c.h);
  c = frame_crop(3670, 5496, 168, 56, 5472, 3648, 156, 44, 6, 0);
  CHECK(c.x0 == 11 && c.y0 == 12 && c.w == 3648 && c.h == 5472, "side full %d %d %d %d", c.x0, c.y0, c.w, c.h);
  // no crop
  c = frame_crop(100, 80, 0, 0, 0, 0, 4, 4, 0, 1);
  CHECK(c.x0 == 0 && c.y0 == 0 && c.w == 100 && c.h == 80, "none");
}

static void test_half_read(const std::string& tmp) {
  test_frame_crop();
  // 192 x 128 active (margins: 4 above, 6 left), the camera's crop 160 x 108 from (10, 6) in it;
  // a grey ramp with a bright square whose place shows a crop out of step
  const int active[4] = {4, 6, 132, 198}, crop[4] = {10, 6, 160, 108};
  auto value = [](int x, int y) -> uint16_t {
    if (x < 0 || y < 0) return 0;
    if (x >= 100 && x < 120 && y >= 40 && y < 60) return 60000;
    return (uint16_t)(4000 + 60 * x + 40 * y);
  };
  struct Case {
    const char* name;
    int orientation;
    bool mono;
    int fw, fh;  // the frame's size read whole
  } cases[] = {{"landscape", 1, false, 160, 108}, {"portrait", 6, false, 108, 160}, {"mono", 1, true, 160, 108}};
  for (const Case& k : cases) {
    std::string path = tmp + "/mfdev_test_half.dng";
    write_file(path, make_dng(204, 136, active, crop, k.orientation, value, k.mono));
    LinearInfo fi, hi;
    RGBf full, half;
    try {
      full = linear(path, demosaic_code("LINEAR"), fi, {}, 0, false);
      half = linear(path, demosaic_code("LINEAR"), hi, {}, 0, true);
    } catch (const std::exception& e) {
      CHECK(false, "%s: %s", k.name, e.what());
      continue;
    }
    CHECK(full.w == k.fw && full.h == k.fh, "%s full %dx%d", k.name, full.w, full.h);
    // the print's size from the tags: the frame read whole, from a RAW just read (kept) and from one not read yet
    {
      std::string other = tmp + "/mfdev_test_size_" + k.name + ".dng";
      write_file(other, make_dng(204, 136, active, crop, k.orientation, value, k.mono));
      for (const std::string& p : {path, other}) {
        int32_t sw = 0, sh = 0, sb = -1;
        CHECK(mfdev_frame_size(p.c_str(), &sw, &sh, &sb) == 0 && sw == k.fw && sh == k.fh &&
                  sb == border_width(k.fw / P::FULL_W),
              "%s frame size %dx%d %d", k.name, sw, sh, sb);
      }
      std::remove(other.c_str());
    }
    if (k.mono) {
      // nothing to bin: read whole
      CHECK(half.w == full.w && half.h == full.h, "%s half %dx%d", k.name, half.w, half.h);
      std::remove(path.c_str());
      continue;
    }
    CHECK(half.w == k.fw / 2 && half.h == k.fh / 2, "%s half %dx%d", k.name, half.w, half.h);
    CHECK(near(hi.clip, fi.clip, 1e-12) && near(hi.black, fi.black, 0) && near(hi.white, fi.white, 0), "%s info", k.name);
    // the same frame: the whole read shrunk to half matches the half read, the square in its place
    RGBf small = shrink(full, half.w, half.h);
    double fx, fy, hx, hy;
    bright_centre(small, fx, fy);
    bright_centre(half, hx, hy);
    CHECK(fx > 0 && near(fx, hx, 0.75) && near(fy, hy, 0.75), "%s square at %.2f,%.2f / %.2f,%.2f", k.name, fx, fy, hx, hy);
    CHECK(mean_diff(small, half) < 0.01, "%s mean diff %.4f", k.name, mean_diff(small, half));
    // the preview: from the half read when it is big enough, else from the whole one, shrunk alike
    LinearInfo pi;
    RGBf pv = preview_linear(path, 60, 0, pi);
    int pw = half.w >= half.h ? 60 : (int)pyround(60.0 * half.w / half.h);
    RGBf want = shrink(half, pw, (int)pyround((double)half.h * pw / half.w));
    CHECK(pv.w == want.w && pv.h == want.h && pv.d == want.d, "%s preview 60: %dx%d", k.name, pv.w, pv.h);
    pv = preview_linear(path, 100, 0, pi);
    pw = full.w >= full.h ? 100 : (int)pyround(100.0 * full.w / full.h);
    want = shrink(full, pw, (int)pyround((double)full.h * pw / full.w));
    CHECK(pv.w == want.w && pv.h == want.h && pv.d == want.d, "%s preview 100: %dx%d", k.name, pv.w, pv.h);
    std::remove(path.c_str());
  }

  // the border as develop adds it (70 px a side on the 650D's 5184), and no size for what is not a RAW
  CHECK(border_width(1.0) == 70 && border_width(2592 / P::FULL_W) == 35, "border %d", border_width(1.0));
  {
    std::string junk = tmp + "/mfdev_test_size.txt";
    write_file(junk, "not a RAW");
    int32_t sw = 1, sh = 1, sb = 1;
    CHECK(mfdev_frame_size(junk.c_str(), &sw, &sh, &sb) == -1 && sw == 0 && sh == 0 && sb == 0, "junk size");
    std::remove(junk.c_str());
  }

  // the C interface: the picture, and a read cancelled before it starts
  std::string path = tmp + "/mfdev_test_half.dng";
  write_file(path, make_dng(204, 136, active, crop, 1, value));
  mfdev_job* job = mfdev_job_new();
  int32_t w = 0, h = 0, bps = 0;
  CHECK(mfdev_preview_linear(job, path.c_str(), 60, 0) == 0, "%s", mfdev_job_error(job));
  const void* px = mfdev_job_pixels(job, &w, &h, &bps);
  CHECK(px && w == 60 && h == 40 && bps == 4, "C %dx%d %d", w, h, bps);
  CHECK(std::string(mfdev_job_info(job)).find("\"clip\": ") != std::string::npos, "%s", mfdev_job_info(job));
  mfdev_job_free(job);
  job = mfdev_job_new();
  mfdev_job_cancel(job);
  CHECK(mfdev_preview_linear(job, path.c_str(), 60, 0) == -2 && std::string(mfdev_job_stage(job)) == "cancelled",
        "cancel: %s", mfdev_job_stage(job));
  mfdev_job_free(job);

  // several reads at once on threads of their own come out as one alone does
  LinearInfo one;
  RGBf alone = preview_linear(path, 60, 0, one);
  mfdev_set_raw_threads(3);
  std::vector<RGBf> got(6);
  std::vector<std::thread> th;
  for (int i = 0; i < 6; i++)
    th.emplace_back([&, i] {
      LinearInfo li;
      got[i] = preview_linear(path, 60, 0, li);
    });
  for (auto& t : th) t.join();
  bool same = true;
  for (const RGBf& g : got) same = same && g.d == alone.d;
  CHECK(same, "reads at once");
  std::remove(path.c_str());
}

// the phone's prefetch: the frame kept for its preview without developing it, and the preview the same
static void test_prefetch(const std::string& data, const std::string& tmp) {
  const int active[4] = {4, 6, 132, 198}, crop[4] = {10, 6, 160, 108};
  auto value = [](int x, int y) -> uint16_t { return (uint16_t)(x < 0 || y < 0 ? 0 : 4000 + 90 * x + 70 * y); };
  std::string path = tmp + "/mfdev_test_prefetch.dng";
  write_file(path, make_dng(204, 136, active, crop, 1, value));
  const std::string opts = "{\"film\": \"portra400\", \"long_edge\": 60, \"film_wb\": true, \"data_dir\": " + json_str(data) + "}";
  mfdev_job* job = mfdev_job_new();
  // cancelled: nothing kept
  mfdev_job_cancel(job);
  CHECK(mfdev_preview_prefetch(job, path.c_str(), opts.c_str()) == -2, "cancel: %s", mfdev_job_error(job));
  mfdev_job_free(job);
  job = mfdev_job_new();
  CHECK(mfdev_preview_prefetch(job, path.c_str(), opts.c_str()) == 0 &&
        std::string(mfdev_job_info(job)) == "{\"read\": true}", "first: %s %s", mfdev_job_error(job), mfdev_job_info(job));
  CHECK(mfdev_preview_prefetch(job, path.c_str(), opts.c_str()) == 0 &&
        std::string(mfdev_job_info(job)) == "{\"read\": false}", "again: %s", mfdev_job_info(job));
  // another white balance is another picture: read
  const std::string cam = "{\"film\": \"portra400\", \"long_edge\": 60, \"data_dir\": " + json_str(data) + "}";
  CHECK(mfdev_preview_prefetch(job, path.c_str(), cam.c_str()) == 0 &&
        std::string(mfdev_job_info(job)) == "{\"read\": true}", "camera wb: %s", mfdev_job_info(job));
  mfdev_job_free(job);
  // the preview from the kept frame is the one read anew
  const std::string pv = "{\"film\": \"portra400\", \"ev\": 0.5, \"long_edge\": 60, \"film_wb\": true, \"data_dir\": " + json_str(data) + "}";
  job = mfdev_job_new();
  CHECK(mfdev_preview_opts(job, path.c_str(), pv.c_str()) == 0, "%s", mfdev_job_error(job));
  int32_t w = 0, h = 0, b = 0;
  const uint8_t* px = (const uint8_t*)mfdev_job_pixels(job, &w, &h, &b);
  std::vector<uint8_t> kept(px, px + (size_t)w * h * 3);
  mfdev_job_free(job);
  Profile prof = profile_from_json(Json::parse("{\"film_wb\": true}"));
  Film film = load_film(data, "portra400");
  LinearInfo li;
  RGBf lin = preview_linear(path, 60, profile_kelvin(prof, film), li);
  apply_profile(film, prof);
  DevelopParams dp;
  dp.ev_offset = 0.5;
  DevelopResult res;
  RGB8 fresh = develop(path, lin, li, film, film_or_lut_table(table_path(data, film), "", "", CUBE_MAX_3D), dp, res);
  CHECK(fresh.w == w && fresh.h == h && fresh.d == kept, "preview from the kept frame");
  // a preview and the prefetch of one frame at once: both done, the frame kept once
  std::string path2 = tmp + "/mfdev_test_prefetch2.dng";
  write_file(path2, make_dng(204, 136, active, crop, 6, value));
  int32_t rp = -9, rv = -9;
  std::string info;
  std::thread a([&] {
    mfdev_job* j = mfdev_job_new();
    rp = mfdev_preview_prefetch(j, path2.c_str(), opts.c_str());
    mfdev_job_free(j);
  });
  std::thread c([&] {
    mfdev_job* j = mfdev_job_new();
    rv = mfdev_preview_opts(j, path2.c_str(), pv.c_str());
    mfdev_job_free(j);
  });
  a.join();
  c.join();
  job = mfdev_job_new();
  CHECK(rp == 0 && rv == 0 && mfdev_preview_prefetch(job, path2.c_str(), opts.c_str()) == 0 &&
        std::string(mfdev_job_info(job)) == "{\"read\": false}", "at once: %d %d %s", rp, rv, mfdev_job_info(job));
  mfdev_job_free(job);
  std::remove(path.c_str());
  std::remove(path2.c_str());
}

// where the checks write their files: TMPDIR (TEMP on Windows), else /tmp
static std::string tmp_dir() {
  for (const char* v : {"TMPDIR", "TEMP", "TMP"})
    if (const char* d = std::getenv(v)) return d;
  return "/tmp";
}

int main(int argc, char** argv) {
  if (argc < 2) {
    std::fprintf(stderr, "usage: mfdev_test DATA_DIR [TMP_DIR]\n");
    return 2;
  }
  std::string data = argv[1];
  std::string tmp = argc > 2 ? argv[2] : tmp_dir();
  test_parse();
  test_apply();
  test_sizes(tmp);
  test_encodings();
  test_table(data, tmp);
  test_tags(tmp);
  test_jpegs();
  test_film_wb();
  test_profile(data);
  test_papers(data);
  test_prefetch(data, tmp);
  test_half_read(tmp);
  std::printf("mfdev_test: %d passed, %d failed\n", g_pass, g_fail);
  return g_fail ? 1 : 0;
}
