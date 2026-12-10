// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Portions ported from rawpy 0.28.0 (data_helper.h, apply_params): Copyright (c) 2014 Maik Riechert,
// MIT (core/third_party/RAWPY_LICENSE.txt).
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
#include "raw.h"

#include <pthread.h>

#include <condition_variable>
#include <cstring>
#include <deque>
#include <exception>
#include <memory>
#include <mutex>

#include "libraw/libraw.h"
#include "params.h"

namespace mf {

int demosaic_code(const std::string& n) {
  if (n == "LINEAR") return 0;
  if (n == "VNG") return 1;
  if (n == "PPG") return 2;
  if (n == "AHD") return 3;
  if (n == "DCB") return 4;
  if (n == "DHT") return 11;
  if (n == "AAHD") return 12;
  throw std::runtime_error("unknown demosaic " + n);
}

// rawpy's data_helper.h struct
struct libraw_colordata_black_level_t {
  unsigned cblack[LIBRAW_CBLACK_SIZE];
  unsigned black;
};

// rawpy's data_helper.h adjust_bl_(), itself LibRaw::adjust_bl() on a copy:
// raw.black_level_per_channel
static void black_levels(LibRaw* lr, unsigned out[4]) {
  libraw_colordata_black_level_t C;
  std::memcpy(&C.cblack, &lr->imgdata.rawdata.color.cblack, sizeof(C.cblack));
  C.black = lr->imgdata.rawdata.color.black;
  unsigned filters = lr->imgdata.idata.filters;
  if (filters > 1000 && (C.cblack[4] + 1) / 2 == 1 && (C.cblack[5] + 1) / 2 == 1) {
    int clrs[4];
    int lastg = -1, gcnt = 0;
    for (int c = 0; c < 4; c++) {
      clrs[c] = lr->FC(c / 2, c % 2);
      if (clrs[c] == 1) {
        gcnt++;
        lastg = c;
      }
    }
    if (gcnt > 1 && lastg >= 0) clrs[lastg] = 3;
    for (int c = 0; c < 4; c++)
      C.cblack[clrs[c]] += C.cblack[6 + c / 2 % C.cblack[4] * C.cblack[5] + c % 2 % C.cblack[5]];
    C.cblack[4] = C.cblack[5] = 0;
  } else if (filters <= 1000 && C.cblack[4] == 1 && C.cblack[5] == 1) {
    for (int c = 0; c < 4; c++) C.cblack[c] += C.cblack[6];
    C.cblack[4] = C.cblack[5] = 0;
  }
  int i = C.cblack[3];
  int c;
  for (c = 0; c < 3; c++)
    if (i > (int)C.cblack[c]) i = C.cblack[c];
  for (c = 0; c < 4; c++) C.cblack[c] -= i;
  C.black += i;
  if (C.cblack[4] && C.cblack[5]) {
    i = C.cblack[6];
    for (c = 1; c < (int)(C.cblack[4] * C.cblack[5]); c++)
      if (i > (int)C.cblack[6 + c]) i = C.cblack[6 + c];
    int nonz = 0;
    for (c = 0; c < (int)(C.cblack[4] * C.cblack[5]); c++) {
      C.cblack[6 + c] -= i;
      if (C.cblack[6 + c]) nonz++;
    }
    C.black += i;
    if (!nonz) C.cblack[4] = C.cblack[5] = 0;
  }
  for (c = 0; c < 4; c++) C.cblack[c] += C.black;
  for (c = 0; c < 4; c++) out[c] = C.cblack[c];
}

// darkroom.white_clip(): where this frame's samples clip, as a share of the white level
static double white_clip(LibRaw* lr, double black, double white) {
  auto& S = lr->imgdata.sizes;
  const uint16_t* raw = lr->imgdata.rawdata.raw_image;
  if (!raw) return 1.0;
  int top = S.top_margin, left = S.left_margin, H = S.height, W = S.width, RW = S.raw_width;
  // rawpy raw_pattern: n x n of COLOR(y - top, x - left), tiled from the raw's (0, 0)
  int n = 4;
  if (lr->imgdata.idata.filters < 1000) {
    if (lr->imgdata.idata.filters == 0) n = 1;
    else if (lr->imgdata.idata.filters == 1) n = 16;
    else if (lr->imgdata.idata.filters == 9) n = 6;
    else throw std::runtime_error("unsupported filters");
  }
  std::vector<int> pat((size_t)n * n);
  for (int y = 0; y < n; y++)
    for (int x = 0; x < n; x++) pat[y * n + x] = lr->COLOR(y - top, x - left);

  const int bits = P::CLIP_BITS;
  const int base = 1 << (bits - 1), shift = bits - 11, nbins = P::CLIP_NBINS;
  std::vector<long> hist[3];
  for (auto& h : hist) h.assign(nbins, 0);
  for (int r = 0; r < H; r++) {
    if (r % P::CLIP_ROW_PERIOD != 0 && r % P::CLIP_ROW_PERIOD != 1) continue;
    const uint16_t* row = raw + (size_t)(r + top) * RW + left;
    int pr = ((r + top) % n) * n;
    for (int x = 0; x < W; x++) {
      int ch = pat[pr + (x + left) % n];
      if (ch == 3) ch = 1;
      if (ch < 0 || ch > 2) continue;
      int k = ((int)row[x] - base) >> shift;
      if (k >= 0 && k < nbins) hist[ch][k]++;
    }
  }
  int pile = -1, top_ = -1;
  for (int ch = 0; ch < 3; ch++) {
    const std::vector<long>& h = hist[ch];
    int t = nbins - 1;
    while (t >= 0 && h[t] < 3) t--;
    top_ = std::max(top_, t);
    if (t < 0) continue;
    long p = 0, u = 0;
    for (int b = std::max(t - 3, 0); b < t + 1; b++) p += h[b];
    for (int b = std::max(t - 11, 0); b < std::max(t - 3, 0); b++) u += h[b];
    if (p < 16 || p < 2 * u) continue;
    long acc = 0;
    int b = t;
    while (b > t - 3 && b > 0) {
      acc += h[b];
      if (acc * 2 >= p) break;
      b--;
    }
    if (pile < 0 || b < pile) pile = b;
  }
  int b = pile >= 0 ? pile : top_ + 1;
  if (b < 0) return 1.0;
  double clip = (base + (b << shift) - black) / (white - black);
  if (pile < 0 && clip < 1) clip = 1.0;
  return (clip < 0.5 || clip > 1.5) ? 1.0 : clip;
}

namespace {
struct ProgressCtx {
  const std::function<bool(double)>* fn;
};

int libraw_progress(void* data, enum LibRaw_progress stage, int iteration, int expected) {
  auto* ctx = (ProgressCtx*)data;
  if (!ctx->fn || !*ctx->fn) return 0;
  // LibRaw's stages are bits in order; turn the highest into a share of the work
  int bit = 0;
  for (unsigned s = (unsigned)stage; s > 1; s >>= 1) bit++;
  double f = std::min(1.0, (bit + (expected > 0 ? (double)iteration / expected : 0)) / 20.0);
  return (*ctx->fn)(f) ? 0 : 1;
}

struct LibRawDeleter {
  void operator()(LibRaw* p) const {
    p->recycle();
    delete p;
  }
};

// All LibRaw work runs on this one thread, which lives as long as the process.
//
// LibRaw uses OpenMP (its demosaicing, and `omp critical` in its memory manager), and on Android
// OpenMP is linked statically (-static-openmp). The static libomp shuts its whole runtime down
// when the last thread that used OpenMP exits (__kmp_internal_end_thread -> __kmp_internal_end;
// the shared libomp skips that). The app calls in from short-lived isolate threads, so the
// runtime was torn down and set up again between frames, and LibRaw's `omp critical` names kept
// pointers to locks freed by the teardown: SIGSEGV in __kmp_acquire_queuing_lock under
// libraw_memmgr::calloc. With one thread that never exits as OpenMP's only caller, the runtime
// is set up once and never torn down. It also keeps one LibRaw decode in memory at a time.
class RawThread {
 public:
  static RawThread& get() {
    static RawThread* t = new RawThread();  // never destroyed: the thread outlives main()
    return *t;
  }

