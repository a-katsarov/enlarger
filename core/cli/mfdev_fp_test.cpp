// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// mfdev_fp_test: a film's grain fingerprint (grain_fp in films.json) is used only when all of it can
// be used. A malformed one (NaN or infinity, sigma or p not strictly increasing, rows too short,
// sizes out of range) must leave the film with its parametric grain: no crash, and the same bytes as
// the film without grain_fp. Also: develop_linear refuses a crop that does not fit its frame.
//
//   mfdev_fp_test DATA_DIR
//
// Built plain and with -DMF_SANITIZE=address / thread, and run by tools/stress_host.sh.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

#include "../include/mfdev.h"

namespace {

const int W = 160, H = 96;

std::string film_line(const std::string& data, const std::string& key) {
  std::ifstream f(data + "/films.json");
  std::string line;
  while (std::getline(f, line))
    if (line.find("\"key\": \"" + key + "\"") != std::string::npos) {
      size_t a = line.find('{'), b = line.rfind('}');
      return line.substr(a, b - a + 1);
    }
  return "";
}

// the entry without its own grain_fp and grain_tone_gain, and without the grain of its layers (it would win)
std::string without_fp(std::string s) {
  const std::string table = ", \"grain_table\": \"";
  const size_t t = s.find(table);
  if (t != std::string::npos) s.erase(t, s.find('"', t + table.size()) + 1 - t);
  for (const char* k : {", \"grain_fp\": ", ", \"grain_tone_curve\": ", ", \"grain_tone_gain\": "}) {
    size_t a = s.find(k);
    if (a == std::string::npos) continue;
    size_t i = a + std::strlen(k);
    int depth = 0;
    do {
      if (s[i] == '{' || s[i] == '[') depth++;
      if (s[i] == '}' || s[i] == ']') depth--;
      i++;
    } while (depth > 0 && i < s.size());
    s.erase(a, i - a);
  }
  return s;
}

std::string table_of(const std::string& data, const std::string& film) {
  size_t a = film.find("\"index\": ");
  int idx = std::atoi(film.c_str() + a + 9);
  char b[32];
  std::snprintf(b, sizeof b, "/tables/LOOK%02d.LUT", idx);
  return data + b;
}

// develop the test picture; "" if the call failed (its error in err)
std::string develop(const std::vector<float>& lin, int w, int h, const std::string& film,
                    const std::string& table, const std::string& opts, std::string* err = nullptr) {
  mfdev_job* j = mfdev_job_new();
  int r = mfdev_develop_linear(j, "fp_test", lin.data(), w, h, "{\"clip\": 1.0}", film.c_str(),
                               table.c_str(), opts.c_str());
  std::string out;
  if (r == 0) {
    int32_t ow, oh, bps;
    const void* p = mfdev_job_pixels(j, &ow, &oh, &bps);
    out.assign((const char*)p, (size_t)ow * oh * 3 * bps);
  } else if (err) {
    *err = mfdev_job_error(j);
  }
  mfdev_job_free(j);
  return out;
}

struct Case {
  const char* name;
  const char* from;
  const char* to;
};

}  // namespace

