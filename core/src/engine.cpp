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
#include "fileio.h"
#include "filter.h"
#include "grain.h"
#include "jpeg.h"
#include "libraw/libraw.h"
#include "lut.h"
#include "paper.h"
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
  o.lut = j.string("lut", "");
  o.lut_input = j.string("lut_input", "");
  o.lut_max_size = (int)j.number("lut_max_size", CUBE_MAX_3D);
  o.profile = profile_from_json(j);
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

// the date for the frame's corner when none is given: when the RAW was shot, else the file's
static std::string frame_date(const std::string& raw, const RawTags& tags) {
  const std::string shot = capture_time(tags);
  return shot.empty() ? file_mtime_local(raw) : shot;
}

// how much of its colour the date in the corner has: what the own LUT (lut, when own names one) leaves of the film's
static double date_colour(const std::string& data_dir, const Film& film, const std::string& own, const Table& lut) {
  return own.empty() || film.mono ? 1 : lut_colour(lut, load_table(table_path(data_dir, film)));
}

std::string develop_frame(const std::string& raw, const std::string& out_jpg, const FrameOptions& o,
                          const Progress& progress, const Dumper* dump, RGB8* out_pixels) {
  auto t0 = std::chrono::steady_clock::now();
  if (o.data_dir.empty()) throw std::runtime_error("no data dir (mfdev_init)");
  Film film = o.has_film_def ? o.film_def : load_film(o.data_dir, o.film);
  Table lut = film_or_lut_table(table_path(o.data_dir, film), o.lut, o.lut_input, o.lut_max_size);
  const double kelvin = profile_kelvin(o.profile, film);
  apply_profile(film, o.profile);
  PaperTones paper;
  std::string paper_title;
  FilterTable filter;
  Filter filter_about;
  const bool filtered = filter_for(o.data_dir, o.profile.filter, film, filter, &filter_about);
  const bool other_paper = paper_for(o.data_dir, o.profile.paper, film, lut, paper, &paper_title);
  GrainTable grain;
  const bool own_layers = grain_table_for(o.data_dir, film, grain, o.lut.empty() ? nullptr : &lut);
  LinearInfo li;
  auto sub = [&](double a, double b) -> Progress {
    return [&progress, a, b](double f, const char* st) { return !progress || progress(a + (b - a) * f, st); };
  };
  Progress praw = sub(0.0, 0.45);
  RGBf lin = linear(raw, demosaic_code(o.demosaic), li, [&](double f) { return !praw || praw(f, "raw"); }, kelvin);
  RawTags tags = read_raw_tags(raw);
  DevelopParams dp;
  dp.ev_offset = o.ev;
  dp.dust = o.dust;
  dp.border = o.border;
  if (filtered) dp.filter = &filter;
  if (other_paper) dp.paper = &paper;
  if (own_layers) dp.grain = &grain;
  if (o.date) {
    dp.when = o.when;
    if (dp.when.empty()) dp.when = frame_date(raw, tags);
    dp.date_colour = date_colour(o.data_dir, film, o.lut, lut);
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
  // the films and papers are ours, similar to those they name: the print never says that it is one of them
  std::string desc = o.film_note.empty() ? "Enlarger, like " + film.title() : o.film_note;
  if (filtered) desc += filter_note(filter_about);
  if (other_paper) desc += " on a paper like " + paper_title;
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
  FileInfo st = file_info(p);
  if (!st.ok) return p;
  return p + "|" + std::to_string(st.size) + "|" + std::to_string(st.mtime);
}

std::string pv_key(const std::string& raw, int long_edge, double kelvin) {
  return file_key(raw) + "|" + std::to_string(long_edge) + "|" + std::to_string(kelvin);
}

// the kept frame (most recently used from now), copied into lin if given
bool pv_find(const std::string& key, RGBf* lin, LinearInfo* info) {
  std::lock_guard<std::mutex> g(g_pv_mu);
  for (auto it = g_pv.begin(); it != g_pv.end(); ++it)
    if (it->key == key) {
      if (lin) *lin = it->lin;  // a copy: develop uses it up
      if (info) *info = it->info;
      g_pv.splice(g_pv.begin(), g_pv, it);
      return true;
    }
  return false;
}

// the frame read small, from the cache or read now and kept. The look and the read run together on a
// LibRaw thread: a preview asked for while its prefetch reads waits for that read and finds it kept.
// true: it was read now.
bool pv_small(const std::string& raw, int long_edge, double kelvin, RGBf* lin, LinearInfo& info,
              const std::function<bool(double)>& progress) {
  const std::string key = pv_key(raw, long_edge, kelvin);
  if (pv_find(key, lin, &info)) return false;
  bool read = false;
  run_on_raw_thread([&] {
    if (pv_find(key, lin, &info)) return;
    RGBf small = preview_linear(raw, long_edge, kelvin, info, progress);
    std::lock_guard<std::mutex> g(g_pv_mu);
    g_pv.push_front(PreviewEntry{key, small, info});
    while (g_pv.size() > PV_KEEP) g_pv.pop_back();
    if (lin) *lin = std::move(small);
    read = true;
  });
  return read;
}
}  // namespace

