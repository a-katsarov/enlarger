// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
#include "engine.h"

#include <sys/stat.h>

#include <chrono>
#include <cmath>
#include <cstdio>
#include <atomic>
#include <cstring>
#include <list>
#include <mutex>

#include "../include/mfdev.h"
#include "exif.h"
#include "jpeg.h"
#include "libraw/libraw.h"
#include "params.h"
#include "pil.h"

namespace mf {

FrameOptions frame_options_from_json(const std::string& json, const std::string& dd) {
  Json j = json.empty() ? Json() : Json::parse(json);
  FrameOptions o;
  o.film = j.string("film", "");
  o.data_dir = j.string("data_dir", dd);
  o.demosaic = j.string("demosaic", "AHD");
  o.ev = j.number("ev", 0);
  o.half = j.boolean("half", false);
  o.dust = j.boolean("dust", false);
  o.border = j.boolean("border", false);
  o.date = j.boolean("date", false);
  o.quality = (int)j.number("quality", P::JPEG_QUALITY);
  o.when = j.string("when", "");
  o.film_note = j.string("film_note", "");
  o.frame_name = j.string("frame_name", "");
  if (j["seed"].type == Json::Number) {
    o.has_seed = true;
    o.seed = (uint64_t)j["seed"].num;
  }
  if (j["film_def"].type == Json::Object) {
    o.has_film_def = true;
    o.film_def = Film::of(j["film_def"]);
  }
  return o;
}

Knobs knobs_from_json(const Json& j) {
  Knobs k;
  if (j.type != Json::Object) return k;
  k.sensor_quiet = j.number("SENSOR_QUIET", k.sensor_quiet);
  k.chroma_sigma = j.number("CHROMA_SIGMA", k.chroma_sigma);
  k.grain_shared = j.number("GRAIN_SHARED", k.grain_shared);
  k.grain_post = j.number("GRAIN_POST", k.grain_post);
  const Json& rgb = j["GRAIN_RGB"];
  if (rgb.type == Json::Array) {
    if (rgb.arr.size() != 3) throw std::runtime_error("GRAIN_RGB: three numbers");
    for (int c = 0; c < 3; c++) k.grain_rgb[c] = rgb.arr[c].num;
  }
  const Json& sc = j["GRAIN_SCALES"];
  if (sc.type == Json::Array) {
    k.grain_scales.clear();
    for (const Json& e : sc.arr) {
      if (e.type != Json::Array || e.arr.size() != 2) throw std::runtime_error("GRAIN_SCALES: [share, weight] pairs");
      k.grain_scales.push_back({e.arr[0].num, e.arr[1].num});
    }
  }
  return k;
}

static std::string fmt_info(int w, int h, double secs, const LinearInfo& li, double ev) {
  char b[512];
  std::snprintf(b, sizeof b,
                "{\"w\": %d, \"h\": %d, \"secs\": %.3f, \"clip\": %.17g, \"wb\": [%.9g, %.9g, %.9g], "
                "\"has_wb\": %s, \"black\": %.17g, \"white\": %.17g, \"ev\": %.17g}",
                w, h, secs, li.clip, li.wb[0], li.wb[1], li.wb[2], li.has_wb ? "true" : "false",
                li.black, li.white, ev);
  return b;
}

std::string develop_frame(const std::string& raw, const std::string& out_jpg, const FrameOptions& o,
                          const Progress& progress, const Dumper* dump, RGB8* out_pixels) {
  auto t0 = std::chrono::steady_clock::now();
  if (o.data_dir.empty()) throw std::runtime_error("no data dir (mfdev_init)");
  Film film = o.has_film_def ? o.film_def : load_film(o.data_dir, o.film);
  Table lut = load_table(table_path(o.data_dir, film));
  LinearInfo li;
  auto sub = [&](double a, double b) -> Progress {
    return [&progress, a, b](double f, const char* st) { return !progress || progress(a + (b - a) * f, st); };
  };
  Progress praw = sub(0.0, 0.45);
  RGBf lin = linear(raw, demosaic_code(o.demosaic), li, [&](double f) { return !praw || praw(f, "raw"); });
  RawTags tags = read_raw_tags(raw);
  DevelopParams dp;
  dp.ev_offset = o.ev;
  dp.dust = o.dust;
  dp.border = o.border;
  if (o.date) {
    dp.when = o.when;
    if (dp.when.empty()) dp.when = capture_time(tags);
    if (dp.when.empty()) dp.when = file_mtime_local(raw);
  }
  dp.has_seed = o.has_seed;
  dp.seed = o.seed;
  if (!o.has_seed && !o.frame_name.empty()) {
    dp.has_seed = true;
    dp.seed = frame_seed(raw, o.frame_name);
  }
  DevelopResult res;
  RGB8 rgb = develop(raw, lin, li, film, lut, dp, res, sub(0.45, 0.92), dump);
  lin.release();
  if (o.half) rgb = pil::reduce2(rgb);  // each 2 x 2 block into one pixel, as the camera bins
  if (progress && !progress(0.92, "jpeg")) throw Cancelled();
  std::string desc = o.film_note.empty() ? film.title() : o.film_note;
  std::vector<uint8_t> exif = make_exif(tags, desc, P::SOFTWARE, file_mtime_local(raw), rgb.w, rgb.h);
  std::vector<uint8_t> jpg = encode_jpeg(rgb, o.quality, exif, true, true);
  if (!out_jpg.empty()) write_file_atomic(out_jpg, jpg);
  double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
  if (progress) progress(1.0, "done");
  if (out_pixels) *out_pixels = std::move(rgb);
  return fmt_info(out_pixels ? out_pixels->w : rgb.w, out_pixels ? out_pixels->h : rgb.h, secs, li, res.ev);
}

// ------------------------------------------------------------------ preview (gui_api.preview)

namespace {
struct PreviewEntry {
  std::string key;
  RGBf lin;
  LinearInfo info;
};
std::mutex g_pv_mu;
std::list<PreviewEntry> g_pv;  // most recent first
const size_t PV_KEEP = 4;

std::string file_key(const std::string& p) {
  struct stat st;
  if (stat(p.c_str(), &st) != 0) return p;
  return p + "|" + std::to_string((long long)st.st_size) + "|" + std::to_string((long long)st.st_mtime);
}
}  // namespace

std::vector<uint8_t> preview_jpeg(const std::string& raw, const std::string& film_key, double ev,
                                  int long_edge, const std::string& data_dir,
                                  const Progress& progress, RGB8* out_pixels) {
  Film film = load_film(data_dir, film_key);
  Table lut = load_table(table_path(data_dir, film));
  std::string key = file_key(raw) + "|" + std::to_string(long_edge);
  RGBf lin;
  LinearInfo info;
  bool found = false;
  {
    std::lock_guard<std::mutex> g(g_pv_mu);
    for (auto it = g_pv.begin(); it != g_pv.end(); ++it)
      if (it->key == key) {
        lin = it->lin;  // a copy: develop uses it up
        info = it->info;
        g_pv.splice(g_pv.begin(), g_pv, it);
        found = true;
        break;
      }
  }
  if (!found) {
    RGBf full = linear(raw, demosaic_code("LINEAR"), info, [&](double f) { return !progress || progress(0.6 * f, "raw"); });
    int tw;
    if (long_edge <= 0) tw = P::PREVIEW_W;
    else tw = full.w >= full.h ? long_edge : (int)pyround((double)long_edge * full.w / full.h);
    int th = (int)pyround((double)full.h * tw / full.w);
    lin = shrink(full, tw, th);
    full.release();
    std::lock_guard<std::mutex> g(g_pv_mu);
    g_pv.push_front(PreviewEntry{key, lin, info});
    while (g_pv.size() > PV_KEEP) g_pv.pop_back();
  }
  DevelopParams dp;
  dp.ev_offset = ev;
  DevelopResult res;
  RGB8 rgb = develop(raw, lin, info, film, lut, dp, res, [&](double f, const char* st) {
    return !progress || progress(0.6 + 0.35 * f, st);
  });
  std::vector<uint8_t> jpg = encode_jpeg(rgb, P::PREVIEW_QUALITY, {}, false, false);
  if (progress) progress(1.0, "done");
  if (out_pixels) *out_pixels = std::move(rgb);
  return jpg;
}

}  // namespace mf