int main(int argc, char** argv) {
  if (argc < 2) {
    std::fprintf(stderr, "usage: mfdev_fp_test DATA_DIR\n");
    return 2;
  }
  const std::string data = argv[1];
  if (mfdev_init(data.c_str()) != 0) return 1;
  std::vector<float> lin((size_t)W * H * 3);
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++)
      for (int c = 0; c < 3; c++) lin[((size_t)y * W + x) * 3 + c] = 0.01f + 0.9f * x / W * (0.6f + 0.2f * c) + 0.05f * y / H;
  const std::string opts = "{\"seed\": 7}";
  // a fingerprint that is valid: the malformed ones below are this with one part broken
  const std::string fp =
      ", \"grain_tone_gain\": [1, 1, 1, 1], \"grain_tone_curve\": [[8, 0], [40, 1], [243, 0]], \"grain_fp\": {\"sigma\": [0.5, 1, 2, 4, 8], "
      "\"gain\": [[1, 1, 1, 1], [1, 1, 1, 1], [1, 1, 1, 1], [1, 1, 1, 1]], \"p\": [0.1, 0.5, 0.9], "
      "\"q\": [[-1.3, 0, 1.3], [-1.3, 0, 1.3], [-1.3, 0, 1.3], [-1.3, 0, 1.3]], \"shared\": 0.5, "
      "\"rgb\": [1, 1, 1], \"lp\": 0.5}";
  const std::vector<Case> cases = {
      {"sigma NaN", "\"sigma\": [0.5, 1, 2,", "\"sigma\": [0.5, 1, nan,"},
      {"sigma infinite", "\"sigma\": [0.5, 1, 2, 4, 8]", "\"sigma\": [0.5, 1, 2, 4, inf]"},
      {"sigma huge", "\"sigma\": [0.5, 1, 2, 4, 8]", "\"sigma\": [0.5, 1, 2, 4, 1e300]"},
      {"sigma not increasing", "\"sigma\": [0.5, 1, 2,", "\"sigma\": [0.5, 2, 1,"},
      {"sigma equal", "\"sigma\": [0.5, 1, 2,", "\"sigma\": [0.5, 1, 1,"},
      {"sigma negative", "\"sigma\": [0.5,", "\"sigma\": [-0.5,"},
      {"sigma one value", "\"sigma\": [0.5, 1, 2, 4, 8]", "\"sigma\": [0.5]"},
      {"sigma not a number", "\"sigma\": [0.5,", "\"sigma\": [\"a\","},
      {"p equal", "\"p\": [0.1, 0.5, 0.9]", "\"p\": [0.1, 0.1, 0.9]"},
      {"p NaN", "\"p\": [0.1, 0.5, 0.9]", "\"p\": [0.1, nan, 0.9]"},
      {"p decreasing", "\"p\": [0.1, 0.5, 0.9]", "\"p\": [0.9, 0.5, 0.1]"},
      {"p at 0 and 1", "\"p\": [0.1, 0.5, 0.9]", "\"p\": [0, 0.5, 1]"},
      {"p one value", "\"p\": [0.1, 0.5, 0.9]", "\"p\": [0.5]"},
      {"gain short row", "\"gain\": [[1, 1, 1, 1],", "\"gain\": [[1, 1, 1],"},
      {"gain NaN", "\"gain\": [[1, 1, 1, 1],", "\"gain\": [[1, nan, 1, 1],"},
      {"gain negative", "\"gain\": [[1, 1, 1, 1],", "\"gain\": [[1, -1, 1, 1],"},
      {"gain three rows", "\"gain\": [[1, 1, 1, 1], ", "\"gain\": ["},
      {"q short row", "\"q\": [[-1.3, 0, 1.3],", "\"q\": [[-1.3, 0],"},
      {"q NaN", "\"q\": [[-1.3, 0, 1.3],", "\"q\": [[-1.3, nan, 1.3],"},
      {"q infinite", "\"q\": [[-1.3, 0, 1.3],", "\"q\": [[-inf, 0, 1.3],"},
      {"shared NaN", "\"shared\": 0.5", "\"shared\": nan"},
      {"rgb NaN", "\"rgb\": [1, 1, 1]", "\"rgb\": [1, nan, 1]"},
      {"rgb short", "\"rgb\": [1, 1, 1]", "\"rgb\": [1, 1]"},
      {"lp NaN", "\"lp\": 0.5", "\"lp\": nan"},
      {"lp huge", "\"lp\": 0.5", "\"lp\": 1e300"},
      {"tone gain NaN", "\"grain_tone_gain\": [1, 1, 1, 1]", "\"grain_tone_gain\": [1, nan, 1, 1]"},
      {"tone gain short", "\"grain_tone_gain\": [1, 1, 1, 1]", "\"grain_tone_gain\": [1, 1]"},
      {"tone gain negative", "\"grain_tone_gain\": [1, 1, 1, 1]", "\"grain_tone_gain\": [1, -1, 1, 1]"},
      {"tone curve NaN", "[40, 1]", "[40, nan]"},
      {"tone curve negative", "[40, 1]", "[40, -1]"},
      {"tone curve not rising", "[40, 1]", "[8, 1]"},
      {"tone curve past white", "[243, 0]", "[256, 0]"},
      {"tone curve a point short", "[40, 1]", "[40]"},
      {"tone curve one point", "[[8, 0], [40, 1], [243, 0]]", "[[8, 0]]"},
      {"tone curve not a list", "[[8, 0], [40, 1], [243, 0]]", "1"},
      {"not an object", "\"grain_fp\": {", "\"grain_fp\": [], \"x\": {"},
  };
  int fails = 0, n = 0;
  for (const char* key : {"portra400", "hp5"}) {   // a colour film and a black-and-white one
    const std::string line = film_line(data, key);
    if (line.empty()) {
      std::printf("FAIL %s: not in films.json\n", key);
      return 1;
    }
    const std::string base = without_fp(line), table = table_of(data, line);
    const std::string good = base.substr(0, base.size() - 1) + fp + "}";
    const std::string ref = develop(lin, W, H, base, table, opts);
    const std::string with_fp = develop(lin, W, H, good, table, opts);
    n += 2;
    if (ref.empty() || with_fp.empty() || ref == with_fp) {
      std::printf("FAIL %s: the valid fingerprint is not used\n", key), fails++;
      continue;
    }
    for (const Case& c : cases) {
      std::string bad = good;
      size_t a = bad.find(c.from);
      if (a == std::string::npos) {
        std::printf("FAIL %s %s: the test's text is not in the film\n", key, c.name), fails++;
        continue;
      }
      bad.replace(a, std::strlen(c.from), c.to);
      const std::string out = develop(lin, W, H, bad, table, opts);
      n++;
      if (out != ref) std::printf("FAIL %s %s: not the parametric grain\n", key, c.name), fails++;
    }
  }
  // the crop of a larger frame
  {
    const std::string line = film_line(data, "portra400"), table = table_of(data, line);
    struct Crop {
      const char* opts;
      bool ok;
    };
    const std::vector<Crop> crops = {
        {"{\"seed\": 7, \"frame_w\": 320, \"frame_h\": 192, \"crop_x\": 160, \"crop_y\": 96}", true},
        {"{\"seed\": 7, \"frame_w\": 320}", true},
        {"{\"seed\": 7, \"frame_w\": 159}", false},
        {"{\"seed\": 7, \"frame_h\": 95}", false},
        {"{\"seed\": 7, \"frame_w\": 320, \"crop_x\": 161}", false},
        {"{\"seed\": 7, \"frame_w\": 320, \"crop_x\": -1}", false},
        {"{\"seed\": 7, \"crop_y\": 1}", false},
        {"{\"seed\": 7, \"frame_w\": 320.5}", false},
        {"{\"seed\": 7, \"frame_w\": 1e12}", false},
        {"{\"seed\": 7, \"frame_w\": nan}", false},
    };
    for (const Crop& c : crops) {
      std::string err;
      const bool ok = !develop(lin, W, H, line, table, c.opts, &err).empty();
      n++;
      if (ok != c.ok) std::printf("FAIL crop %s: %s\n", c.opts, ok ? "accepted" : err.c_str()), fails++;
    }
  }
  std::printf("{\"checks\": %d, \"failures\": %d}\n", n, fails);
  return fails ? 1 : 0;
}