  // runs f on the LibRaw thread and waits for it; f's exception is rethrown here
  void run(const std::function<void()>& f) {
    if (pthread_equal(pthread_self(), tid_)) {
      f();
      return;
    }
    Task t{&f};
    {
      std::lock_guard<std::mutex> g(mu_);
      q_.push_back(&t);
    }
    cv_.notify_one();
    std::unique_lock<std::mutex> g(mu_);
    done_cv_.wait(g, [&] { return t.done; });
    if (t.error) std::rethrow_exception(t.error);
  }

 private:
  struct Task {
    const std::function<void()>* f;
    bool done = false;
    std::exception_ptr error;
  };

  RawThread() {
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, 8u << 20);  // as a desktop main thread (Android's default is 1 MB)
    if (pthread_create(&tid_, &a, &RawThread::main, this) != 0) throw std::runtime_error("cannot start the LibRaw thread");
    pthread_attr_destroy(&a);
  }

  static void* main(void* self) {
    auto* me = (RawThread*)self;
    for (;;) {
      Task* t;
      {
        std::unique_lock<std::mutex> g(me->mu_);
        me->cv_.wait(g, [&] { return !me->q_.empty(); });
        t = me->q_.front();
        me->q_.pop_front();
      }
      std::exception_ptr err;
      try {
        (*t->f)();
      } catch (...) {
        err = std::current_exception();
      }
      {
        std::lock_guard<std::mutex> g(me->mu_);
        t->error = err;
        t->done = true;
      }
      me->done_cv_.notify_all();
    }
    return nullptr;
  }