bool preview_prefetch(const std::string& raw, const std::string& film_key, int long_edge, const std::string& data_dir,
                      const Profile& profile, const std::function<bool(double)>& progress) {
  Film film = load_film(data_dir, film_key);
  LinearInfo info;
  return pv_small(raw, long_edge, profile_kelvin(profile, film), nullptr, info, progress);
}

RGBf preview_linear(const std::string& raw, int long_edge, double kelvin, LinearInfo& info,
                    const std::function<bool(double)>& progress) {
  // half size: four times fewer pixels to read out and no demosaicing, for a picture shrunk to a
  // quarter of the RAW's width anyway (the print itself is always developed from the whole RAW)
  RGBf full = linear(raw, demosaic_code("LINEAR"), info, progress, kelvin, true);
  // PREVIEW_W on the longer side by default, upright frames too: the desktop and the phone preview alike
  if (long_edge <= 0) long_edge = P::PREVIEW_W;
  auto target = [&](const RGBf& f, int& tw, int& th) {
    tw = f.w >= f.h ? long_edge : (int)pyround((double)long_edge * f.w / f.h);
    th = (int)pyround((double)f.h * tw / f.w);
  };
  int tw, th;
  target(full, tw, th);
  if (full.w < tw) {
    // a sensor less than twice the preview's width: read whole, so the preview is not blown up
    full = linear(raw, demosaic_code("LINEAR"), info, progress, kelvin, false);
    target(full, tw, th);
  }
  RGBf lin = shrink(full, tw, th);
  full.release();
  return lin;
}

