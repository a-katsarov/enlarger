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

#include <array>
#include <chrono>

#include <cmath>
#include <filesystem>
#include <functional>
#include <thread>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

#include "darkroom.h"
#include "engine.h"
#include "exif.h"
#include "filter.h"
#include "grain.h"
#include "lut.h"
#include "mfdev.h"
#include "nprandom.h"
#include "paper.h"
#include "pil.h"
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

static void write_file(const std::string& path, const std::string& bytes) {
  FILE* f = std::fopen(path.c_str(), "wb");
  std::fwrite(bytes.data(), 1, bytes.size(), f);
  std::fclose(f);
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
  // and back: the light of these multipliers (McCamy's formula is within 40 K of the temperature here)
  for (double k : {2850.0, 3400.0, 5500.0, 6500.0, 7500.0}) {
    film_white_xyz(k, xyz);
    CHECK(film_wb_mul(rgb_cam, pre, xyz, mul) && near(wb_kelvin(rgb_cam, pre, mul), k, 40), "%g K: %g", k, wb_kelvin(rgb_cam, pre, mul));
  }
  const double none[3] = {0, 1, 1};
  CHECK(wb_kelvin(rgb_cam, pre, none) == 0 && wb_kelvin(bad, pre, mul) == 0, "no light");
  // the matrix from one balance to another: a grey under the light wanted, developed with the other's multipliers
  double warm[3], day[3], m[3][3];
  film_white_xyz(3200, xyz);
  film_wb_mul(rgb_cam, pre, xyz, warm);
  film_white_xyz(5500, xyz);
  film_wb_mul(rgb_cam, pre, xyz, day);
  CHECK(wb_matrix(rgb_cam, day, warm, m), "a matrix");
  double seen[3], back[3];
  for (int i = 0; i < 3; i++) {
    seen[i] = 0;
    for (int c = 0; c < 3; c++) seen[i] += rgb_cam[i][c] * day[c] / warm[c];
  }
  for (int i = 0; i < 3; i++) back[i] = m[i][0] * seen[0] + m[i][1] * seen[1] + m[i][2] * seen[2];
  CHECK(seen[0] > 1.5 * seen[2] && near(back[0], back[1], 1e-5) && near(back[2], back[1], 1e-5), "%g %g %g from %g %g %g", back[0], back[1],
        back[2], seen[0], seen[1], seen[2]);
  CHECK(!wb_matrix(bad, day, warm, m) && !wb_matrix(rgb_cam, none, warm, m), "no matrix there");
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
  CHECK(f.table_size == 2 && f.table_amount == 0.5, "the grain of its layers: %g %g", f.table_size, f.table_amount);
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

// ------------------------------------------------------------------ the colour filters

// one pixel through a filter: what its channels are multiplied by
static double through(const FilterTable& t, const float rgb[3], const LinearInfo& li, double top = 1e9) {
  RGBf a(1, 1);
  for (int c = 0; c < 3; c++) a.d[c] = rgb[c];
  through_filter(a, t, li, top);
  const int c = rgb[0] >= rgb[1] && rgb[0] >= rgb[2] ? 0 : rgb[1] >= rgb[2] ? 1 : 2;
  return a.d[c] / rgb[c];
}

// the reading of the two files, on small ones made here: 2 groups, 2 lights, 3 x 3 nodes, 2 filters
static void test_filter_file(const std::string& tmp) {
  const std::string dir = tmp + "/filters";
  std::filesystem::create_directories(dir);
  const std::string about = R"({"format": 1, "scale": 1000, "n": 3, "dark": 1e-6, "domain": {"u_min": 0.2, "u_max": 0.6, "v_min": 0.1, "v_max": 0.5},
    "basis": [[1, 0, 0], [0, 1, 0], [0, 0, 1]], "lights": [{"key": "a", "kelvin": 2500}, {"key": "b", "kelvin": 5000}],
    "groups": ["one", "two"], "films": {"early": "one", "late": "two", "lost": "three"},
    "filters": [{"key": "8", "name": "yellow", "factor": 2}, {"key": "collodion", "name": "wet collodion", "factor": 1}]})";
  // the value of a node: another number for each group, light, row, column and filter
  auto value = [](int g, int l, int i, int j, int f) { return -(1000 * g + 500 * l + 100 * i + 10 * j + 3 * f) + 700; };
  std::string bin;
  for (int g = 0; g < 2; g++)
    for (int l = 0; l < 2; l++)
      for (int i = 0; i < 3; i++)
        for (int j = 0; j < 3; j++)
          for (int f = 0; f < 2; f++) {
            const uint16_t v = (uint16_t)(int16_t)value(g, l, i, j, f);
            bin += (char)(v & 255), bin += (char)(v >> 8);
          }
  auto files = [&](const std::string& json, const std::string& b) {
    write_file(dir + "/filters.json", json);
    write_file(dir + "/filters.bin", b);
  };
  files(about, bin);
  Film film;
  film.key = "late", film.mono = 1;
  FilterTable t;
  Filter which;
  CHECK(filter_for(dir, "collodion", film, t, &which) && which.name == "wet collodion" && which.number().empty(), "%s", which.name.c_str());
  bool all = t.n == 3 && t.kelvin.size() == 2 && t.stops.size() == 2;
  for (int l = 0; all && l < 2; l++)
    for (int i = 0; i < 3; i++)
      for (int j = 0; j < 3; j++) all = all && t.stops[l][i * 3 + j] == (float)(value(1, l, i, j, 1) / 1000.0);
  CHECK(all, "the nodes of the second group");
  // between the lights by reciprocal kelvin, the nearest one beyond them; no light: daylight
  const double a = value(1, 0, 1, 2, 1) / 1000.0, b = value(1, 1, 1, 2, 1) / 1000.0;
  CHECK(near(filter_stops(t, 10000.0 / 3)[5], (a + b) / 2, 1e-6) && filter_stops(t, 1000)[5] == (float)a && filter_stops(t, 9000)[5] == (float)b &&
            filter_stops(t, 0)[5] == (float)b,
        "the light: %g", filter_stops(t, 10000.0 / 3)[5]);
  // between the nodes in straight lines of the log2, the edge beyond them
  LinearInfo li;
  li.light = 5000;
  const float mid[3] = {0.3f, 0.5f, 0.2f}, out[3] = {0.0f, 0.02f, 0.98f};    // u 0.3, v 0.2: halfway between the first nodes
  const double e = (value(1, 1, 0, 0, 1) + value(1, 1, 1, 1, 1)) / 2000.0, o = value(1, 1, 0, 2, 1) / 1000.0;
  CHECK(near(through(t, mid, li) / std::pow(2, e), 1, 2e-6), "%g for %g", through(t, mid, li), std::pow(2, e));
  CHECK(near(through(t, out, li) / std::pow(2, o), 1, 2e-6), "beyond the table: %g for %g", through(t, out, li), std::pow(2, o));
  // 2^x on its own: a table of one value everywhere
  double worst = 0;
  for (int i = -1600; i <= 1600; i++) {
    for (auto& s : t.stops) std::fill(s.begin(), s.end(), i / 100.0f);
    worst = std::max(worst, std::fabs(through(t, mid, li) / std::exp2(i / 100.0f) - 1));
  }
  CHECK(worst < 5e-7, "2^x is off by %g", worst);
  // no filter, or a film that takes none: the files are not even opened
  Film slide = film, colour = film;
  slide.slide = 1, colour.mono = 0;
  CHECK(!filter_for("/nowhere", "", film, t) && !filter_for("/nowhere", "none", film, t) && !filter_for("/nowhere", "8", slide, t) &&
            !filter_for("/nowhere", "nonsense", colour, t) && filters_json("/nowhere", colour) == "{\"filters\": []}",
        "none");
  // the list, and a film the file does not know
  CHECK(filters_json(dir, film) == "{\"filters\": [{\"key\": \"8\", \"name\": \"yellow\", \"number\": \"8\", \"factor\": 2}, "
                                   "{\"key\": \"collodion\", \"name\": \"wet collodion\", \"number\": \"\", \"factor\": 1}]}",
        "%s", filters_json(dir, film).c_str());
  Film other = film, lost = film;
  other.key = "other", lost.key = "lost";
  CHECK(filters_json(dir, other) == "{\"filters\": []}", "%s", filters_json(dir, other).c_str());
  auto err = [&](const char* key, const Film& f) -> std::string {
    try {
      filter_for(dir, key, f, t);
    } catch (const std::exception& e) {
      return e.what();
    }
    return "";
  };
  CHECK(err("25", film) == "no filter 25", "%s", err("25", film).c_str());
  CHECK(err("8", other) == "no filters for the film other", "%s", err("8", other).c_str());
  CHECK(err("8", lost) == "filters.json: lost: no such group", "%s", err("8", lost).c_str());
  // files that cannot be used
  files(about, bin.substr(2));
  CHECK(err("8", film) == "filters.bin: not the size that filters.json says", "%s", err("8", film).c_str());
  std::remove((dir + "/filters.bin").c_str());
  CHECK(err("8", film).find("cannot open") == 0, "%s", err("8", film).c_str());
  auto with = [&](const std::string& from, const std::string& to) {
    std::string j = about;
    j.replace(j.find(from), from.size(), to);
    files(j, bin);
    return err("8", film);
  };
  CHECK(with("\"format\": 1", "\"format\": 2") == "filters.json: format", "%s", with("\"format\": 1", "\"format\": 2").c_str());
  CHECK(with("\"n\": 3", "\"n\": 1") == "filters.json: n" && with("\"scale\": 1000", "\"scale\": 0") == "filters.json: scale" &&
            with("\"dark\": 1e-6", "\"dark\": 0") == "filters.json: dark" && with("\"kelvin\": 5000", "\"kelvin\": 2000") == "filters.json: lights not rising" &&
            with("\"u_max\": 0.6", "\"u_max\": 0.1") == "filters.json: domain" && with("[0, 1, 0]", "[0, 1]") == "filters.json: basis" &&
            with("\"factor\": 2", "\"factor\": 0") == "filters.json: 8: factor",
        "a number missing or out of reason");
  std::filesystem::remove_all(dir);
}