// ------------------------------------------------------------------ the C interface

struct mfdev_job {
  std::atomic<double> fraction{0};
  std::atomic<const char*> stage{"idle"};
  std::atomic<int> cancel{0};
  std::string error, info;
  std::vector<uint8_t> result;
  mf::RGBf lin;    // mfdev_linear
  mf::RGB8 print;  // mfdev_develop_linear
};

namespace {
std::mutex g_mu;
std::string g_data_dir;

std::string data_dir() {
  std::lock_guard<std::mutex> g(g_mu);
  return g_data_dir;
}

// stage ids that live forever (the job hands out the pointer)
const char* intern_stage(const char* s) {
  static const char* known[] = {"idle", "raw", "chroma", "soften", "edge", "glow", "grain",
                                "print", "extras", "jpeg", "done", "failed", "cancelled"};
  for (const char* k : known)
    if (std::strcmp(k, s) == 0) return k;
  return "work";
}

mf::Progress job_progress(mfdev_job* job) {
  return [job](double f, const char* st) {
    job->fraction.store(f);
    job->stage.store(intern_stage(st));
    return job->cancel.load() == 0;
  };
}

template <class F>
int32_t run(mfdev_job* job, F&& fn) {
  job->error.clear();
  job->fraction.store(0);
  job->stage.store("raw");
  try {
    fn();
    job->stage.store("done");
    job->fraction.store(1.0);
    return 0;
  } catch (const mf::Cancelled&) {
    job->stage.store("cancelled");
    job->error = "cancelled";
    return -2;
  } catch (const std::exception& e) {
    job->stage.store("failed");
    job->error = e.what();
    return -1;
  } catch (...) {
    job->stage.store("failed");
    job->error = "unknown error";
    return -1;
  }
}
}  // namespace