std::vector<uint8_t> preview_jpeg(const std::string& raw, const std::string& film_key, double ev,
                                  int long_edge, const std::string& data_dir,
                                  const Progress& progress, RGB8* out_pixels, const std::string& lut_file,
                                  const std::string& lut_input, const Profile& profile, int lut_max_size,
                                  bool date, const std::string& when) {
  Film film = load_film(data_dir, film_key);
  Table lut = film_or_lut_table(table_path(data_dir, film), lut_file, lut_input, lut_max_size);
  const double kelvin = profile_kelvin(profile, film);
  apply_profile(film, profile);
  PaperTones paper;
  const bool other_paper = paper_for(data_dir, profile.paper, film, lut, paper);
  FilterTable filter;
  const bool filtered = filter_for(data_dir, profile.filter, film, filter);
  GrainTable grain;
  const bool own_layers = grain_table_for(data_dir, film, grain, lut_file.empty() ? nullptr : &lut);
  RGBf lin;
  LinearInfo info;
  pv_small(raw, long_edge, kelvin, &lin, info, [&](double f) { return !progress || progress(0.6 * f, "raw"); });
  DevelopParams dp;
  dp.ev_offset = ev;
  if (date) {
    dp.when = when.empty() ? frame_date(raw, read_raw_tags(raw)) : when;
    dp.date_colour = date_colour(data_dir, film, lut_file, lut);
  }
  if (filtered) dp.filter = &filter;
  if (other_paper) dp.paper = &paper;
  if (own_layers) dp.grain = &grain;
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

// LibRaw's share of the work, for the reads alone
std::function<bool(double)> raw_progress(mfdev_job* job) {
  return [job](double f) {
    job->fraction.store(f);
    return job->cancel.load() == 0;
  };
}

// what a read found, as mfdev_job_info gives it after mfdev_linear
std::string linear_info_json(const mf::LinearInfo& li) {
  char b[768];
  const double (&m)[3][3] = li.to_light;
  std::snprintf(b, sizeof b,
                "{\"clip\": %.17g, \"wb\": [%.17g, %.17g, %.17g], \"has_wb\": %s, \"black\": %.17g, "
                "\"white\": %.17g, \"orientation\": %d, \"light\": %.17g, "
                "\"to_light\": [[%.17g, %.17g, %.17g], [%.17g, %.17g, %.17g], [%.17g, %.17g, %.17g]]}",
                li.clip, li.wb[0], li.wb[1], li.wb[2], li.has_wb ? "true" : "false", li.black, li.white, li.orientation, li.light,
                m[0][0], m[0][1], m[0][2], m[1][0], m[1][1], m[1][2], m[2][0], m[2][1], m[2][2]);
  return b;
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
  return mfdev_linear_kelvin(job, raw, demosaic, 0);
}

int32_t mfdev_linear_kelvin(mfdev_job* job, const char* raw, const char* demosaic, double kelvin) {
  job->print = mf::RGB8();
  return run(job, [&] {
    mf::LinearInfo li;
    job->lin = mf::linear(raw, mf::demosaic_code(demosaic ? demosaic : "AHD"), li, raw_progress(job),
                          kelvin > 0 ? kelvin : 0);
    job->info = linear_info_json(li);
  });
}

int32_t mfdev_preview_linear(mfdev_job* job, const char* raw, int32_t long_edge, double kelvin) {
  job->print = mf::RGB8();
  job->lin = mf::RGBf();
  return run(job, [&] {
    mf::LinearInfo li;
    job->lin = mf::preview_linear(raw ? raw : "", long_edge, kelvin > 0 ? kelvin : 0, li, raw_progress(job));
    job->info = linear_info_json(li);
  });
}

void mfdev_set_raw_threads(int32_t n) { mf::set_raw_threads(n); }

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
    li.orientation = (int)ij.number("orientation", 1);
    li.light = ij.number("light", 0);
    for (int r = 0; r < 3; r++)
      for (int c = 0; c < 3; c++) {
        const mf::Json& row = ij["to_light"];
        if (r < (int)row.arr.size() && c < (int)row.arr[r].arr.size()) li.to_light[r][c] = row.arr[r].arr[c].num;
      }
    mf::Film film = mf::Film::of(mf::Json::parse(film_json ? film_json : "{}"));
    mf::Json o = mf::Json::parse(options && *options ? options : "{}");
    const mf::Profile profile = mf::profile_from_json(o);
    mf::apply_profile(film, profile);
    mf::Table lut = mf::film_or_lut_table(table ? table : "", o.string("lut", ""), o.string("lut_input", ""),
                                          (int)o.number("lut_max_size", mf::CUBE_MAX_3D));
    mf::PaperTones paper;
    mf::DevelopParams dp;
    if (mf::paper_for(o.string("data_dir", data_dir()), profile.paper, film, lut, paper)) dp.paper = &paper;
    mf::FilterTable filter;
    if (mf::filter_for(o.string("data_dir", data_dir()), profile.filter, film, filter)) dp.filter = &filter;
    mf::GrainTable grain;
    if (mf::grain_table_for(o.string("data_dir", data_dir()), film, grain, o.string("lut", "").empty() ? nullptr : &lut)) dp.grain = &grain;
    dp.ev_offset = o.number("ev", 0);
    dp.dust = o.boolean("dust", false);
    dp.border = o.boolean("border", false);
    dp.when = o.string("when", "");
    if (!dp.when.empty()) dp.date_colour = mf::date_colour(o.string("data_dir", data_dir()), film, o.string("lut", ""), lut);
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

int32_t mfdev_frame_size(const char* raw_path, int32_t* w, int32_t* h, int32_t* border) {
  if (w) *w = 0;
  if (h) *h = 0;
  if (border) *border = 0;
  if (!raw_path) return -1;
  try {
    const mf::RawMeta m = mf::raw_meta(raw_path);
    if (!m.ok || m.frame_w <= 0 || m.frame_h <= 0) return -1;
    if (w) *w = m.frame_w;
    if (h) *h = m.frame_h;
    // as develop scales it: by the frame's width against the 650D's (darkroom.cpp, add_border)
    if (border) *border = mf::border_width(m.frame_w / mf::P::FULL_W);
    return 0;
  } catch (...) {
    return -1;
  }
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

// ---- own LUTs (lut.h) ----

const char* mfdev_lut_inputs(void) {
  static const std::string s = mf::lut_inputs_json();
  return s.c_str();
}

int32_t mfdev_lut_check(mfdev_job* job, const char* cube_path, const char* input) {
  job->error.clear();
  try {
    std::string in = input ? input : "";
    mf::LutInput li;
    if (!in.empty() && !mf::lut_input_from_name(in, li))
      throw mf::CubeError("input", 0, "unknown LUT input \"" + in + "\"");
    // read and checked without keeping its entries: "bytes" says what loading it will take
    job->info = mf::cube_info_json(mf::load_cube(cube_path ? cube_path : "", mf::CUBE_MAX_3D, false));
    return 0;
  } catch (const mf::CubeError& e) {
    job->error = e.what();
    job->info = "{\"error\": \"" + e.code + "\", \"line\": " + std::to_string(e.line) + "}";
  } catch (const std::exception& e) {
    job->error = e.what();
    job->info = "{\"error\": \"other\", \"line\": 0}";
  }
  return -1;
}

int32_t mfdev_preview_lut(mfdev_job* job, const char* raw, const char* film, double ev, int32_t long_edge,
                          const char* lut_path, const char* lut_input) {
  return run(job, [&] {
    job->result = mf::preview_jpeg(raw, film, ev, long_edge, data_dir(), job_progress(job), nullptr,
                                   lut_path ? lut_path : "", lut_input ? lut_input : "");
  });
}

// ---- own profiles (profile.h) ----

const char* mfdev_profile_limits(void) {
  static const std::string s = mf::profile_limits_json();
  return s.c_str();
}

// ---- photographic papers (paper.h) ----

int32_t mfdev_papers(mfdev_job* job, const char* options) {
  return run(job, [&] {
    mf::Json o = mf::Json::parse(options && *options ? options : "{}");
    const std::string dir = o.string("data_dir", data_dir());
    const mf::Film film = o["film_def"].type == mf::Json::Object ? mf::Film::of(o["film_def"])
                                                                 : mf::load_film(dir, o.string("film", ""));
    const mf::Table lut = mf::film_or_lut_table(mf::table_path(dir, film), o.string("lut", ""), o.string("lut_input", ""),
                                                (int)o.number("lut_max_size", mf::CUBE_MAX_3D));
    job->info = mf::papers_json(dir, film, lut);
  });
}

// ---- colour filters (filter.h) ----

int32_t mfdev_filters(mfdev_job* job, const char* options) {
  return run(job, [&] {
    mf::Json o = mf::Json::parse(options && *options ? options : "{}");
    const std::string dir = o.string("data_dir", data_dir());
    const mf::Film film = o["film_def"].type == mf::Json::Object ? mf::Film::of(o["film_def"])
                                                                 : mf::load_film(dir, o.string("film", ""));
    job->info = mf::filters_json(dir, film);
  });
}

int32_t mfdev_preview_prefetch(mfdev_job* job, const char* raw, const char* options) {
  return run(job, [&] {
    mf::Json o = mf::Json::parse(options && *options ? options : "{}");
    bool read = mf::preview_prefetch(raw ? raw : "", o.string("film", ""), (int)o.number("long_edge", 0),
                                     o.string("data_dir", data_dir()), mf::profile_from_json(o), raw_progress(job));
    job->info = read ? "{\"read\": true}" : "{\"read\": false}";
  });
}

int32_t mfdev_preview_opts(mfdev_job* job, const char* raw, const char* options) {
  job->print = mf::RGB8();
  job->lin = mf::RGBf();
  return run(job, [&] {
    mf::Json o = mf::Json::parse(options && *options ? options : "{}");
    // the print's pixels stay in the job too (mfdev_job_pixels), for a check against the desktop's
    job->result = mf::preview_jpeg(raw, o.string("film", ""), o.number("ev", 0), (int)o.number("long_edge", 0),
                                   o.string("data_dir", data_dir()), job_progress(job), &job->print, o.string("lut", ""),
                                   o.string("lut_input", ""), mf::profile_from_json(o),
                                   (int)o.number("lut_max_size", mf::CUBE_MAX_3D), o.boolean("date", false),
                                   o.string("when", ""));
  });
}

}  // extern "C"