// the filters as they stand in data/, on the film and in the print
static void test_filters(const std::string& data, const std::string& tmp) {
  const Film hp5 = load_film(data, "hp5"), portra = load_film(data, "portra400"), slide = load_film(data, "velvia50");
  const std::vector<Filter> all = load_filters(data, hp5);
  std::string keys;
  for (const Filter& f : all) keys += f.key + " ";
  CHECK(keys == "8 15 21 25 11 58 47 collodion ", "%s", keys.c_str());
  // every black-and-white film has them all, and a grey stays through each, in every light; no other film has any
  int bw = 0;
  double grey_off = 0;
  const Json films = Json::parse(read_file(data + "/films.json"));
  for (const Json& e : films["films"].arr) {
    const Film f = Film::of(e);
    const std::vector<Filter> has = load_filters(data, f);
    CHECK(has.size() == (f.mono ? all.size() : 0), "%s: %zu filters", f.key.c_str(), has.size());
    if (!f.mono) continue;
    bw++;
    for (const Filter& on : has) {
      FilterTable t;
      CHECK(filter_for(data, on.key, f, t), "%s through %s", f.key.c_str(), on.key.c_str());
      LinearInfo li;
      const float g[3] = {0.18f, 0.18f, 0.18f};
      for (double k : {2000, 2850, 4000, 5503, 6500, 9000}) li.light = k, grey_off = std::max(grey_off, std::fabs(std::log2(through(t, g, li))));
    }
  }
  CHECK(bw == 22 && grey_off < 0.01, "%d black-and-white films, a grey moves by up to %g stops", bw, grey_off);
  std::printf("filters: %d films, a grey moves by at most %.4f stops\n", bw, grey_off);
  // the ratios of core/tools/filter_table.py, the reference (filter_checks.py writes them from the same data)
  const std::string path = tmp + "/filter_checks.json";
  if (std::filesystem::exists(path)) {
    const Json j = Json::parse(read_file(path));
    double worst = 0;
    std::string film_key, filter_key;
    FilterTable t;
    LinearInfo li;
    Film f;
    for (const Json& c : j.arr) {
      if (c.string("film", "") != film_key || c.string("filter", "") != filter_key) {
        film_key = c.string("film", ""), filter_key = c.string("filter", "");
        f = load_film(data, film_key);
        CHECK(filter_for(data, filter_key, f, t), "%s, %s", film_key.c_str(), filter_key.c_str());
      }
      li.light = c.number("kelvin", 0);
      const double want = c.number("ratio", 0);
      RGBf a(1, 1);
      double top = 0;
      for (int i = 0; i < 3; i++) a.d[i] = (float)c["rgb"].arr[i].num, top = std::max(top, c["rgb"].arr[i].num);
      through_filter(a, t, li, 1e9);
      for (int i = 0; i < 3; i++)
        if (c["rgb"].arr[i].num > 0) worst = std::max(worst, std::fabs(a.d[i] / (float)c["rgb"].arr[i].num / want - 1));
    }
    CHECK(j.arr.size() > 100 && worst < 1e-3, "%zu ratios, the worst off by %g of it", j.arr.size(), worst);
    std::printf("filters: %zu ratios of the reference, the worst off by %.2g of it\n", j.arr.size(), worst);
  } else {
    std::printf("filters: no %s, not checked against the reference (tools/filter_checks.py)\n", path.c_str());
  }
  // what every one of them does to a sky, a red and a leaf, in daylight
  auto ratio = [&](const char* key, std::array<float, 3> rgb) {
    FilterTable t;
    filter_for(data, key, hp5, t);
    LinearInfo li;
    li.light = 5503;
    return through(t, rgb.data(), li);
  };
  const std::array<float, 3> sky{0.1f, 0.18f, 0.44f}, red{0.5f, 0.02f, 0.02f}, leaf{0.06f, 0.15f, 0.03f};
  CHECK(ratio("8", sky) < 0.8 && ratio("15", sky) < ratio("8", sky) && ratio("21", sky) < ratio("15", sky) && ratio("25", sky) < ratio("21", sky),
        "the sky: %g %g %g %g", ratio("8", sky), ratio("15", sky), ratio("21", sky), ratio("25", sky));
  CHECK(ratio("47", sky) > 1.2 && ratio("collodion", sky) > ratio("47", sky), "blue, collodion: %g %g", ratio("47", sky), ratio("collodion", sky));
  CHECK(ratio("25", red) > 2.5 && ratio("58", red) < 0.6 && ratio("47", red) < 0.6 && ratio("58", leaf) > 1.2 && ratio("11", leaf) > 1 && ratio("25", leaf) < 1,
        "red and leaf: %g %g %g %g %g %g", ratio("25", red), ratio("58", red), ratio("47", red), ratio("58", leaf), ratio("11", leaf), ratio("25", leaf));

  // brighter and brighter until all of it is cut: a white stays through every filter, whatever balance the picture was read
  // with; a colour keeps the filter's hold on it, without a step (a step draws a line round every bright thing)
  double white_off = 0, step = 0, held = 1e9;
  for (const std::array<double, 3>& lit : {std::array<double, 3>{1, 1, 1}, {1, 0.54, 0.22}, {0.33, 0.53, 1}})  // a white as the picture has it
    for (const char* key : {"8", "25", "58", "47"}) {
      FilterTable t;
      filter_for(data, key, hp5, t);
      LinearInfo li;
      li.light = 5503;
      for (int c = 0; c < 3; c++) li.to_light[c][c] = 1 / lit[c];
      double last = 0;
      for (int i = 0; i <= 400; i++) {
        const double e = std::pow(2.0, -2 + 5.0 * i / 400);
        float w[3], o[3];
        for (int c = 0; c < 3; c++) w[c] = (float)std::min(e * lit[c], 1.0), o[c] = (float)std::min(e * lit[c] * red[c] * 2, 1.0);
        white_off = std::max(white_off, std::fabs(std::log2(through(t, w, li, 1.0))));
        const double r = std::log2(through(t, o, li, 1.0));
        if (i) step = std::max(step, std::fabs(r - last));
        if (std::string(key) == "25") held = std::min(held, r);
        last = r;
      }
    }
  CHECK(white_off < 0.03 && step < 0.1 && held > 1, "burnt out: a white moves by %g stops, a red in steps of %g, not under %g", white_off, step, held);

  // in the darkroom: a grey ramp above, colours below
  const int W = 240, H = 160;
  RGBf grey(W, H), img(W, H);
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++)
      for (int c = 0; c < 3; c++) {
        const float l = (float)std::pow(2.0, -9 + 9.0 * x / (W - 1));
        grey.d[(size_t)(y * W + x) * 3 + c] = l;
        img.d[(size_t)(y * W + x) * 3 + c] = y < H / 2 ? l : l * 2 * (y < H * 3 / 4 ? sky : red)[c];
      }
  LinearInfo li;
  auto print = [&](const RGBf& pic, const Film& film, const char* key, double* ev = nullptr) {
    const Table lut = load_table(table_path(data, film));
    FilterTable t;
    DevelopParams o;
    o.has_seed = true, o.seed = 5;
    GrainTable g;
    if (grain_table_for(data, film, g)) o.grain = &g;
    if (filter_for(data, key, film, t)) o.filter = &t;
    RGBf a = pic;
    DevelopResult r;
    RGB8 out = develop("frame", a, li, film, lut, o, r);
    if (ev) *ev = r.ev;
    return out;
  };
  double ev0 = 0, ev1 = 0;
  const RGB8 plain = print(img, hp5, "", &ev0), g0 = print(grey, hp5, "");
  CHECK(print(img, hp5, "none").d == plain.d, "none is no filter");
  CHECK(print(img, portra, "25").d == print(img, portra, "").d && print(img, slide, "25").d == print(img, slide, "").d, "a colour film and a slide");
  for (const Filter& f : all) {
    const RGB8 on = print(img, hp5, f.key.c_str(), &ev1), g1 = print(grey, hp5, f.key.c_str());
    int most = 0, moved = 0;
    for (size_t i = 0; i < g0.d.size(); i++) {
      const int d = std::abs((int)g1.d[i] - g0.d[i]);
      most = std::max(most, d), moved += d > 0;
    }
    CHECK(most <= 1 && moved < 0.08 * g0.d.size(), "a grey through %s: %d at most, %g of it moved", f.key.c_str(), most, (double)moved / g0.d.size());
    CHECK(ev0 == ev1, "the exposure through %s: %g, %g", f.key.c_str(), ev0, ev1);
    double shift[2] = {0, 0};   // the sky, the red
    for (int y = H * 9 / 16; y < H; y++)
      for (int x = W / 2; x < W * 3 / 4; x++)
        if (y < H * 11 / 16 || y >= H * 13 / 16) shift[y >= H * 13 / 16] += ((double)on.d[(size_t)(y * W + x) * 3] - plain.d[(size_t)(y * W + x) * 3]);
    CHECK((shift[0] > 0) == (ratio(f.key.c_str(), sky) > 1) && (shift[1] > 0) == (ratio(f.key.c_str(), red) > 1), "the print through %s: the sky %g, the red %g",
          f.key.c_str(), shift[0], shift[1]);
  }
  // the sensor's noise in the colours does not come out of a filter as grain, nor does taking it away draw a line round a
  // coloured edge: a dark brown field, and a red one beside a white, with noise and without
  {
    const int w = 1200, h = 480, edge = 900;           // big enough for the noise to be read from it (SENSOR_MIN_SAMPLES)
    RGBf clean(w, h), noisy(w, h);
    NpRng rng(9);
    const float brown[3] = {0.05f, 0.024f, 0.01f}, wall[3] = {0.6f, 0.6f, 0.6f}, coat[3] = {0.35f, 0.03f, 0.03f};
    for (int y = 0; y < h; y++)
      for (int x = 0; x < w; x++)
        for (int c = 0; c < 3; c++) {
          const float v = (x < 600 ? brown : x < edge ? coat : wall)[c];
          clean.row(y)[x * 3 + c] = v;
          noisy.row(y)[x * 3 + c] = std::max(v + (float)rng.normal(0, 0.10 * std::sqrt(0.02 * v)), 0.0f);
        }
    Film f = hp5;
    f.grain = 0;
    const Table lut = load_table(table_path(data, f));
    auto dev = [&](const RGBf& pic, const char* key, bool quiet = true) {
      FilterTable t;
      DevelopParams o;
      o.has_seed = true, o.seed = 5, o.frame_w = 5472, o.frame_h = 3648, o.crop_x = 2400, o.crop_y = 1700;
      if (!quiet) o.knobs.sensor_quiet = 0;            // by the colour as it stands
      if (filter_for(data, key, f, t)) o.filter = &t;
      RGBf a = pic;
      DevelopResult r;
      return develop("frame", a, li, f, lut, o, r);
    };
    auto spread = [&](const RGB8& a) {                 // of the brown field
      double s = 0, q = 0;
      int n = 0;
      for (int y = 30; y < h - 30; y++)
        for (int x = 40; x < 560; x++) s += a.row(y)[x * 3], q += (double)a.row(y)[x * 3] * a.row(y)[x * 3], n++;
      return std::sqrt(q / n - s / n * s / n);
    };
    const double none = spread(dev(noisy, ""));
    for (const char* key : {"25", "47", "58"}) {
      const RGB8 a = dev(noisy, key), b = dev(clean, key, false);
      const double on = spread(a);
      double line = 0;                                 // a column's mean against the picture without noise, 3 to 12 pixels from the edge
      for (int x = edge - 12; x <= edge + 12; x++) {
        if (std::abs(x - edge) < 3) continue;
        double m = 0;
        for (int y = 20; y < h - 20; y++) m += (double)a.row(y)[x * 3] - b.row(y)[x * 3];
        line = std::max(line, std::fabs(m / (h - 40)));
      }
      CHECK(on < 2.5 * none + 0.5 && line < 8, "through %s the noise is %g levels (%g without), a line of %g by the edge", key, on, none, line);
    }
  }
  // the option and the words for the EXIF
  CHECK(profile_from_json(Json::parse("{\"filter\": \"25\"}")).filter == "25", "the option");
  Filter f;
  FilterTable t;
  filter_for(data, "25", hp5, t, &f);
  CHECK(filter_note(f) == " through a red filter" && f.number() == "25", "%s", filter_note(f).c_str());
  filter_for(data, "21", hp5, t, &f);
  CHECK(filter_note(f) == " through an orange filter", "%s", filter_note(f).c_str());
  filter_for(data, "collodion", hp5, t, &f);
  CHECK(filter_note(f) == " like wet collodion", "%s", filter_note(f).c_str());
}

// ------------------------------------------------------------------ the grain of a film's layers

// a patch of one colour with the grain on it, n x n x 3, from the frame's column x0 and row y0
static std::vector<float> grain_patch(const LayerGrain& g, const float colour[3], int n, int x0 = 0, int y0 = 0) {
  LayerGrain::Rows rows(g, x0, n);
  std::vector<float> a((size_t)n * n * 3);
  for (size_t i = 0; i < a.size(); i++) a[i] = colour[i % 3];
  for (int y = 0; y < n; y++) rows.add(y0 + y, a.data() + (size_t)y * n * 3);
  return a;
}

struct GrainStats {
  double mean[3] = {}, sd[3] = {}, corr[3] = {}, skew[3] = {};   // corr: red-green, red-blue, green-blue
  double near = 0;                                               // how alike two neighbours are, green
};

static GrainStats grain_stats(const std::vector<float>& a, int n) {
  GrainStats s;
  const size_t N = (size_t)n * n;
  for (size_t i = 0; i < N * 3; i++) s.mean[i % 3] += a[i] / N;
  auto e = [&](size_t i, int c) { return a[i * 3 + c] - s.mean[c]; };
  double cov[3] = {}, third[3] = {}, side = 0;
  for (size_t i = 0; i < N; i++) {
    for (int c = 0; c < 3; c++) s.sd[c] += e(i, c) * e(i, c) / N, third[c] += std::pow(e(i, c), 3) / N;
    cov[0] += e(i, 0) * e(i, 1) / N, cov[1] += e(i, 0) * e(i, 2) / N, cov[2] += e(i, 1) * e(i, 2) / N;
    if (i % n) side += e(i, 1) * e(i - 1, 1) / (N - n);
  }
  s.near = side / s.sd[1];
  for (int c = 0; c < 3; c++) s.sd[c] = std::sqrt(s.sd[c]), s.skew[c] = third[c] / std::pow(s.sd[c], 3);
  s.corr[0] = cov[0] / s.sd[0] / s.sd[1], s.corr[1] = cov[1] / s.sd[0] / s.sd[2], s.corr[2] = cov[2] / s.sd[1] / s.sd[2];
  return s;
}

static std::vector<float> averaged(const std::vector<float>& a, int n, int by) {
  const int m = n / by;
  std::vector<float> o((size_t)m * m * 3, 0.0f);
  for (int y = 0; y < m * by; y++)
    for (int x = 0; x < m * by; x++)
      for (int c = 0; c < 3; c++) o[((size_t)(y / by) * m + x / by) * 3 + c] += a[((size_t)y * n + x) * 3 + c] / (by * by);
  return o;
}

