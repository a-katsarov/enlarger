// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// mfdev: the developing core on the command line; mobile/tools/test_engine_host.sh checks the app's Dart side
// against it.
//
//   mfdev develop RAW OUT.jpg --data DIR --film KEY [--ev E] [--half] [--dust] [--border]
//                 [--date] [--when "YYYY-MM-DD HH:MM:SS"] [--demosaic AHD] [--quality 95]
//                 [--seed N] [--threads N] [--dump DIR] [--rgb OUT.npy]
//                 [--lut FILE.cube --lut-input logc3|slog3|slog3sg3|cineon|rec709|srgb|linear]
//                 [--profile '{"grain_size": 1.2, "film_wb": true, ...}']  (core/src/profile.h)
//                 [--paper KEY]  (data/papers.json, core/src/paper.h; after --profile)
//                 [--filter KEY]  (data/filters.json, core/src/filter.h; after --profile)
//   mfdev preview RAW OUT.jpg --data DIR --film KEY [--ev E] [--long-edge N] [--rgb OUT.npy]
//                 [--lut FILE.cube --lut-input ...] [--profile JSON] [--paper KEY] [--filter KEY] [--date] [--when ...]
//   mfdev embedded RAW OUT.jpg
//
// --dump writes each step's result as .npy (linear, exposed, sensor, filter, chroma, soften, edge, glow,
// grain0-2, print); --rgb the final pixels before JPEG.
#include "peak_rss.h"

#include <chrono>
#include <cstdio>
#include <cstring>
#include <string>

#include "engine.h"
#include "exif.h"
#include "jpeg.h"
#include "mfdev.h"

using namespace mf;

static void npy(const std::string& path, const char* descr, const void* data, size_t bytes,
                std::initializer_list<int> shape) {
  std::string sh = "(";
  for (int s : shape) sh += std::to_string(s) + ", ";
  if (shape.size() > 1) sh.resize(sh.size() - 2);
  sh += ")";
  std::string hdr = std::string("{'descr': '") + descr + "', 'fortran_order': False, 'shape': " + sh + ", }";
  size_t total = 10 + hdr.size() + 1;
  hdr.append((64 - total % 64) % 64, ' ');
  hdr += '\n';
  FILE* f = std::fopen(path.c_str(), "wb");
  if (!f) throw std::runtime_error("cannot write " + path);
  const char magic[] = "\x93NUMPY\x01\x00";
  std::fwrite(magic, 1, 8, f);
  uint16_t hl = (uint16_t)hdr.size();
  std::fwrite(&hl, 2, 1, f);
  std::fwrite(hdr.data(), 1, hdr.size(), f);
  std::fwrite(data, 1, bytes, f);
  std::fclose(f);
}

int main(int argc, char** argv) {
  if (argc < 4) {
    std::fprintf(stderr, "usage: mfdev develop|preview|embedded RAW OUT.jpg [options]\n");
    return 2;
  }
  std::string cmd = argv[1], raw = argv[2], out = argv[3];
  FrameOptions o;
  std::string dump_dir, rgb_path;
  int long_edge = 0;
  for (int i = 4; i < argc; i++) {
    std::string a = argv[i];
    auto next = [&]() -> std::string {
      if (i + 1 >= argc) throw std::runtime_error("missing value for " + a);
      return argv[++i];
    };
    if (a == "--data") o.data_dir = next();
    else if (a == "--film") o.film = next();
    else if (a == "--ev") o.ev = std::stod(next());
    else if (a == "--half") o.half = true;
    else if (a == "--dust") o.dust = true;
    else if (a == "--border") o.border = true;
    else if (a == "--date") o.date = true;
    else if (a == "--when") o.when = next();
    else if (a == "--demosaic") o.demosaic = next();
    else if (a == "--quality") o.quality = std::stoi(next());
    else if (a == "--seed") { o.has_seed = true; o.seed = std::stoull(next()); }
    else if (a == "--threads") set_num_threads(std::stoi(next()));
    else if (a == "--dump") dump_dir = next();
    else if (a == "--rgb") rgb_path = next();
    else if (a == "--long-edge") long_edge = std::stoi(next());
    else if (a == "--film-note") o.film_note = next();
    else if (a == "--lut") o.lut = next();
    else if (a == "--lut-input") o.lut_input = next();
    else if (a == "--profile") o.profile = profile_from_json(Json::parse(next()));
    else if (a == "--paper") o.profile.paper = next();
    else if (a == "--filter") o.profile.filter = next();
    else throw std::runtime_error("unknown option " + a);
  }
  auto t0 = std::chrono::steady_clock::now();
  try {
    if (cmd == "embedded") {
      int orient = 1;
      std::vector<uint8_t> j = embedded_jpeg(raw, &orient);
      if (j.empty()) { std::printf("{\"jpeg\": null}\n"); return 1; }
      write_file_atomic(out, j);
      std::printf("{\"bytes\": %zu, \"orientation\": %d}\n", j.size(), orient);
      return 0;
    }
    Dumper d;
    if (!dump_dir.empty()) {
      d.rgb = [&](const char* n, const RGBf& x) {
        npy(dump_dir + "/" + n + ".npy", "<f4", x.d.data(), x.d.size() * 4, {x.h, x.w, 3});
      };
      d.plane = [&](const char* n, const Plane& x) {
        npy(dump_dir + "/" + n + ".npy", "<f4", x.d.data(), x.d.size() * 4, {x.h, x.w});
      };
      d.rgb8 = [&](const char* n, const RGB8& x) {
        npy(dump_dir + "/" + n + ".npy", "|u1", x.d.data(), x.d.size(), {x.h, x.w, 3});
      };
    }
    RGB8 px;
    std::string info;
    Progress pr = [](double f, const char* st) {
      static const char* last = "";
      if (std::strcmp(last, st) != 0) {
        std::fprintf(stderr, "  %5.1f%% %s\n", f * 100, st);
        last = st;
      }
      return true;
    };
    if (cmd == "develop") {
      info = develop_frame(raw, out, o, pr, dump_dir.empty() ? nullptr : &d, &px);
    } else if (cmd == "preview") {
      std::vector<uint8_t> j = preview_jpeg(raw, o.film, o.ev, long_edge, o.data_dir, pr, &px, o.lut, o.lut_input, o.profile, o.lut_max_size,
                                             o.date, o.when);
      write_file_atomic(out, j);
      info = "{\"w\": " + std::to_string(px.w) + ", \"h\": " + std::to_string(px.h) + "}";
    } else {
      throw std::runtime_error("unknown command " + cmd);
    }
    if (!rgb_path.empty()) npy(rgb_path, "|u1", px.d.data(), px.d.size(), {px.h, px.w, 3});
    double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
    std::printf("%s\n{\"wall\": %.2f, \"peak_rss_mb\": %.0f}\n", info.c_str(), secs, peak_rss_mb());
  } catch (const std::exception& e) {
    std::fprintf(stderr, "mfdev: %s\n", e.what());
    return 1;
  }
  return 0;
}