  pthread_t tid_{};
  std::mutex mu_;
  std::condition_variable cv_, done_cv_;
  std::deque<Task*> q_;
};

RGBf linear_here(const std::string& path, int demosaic, LinearInfo& info,
                 const std::function<bool(double)>& progress);
}  // namespace

RGBf linear(const std::string& path, int demosaic, LinearInfo& info,
            const std::function<bool(double)>& progress) {
#ifdef MF_NO_RAW_THREAD
  return linear_here(path, demosaic, info, progress);  // only to reproduce the crash (test_native)
#else
  RGBf out;
  RawThread::get().run([&] { out = linear_here(path, demosaic, info, progress); });
  return out;
#endif
}

namespace {
RGBf linear_here(const std::string& path, int demosaic, LinearInfo& info,
                 const std::function<bool(double)>& progress) {
  std::unique_ptr<LibRaw, LibRawDeleter> lr(new LibRaw(0));
  int e = lr->open_file(path.c_str());
  if (e != LIBRAW_SUCCESS) throw std::runtime_error(std::string("LibRaw: ") + libraw_strerror(e));
  lr->imgdata.rawparams.shot_select = 0;
  e = lr->unpack();
  if (e != LIBRAW_SUCCESS) throw std::runtime_error(std::string("LibRaw: ") + libraw_strerror(e));
  if (progress && !progress(0.05)) throw Cancelled();

  unsigned bl[4];
  black_levels(lr.get(), bl);
  double black = ((double)bl[0] + bl[1] + bl[2] + bl[3]) / 4.0;
  double white = (double)lr->imgdata.rawdata.color.maximum;
  double clip = white_clip(lr.get(), black, white);
  float wb[4];
  std::memcpy(wb, lr->imgdata.rawdata.color.cam_mul, sizeof wb);
  bool has_wb = wb[1] > 0 && wb[0] > 0 && wb[2] > 0;
  if (has_wb) {
    double least = std::min((double)wb[0] / (double)wb[1], (double)wb[2] / (double)wb[1]);
    if (least < 1) clip *= least;
  }

  // rawpy.Params(...) as darkroom.linear() gives them, applied as rawpy's apply_params does
  libraw_output_params_t& p = lr->imgdata.params;
  p.user_qual = demosaic;
  p.half_size = 0;
  p.four_color_rgb = 0;
  p.dcb_iterations = 0;
  p.dcb_enhance_fl = 0;
  p.fbdd_noiserd = 0;
  p.threshold = 0.0f;
  p.med_passes = 0;
  p.use_camera_wb = has_wb ? 1 : 0;
  p.use_auto_wb = 0;
  for (int i = 0; i < 4; i++) p.user_mul[i] = 0;
  p.output_color = 1;  // sRGB
  p.output_bps = 16;
  p.user_flip = -1;
  p.user_black = -1;
  p.user_sat = (int)std::nearbyint((white - black) * clip);
  p.no_auto_bright = 1;
  p.no_auto_scale = 0;
  p.auto_bright_thr = LIBRAW_DEFAULT_AUTO_BRIGHTNESS_THRESHOLD;
  p.adjust_maximum_thr = 0.75f;
  p.bright = 1.0f;
  p.highlight = 0;  // HighlightMode.Clip
  p.exp_correc = -1;
  p.exp_shift = 1.0f;
  p.exp_preser = 0.0f;
  p.gamm[0] = 1.0;  // gamma=(1, 1): gamm = (1/1, 1)
  p.gamm[1] = 1.0;
  p.aber[0] = 1.0;
  p.aber[2] = 1.0;

  ProgressCtx ctx{&progress};
  lr->set_progress_handler(libraw_progress, &ctx);
  e = lr->dcraw_process();
  if (e == LIBRAW_CANCELLED_BY_CALLBACK) throw Cancelled();
  if (e != LIBRAW_SUCCESS) throw std::runtime_error(std::string("LibRaw: ") + libraw_strerror(e));
  int err = 0;
  libraw_processed_image_t* img = lr->dcraw_make_mem_image(&err);
  if (!img) throw std::runtime_error(std::string("LibRaw: ") + libraw_strerror(err));
  std::unique_ptr<libraw_processed_image_t, void (*)(libraw_processed_image_t*)> img_guard(
      img, [](libraw_processed_image_t* q) { LibRaw::dcraw_clear_mem(q); });

  // rawpy.sizes after postprocess
  const auto& S = lr->imgdata.sizes;
  int cleft = S.raw_inset_crops[0].cleft != 0xFFFF ? S.raw_inset_crops[0].cleft : 0;
  int ctop = S.raw_inset_crops[0].ctop != 0xFFFF ? S.raw_inset_crops[0].ctop : 0;
  int cw = S.raw_inset_crops[0].cwidth, chh = S.raw_inset_crops[0].cheight;
  int flip = S.flip;
  int left_margin = S.left_margin, top_margin = S.top_margin;
  // the RAW itself is no longer needed: give its memory back before the float image
  lr->recycle();

  int IH = img->height, IW = img->width;
  int x0 = 0, y0 = 0, ow = IW, oh = IH;
  if (cw && chh && flip == 0) {
    int xx = cleft - left_margin, yy = ctop - top_margin;
    if (0 <= xx && 0 <= yy && xx + cw <= IW && yy + chh <= IH) {
      x0 = xx; y0 = yy; ow = cw; oh = chh;
    }
  } else if (cw && chh) {
    int w2 = IH > IW ? chh : cw, h2 = IH > IW ? cw : chh;
    // turned on its side: LibRaw has already turned it; the middle at the camera's size
    if (IH - h2 >= 0 && IW - w2 >= 0) {
      int yy = (IH - h2) / 2, xx = (IW - w2) / 2;
      x0 = xx; y0 = yy; ow = std::min(w2, IW - xx); oh = std::min(h2, IH - yy);
    }
  }
  if (img->colors != 3 || img->bits != 16) throw std::runtime_error("unexpected LibRaw image");
  const uint16_t* src = (const uint16_t*)img->data;
  RGBf lin(ow, oh);
  const float k = (float)(clip / 65535.0);
  parallel_for(oh, [&](int a, int b) {
    for (int y = a; y < b; y++) {
      const uint16_t* s = src + ((size_t)(y + y0) * IW + x0) * 3;
      float* o = lin.row(y);
      for (int i = 0; i < ow * 3; i++) o[i] = (float)s[i] * k;
    }
  });
  info.clip = clip;
  for (int c = 0; c < 3; c++) info.wb[c] = wb[c];
  info.has_wb = has_wb;
  info.black = black;
  info.white = white;
  return lin;
}
}  // namespace

}  // namespace mf