static void test_layer_grain(const std::string& data) {
  GrainTable t, u;
  const Film portra = load_film(data, "portra400");
  CHECK(grain_table_for(data, portra, t) && t.n == 3 && t.layer[2].tones.size() == 18, "Portra 400: %d layers", t.n);
  if (t.n != 3) return;
  // every film that names a table has one that makes grain and moves no tone; the others have none
  const Json films = Json::parse(read_file(data + "/films.json"));
  for (const Json& e : films["films"].arr) {
    const Film f = Film::of(e);
    CHECK(grain_table_for(data, f, u) == !f.grain_table.empty(), "%s", f.key.c_str());
    if (f.grain_table.empty()) continue;
    // one layer is silver's: not a colour film's, nor a chromogenic one's (XP2 Super, C-41)
    CHECK(u.n == (f.process == "B&W" ? 1 : 3) && (u.n == 3 || f.mono), "%s, %s: %d layers", f.key.c_str(), f.process.c_str(), u.n);
    const float mid[3] = {107, 107, 107};
    const GrainStats s = grain_stats(grain_patch(LayerGrain(u, 152, 1, 1, 7), mid, 300), 300);
    for (int c = 0; c < 3; c++)
      CHECK(s.sd[c] > 0.5 && s.sd[c] < 30 && std::fabs(s.mean[c] - mid[c]) < 0.3, "%s, colour %d: sd %g, mean %g", f.key.c_str(), c, s.sd[c], s.mean[c]);
  }
  Film other = portra;
  other.grain_table = "nofilm";
  std::string err;
  try {
    grain_table_for(data, other, u);
  } catch (const std::exception& e) {
    err = e.what();
  }
  CHECK(err == "grain.json: no film nofilm", "%s", err.c_str());

  // Even patches at 152 pixels a mm against the model the look was approved on, a slower one made in another way
  // (every layer's density drawn from the distribution of its pixels, then blurred): the deviation of each colour in
  // levels, the likeness of the colours, of the neighbours, the skewness. From patches of 1000 x 1000 pixels, with the
  // spread of 5 um that grain.json has
  static const struct { const char* name; float colour[3]; double sd[3], corr[3], near, skew[3]; } LIKE[] = {
      {"black", {0, 0, 0}, {0.44, 0.39, 0.50}, {0.31, 0.03, 0.36}, 0.673, {0.66, 0.75, 0.76}},
      {"grey 14", {14, 14, 14}, {1.86, 1.58, 2.07}, {0.32, 0.04, 0.34}, 0.678, {0.63, 0.45, 0.88}},
      {"grey 24", {24, 24, 24}, {6.33, 4.88, 7.60}, {0.32, 0.05, 0.34}, 0.679, {0.72, 0.49, 1.02}},
      {"grey 48", {48, 48, 48}, {7.48, 5.68, 9.45}, {0.33, 0.04, 0.34}, 0.681, {0.37, 0.25, 0.57}},
      {"grey 107", {107, 107, 107}, {8.87, 7.20, 12.40}, {0.33, 0.04, 0.37}, 0.680, {-0.03, -0.03, -0.03}},
      {"grey 170", {170, 170, 170}, {6.44, 5.67, 9.66}, {0.32, 0.04, 0.40}, 0.680, {-0.25, -0.25, -0.38}},
      {"grey 214", {214, 214, 214}, {2.33, 2.24, 3.81}, {0.31, 0.04, 0.38}, 0.677, {-0.46, -0.46, -0.71}},
      {"white", {243, 243, 243}, {0.07, 0.08, 0.13}, {0.31, 0.04, 0.34}, 0.678, {0.06, 0.14, -0.48}},
      {"skin", {212.4f, 196.2f, 192.4f}, {2.55, 4.23, 7.38}, {0.31, 0.04, 0.40}, 0.680, {-0.49, -0.25, -0.39}},
      // (navy blue: the model multiplied by the grey of the pixel, 10.36; the colour's own level 51 gives 9.81)
      {"navy", {41.5f, 39.5f, 51.4f}, {6.96, 5.16, 9.81}, {0.33, 0.05, 0.33}, 0.680, {0.36, 0.17, 0.54}},
      {"red", {220.4f, 95.6f, 97.5f}, {1.66, 7.62, 12.36}, {0.31, 0.04, 0.35}, 0.681, {-0.40, -0.05, 0.00}},
      {"foliage", {144.2f, 154.0f, 103.7f}, {8.07, 6.47, 12.42}, {0.33, 0.04, 0.39}, 0.681, {-0.15, -0.19, -0.02}},
      {"blue", {85.3f, 130.9f, 200.9f}, {9.02, 7.29, 6.40}, {0.33, 0.04, 0.39}, 0.681, {0.00, -0.08, -0.52}},
  };
  // (the constants that model had: the kind's in grain.json have been fitted to more scans since)
  GrainTable then = t;
  then.strength = 1.19, then.own[0] = 1.2888, then.own[2] = 0.7962, then.reader = 0.0526;
  then.tone = {{23, 1.842}, {25, 1.71}, {27, 1.584}, {29, 1.468}, {31, 1.366}, {34, 1.247}, {37, 1.182},
               {42, 1.137}, {47, 1.109}, {52.5, 1.083}, {57.5, 1.056}, {62.5, 1.029}, {67.5, 1.008}, {72.5, 1}};
  const int n = 600;
  const LayerGrain like(then, 152, 1, 1, 7), full(t, 152, 1, 1, 7);
  for (const auto& k : LIKE) {
    const std::vector<float> a = grain_patch(like, k.colour, n);
    const GrainStats s = grain_stats(a, n);
    const bool faint = k.sd[1] < 0.5;       // the ends: next to none, and no more than the model's
    for (int c = 0; c < 3; c++) {
      CHECK(std::fabs(s.sd[c] - k.sd[c]) < std::max(0.025 * k.sd[c], 0.03), "%s, colour %d: sd %g, not %g", k.name, c, s.sd[c], k.sd[c]);
      CHECK(std::fabs(s.corr[c] - k.corr[c]) < 0.03, "%s, pair %d: %g, not %g", k.name, c, s.corr[c], k.corr[c]);
      CHECK(std::fabs(s.mean[c] - k.colour[c]) < 0.15, "%s, colour %d: the mean moved by %g", k.name, c, s.mean[c] - k.colour[c]);
      CHECK(std::fabs(s.skew[c] - k.skew[c]) < (faint ? 0.3 : 0.1), "%s, colour %d: skewness %g, not %g", k.name, c, s.skew[c], k.skew[c]);
    }
    CHECK(std::fabs(s.near - k.near) < 0.015, "%s: neighbours %g, not %g", k.name, s.near, k.near);
    // one size on the film: a picture of half and of a quarter of the pixels has the grain of this one averaged
    if (!faint)
      for (int by : {2, 4}) {
        const GrainStats small = grain_stats(grain_patch(LayerGrain(then, 152.0 / by, 1, 1, 8), k.colour, n), n),
                         mean = grain_stats(averaged(a, n, by), n / by);
        for (int c = 0; c < 3; c++)
          CHECK(std::fabs(small.sd[c] / mean.sd[c] - 1) < 0.04, "%s 1/%d, colour %d: sd %g, averaged %g", k.name, by, c, small.sd[c], mean.sd[c]);
        CHECK(std::fabs(small.near - mean.near) < 0.03, "%s 1/%d: neighbours %g, averaged %g", k.name, by, small.near, mean.near);
      }
  }

  // a scan stretches every channel by that channel's own level: each colour's grain is as much stronger than the
  // paper's as the kind's "tone" says at the colour's OWN level, not at the grey of the pixel
  auto shown = [&](double v) {
    for (size_t i = 1; i < t.tone.size(); i++)
      if (v <= t.tone[i][0])
        return t.tone[i - 1][1] + std::max(0.0, v - t.tone[i - 1][0]) / (t.tone[i][0] - t.tone[i - 1][0]) * (t.tone[i][1] - t.tone[i - 1][1]);
    return t.tone.back()[1];
  };
  GrainTable paper = t;
  paper.tone = {{0, 1}, {255, 1}};
  const LayerGrain plain(paper, 152, 1, 1, 7);
  static const float DARK[][3] = {{16, 24, 30}, {30, 18, 17}, {20, 45, 22}, {85, 131, 201}, {15, 15, 15}};
  for (const auto& colour : DARK) {
    const GrainStats scan = grain_stats(grain_patch(full, colour, 300), 300), flat = grain_stats(grain_patch(plain, colour, 300), 300);
    for (int c = 0; c < 3; c++) {
      CHECK(near(scan.sd[c] / flat.sd[c], shown(colour[c]), 0.01), "%g %g %g, colour %d: x%g, not x%g", colour[0], colour[1], colour[2], c,
            scan.sd[c] / flat.sd[c], shown(colour[c]));
      CHECK(std::fabs(scan.mean[c] - colour[c]) < 0.5, "%g %g %g, colour %d: the mean moved by %g", colour[0], colour[1], colour[2], c, scan.mean[c] - colour[c]);
    }
  }
  // towards black the scan shows more and more of it (the paper's own curve has next to none there)
  CHECK(shown(17) > shown(20) && shown(20) > shown(23), "the dark: x%g x%g x%g", shown(17), shown(20), shown(23));

  // the same pixels from any corner of the frame; another seed is another grain
  const float grey[3] = {90, 90, 90};
  const std::vector<float> whole = grain_patch(full, grey, n), part = grain_patch(full, grey, 200, 310, 170);
  bool same = true;
  for (int y = 0; y < 200; y++)
    same = same && std::memcmp(&part[(size_t)y * 600], &whole[((size_t)(170 + y) * n + 310) * 3], 600 * sizeof(float)) == 0;
  CHECK(same, "a crop has the grain of its frame");
  // (nor that of the seed before, a row lower)
  const LayerGrain next(t, 152, 1, 1, 8);
  CHECK(grain_patch(next, grey, 200) != grain_patch(full, grey, 200) && grain_patch(next, grey, 200) != grain_patch(full, grey, 200, 0, 1), "the seed");
  // an own profile's strength and size
  const GrainStats one = grain_stats(whole, n), half = grain_stats(grain_patch(LayerGrain(t, 152, 1, 0.5, 7), grey, n), n),
                   big = grain_stats(grain_patch(LayerGrain(t, 152, 2, 1, 7), grey, n), n);
  CHECK(near(half.sd[1] / one.sd[1], 0.5, 0.02), "half the strength: %g", half.sd[1] / one.sd[1]);
  CHECK(big.near > 0.9 && near(big.sd[1] / one.sd[1], 1, 0.06), "twice the size: %g, sd x%g", big.near, big.sd[1] / one.sd[1]);

  // a black-and-white film's table: one layer, the same grain in the three colours
  GrainTable bw;
  bw.n = 1, bw.mix[0][0] = 1, bw.spread_um = 6, bw.px_per_mm = 152;
  bw.tone = {{0, 1}, {255, 1}};
  bw.print = {{10, 0.3}, {240, 1.8}};
  bw.layer[0].tones = {{0.1, 0.05, 0.2}, {2, 0.05, 0.2}};
  const std::vector<float> m = grain_patch(LayerGrain(bw, 152, 1, 1, 7), grey, 300);
  same = true;
  for (size_t i = 0; i < m.size(); i += 3) same = same && m[i] == m[i + 1] && m[i] == m[i + 2];
  CHECK(same && near(grain_stats(m, 300).sd[1], 0.05 * 230 / 1.5 * 0.308, 0.1), "one layer: sd %g", grain_stats(m, 300).sd[1]);

  // in the darkroom: over the print's tones, with 1 and with 4 threads
  const int W = 480, H = 320;
  RGBf img(W, H);
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++)
      for (int c = 0; c < 3; c++) img.d[(size_t)(y * W + x) * 3 + c] = (float)std::pow(2.0, -9 + 10.0 * x / (W - 1));
  const Table lut = load_table(table_path(data, portra));
  LinearInfo li;
  DevelopResult r;
  auto print = [&](const GrainTable* table, double grain, int threads) {
    Film f = portra;
    f.grain *= grain;
    DevelopParams o;
    o.has_seed = true, o.seed = 5, o.grain = table, o.frame_w = 5472, o.frame_h = 3648;
    RGBf a = img;
    set_num_threads(threads);
    RGB8 out = develop("frame", a, li, f, lut, o, r);
    set_num_threads(0);
    return out;
  };
  const RGB8 bare = print(&t, 0, 2), a1 = print(&t, 1, 1), a4 = print(&t, 1, 4), before = print(nullptr, 1, 2);
  CHECK(a1.d == a4.d, "the same with 1 and 4 threads");
  CHECK(a1.d != before.d && a1.d != bare.d, "the grain of the layers, not the other");
  double off[8][3] = {}, all[8] = {};
  for (size_t i = 0; i < bare.d.size(); i++) {
    const int tone = bare.d[i / 3 * 3 + 1] / 32;
    off[tone][i % 3] += (double)a1.d[i] - bare.d[i];
    all[tone] += 1.0 / 3;
  }
  for (int tone = 0; tone < 8; tone++)
    for (int c = 0; c < 3; c++)
      CHECK(all[tone] < 2000 || std::fabs(off[tone][c] / all[tone]) < 1, "tones from %d, colour %d: the mean moved by %g", tone * 32, c, off[tone][c] / all[tone]);
  // the C interface takes the table by the film's entry
  for (const char* from : {"\"portra400\"", "\"nofilm\""}) {
    std::string film = "{\"index\": 0, \"key\": \"portra400\", \"ev\": 0.3, \"grain\": 0.1, \"grain_table\": " + std::string(from) + "}";
    mfdev_job* job = mfdev_job_new();
    const int32_t got = mfdev_develop_linear(job, "frame", img.d.data(), W, H, "{}", film.c_str(), table_path(data, portra).c_str(),
                                             ("{\"seed\": 5, \"data_dir\": " + json_str(data) + "}").c_str());
    if (from[1] == 'p') CHECK(got == 0, "%s", mfdev_job_error(job));
    else CHECK(got == -1 && std::string(mfdev_job_error(job)) == "grain.json: no film nofilm", "%d %s", got, mfdev_job_error(job));
    mfdev_job_free(job);
  }
}