extern "C" {

const char* mfdev_version(void) {
  static const std::string v = std::string("mfdev 1.1 (enlarger core; LibRaw ") + libraw_version() + ")";
  return v.c_str();
}

int32_t mfdev_init(const char* dir) {
  std::lock_guard<std::mutex> g(g_mu);
  g_data_dir = dir ? dir : "";
  return 0;
}

void mfdev_set_threads(int32_t n) { mf::set_num_threads(n); }

mfdev_job* mfdev_job_new(void) { return new mfdev_job(); }
void mfdev_job_free(mfdev_job* job) { delete job; }
double mfdev_job_fraction(mfdev_job* job) { return job->fraction.load(); }
const char* mfdev_job_stage(mfdev_job* job) { return job->stage.load(); }
void mfdev_job_cancel(mfdev_job* job) { job->cancel.store(1); }
const char* mfdev_job_error(mfdev_job* job) { return job->error.c_str(); }
const char* mfdev_job_info(mfdev_job* job) { return job->info.c_str(); }
const uint8_t* mfdev_job_result(mfdev_job* job) { return job->result.data(); }
int64_t mfdev_job_result_size(mfdev_job* job) { return (int64_t)job->result.size(); }

int32_t mfdev_develop(mfdev_job* job, const char* raw, const char* out, const char* options) {
  return run(job, [&] {
    mf::FrameOptions o = mf::frame_options_from_json(options ? options : "", data_dir());
    job->info = mf::develop_frame(raw, out, o, job_progress(job));
  });
}

int32_t mfdev_preview(mfdev_job* job, const char* raw, const char* film, double ev, int32_t long_edge) {
  return run(job, [&] {
    job->result = mf::preview_jpeg(raw, film, ev, long_edge, data_dir(), job_progress(job));
  });
}

int32_t mfdev_embedded_jpeg(mfdev_job* job, const char* raw) {
  int orient = 1;
  int32_t r = run(job, [&] { job->result = mf::embedded_jpeg(raw, &orient); });
  return r == 0 ? orient : -1;
}

int32_t mfdev_linear(mfdev_job* job, const char* raw, const char* demosaic) {
  job->print = mf::RGB8();
  return run(job, [&] {
    mf::LinearInfo li;
    job->lin = mf::linear(raw, mf::demosaic_code(demosaic ? demosaic : "AHD"), li, [job](double f) {
      job->fraction.store(f);
      return job->cancel.load() == 0;
    });
    char b[256];
    std::snprintf(b, sizeof b,
                  "{\"clip\": %.17g, \"wb\": [%.17g, %.17g, %.17g], \"has_wb\": %s, \"black\": %.17g, "
                  "\"white\": %.17g}",
                  li.clip, li.wb[0], li.wb[1], li.wb[2], li.has_wb ? "true" : "false", li.black, li.white);
    job->info = b;
  });
}

int32_t mfdev_develop_linear(mfdev_job* job, const char* frame, const float* lin, int32_t w, int32_t h,
                             const char* info_json, const char* film_json, const char* table,
                             const char* options) {
  job->lin = mf::RGBf();
  return run(job, [&] {
    if (!lin || w <= 0 || h <= 0) throw std::runtime_error("no picture");
    mf::Json ij = mf::Json::parse(info_json && *info_json ? info_json : "{}");
    mf::LinearInfo li;
    li.clip = ij.number("clip", 1.0);
    li.has_wb = ij.boolean("has_wb", false);
    for (int c = 0; c < 3; c++) li.wb[c] = c < (int)ij["wb"].arr.size() ? ij["wb"].arr[c].num : 0.0;
    li.black = ij.number("black", 0);
    li.white = ij.number("white", 0);
    mf::Film film = mf::Film::of(mf::Json::parse(film_json ? film_json : "{}"));
    mf::Table lut = mf::load_table(table ? table : "");
    mf::Json o = mf::Json::parse(options && *options ? options : "{}");
    mf::DevelopParams dp;
    dp.ev_offset = o.number("ev", 0);
    dp.dust = o.boolean("dust", false);
    dp.border = o.boolean("border", false);
    dp.when = o.string("when", "");
    // a crop of a larger frame: whole numbers, the frame at least the picture, the crop inside the frame
    auto whole = [&](const char* k, double lo, double hi) {
      const double v = o.number(k, 0);
      if (!(v >= lo && v <= hi) || v != std::floor(v))
        throw std::runtime_error(std::string("bad option ") + k);
      return (int)v;
    };
    dp.frame_w = whole("frame_w", 0, 1 << 16);
    dp.frame_h = whole("frame_h", 0, 1 << 16);
    const int fw = dp.frame_w > 0 ? dp.frame_w : w, fh = dp.frame_h > 0 ? dp.frame_h : h;
    if (fw < w || fh < h) throw std::runtime_error("frame_w / frame_h smaller than the picture");
    dp.crop_x = whole("crop_x", 0, fw - w);
    dp.crop_y = whole("crop_y", 0, fh - h);
    std::string name = o.string("frame_name", "");
    if (o["seed"].type == mf::Json::Number) {
      dp.has_seed = true;
      dp.seed = (uint64_t)o["seed"].num;
    } else if (!name.empty()) {
      dp.has_seed = true;
      dp.seed = mf::frame_seed(frame ? frame : "", name);
    }
    dp.knobs = mf::knobs_from_json(o["knobs"]);
    mf::RGBf img(w, h);
    std::memcpy(img.d.data(), lin, img.d.size() * sizeof(float));
    mf::DevelopResult res;
    job->print = mf::develop(frame ? frame : "", img, li, film, lut, dp, res, job_progress(job));
    char b[64];
    std::snprintf(b, sizeof b, "{\"ev\": %.17g}", res.ev);
    job->info = b;
  });
}

const void* mfdev_job_pixels(mfdev_job* job, int32_t* w, int32_t* h, int32_t* bps) {
  if (!job->print.d.empty()) {
    if (w) *w = job->print.w;
    if (h) *h = job->print.h;
    if (bps) *bps = 1;
    return job->print.d.data();
  }
  if (!job->lin.d.empty()) {
    if (w) *w = job->lin.w;
    if (h) *h = job->lin.h;
    if (bps) *bps = 4;
    return job->lin.d.data();
  }
  if (w) *w = 0;
  if (h) *h = 0;
  if (bps) *bps = 0;
  return nullptr;
}

int32_t mfdev_shrink(const float* lin, int32_t w, int32_t h, float* out, int32_t ow, int32_t oh) {
  try {
    mf::RGBf img(w, h);
    std::memcpy(img.d.data(), lin, img.d.size() * sizeof(float));
    mf::RGBf s = mf::shrink(img, ow, oh);
    std::memcpy(out, s.d.data(), s.d.size() * sizeof(float));
    return 0;
  } catch (...) {
    return -1;
  }
}

void mfdev_print_size(int32_t w, int32_t h, int32_t* pw, int32_t* ph) {
  int a, b;
  mf::print_size(w, h, a, b);
  *pw = a;
  *ph = b;
}

double mfdev_scanner_ev(const float* small, int32_t w, int32_t h, const char* film_json) {
  mf::RGBf img(w, h);
  std::memcpy(img.d.data(), small, img.d.size() * sizeof(float));
  return mf::scanner_ev(img, mf::Film::of(mf::Json::parse(film_json ? film_json : "{}")));
}

int32_t mfdev_gauss_here(const float* in, int32_t w, int32_t h, double sigma, float* out) {
  try {
    mf::Plane p(w, h);
    std::memcpy(p.d.data(), in, p.d.size() * sizeof(float));
    mf::Plane g = mf::gauss_here(p, sigma);
    std::memcpy(out, g.d.data(), g.d.size() * sizeof(float));
    return 0;
  } catch (...) {
    return -1;
  }
}

double mfdev_edge_for(const char* process, int32_t mono) { return mf::edge_for(process ? process : "", mono); }

void* mfdev_alloc(int64_t size) { return std::malloc((size_t)(size > 0 ? size : 1)); }
void mfdev_free(void* p) { std::free(p); }

}  // extern "C"