// a black-and-white silver film: one layer, the same grain in the three colours
static void test_silver_grain(const std::string& data) {
  GrainTable t, colour;
  const Film hp5 = load_film(data, "hp5");
  CHECK(grain_table_for(data, hp5, t) && t.n == 1 && t.layer[0].tones.size() == 18, "HP5 Plus: %d layers", t.n);
  if (t.n != 1) return;
  // how a scan shows the grain is one set of numbers for both kinds
  grain_table_for(data, load_film(data, "portra400"), colour);
  CHECK(t.strength == colour.strength && t.spread_um == colour.spread_um && t.px_per_mm == colour.px_per_mm && t.tone == colour.tone, "the scan's constants");

  // Even greys at 152 pixels a mm against the prototype the look was approved on, made in another way (every pixel's
  // density from the distribution of the model's pixels, blurred, through the paper, then times the scan's strength and
  // tone): the deviation in levels, the likeness of the neighbours, the skewness. From patches of 1500 x 1500 pixels, with
  // the spread of 5 um that grain.json has
  static const struct { float grey; double sd, near, skew; } LIKE[] = {
      {14, 3.34, 0.660, 0.64}, {24, 5.67, 0.662, 0.50}, {36, 7.73, 0.664, 0.25}, {55, 7.24, 0.665, 0.02}, {85, 8.09, 0.665, 0.20},
      {125, 9.50, 0.665, 0.07}, {165, 8.56, 0.666, -0.02}, {195, 8.87, 0.665, 0.09}, {221, 7.69, 0.660, -0.53}, {229, 5.80, 0.656, -0.82},
  };
  const int n = 600;
  const LayerGrain g(t, 152, 1, 1, 7);
  for (const auto& k : LIKE) {
    const float grey[3] = {k.grey, k.grey, k.grey};
    const std::vector<float> a = grain_patch(g, grey, n);
    const GrainStats s = grain_stats(a, n);
    CHECK(near(s.sd[1] / k.sd, 1, 0.025), "grey %g: sd %g, not %g", k.grey, s.sd[1], k.sd);
    CHECK(near(s.near, k.near, 0.015), "grey %g: neighbours %g, not %g", k.grey, s.near, k.near);
    CHECK(near(s.skew[1], k.skew, 0.1), "grey %g: skewness %g, not %g", k.grey, s.skew[1], k.skew);
    CHECK(near(s.mean[1], k.grey, 0.15), "grey %g: the mean moved by %g", k.grey, s.mean[1] - k.grey);
    for (int by : {2, 4}) {                  // one size on the film, whatever the picture's
      const GrainStats small = grain_stats(grain_patch(LayerGrain(t, 152.0 / by, 1, 1, 8), grey, n), n), mean = grain_stats(averaged(a, n, by), n / by);
      CHECK(near(small.sd[1] / mean.sd[1], 1, 0.04) && near(small.near, mean.near, 0.03), "grey %g 1/%d: sd %g, averaged %g; neighbours %g, %g", k.grey, by,
            small.sd[1], mean.sd[1], small.near, mean.near);
    }
  }
  for (float end : {0.0f, 8.0f, 243.0f, 255.0f}) {   // it fades out at the black and at the white of the film's own print
    const float grey[3] = {end, end, end};
    const GrainStats s = grain_stats(grain_patch(g, grey, 300), 300);
    CHECK(s.sd[1] < 0.6 && near(s.mean[1], end, 0.15), "grey %g: sd %g, mean %g", end, s.sd[1], s.mean[1]);
  }

  // the three colours get the very same grain, by the pixel's brightness, so a toned print keeps its tone
  const float even[3] = {120, 120, 120}, warm[3] = {135, 120, 120 - 15 * P::LUMA[0] / P::LUMA[2]};
  const std::vector<float> grey = grain_patch(g, even, n), toned = grain_patch(g, warm, n), part = grain_patch(g, even, 200, 310, 170);
  double apart = 0, moved = 0;
  bool neutral = true, crop = true;
  for (size_t i = 0; i < grey.size(); i += 3) {
    neutral = neutral && grey[i] == grey[i + 1] && grey[i] == grey[i + 2];
    for (int c = 0; c < 3; c++) apart = std::max(apart, (double)std::fabs((toned[i + c] - warm[c]) - (grey[i + c] - even[c])));
    moved = std::max(moved, (double)std::fabs(grey[i] - even[0]));
  }
  CHECK(neutral && moved > 20 && apart < 1e-3, "grey %d, toned: %g apart of %g", neutral, apart, moved);
  for (int y = 0; y < 200; y++)
    crop = crop && std::memcmp(&part[(size_t)y * 600], &grey[((size_t)(170 + y) * n + 310) * 3], 600 * sizeof(float)) == 0;
  CHECK(crop, "a crop has the grain of its frame");

  // in the darkroom, dark to light: the film's own table, a toned LUT, another (warm) paper
  const Table own = load_table(table_path(data, hp5));
  Table sepia = own;
  for (size_t i = 0; i < sepia.v.size(); i++) sepia.v[i] *= 1 + 0.04f * (float)(1 - (int)(i % 3));
  const int W = 480, H = 320;
  RGBf ramp(W, H);
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++)
      for (int c = 0; c < 3; c++) ramp.d[(size_t)(y * W + x) * 3 + c] = (float)std::pow(2.0, -9 + 10.0 * x / (W - 1));
  PaperTones paper;
  CHECK(paper_for(data, "kodak-ektalure", hp5, own, paper), "a warm paper");
  auto print = [&](const Table& lut, const PaperTones* on, double grain, int threads) {
    Film f = hp5;
    f.grain *= grain;
    GrainTable table;
    grain_table_for(data, hp5, table, &lut == &own ? nullptr : &lut);
    DevelopParams o;
    DevelopResult r;
    o.has_seed = true, o.seed = 5, o.grain = &table, o.paper = on, o.frame_w = 5472, o.frame_h = 3648;
    RGBf a = ramp;
    set_num_threads(threads);
    RGB8 out = develop("frame", a, LinearInfo(), f, lut, o, r);
    set_num_threads(0);
    return out;
  };
  // the furthest a tone's mean moves (tones of 32 levels, each colour), and the grain's deviation in the middle ones
  auto measured = [&](const RGB8& with, const RGB8& bare, double& off, double& sd) {
    double sum[8][3] = {}, square[8][3] = {}, all[8] = {};
    for (size_t i = 0; i < bare.d.size(); i++) {
      const int tone = bare.d[i / 3 * 3 + 1] / 32;
      const double d = (double)with.d[i] - bare.d[i];
      sum[tone][i % 3] += d, square[tone][i % 3] += d * d, all[tone] += 1.0 / 3;
    }
    off = 0;
    for (int tone = 0; tone < 8; tone++)
      for (int c = 0; c < 3; c++)
        if (all[tone] > 5000) off = std::max(off, std::fabs(sum[tone][c] / all[tone]));
    sd = std::sqrt(square[4][1] / all[4]);
  };
  const RGB8 bare = print(own, nullptr, 0, 2), a1 = print(own, nullptr, 1, 1), a4 = print(own, nullptr, 1, 4);
  double off, sd, sd0;
  measured(a1, bare, off, sd0);
  neutral = true;
  for (size_t i = 0; i < a1.d.size(); i += 3) neutral = neutral && a1.d[i] == a1.d[i + 1] && a1.d[i] == a1.d[i + 2];
  CHECK(a1.d == a4.d && neutral && off < 0.5 && near(sd0, 8.7, 0.5), "the print: neutral %d, a mean moved by %g, sd %g", neutral, off, sd0);
  const RGB8 bare_toned = print(sepia, nullptr, 0, 2), a_toned = print(sepia, nullptr, 1, 2);
  measured(a_toned, bare_toned, off, sd);
  int most = 0;
  for (size_t i = 0; i < a_toned.d.size(); i += 3)
    for (int c : {0, 2})
      if (bare_toned.d[i + 1] < 200) most = std::max(most, std::abs((a_toned.d[i + c] - a_toned.d[i + 1]) - (bare_toned.d[i + c] - bare_toned.d[i + 1])));
  CHECK(off < 0.5 && near(sd / sd0, 1, 0.05) && most <= 2, "a toned LUT: a mean moved by %g, sd %g, the tone by %d", off, sd, most);   // (rounded; no light, it may reach 255)
  const RGB8 a_paper = print(own, &paper, 1, 2);     // the grain is on the negative: the paper prints it with the picture
  double worst = 0;
  for (size_t i = 0; i < a_paper.d.size(); i++) worst = std::max(worst, std::fabs(a_paper.d[i] - (double)paper.at(i % 3, a1.d[i])));
  bool tinted = false;
  for (size_t i = 0; i < a_paper.d.size(); i += 3) tinted = tinted || a_paper.d[i] > a_paper.d[i + 2] + 3;
  CHECK(tinted && worst < 2, "a warm paper: tinted %d, %g from the print on it", tinted, worst);
}

// text with the value of "key" replaced, the first one from the place `after` on ("": the key taken out)
static std::string with_value(std::string text, const std::string& after, const std::string& key, const std::string& value) {
  const std::string name = "\"" + key + "\": ";
  const size_t a = text.find(name, text.find(after));
  if (a == std::string::npos) return "";
  size_t b = a + name.size();
  for (int depth = 0; depth > 0 || (text[b] != ',' && text[b] != '\n' && text[b] != '}'); b++) depth += text[b] == '[' ? 1 : text[b] == ']' ? -1 : 0;
  return value.empty() ? text.erase(a, b - a + (text[b] == ',')) : text.replace(a + name.size(), b - a - name.size(), value);
}

// a damaged grain.json is refused with a plain error; it never gets as far as a crash or a black picture
static void test_grain_file(const std::string& data, const std::string& tmp) {
  const std::string text = read_file(data + "/grain.json"), dir = tmp + "/grain_file", kind = "\"c41\"", film = "\"portra400\"";
  std::filesystem::create_directory(dir);
  const Film portra = load_film(data, "portra400"), hp5 = load_film(data, "hp5");
  auto refused = [&](const std::string& s, bool silver = false) -> std::string {
    if (s.empty()) return "(the test's own replacement failed)";
    write_file(dir + "/grain.json", s);
    GrainTable t;
    try {
      grain_table_for(dir, silver ? hp5 : portra, t);
    } catch (const std::exception& e) {
      return e.what();
    }
    return "";
  };
  CHECK(refused(text).empty() && refused(with_value(text, "\"scan\"", "strength", "1.5")).empty(), "%s", refused(text).c_str());
  const std::string film_print = "[[10, 0, 0, 0], [240, 1, 1, 1]]";
  CHECK(refused(with_value(text, film, "print", film_print)).empty(), "%s", refused(with_value(text, film, "print", film_print)).c_str());
  static const struct { const char *in, *key, *value, *error; } BAD[] = {
      // layers that cannot be told apart in the negative: two rows alike (also almost), nothing, no numbers
      {"\"c41\"", "mix", "[[1, 0.1, 0], [1, 0.1, 0], [0, 0, 1]]", "the kind's mix cannot be undone"},
      {"\"c41\"", "mix", "[[1, 0.1, 0], [1, 0.1000001, 0], [0, 0, 1]]", "the kind's mix cannot be undone"},
      {"\"c41\"", "mix", "[[0, 0, 0], [0, 0, 0], [0, 0, 0]]", "the kind's mix cannot be undone"},
      {"\"c41\"", "mix", "[[1, 0, 0], [0, 1e999, 0], [0, 0, 1]]", "the kind's mix"},
      {"\"c41\"", "mix", "[[1, 0, 0], [0, 1e200, 0], [0, 0, 1]]", "the kind's mix"},
      {"\"c41\"", "mix", "[[1, 0, 0], [0, 1, 0]]", "the kind's mix"},
      {"\"c41\"", "layers", "[1, null, 1]", "the kind's layers"},
      {"\"scan\"", "strength", "", "the scan's strength"},
      {"\"scan\"", "strength", "\"1.19\"", "the scan's strength"},
      {"\"scan\"", "strength", "true", "the scan's strength"},
      {"\"scan\"", "strength", "1e999", "the scan's strength"},
      {"\"scan\"", "strength", "-1", "the scan's strength"},
      {"\"scan\"", "strength", "1000", "the scan's strength"},
      {"\"c41\"", "reader", "", "the kind's reader"},
      {"\"c41\"", "reader", "1e999", "the kind's reader"},
      {"\"c41\"", "reader", "-0.5", "the kind's reader"},
      {"\"scan\"", "spread_um", "1e999", "the scan's spread_um"},
      {"\"scan\"", "spread_um", "", "the scan's spread_um"},
      {"\"scan\"", "px_per_mm", "0", "the scan's px_per_mm"},
      {"\"scan\"", "px_per_mm", "1e999", "the scan's px_per_mm"},
      {"\"scan\"", "tone", "[[23, 1], [23, 2]]", "the scan's tone not rising"},
      {"\"scan\"", "tone", "[[23, 1], [30, -1e999]]", "the scan's tone"},
      {"\"portra400\"", "base", "[0.1, 0.5]", "portra400: base"},
      {"\"portra400\"", "print", "[[10, 0, 0, 0], [240, 1, 0, 1]]", "portra400: print not rising"},
      {"\"portra400\"", "print", "[[10, 0, 0, 0], [240, 1, 1e999, 1]]", "portra400: print"},
      {"\"portra400\"", "neighbour", "", "portra400: neighbour"},
      {"\"portra400\"", "tones", "[[0.1, 0.04, 0], [1, 1e999, 0]]", "portra400: tones"},
      {"\"portra400\"", "tones", "[[0.1, 0.04, 0], [1, 0.04, -1e999]]", "portra400: tones"},
      {"\"portra400\"", "tones", "[[0.1, 0.04, 0], [0.1000000001, 0.04, 0]]", "portra400: tones not rising"},
      {"\"portra400\"", "tones", "[[0.1, 0.04, 0], [0.10001, 0.04, 0]]", "portra400: tones too close"},
  };
  for (const auto& b : BAD) {
    const std::string e = refused(with_value(text, b.in, b.key, b.value));
    CHECK(e == std::string("grain.json: ") + b.error, "%s %s: \"%s\"", b.key, b.value, e.c_str());
  }
  // the same for one layer, which asks for one number where the colour film has three
  static const struct { const char *in, *key, *value, *error; } BAD1[] = {
      {"\"silver\"", "mix", "[[0]]", "the kind's mix cannot be undone"},
      {"\"silver\"", "mix", "[[1, 0, 0], [0, 1, 0], [0, 0, 1]]", "the kind's mix"},
      {"\"silver\"", "layers", "[1, 1, 1]", "the kind's layers"},
      {"\"scan\"", "strength", "", "the scan's strength"},
      {"\"hp5\"", "kind", "\"c41\"", "the kind's layers"},
      {"\"hp5\"", "kind", "\"nokind\"", "hp5: no kind nokind"},
      {"\"hp5\"", "base", "[0.1, 0.5, 0.7]", "hp5: base"},
      {"\"hp5\"", "print", "[[10, 0, 0, 0], [240, 1, 1, 1]]", "hp5: print"},
      {"\"hp5\"", "print", "[[10, 1], [240, 0]]", "hp5: print not rising"},
      {"\"hp5\"", "tones", "[[0.1, 0.04], [1, 0.04]]", "hp5: tones"},
  };
  CHECK(refused(text, true).empty() && refused(with_value(text, "\"hp5\"", "print", "[[10, 0], [240, 1]]"), true).empty(), "%s", refused(text, true).c_str());
  for (const auto& b : BAD1) {
    const std::string e = refused(with_value(text, b.in, b.key, b.value), true);
    CHECK(e == std::string("grain.json: ") + b.error, "one layer, %s %s: \"%s\"", b.key, b.value, e.c_str());
  }
  // through the C interface: an error and no crash; and with the grain switched off the file is not asked for
  std::vector<float> grey(40 * 30 * 3, 0.18f);
  const std::string table = table_path(data, portra), def = "{\"index\": 0, \"key\": \"portra400\", \"grain\": 0.1, \"grain_table\": \"portra400\"}";
  auto run = [&](const char* settings) {
    mfdev_job* job = mfdev_job_new();
    mfdev_develop_linear(job, "frame", grey.data(), 40, 30, "{}", def.c_str(), table.c_str(), ("{\"data_dir\": " + json_str(dir) + settings + "}").c_str());
    const std::string e = mfdev_job_error(job);
    mfdev_job_free(job);
    return e;
  };
  refused(with_value(text, kind, "mix", "[[1, 0.1, 0], [1, 0.1, 0], [0, 0, 1]]"));
  CHECK(run("") == "grain.json: the kind's mix cannot be undone", "%s", run("").c_str());
  std::remove((dir + "/grain.json").c_str());
  CHECK(run("").find("cannot open") == 0, "%s", run("").c_str());
  CHECK(run(", \"no_grain\": true").empty() && run(", \"grain_amount\": 0").empty(), "no grain: %s", run(", \"no_grain\": true").c_str());
  std::filesystem::remove_all(dir);
}

// an own LUT with less colour than the film's table: the grain keeps its brightness and loses as much of its colour
static void test_grain_lut(const std::string& data) {
  const Film portra = load_film(data, "portra400");
  const Table own = load_table(table_path(data, portra));
  // the film's table with a share of its colour, then toned: a warm light, a cool dark
  auto made = [&](double colour, double toned) {
    Table t = own;
    for (size_t i = 0; i < t.v.size(); i += 3) {
      const float y = own.v[i] * P::LUMA[0] + own.v[i + 1] * P::LUMA[1] + own.v[i + 2] * P::LUMA[2];
      for (int c = 0; c < 3; c++) t.v[i + c] = (float)(y + colour * (own.v[i + c] - y) + toned * (1 - c) * (y / 128 - 1) * 12);
    }
    return t;
  };
  const Table grey = made(0, 0), sepia = made(0, 1), half = made(0.5, 0), same = made(1, 0), strong = made(1.4, 0);
  auto left = [&](const Table* lut) {
    GrainTable t;
    grain_table_for(data, portra, t, lut);
    return t.colour;
  };
  CHECK(left(nullptr) == 1 && left(&own) == 1 && left(&strong) == 1 && near(left(&same), 1, 1e-6), "the film's colour: %.9g", left(&same));
  CHECK(left(&grey) < 1e-9 && left(&sepia) < 0.02 && near(left(&half), 0.5, 1e-3), "%g %g %g", left(&grey), left(&sepia), left(&half));

  // grain on an even picture of mid grey, over the print without it
  const int n = 300;
  GrainTable t;
  auto grain_with = [&](const Table& lut, const Table* given, std::vector<float>* print) {
    grain_table_for(data, portra, t, given);
    std::vector<float> d((size_t)n * n * 3);
    RGB8 out[2];
    for (int on = 0; on < 2; on++) {
      RGBf img(n, n);
      std::fill(img.d.begin(), img.d.end(), 0.18f);
      Film f = portra;
      f.grain *= on;
      DevelopParams o;
      o.has_seed = true, o.seed = 4, o.grain = &t, o.frame_w = 5472, o.frame_h = 3648, o.crop_x = 2500, o.crop_y = 1700;
      DevelopResult r;
      out[on] = develop("frame", img, LinearInfo(), f, lut, o, r);
    }
    for (size_t i = 0; i < d.size(); i++) d[i] = (float)out[1].d[i] - out[0].d[i];
    if (print) print->assign(out[1].d.begin(), out[1].d.end());
    return d;
  };
  // the deviation of the brightness and of red less green
  auto measured = [&](const std::vector<float>& d, double& y, double& rg) {
    std::vector<float> v(d.size());
    for (size_t i = 0; i < d.size(); i += 3)
      v[i] = d[i] * P::LUMA[0] + d[i + 1] * P::LUMA[1] + d[i + 2] * P::LUMA[2], v[i + 1] = d[i] - d[i + 1], v[i + 2] = 0;
    const GrainStats s = grain_stats(v, n);
    y = s.sd[0], rg = s.sd[1];
  };
  double y0, rg0, y, rg;
  std::vector<float> print;
  measured(grain_with(own, nullptr, nullptr), y0, rg0);
  CHECK(near(y0, 5.8, 0.3) && near(rg0, 8.9, 0.5), "the film's own: brightness %g, red-green %g", y0, rg0);
  measured(grain_with(grey, &grey, &print), y, rg);
  bool neutral = true;
  for (size_t i = 0; i < print.size(); i += 3) neutral = neutral && print[i] == print[i + 1] && print[i] == print[i + 2];
  CHECK(neutral && rg == 0 && near(y / y0, 1, 0.02), "a black-and-white LUT: brightness %g, red-green %g", y, rg);
  measured(grain_with(sepia, &sepia, nullptr), y, rg);
  CHECK(rg < 0.8 && near(y / y0, 1, 0.03), "a toned one: brightness %g, red-green %g", y, rg);   // (rounded to levels)
  measured(grain_with(half, &half, nullptr), y, rg);
  CHECK(near(rg / rg0, 0.5, 0.02) && near(y / y0, 1, 0.02), "half the colour: brightness %g, red-green %g", y, rg);
}

// a picture one pixel wide or high: the middle of the lens' field, not a division by nothing
static void test_thin(const std::string& data) {
  for (const char* key : {"portra400", "hp5", "velvia50"}) {
    const Film film = load_film(data, key);
    const Table lut = load_table(table_path(data, film));
    GrainTable grain;
    DevelopParams o;
    o.has_seed = true, o.seed = 3, o.dust = o.border = true, o.when = "2026-12-05 10:00:00";
    if (grain_table_for(data, film, grain)) o.grain = &grain;
    for (const auto& size : {std::array<int, 2>{1, 1}, {1, 2}, {2, 1}, {1, 90}, {90, 1}, {3, 3}}) {
      RGBf img(size[0], size[1]);
      std::fill(img.d.begin(), img.d.end(), 0.18f);
      RGBf bare = img;
      DevelopResult r;
      const RGB8 out = develop("frame", img, LinearInfo(), film, lut, o, r);
      const int b = border_width(size[0] / P::FULL_W);
      CHECK(out.w == size[0] + 2 * b && out.h == size[1] + 2 * b, "%s %d x %d: %d x %d", key, size[0], size[1], out.w, out.h);
      Film plain = film;                     // the middle of a small even picture is the same whatever its shape
      plain.grain = 0;
      const RGB8 q = develop("frame", bare, LinearInfo(), plain, lut, DevelopParams(), r);
      static int mid[3];
      const uint8_t* m = q.row(size[1] / 2) + (size[0] / 2) * 3;
      if (size[0] * size[1] == 1) for (int c = 0; c < 3; c++) mid[c] = m[c];
      if (size[0] % 2 && size[1] % 2)
        CHECK(std::abs(m[0] - mid[0]) <= 1 && std::abs(m[1] - mid[1]) <= 1 && std::abs(m[2] - mid[2]) <= 1, "%s %d x %d: %d, not %d", key, size[0], size[1], m[1], mid[1]);
    }
  }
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

// a filter on a RAW, through the C interface: the light that the read tells of, the same ratio whatever white balance the
// frame was read with, the EXIF and the preview
static void test_filter_light(const std::string& data, const std::string& tmp) {
  const int active[4] = {4, 6, 132, 198}, crop[4] = {10, 6, 160, 108};
  // bluish on the left, reddish on the right, within sRGB at both balances (what is cut at 0 cannot come back)
  auto value = [](int x, int y) -> uint16_t {
    if (x < 0 || y < 0) return 0;
    const bool r = !(x & 1) && !(y & 1), b = (x & 1) && (y & 1), left = x < 96;
    return (uint16_t)(r ? (left ? 10000 : 12500) : b ? (left ? 12500 : 10000) : 11000);
  };
  const std::string path = tmp + "/mfdev_test_filter.dng", jpg = tmp + "/mfdev_test_filter.jpg";
  write_file(path, make_dng(204, 136, active, crop, 1, value));
  LinearInfo cam, film;
  const RGBf a = linear(path, 0, cam), b = linear(path, 0, film, {}, 4500);
  bool uncut = true;
  for (int x : {20, 40, 120, 140})
    for (int c = 0; c < 3; c++) uncut = uncut && a.row(50)[x * 3 + c] > 0 && b.row(50)[x * 3 + c] > 0 && a.row(50)[x * 3 + c] < cam.clip && b.row(50)[x * 3 + c] < film.clip;
  CHECK(uncut, "a colour of the test is cut");
  CHECK(cam.to_light[0][0] == 1 && cam.to_light[0][1] == 0 && cam.light > 5000 && cam.light < 8000 && film.light == cam.light, "the light %g, %g", cam.light, film.light);
  FilterTable t;
  const Film hp5 = load_film(data, "hp5");
  double worst = 0, most = 0;
  for (const char* key : {"8", "25", "58", "47"}) {
    filter_for(data, key, hp5, t);
    for (int x : {20, 40, 120, 140}) {
      const float *p = a.row(50) + x * 3, *q = b.row(50) + x * 3;
      // the same colour to the two pictures' own scale (dark is a fixed number), compared at one brightness
      float pn[3], qn[3];
      double back[3], sp = 0, sq = 0;
      for (int c = 0; c < 3; c++) back[c] = film.to_light[c][0] * q[0] + film.to_light[c][1] * q[1] + film.to_light[c][2] * q[2];
      for (int c = 0; c < 3; c++) sp += p[c], sq += back[c];
      for (int c = 0; c < 3; c++) pn[c] = (float)(p[c] * 100 / sp), qn[c] = (float)(q[c] * 100 / sq);
      const double rp = std::log2(through(t, pn, cam)), rq = std::log2(through(t, qn, film));
      worst = std::max(worst, std::fabs(rp - rq)), most = std::max(most, std::fabs(rp));
    }
  }
  CHECK(worst < 0.01 && most > 0.2, "the two white balances: %g stops apart, the filters move %g", worst, most);
  mfdev_job* job = mfdev_job_new();
  auto opts = [&](const std::string& more) { return "{\"film\": \"hp5\", \"seed\": 1" + more + ", \"data_dir\": " + json_str(data) + "}"; };
  auto develop_to = [&](const std::string& more) {
    CHECK(mfdev_develop(job, path.c_str(), jpg.c_str(), opts(more).c_str()) == 0, "%s", mfdev_job_error(job));
    return read_file(jpg);
  };
  const std::string plain = develop_to(""), none = develop_to(", \"filter\": \"none\""), red = develop_to(", \"filter\": \"25\", \"paper\": \"kodak-ektalure\"");
  CHECK(plain == none, "none");
  CHECK(plain.find(std::string("Enlarger, like ILFORD HP5 Plus") + '\0') != std::string::npos &&
            red.find(std::string("Enlarger, like ILFORD HP5 Plus through a red filter on a paper like KODAK Ektalure") + '\0') != std::string::npos,
        "the EXIF");
  CHECK(develop_to(", \"filter\": \"collodion\"").find(std::string("Enlarger, like ILFORD HP5 Plus like wet collodion") + '\0') != std::string::npos, "the EXIF of collodion");
  CHECK(mfdev_develop(job, path.c_str(), jpg.c_str(), opts(", \"filter\": \"26\"").c_str()) == -1 && std::string(mfdev_job_error(job)) == "no filter 26", "%s",
        mfdev_job_error(job));
  CHECK(mfdev_filters(job, opts("").c_str()) == 0 && std::string(mfdev_job_info(job)) == filters_json(data, hp5) &&
            std::string(mfdev_job_info(job)).find("{\"key\": \"25\", \"name\": \"red\", \"number\": \"25\", \"factor\": 8}") != std::string::npos,
        "%s", mfdev_job_info(job));
  CHECK(mfdev_filters(job, ("{\"film\": \"portra400\", \"data_dir\": " + json_str(data) + "}").c_str()) == 0 &&
            std::string(mfdev_job_info(job)) == "{\"filters\": []}", "%s", mfdev_job_info(job));
  // the preview, and the same in two steps, as the desktop makes it: the read's info handed on
  auto pixels = [&] {
    int32_t w = 0, h = 0, bps = 0;
    const uint8_t* p = (const uint8_t*)mfdev_job_pixels(job, &w, &h, &bps);
    return std::vector<uint8_t>(p, p + (size_t)w * h * 3);
  };
  const std::string on = opts(", \"long_edge\": 60, \"kelvin\": 4500, \"filter\": \"25\"");
  CHECK(mfdev_preview_opts(job, path.c_str(), opts(", \"long_edge\": 60, \"kelvin\": 4500").c_str()) == 0, "%s", mfdev_job_error(job));
  const std::vector<uint8_t> before = pixels();
  CHECK(mfdev_preview_opts(job, path.c_str(), on.c_str()) == 0, "%s", mfdev_job_error(job));
  const std::vector<uint8_t> phone = pixels();
  CHECK(phone != before, "the preview through a filter");
  CHECK(mfdev_preview_linear(job, path.c_str(), 60, 4500) == 0, "%s", mfdev_job_error(job));
  int32_t w = 0, h = 0, bps = 0;
  const float* lin = (const float*)mfdev_job_pixels(job, &w, &h, &bps);
  const std::vector<float> small(lin, lin + (size_t)w * h * 3);
  const std::string info = mfdev_job_info(job);
  CHECK(info.find("\"light\": ") != std::string::npos && info.find("\"to_light\": [[") != std::string::npos, "%s", info.c_str());
  LinearInfo li;
  const RGBf sm = preview_linear(path, 60, 4500, li);
  const Json ij = Json::parse(info);
  bool same = ij.number("light", 0) == li.light && sm.d == small;
  for (int r = 0; r < 3; r++)
    for (int c = 0; c < 3; c++) same = same && ij["to_light"].arr[r].arr[c].num == li.to_light[r][c];
  CHECK(same, "the read's info, number for number");
  // the film's entry of films.json as it stands there
  const std::string films = read_file(data + "/films.json");
  size_t from = films.rfind('{', films.find("\"hp5\"")), to = from;
  for (int deep = 0; to < films.size(); to++) {
    deep += (films[to] == '{') - (films[to] == '}');
    if (deep == 0) break;
  }
  const std::string entry = films.substr(from, to + 1 - from), table = table_path(data, hp5);
  CHECK(mfdev_develop_linear(job, path.c_str(), small.data(), w, h, info.c_str(), entry.c_str(), table.c_str(), opts(", \"filter\": \"25\"").c_str()) == 0, "%s",
        mfdev_job_error(job));
  const std::vector<uint8_t> desktop = pixels();
  // the same seed for both: the preview's comes from the frame's name, so the grain is left out
  CHECK(mfdev_preview_opts(job, path.c_str(), opts(", \"long_edge\": 60, \"kelvin\": 4500, \"filter\": \"25\", \"no_grain\": true").c_str()) == 0, "%s", mfdev_job_error(job));
  const std::vector<uint8_t> bare = pixels();
  CHECK(mfdev_develop_linear(job, path.c_str(), small.data(), w, h, info.c_str(), entry.c_str(), table.c_str(),
                             opts(", \"filter\": \"25\", \"no_grain\": true").c_str()) == 0 && pixels() == bare && desktop != bare,
        "the desktop's preview is the phone's");
  // without the read's info the frame is taken for daylight's
  CHECK(mfdev_develop_linear(job, path.c_str(), small.data(), w, h, "{}", entry.c_str(), table.c_str(),
                             opts(", \"filter\": \"25\", \"no_grain\": true").c_str()) == 0 && pixels() != bare, "without the info");
  mfdev_job_free(job);
  std::remove(path.c_str());
  std::remove(jpg.c_str());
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
  GrainTable grain;
  if (grain_table_for(data, film, grain)) dp.grain = &grain;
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

// ------------------------------------------------------------------ the date in the corner

// a flat W x H frame of scene light in the film's colours alone (no halation, softness, nor grain unless asked for); o: the date (when) and the other extras
static RGB8 flat_print(const std::string& data, const char* key, int W, int H, float light, DevelopParams o, int orientation = 1, bool grain = false) {
  Film f = load_film(data, key);
  f.halation = f.soft = f.edge = 0;
  if (!grain) f.grain = 0;
  const Table lut = load_table(table_path(data, f));
  RGBf img(W, H);
  std::fill(img.d.begin(), img.d.end(), light);
  LinearInfo li;
  li.orientation = orientation;
  if (!o.has_seed) o.has_seed = true, o.seed = 5;
  if (!f.slide) o.ev_offset = -scanner_ev(img, f);
  o.knobs.sensor_quiet = o.knobs.chroma_sigma = 0;               // nothing to clean
  DevelopResult r;
  return develop("frame", img, li, f, lut, o, r);
}

// where a, on a dark ground, differs from b by half the greatest difference in blue or more (the white digits: their orange
// glow has next to none): how far that is from each edge of the picture, in mm of a frame 36 mm long
struct DateBox {
  double left = -1, top = -1, right = -1, bottom = -1, w = 0, h = 0;
};
static DateBox date_box(const RGB8& a, const RGB8& b) {
  DateBox r;
  if (a.w != b.w || a.h != b.h) return r;
  int most = 0, x0 = a.w, x1 = -1, y0 = a.h, y1 = -1;
  for (size_t i = 2; i < a.d.size(); i += 3) most = std::max(most, std::abs(a.d[i] - b.d[i]));
  if (!most) return r;
  for (int y = 0; y < a.h; y++)
    for (int x = 0; x < a.w; x++)
      if (2 * std::abs(a.row(y)[x * 3 + 2] - b.row(y)[x * 3 + 2]) >= most)
        x0 = std::min(x0, x), x1 = std::max(x1, x), y0 = std::min(y0, y), y1 = std::max(y1, y);
  const double mm = 36.0 / std::max(a.w, a.h);
  r = {x0 * mm, y0 * mm, (a.w - 1 - x1) * mm, (a.h - 1 - y1) * mm, (x1 + 1 - x0) * mm, (y1 + 1 - y0) * mm};
  return r;
}

// the date in the corner of a dark frame, read back as "'26 12  6": of each digit's place its seven strokes, lit or not, and
// between them the ground, never lit; "" when there is none, a ? for a place that is no digit
static std::string date_read(const std::string& data, const char* when) {
  static const char* const STROKES[10] = {"abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg"};
  const P::DateLook& k = P::DATE_LOOK;
  const int W = 2592, H = 1728;
  const double ppm = W / 36.0, tall = 0.72 * ppm;
  DevelopParams none, dated;
  dated.when = when;
  const RGB8 a = flat_print(data, "gold200", W, H, 0.02f, none), b = flat_print(data, "gold200", W, H, 0.02f, dated);
  if (a.d == b.d) return "";
  // lit at x, y of a digit's place (heights of a digit, from its left and its top): blue, which the glow has next to none of
  const double top = H - 2.1 * ppm - tall, wide = k.apostrophe + 5 * k.pitch + 2 * (k.space - (k.pitch - k.width)) + k.width + k.lean;
  double place = 0;
  auto lit = [&](double x, double y) {
    const int px = (int)(W - 3.5 * ppm + (place + x + k.lean * (1 - y) - wide) * tall), py = (int)(top + y * tall);
    return b.row(py)[px * 3 + 2] - a.row(py)[px * 3 + 2] > 60;
  };
  const double m = k.digit_slot / 2, r = k.width - m;
  const struct { char name; double x, y; } at[9] = {{'a', k.width / 2, m}, {'b', r, 0.27}, {'c', r, 0.73}, {'d', k.width / 2, 1 - m}, {'e', m, 0.73},
                                                    {'f', m, 0.27}, {'g', k.width / 2, 0.5}, {'-', k.width / 2, 0.27}, {'-', k.width / 2, 0.73}};
  std::string out = lit(0.04 + m, 0.07) ? "'" : "?";
  for (int i = 0; i < 6; i++) {
    place = k.apostrophe + i * k.pitch + i / 2 * (k.space - (k.pitch - k.width));
    std::string strokes;
    for (const auto& p : at)
      if (lit(p.x, p.y)) strokes += p.name;
    char c = strokes.empty() ? ' ' : '?';
    for (int d = 0; d < 10; d++)
      if (strokes == STROKES[d]) c = (char)('0' + d);
    if (i == 2 || i == 4) out += ' ';
    out += c;
  }
  return out;
}

// its size and place on the film, whatever the picture's size; as the camera was held; cut by a crop; the other extras
static void test_date(const std::string& data, const std::string& tmp) {
  DevelopParams none, dated;
  dated.when = "2028-08-08 10:20:30";                            // every segment, and two places left empty
  double wide = 0;
  for (int W : {5184, 2592, 1296}) {
    const int H = W / 3 * 2;
    const RGB8 a = flat_print(data, "gold200", W, H, 0.02f, none), b = flat_print(data, "gold200", W, H, 0.02f, dated);
    const DateBox d = date_box(a, b);
    CHECK(near(d.h, 0.72, 0.06) && near(d.right, 3.5, 0.06) && near(d.bottom, 2.1, 0.05), "%d: %.3f high, %.3f from the right, %.3f from the bottom",
          W, d.h, d.right, d.bottom);
    CHECK(d.w > 3 && d.w < 6 && (!wide || near(d.w, wide, 0.03)), "%d: %.3f wide", W, d.w);
    wide = d.w;
    if (W != 2592) continue;
    // half size, and with the film's border round it: the same place on the film
    const DateBox h = date_box(pil::reduce2(a), pil::reduce2(b));
    CHECK(near(h.h, d.h, 0.03) && near(h.right, d.right, 0.03) && near(h.bottom, d.bottom, 0.03), "half: %.3f, %.3f, %.3f", h.h, h.right, h.bottom);
    DevelopParams o = dated;
    o.border = true;
    const RGB8 e = flat_print(data, "gold200", W, H, 0.02f, o);
    const int m = border_width(W / P::FULL_W);
    bool same = e.w == W + 2 * m;
    for (int y = H * 3 / 4; same && y < H * 97 / 100; y++) same = std::memcmp(e.row(y + m) + (m + W * 3 / 4) * 3, b.row(y) + W * 3 / 4 * 3, W / 5 * 3) == 0;
    CHECK(same, "with the border");
    // a crop of the frame has the part of the date in it, or none
    o = dated;
    o.frame_w = W, o.frame_h = H, o.crop_x = W - 400, o.crop_y = H - 300;
    const RGB8 c = flat_print(data, "gold200", 300, 200, 0.02f, o);
    same = true;
    int cut = 0;
    for (int y = 0; y < 200; y++)
      for (int x = 0; x < 900; x++) {
        const size_t i = ((size_t)(y + o.crop_y) * W + o.crop_x) * 3 + x;
        same = same && std::abs(c.row(y)[x] - b.d[i]) <= 1;      // (the crop's metering rounds apart)
        cut += b.d[i] != a.d[i];
      }
    CHECK(same && cut > 1000, "a crop through the date: %d", cut);
    o.crop_x = 0;
    const RGB8 far = flat_print(data, "gold200", 300, 200, 0.02f, o);
    o.when = "";
    CHECK(far.d == flat_print(data, "gold200", 300, 200, 0.02f, o).d, "a crop beside the date");
  }

  // turned with the film: 6 bottom left and read downwards, 8 top right and read upwards, 3 top left upside down
  const int W = 864, H = 576;
  const RGB8 lying = flat_print(data, "gold200", W, H, 0.02f, dated);
  for (int orientation : {6, 8, 3, 1}) {
    const bool side = orientation != 3;                          // 1: a tall frame whose tag is not known, as 6
    const int w = side ? H : W, h = side ? W : H;
    const RGB8 a = flat_print(data, "gold200", w, h, 0.02f, none, orientation), b = flat_print(data, "gold200", w, h, 0.02f, dated, orientation);
    const DateBox d = date_box(a, b);
    if (orientation == 8) CHECK(near(d.right, 2.1, 0.05) && near(d.top, 3.5, 0.06), "8: %.3f %.3f", d.right, d.top);
    else if (orientation == 3) CHECK(near(d.left, 3.5, 0.06) && near(d.top, 2.1, 0.05), "3: %.3f %.3f", d.left, d.top);
    else CHECK(near(d.left, 2.1, 0.05) && near(d.bottom, 3.5, 0.06), "%d: %.3f %.3f", orientation, d.left, d.bottom);
    int worst = 0;
    for (int y = 0; y < H; y++)
      for (int x = 0; x < W; x++) {
        const int px = orientation == 3 ? W - 1 - x : orientation == 8 ? y : H - 1 - y, py = orientation == 3 ? H - 1 - y : orientation == 8 ? W - 1 - x : x;
        for (int c = 0; c < 3; c++) worst = std::max(worst, std::abs(b.row(py)[px * 3 + c] - lying.row(y)[x * 3 + c]));
      }
    CHECK(worst <= 1, "%d: not the frame lying down, turned: %d", orientation, worst);
  }

  // nothing but the date changes, with dust and the border too; no date, no change
  DevelopParams all;
  all.dust = all.border = true;
  const RGB8 a = flat_print(data, "gold200", W, H, 0.02f, all);
  all.when = dated.when;
  const RGB8 b = flat_print(data, "gold200", W, H, 0.02f, all);
  int outside = 0;
  for (int y = 0; y < a.h; y++)
    for (int x = 0; x < a.w * 3; x++) outside += a.row(y)[x] != b.row(y)[x] && (y < a.h * 8 / 10 || x < a.w * 3 * 7 / 10);
  CHECK(outside == 0 && a.d != b.d, "%d values beside the date", outside);
  for (const char* when : {"2028-08", "today, or so", "2028-xx-08 10:00:00"}) {
    all.when = when;
    CHECK(flat_print(data, "gold200", W, H, 0.02f, all).d == a.d, "%s", when);
  }

  // the digits as they are seen, a leading 0 of the month and the day left empty; what is no day of the calendar
  for (const auto& d : {std::array<const char*, 2>{"2001-12-23 10:20:30", "'01 12 23"}, {"2045-06-07", "'45  6  7"}, {"2089-10-30 08:00:00", "'89 10 30"},
                        {"2026:12:06 10:20:30", "'26 12  6"}, {"2026/12/06", "'26 12  6"}, {"2024-02-29", "'24  2 29"}, {"2026-13-05", ""}, {"2026-00-05", ""},
                        {"2026-12-00", ""}, {"2026-04-31", ""}, {"2026-02-29", ""}, {"2026-1-6 10:20:30", ""}}) {
    const std::string seen = date_read(data, d[0]);
    CHECK(seen == d[1], "%s is read as %s, not %s", d[0], seen.c_str(), d[1]);
  }

  // black and white: white light alone. On a dark, a mid and a light ground, with the film's grain and without it, on the
  // usual paper and on a neutral, a warm and a cool one, nothing is darker than without the date, nor made whiter than the
  // paper's white; it has the paper's own tones, and the lighter the ground the less there is of it
  for (const char* key : {"hp5", "tmax400"}) {
    const Film film = load_film(data, key);
    const Table table = load_table(table_path(data, film));
    for (const char* paper : {"", "kodak-polymax-fine-art", "kodak-ektalure", "ilford-multigrade-rc-cooltone"}) {
      PaperTones tones;
      const bool other = paper_for(data, paper, film, table, tones), warm = std::string(paper) == "kodak-ektalure";
      for (bool grain : {false, true}) {
        int before = 255;
        for (float light : {0.005f, 0.18f, 1.0f}) {
          DevelopParams o = none;
          if (other) o.paper = &tones;
          const RGB8 p = flat_print(data, key, W, H, light, o, 1, grain);
          o.when = dated.when;
          const RGB8 q = flat_print(data, key, W, H, light, o, 1, grain);
          int lighter = 0, darker = 0, whiter = 0, off = 0;
          for (size_t i = 0; i < q.d.size(); i++) {
            const int c = (int)(i % 3), d = q.d[i] - p.d[i];
            lighter = std::max(lighter, d), darker = std::max(darker, -d);
            whiter += d > 0 && q.d[i] > (other ? tones.at(c, 255) : 255) + 1;
            if (c == 2 && !other) off += q.d[i] != q.d[i - 1] || q.d[i] != q.d[i - 2];
            if (c == 2 && warm) off += q.d[i - 2] < q.d[i - 1] || q.d[i - 1] < q.d[i];
          }
          CHECK(!darker && !whiter && !off, "%s, paper \"%s\", grain %d, on %d: up to %d darker, %d whiter than the paper, %d not in its tones", key, paper,
                grain, p.d[1], darker, whiter, off);
          CHECK(lighter > 0 && lighter < before && (light > 0.01f || lighter > 120), "%s, paper \"%s\", grain %d, on %d: up to %d lighter", key, paper, grain,
                p.d[1], lighter);
          before = lighter;
        }
      }
    }
  }
  // colour film is not black and white: its orange glow takes from a light ground (as measured before black and white film
  // had a look of its own), and a slide has it as well
  const RGB8 la = flat_print(data, "gold200", W, H, 1.0f, none), lb = flat_print(data, "gold200", W, H, 1.0f, dated);
  int less[3] = {0, 0, 0};
  for (size_t i = 0; i < la.d.size(); i++) less[i % 3] = std::max(less[i % 3], la.d[i] - lb.d[i]);
  CHECK(!less[0] && near(less[1], 33, 3) && near(less[2], 72, 3), "colour film on a light ground: %d %d %d darker", less[0], less[1], less[2]);
  const RGB8 sa = flat_print(data, "e100vs", W, H, 0.02f, none), sb = flat_print(data, "e100vs", W, H, 0.02f, dated);
  int more[3] = {0, 0, 0};
  for (size_t i = 0; i < sa.d.size(); i++) more[i % 3] = std::max(more[i % 3], sb.d[i] - sa.d[i]);
  CHECK(more[0] > more[1] + 15 && more[1] > more[2] + 10, "a slide: %d %d %d", more[0], more[1], more[2]);
  // dust lies on the film: on a slide it is dark over the date as well
  DevelopParams dusty;
  dusty.dust = dusty.has_seed = true, dusty.seed = 1405;                // a speck on the date
  const RGB8 da = flat_print(data, "e100vs", W, H, 0.2f, dusty), ca = flat_print(data, "e100vs", W, H, 0.2f, none);
  dusty.when = dated.when;
  const RGB8 db = flat_print(data, "e100vs", W, H, 0.2f, dusty), cb = flat_print(data, "e100vs", W, H, 0.2f, dated);
  int under = 0, clean = 0, dirty = 0;   // how much the date lightens them, without dust and with it (laid over the dust: twice as much)
  for (size_t i = 0; i < ca.d.size(); i += 3)
    if (cb.d[i] > ca.d[i] + 20 && da.d[i] < ca.d[i] - 80) under++, clean += cb.d[i] - ca.d[i], dirty += db.d[i] - da.d[i];
  CHECK(under > 3 && dirty < clean * 3 / 2, "%d dusty pixels of the date, lighter by %d, by %d without dust", under, dirty, clean);

  // the previews: the date when it is asked for, the phone's and the desktop's alike
  const int active[4] = {0, 0, 800, 1200}, crop[4] = {0, 0, 1200, 800};
  auto value = [](int x, int y) -> uint16_t { return (uint16_t)(3000 + (x / 20 + y / 20) % 2 * 300); };
  for (int orientation : {1, 6, 8, 3}) {
    const std::string path = tmp + "/mfdev_test_date" + std::to_string(orientation) + ".dng";
    write_file(path, make_dng(1200, 800, active, crop, orientation, value));
    auto preview = [&](const std::string& more) {
      mfdev_job* job = mfdev_job_new();
      const std::string opts = "{\"film\": \"gold200\", \"long_edge\": 720, \"no_grain\": true, \"seed\": 5" + more + ", \"data_dir\": " + json_str(data) + "}";
      const int32_t got = mfdev_preview_opts(job, path.c_str(), opts.c_str());
      CHECK(got == 0, "%s", mfdev_job_error(job));
      int32_t w = 0, h = 0, bps = 0;
      const uint8_t* px = (const uint8_t*)mfdev_job_pixels(job, &w, &h, &bps);
      RGB8 p(w, h);
      if (px) std::memcpy(p.d.data(), px, p.d.size());
      mfdev_job_free(job);
      return p;
    };
    const RGB8 plain = preview(""), with = preview(", \"date\": true, \"when\": \"2028-08-08 10:20:30\"");
    CHECK(preview(", \"date\": false, \"when\": \"2028-08-08\"").d == plain.d, "%d: not asked for", orientation);
    const DateBox d = date_box(plain, with);
    const double x = orientation == 8 || orientation == 1 ? d.right : d.left, y = orientation == 1 || orientation == 6 ? d.bottom : d.top;
    const bool side = orientation == 6 || orientation == 8;
    CHECK(near(side ? y : x, 3.5, 0.1) && near(side ? x : y, 2.1, 0.1), "%d: a preview's at %.2f, %.2f", orientation, x, y);
    CHECK(preview(", \"date\": true").d != plain.d, "%d: the RAW's own date", orientation);
    // the desktop reads the frame, then develops it (mfdev_preview_linear, mfdev_develop_linear)
    mfdev_job *read = mfdev_job_new(), *job = mfdev_job_new();
    int32_t w = 0, h = 0, bps = 0;
    CHECK(mfdev_preview_linear(read, path.c_str(), 720, 0) == 0, "%s", mfdev_job_error(read));
    const float* lin = (const float*)mfdev_job_pixels(read, &w, &h, &bps);
    const std::string opts = "{\"no_grain\": true, \"when\": \"2028-08-08 10:20:30\", \"data_dir\": " + json_str(data) + "}";
    const Film f = load_film(data, "gold200");
    const std::string film = "{\"index\": " + std::to_string(f.index) + ", \"key\": \"gold200\", \"ev\": 0.5}";
    CHECK(mfdev_develop_linear(job, path.c_str(), lin, w, h, mfdev_job_info(read), film.c_str(), table_path(data, f).c_str(), opts.c_str()) == 0,
          "%s", mfdev_job_error(job));
    const uint8_t* px = (const uint8_t*)mfdev_job_pixels(job, &w, &h, &bps);
    RGB8 desk(w, h);
    if (px) std::memcpy(desk.d.data(), px, desk.d.size());
    mfdev_job_free(job);
    job = mfdev_job_new();
    CHECK(mfdev_develop_linear(job, path.c_str(), lin, w, h, mfdev_job_info(read), film.c_str(), table_path(data, f).c_str(),
                               ("{\"no_grain\": true, \"data_dir\": " + json_str(data) + "}").c_str()) == 0, "%s", mfdev_job_error(job));
    px = (const uint8_t*)mfdev_job_pixels(job, &w, &h, &bps);
    RGB8 bare(w, h);
    if (px) std::memcpy(bare.d.data(), px, bare.d.size());
    const DateBox e = date_box(bare, desk);
    CHECK(near(e.left, d.left, 0.06) && near(e.top, d.top, 0.06) && near(e.h, d.h, 0.06), "%d: the desktop's at %.2f, %.2f", orientation, e.left, e.top);
    mfdev_job_free(job);
    mfdev_job_free(read);
    std::remove(path.c_str());
  }
}

// the look of the date (params.h, DATE_LOOK) and of nothing else: another look, other numbers here. How strong the
// glow and how solid the digits are, across the lower right stroke of the last 6 of '26 12  6 in a frame 5184 wide: from
// the prototype the owner chose from, as is how they are laid on (the glow and the digits at 70 %; on black and white film
// white light alone, which takes nothing from the ground).
static void test_date_look(const std::string& data) {
  const double across[5][3] = {{0, 0.922, 0.947}, {8, 0.629, 0.317}, {14, 0.363, 0.011}, {24, 0.085, 0}, {36, 0.006, 0}};   // pixels from its middle
  const double colour[3][3] = {{0.595, 0.268, 0.036}, {0, 0.214, 0.378}, {255, 252, 245}};   // the glow's light, what it takes; the digits
  const double white[3] = {0.7, 0, 255};                                                      // the same three on black and white film
  const int W = 1300, H = 500;                                   // the corner of a 5184 x 3456 frame: 144 pixels a mm
  DevelopParams none, dated;
  none.frame_w = 5184, none.frame_h = 3456, none.crop_x = 5184 - W, none.crop_y = 3456 - H;
  dated = none;
  dated.when = "2026-12-06 10:20:30";
  for (const char* key : {"gold200", "hp5"})
    for (float light : {0.01f, 0.18f, 1.0f}) {                   // dark, grey, light
      const RGB8 a = flat_print(data, key, W, H, light, none), b = flat_print(data, key, W, H, light, dated);
      for (const auto& p : across)
        for (int c = 0; c < 3; c++) {
          const size_t i = ((size_t)(3127 - none.crop_y) * W + 4666 - none.crop_x + (int)p[0]) * 3 + c;
          double k[3];
          for (int j = 0; j < 3; j++) k[j] = key[0] == 'h' ? white[j] : colour[j][c];
          const double glow = (255 - (255 - a.d[i]) * (1 - k[0] * p[1])) * (1 - k[1] * p[1]), want = glow + (k[2] - glow) * 0.7 * p[2];
          CHECK(near(b.d[i], want, 3), "%s, colour %d on %d, %g pixels out: %d, not %.0f", key, c, a.d[i], p[0], b.d[i], want);
        }
    }
}

// The picture's own texture in the digits, so they lie in it and not on it: the ground shows through (the 30 % they leave)
// and the digits themselves have 0.3 of what is finer than 0.03 mm. Rows two pixels high (0.014 mm), dark and darker.
static void test_date_texture(const std::string& data) {
  const int W = 1300, H = 500, x = 4666 - (5184 - W), y = 3127 - (3456 - H);   // as in test_date_look: the middle of a stroke
  Film f = load_film(data, "gold200");
  f.grain = f.halation = f.soft = f.edge = 0;
  const Table lut = load_table(table_path(data, f));
  RGBf img(W, H);
  for (size_t i = 0; i < img.d.size(); i++) img.d[i] = i / 3 / W / 2 % 2 ? 0.10f : 0.05f;
  auto print = [&](const char* when) {
    RGBf copy = img;
    DevelopParams o;
    o.when = when, o.has_seed = true, o.seed = 5, o.ev_offset = -scanner_ev(img, f);
    o.frame_w = 5184, o.frame_h = 3456, o.crop_x = 5184 - W, o.crop_y = 3456 - H;
    o.knobs.sensor_quiet = o.knobs.chroma_sigma = 0;
    DevelopResult r;
    return develop("frame", copy, LinearInfo(), f, lut, o, r);
  };
  const RGB8 a = print(""), b = print("2026-12-06");
  for (int c = 0; c < 3; c++) {
    auto apart = [&](const RGB8& p) {                            // two light rows less the dark one over and under them
      const int l = y + 2 - y % 4;
      return (p.row(l)[x * 3 + c] + p.row(l + 1)[x * 3 + c] - p.row(l - 1)[x * 3 + c] - p.row(l + 2)[x * 3 + c]) / 2.0;
    };
    // the ink is all but as light as it goes, which cuts off some of its texture
    static const double INK[3] = {255, 252, 245}, GLOW[3] = {0.595, 0.425, 0.40};   // GLOW: what the glow takes of the ground's contrast
    const double was = apart(a), solid = 0.7 * 0.947, fine = 0.3 * was / 2;
    const double want = was * (1 - GLOW[c] * 0.922) * (1 - solid) + (std::min(INK[c] + fine, 255.0) - (INK[c] - fine)) * solid;
    CHECK(was > 25 && near(apart(b), want, 1.6), "colour %d: %.1f apart in the picture, %.1f in the digits, not %.1f", c, was, apart(b), want);
  }
}

// An own LUT with less colour than the film's table, or none, on colour film: the date has as much less of it, so on a
// black-and-white print, toned or not, it is the white one of black and white film (test_date_look).
static void test_date_lut(const std::string& data, const std::string& tmp) {
  const Film f = load_film(data, "gold200");
  const Table own = load_table(table_path(data, f));
  const std::string film = "{\"index\": " + std::to_string(f.index) + ", \"key\": \"gold200\"}", path = tmp + "/mfdev_test_date.cube";
  const int W = 1296, H = 864;
  struct Date { double red = 0, blue = 0, green = 0; bool grey = true; int lighter = 0, darker = 0; };
  // the film's own table with this share of its colour, toned by so many levels red over blue, as a .cube
  auto write_lut = [&](float share, float tone) {
    Table t = own;
    for (size_t i = 0; i < t.v.size(); i += 3) {
      float* o = &t.v[i];
      const float grey = o[0] * P::LUMA[0] + o[1] * P::LUMA[1] + o[2] * P::LUMA[2];
      for (int c = 0; c < 3; c++) o[c] = grey + share * (o[c] - grey) + (1 - c) * tone * (1 - grey / 255);
    }
    write_file(path, film_table_cube(t));
  };
  auto changed = [&](const RGB8& a, const RGB8& b) {             // what the date changes
    Date d;
    for (size_t i = 0; i < a.d.size() && a.d.size() == b.d.size(); i += 3) {
      const int r = b.d[i] - a.d[i], g = b.d[i + 1] - a.d[i + 1], bl = b.d[i + 2] - a.d[i + 2];
      d.red += r, d.green += g, d.blue += bl;
      d.grey = d.grey && r == g && g == bl;
      d.lighter = std::max(d.lighter, g), d.darker = std::max({d.darker, -r, -g, -bl});
    }
    return d;
  };
  auto date = [&](float share, float tone, float light) {
    write_lut(share, tone);
    const std::vector<float> lin((size_t)W * H * 3, light);
    auto print = [&](const char* when) {
      mfdev_job* job = mfdev_job_new();
      const std::string opts = std::string("{\"no_grain\": true, \"lut_input\": \"cineon\", \"seed\": 5, \"ev\": ") + (light < 0.1f ? "-3" : light < 0.5f ? "0" : "3") + ", \"when\": \"" + when +
                               "\", \"lut\": " + json_str(path) + ", \"data_dir\": " + json_str(data) + "}";
      CHECK(mfdev_develop_linear(job, "frame", lin.data(), W, H, "{\"clip\": 1}", film.c_str(), path.c_str(), opts.c_str()) == 0, "%s", mfdev_job_error(job));
      int32_t w = 0, h = 0, bps = 0;
      const uint8_t* px = (const uint8_t*)mfdev_job_pixels(job, &w, &h, &bps);
      RGB8 p(w, h);
      if (px) std::memcpy(p.d.data(), px, p.d.size());
      mfdev_job_free(job);
      return p;
    };
    return changed(print(""), print("2026-12-06"));
  };
  const Date all = date(1, 0, 0.02f), half = date(0.5f, 0, 0.02f), none = date(0, 0, 0.02f), sepia = date(0, 12, 0.02f);
  CHECK(all.red > 1.3 * all.green && all.green > 1.1 * all.blue, "the film's own colour: %.0f %.0f %.0f", all.red, all.green, all.blue);
  CHECK(none.grey && none.lighter > 120 && !none.darker, "a black-and-white LUT: %.0f %.0f %.0f", none.red, none.green, none.blue);
  CHECK(sepia.grey && sepia.lighter > 120, "a toned one: %.0f %.0f %.0f", sepia.red, sepia.green, sepia.blue);
  int before[2] = {none.lighter, sepia.lighter};
  CHECK(!sepia.darker, "a toned one, on a dark ground: up to %d darker", sepia.darker);
  for (float light : {0.18f, 1.0f})                              // a mid and a white ground: nothing is darker there either
    for (int toned : {0, 1}) {
      const Date d = date(0, 12.0f * toned, light);
      CHECK(!d.darker && d.lighter > 0 && d.lighter < before[toned], "toned %d, light %g: up to %d darker, %d lighter", toned, light, d.darker, d.lighter);
      before[toned] = d.lighter;
    }
  const double left = (half.red - half.blue) / (all.red - all.blue);
  CHECK(near(left, 0.5, 0.06), "half the film's colour: %.2f of the date's", left);

  // a whole frame and the phone's preview, from a RAW: the same
  const int active[4] = {0, 0, 800, 1200}, crop[4] = {0, 0, 1200, 800};
  const std::string raw = tmp + "/mfdev_test_date_lut.dng";
  write_file(raw, make_dng(1200, 800, active, crop, 1, [](int x, int y) -> uint16_t { return (uint16_t)(3000 + (x / 20 + y / 20) % 2 * 300); }));
  write_lut(0, 0);
  FrameOptions o;
  o.film = "gold200", o.data_dir = data, o.lut = path, o.lut_input = "cineon", o.when = "2026-12-06", o.profile.no_grain = true;
  RGB8 frame[2], preview[2];
  for (int with : {0, 1}) {
    o.date = with;
    develop_frame(raw, "", o, {}, nullptr, &frame[with]);
    preview_jpeg(raw, o.film, 0, 1000, data, {}, &preview[with], path, "cineon", o.profile, CUBE_MAX_3D, with, o.when);
  }
  for (const Date& d : {changed(frame[0], frame[1]), changed(preview[0], preview[1])})
    CHECK(d.grey && d.lighter > 60, "from a RAW: %.0f %.0f %.0f, up to %d lighter", d.red, d.green, d.blue, d.lighter);
  std::remove(raw.c_str());
  std::remove(path.c_str());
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
  test_date(data, tmp);
  test_date_look(data);
  test_date_texture(data);
  test_date_lut(data, tmp);
  test_jpegs();
  test_film_wb();
  test_profile(data);
  test_papers(data);
  test_filter_file(tmp);
  test_filters(data, tmp);
  test_filter_light(data, tmp);
  test_layer_grain(data);
  test_silver_grain(data);
  test_grain_file(data, tmp);
  test_grain_lut(data);
  test_thin(data);
  test_prefetch(data, tmp);
  test_half_read(tmp);
  std::printf("mfdev_test: %d passed, %d failed\n", g_pass, g_fail);
  return g_fail ? 1 : 0;
}
