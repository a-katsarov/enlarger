// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Portions ported from rawpy 0.28.0 (data_helper.h, apply_params): Copyright (c) 2014 Maik Riechert,
// MIT (core/third_party/RAWPY_LICENSE.txt).
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
#include "raw.h"

#include <pthread.h>

#include <algorithm>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <exception>
#include <memory>
#include <mutex>

#include "exif.h"
#include "fileio.h"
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

// The bits the RAW's samples take, from its white level, for white_clip(): 14 for the M-Film
// camera's CR2 (and every white level from 4096 to 16383, so those develop as they always did);
// 12 for the 12-bit RAWs of other makes (white 4095 or a little below: Olympus, Panasonic, 12-bit
// Nikon and Sony); 15 or 16 for RAWs scaled up to 16 bits (some DNGs).
static int sample_bits(double white) {
  if (!(white > 0)) return P::CLIP_BITS;
  int b = (int)std::ceil(std::log2(white + 1));
  if (b > 12 && b < P::CLIP_BITS) b = P::CLIP_BITS;
  return std::min(std::max(b, 11), 16);  // 11 at least: the histogram below needs bits - 11 >= 0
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

  const int bits = sample_bits(white);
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

// All LibRaw work runs on these threads, which live as long as the process.
//
// LibRaw uses OpenMP (its demosaicing, and `omp critical` in its memory manager), and on Android
// OpenMP is linked statically (-static-openmp). The static libomp shuts its whole runtime down
// when the last thread that used OpenMP exits (__kmp_internal_end_thread -> __kmp_internal_end;
// the shared libomp skips that). The app calls in from short-lived isolate threads, so the
// runtime was torn down and set up again between frames, and LibRaw's `omp critical` names kept
// pointers to locks freed by the teardown: SIGSEGV in __kmp_acquire_queuing_lock under
// libraw_memmgr::calloc. With threads that never exit as OpenMP's only callers, the runtime is
// set up once and never torn down. There is one thread unless set_raw_threads() asks for more
// (the desktop's preview reads several frames at once; the phone keeps one LibRaw decode in
// memory at a time).
class RawThread {
 public:
  static RawThread& get() {
    static RawThread* t = new RawThread();  // never destroyed: the threads outlive main()
    return *t;
  }

  // runs f on a LibRaw thread and waits for it; f's exception is rethrown here
  void run(const std::function<void()>& f) {
    if (here_) {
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

  // at least n threads (never fewer: a thread that used OpenMP must not exit, above)
  void grow(int n) {
    std::lock_guard<std::mutex> g(grow_mu_);
    while (count_ < n) start();
  }

 private:
  struct Task {
    const std::function<void()>* f;
    bool done = false;
    std::exception_ptr error;
  };

  static thread_local bool here_;  // this thread is one of them

  RawThread() { grow(1); }

  void start() {
    pthread_t tid;
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, 8u << 20);  // as a desktop main thread (Android's default is 1 MB)
    int e = pthread_create(&tid, &a, &RawThread::main, this);
    pthread_attr_destroy(&a);
    if (e != 0) {
      if (count_ == 0) throw std::runtime_error("cannot start the LibRaw thread");
      return;  // the ones there are will do
    }
    pthread_detach(tid);
    count_++;
  }

  static void* main(void* self) {
    auto* me = (RawThread*)self;
    here_ = true;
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

  std::mutex mu_, grow_mu_;
  std::condition_variable cv_, done_cv_;
  std::deque<Task*> q_;
  int count_ = 0;
};

thread_local bool RawThread::here_ = false;

RGBf linear_here(const std::string& path, int demosaic, LinearInfo& info,
                 const std::function<bool(double)>& progress, double kelvin, bool half);

// the tags of the last few RAWs linear() read, so raw_meta() need not open them again (it would
// wait on the LibRaw thread behind other frames)
std::mutex g_meta_mu;
std::deque<std::pair<std::string, RawMeta>> g_meta;

// a file's name, size and time, so a file written again is read again
std::string meta_key(const std::string& path) {
  FileInfo st = file_info(path);
  if (!st.ok) return path;
  return path + "|" + std::to_string(st.size) + "|" + std::to_string(st.mtime);
}

RawMeta meta_of(LibRaw* lr) {
  RawMeta m;
  const auto& d = lr->imgdata;
  m.ok = true;
  m.make = d.idata.make;
  m.model = d.idata.model;
  m.lens = d.lens.Lens;
  m.timestamp = (long long)d.other.timestamp;
  m.iso = d.other.iso_speed;
  m.shutter = d.other.shutter;
  m.aperture = d.other.aperture;
  m.focal = d.other.focal_len;
  // the size dcraw_make_mem_image will give the whole frame (LibRaw's own sums, its pixel aspect and Fuji's
  // turned sensor included; nothing is read at half size yet), less the camera's crop, as linear_here cuts it
  const auto& S = d.sizes;
  int IW = 0, IH = 0, colors = 0, bps = 0;
  lr->get_mem_image_format(&IW, &IH, &colors, &bps);
  if (IW > 0 && IH > 0) {
    int cleft = S.raw_inset_crops[0].cleft != 0xFFFF ? S.raw_inset_crops[0].cleft : 0;
    int ctop = S.raw_inset_crops[0].ctop != 0xFFFF ? S.raw_inset_crops[0].ctop : 0;
    const FrameCrop fc = frame_crop(IW, IH, cleft, ctop, S.raw_inset_crops[0].cwidth, S.raw_inset_crops[0].cheight,
                                    S.left_margin, S.top_margin, S.flip, 0);
    m.frame_w = fc.w;
    m.frame_h = fc.h;
  }
  return m;
}

void keep_meta(const std::string& path, const RawMeta& m) {
  const std::string key = meta_key(path);
  std::lock_guard<std::mutex> g(g_meta_mu);
  for (auto it = g_meta.begin(); it != g_meta.end(); ++it)
    if (it->first == key) {
      g_meta.erase(it);
      break;
    }
  g_meta.emplace_front(key, m);
  while (g_meta.size() > 8) g_meta.pop_back();
}
}  // namespace

RGBf linear(const std::string& path, int demosaic, LinearInfo& info,
            const std::function<bool(double)>& progress, double kelvin, bool half) {
#ifdef MF_NO_RAW_THREAD
  return linear_here(path, demosaic, info, progress, kelvin, half);  // only to reproduce the crash (test_native)
#else
  RGBf out;
  RawThread::get().run([&] { out = linear_here(path, demosaic, info, progress, kelvin, half); });
  return out;
#endif
}

void run_on_raw_thread(const std::function<void()>& f) {
#ifdef MF_NO_RAW_THREAD
  f();
#else
  RawThread::get().run(f);
#endif
}

void set_raw_threads(int n) {
#ifndef MF_NO_RAW_THREAD
  RawThread::get().grow(std::max(1, std::min(n, 16)));
#else
  (void)n;
#endif
}

FrameCrop frame_crop(int IW, int IH, int cleft, int ctop, int cw, int chh, int left_margin, int top_margin,
                     int flip, int shrink) {
  FrameCrop c;
  c.w = IW;
  c.h = IH;
  // at half size a pixel is a 2 x 2 block counted from the margins' corner: the crop in blocks
  cw >>= shrink;
  chh >>= shrink;
  if (cw && chh && flip == 0) {
    int xx = cleft - left_margin, yy = ctop - top_margin;
    if (shrink) {
      xx = xx < 0 ? -1 : xx >> shrink;
      yy = yy < 0 ? -1 : yy >> shrink;
    }
    if (0 <= xx && 0 <= yy && xx + cw <= IW && yy + chh <= IH) {
      c.x0 = xx; c.y0 = yy; c.w = cw; c.h = chh;
    }
  } else if (cw && chh) {
    int w2 = IH > IW ? chh : cw, h2 = IH > IW ? cw : chh;
    // turned on its side: LibRaw has already turned it; the middle at the camera's size
    if (IH - h2 >= 0 && IW - w2 >= 0) {
      int yy = (IH - h2) / 2, xx = (IW - w2) / 2;
      c.x0 = xx; c.y0 = yy; c.w = std::min(w2, IW - xx); c.h = std::min(h2, IH - yy);
    }
  }
  return c;
}

// ------------------------------------------------------------------ a film's white balance

namespace {
// Wyman, Sloan, Shirley (JCGT 2013), equation 4 and table 1: alpha, beta, gamma, delta of each lobe
struct Lobe {
  double a, b, g, d;
};
const Lobe CMF_X[3] = {{0.362, 442.0, 0.0624, 0.0374}, {1.056, 599.8, 0.0264, 0.0323}, {-0.065, 501.1, 0.0490, 0.0382}};
const Lobe CMF_Y[2] = {{0.821, 568.8, 0.0213, 0.0247}, {0.286, 530.9, 0.0613, 0.0322}};
const Lobe CMF_Z[2] = {{1.217, 437.0, 0.0845, 0.0278}, {0.681, 459.0, 0.0385, 0.0725}};

double cmf(const Lobe* l, int n, double nm) {
  double v = 0;
  for (int i = 0; i < n; i++) {
    double t = (nm - l[i].b) * (nm < l[i].b ? l[i].g : l[i].d);
    v += l[i].a * std::exp(-0.5 * t * t);
  }
  return v;
}
}  // namespace

void planck_xyz(double kelvin, double xyz[3]) {
  const double c2 = 1.4388e-2;  // m K
  double X = 0, Y = 0, Z = 0;
  for (int nm = 360; nm <= 830; nm++) {
    double l = nm * 1e-9;
    double e = 1.0 / (std::pow(l, 5) * (std::exp(c2 / (l * kelvin)) - 1.0));
    X += e * cmf(CMF_X, 3, nm);
    Y += e * cmf(CMF_Y, 2, nm);
    Z += e * cmf(CMF_Z, 2, nm);
  }
  xyz[0] = X / Y;
  xyz[1] = 1.0;
  xyz[2] = Z / Y;
}

void film_white_xyz(double kelvin, double xyz[3]) {
  if (kelvin < 4000) {
    planck_xyz(kelvin, xyz);
    return;
  }
  const double T = std::min(kelvin, 25000.0) * 1.4388 / 1.4380;
  const double x = T <= 7000 ? -4.6070e9 / (T * T * T) + 2.9678e6 / (T * T) + 0.09911e3 / T + 0.244063
                             : -2.0064e9 / (T * T * T) + 1.9018e6 / (T * T) + 0.24748e3 / T + 0.237040;
  const double y = -3.000 * x * x + 2.870 * x - 0.275;
  xyz[0] = x / y;
  xyz[1] = 1.0;
  xyz[2] = (1 - x - y) / y;
}

namespace {
// LibRaw's own sRGB <-> XYZ (D65)
const double XYZ_RGB[3][3] = {{0.412453, 0.357580, 0.180423}, {0.212671, 0.715160, 0.072169}, {0.019334, 0.119193, 0.950227}};
}  // namespace

bool film_wb_mul(const float rgb_cam[3][4], const float pre_mul[4], const double xyz[3], double mul[3]) {
  // linear sRGB of the white
  double a[3][3], b[3][3];
  if (!inv3(XYZ_RGB, a)) return false;
  double s[3];
  for (int i = 0; i < 3; i++) s[i] = a[i][0] * xyz[0] + a[i][1] * xyz[1] + a[i][2] * xyz[2];
  // the camera's normalised response to linear sRGB: the inverse of rgb_cam (3 colours)
  double rc[3][3];
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) rc[i][j] = rgb_cam[i][j];
  if (!inv3(rc, b)) return false;
  double raw[3];
  for (int c = 0; c < 3; c++) {
    if (!(pre_mul[c] > 0)) return false;
    raw[c] = (b[c][0] * s[0] + b[c][1] * s[1] + b[c][2] * s[2]) / pre_mul[c];
    if (!(raw[c] > 0)) return false;
  }
  for (int c = 0; c < 3; c++) mul[c] = raw[1] / raw[c];
  return true;
}

double wb_kelvin(const float rgb_cam[3][4], const float pre_mul[4], const double mul[3]) {
  double s[3] = {0, 0, 0}, xyz[3] = {0, 0, 0};
  for (int c = 0; c < 3; c++) {
    if (!(mul[c] > 0) || !(pre_mul[c] > 0)) return 0;
    for (int i = 0; i < 3; i++) s[i] += rgb_cam[i][c] * pre_mul[c] / mul[c];
  }
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) xyz[i] += XYZ_RGB[i][j] * s[j];
  const double sum = xyz[0] + xyz[1] + xyz[2];
  if (!(sum > 0)) return 0;
  const double n = (xyz[0] / sum - 0.3320) / (0.1858 - xyz[1] / sum);
  const double t = ((449 * n + 3525) * n + 6823.3) * n + 5520.33;
  return t > 1000 && t < 1e5 ? t : 0;                 // McCamy's is for a white: this is none
}

bool wb_matrix(const float rgb_cam[3][4], const double used[3], const double wanted[3], double m[3][3]) {
  double rc[3][3], back[3][3];
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) rc[i][j] = rgb_cam[i][j];
  for (int c = 0; c < 3; c++)
    if (!(used[c] > 0) || !(wanted[c] > 0)) return false;
  if (!inv3(rc, back)) return false;
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) {
      m[i][j] = 0;
      for (int c = 0; c < 3; c++) m[i][j] += rc[i][c] * (wanted[c] / wanted[1]) / (used[c] / used[1]) * back[c][j];
    }
  return true;
}

namespace {
// LibRaw's flip as the EXIF orientation
int exif_orientation(int flip) {
  switch (flip) {
    case 3: return 3;
    case 5: return 8;
    case 6: return 6;
    default: return 1;
  }
}

RGBf linear_here(const std::string& path, int demosaic, LinearInfo& info,
                 const std::function<bool(double)>& progress, double kelvin, bool half) {
  std::unique_ptr<LibRaw, LibRawDeleter> lr(new LibRaw(0));
  int e = libraw_open(*lr, path);
  if (e != LIBRAW_SUCCESS) throw std::runtime_error(std::string("LibRaw: ") + libraw_strerror(e));
  keep_meta(path, meta_of(lr.get()));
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
  // the film's white balance in place of the camera's: light of the film's colour temperature grey
  bool film_wb = false;
  if (kelvin > 0 && lr->imgdata.idata.colors == 3) {
    double xyz[3], mul[3];
    film_white_xyz(kelvin, xyz);
    if (film_wb_mul(lr->imgdata.color.rgb_cam, lr->imgdata.color.pre_mul, xyz, mul)) {
      for (int c = 0; c < 3; c++) wb[c] = (float)mul[c];
      wb[3] = wb[1];
      has_wb = film_wb = true;
    }
  }
  // the light of the scene, by the camera's balance; without one, the light the frame is balanced to (LibRaw's daylight)
  info.light = 0;
  info.to_light[0][0] = info.to_light[1][1] = info.to_light[2][2] = 1;
  info.to_light[0][1] = info.to_light[0][2] = info.to_light[1][0] = info.to_light[1][2] = info.to_light[2][0] = info.to_light[2][1] = 0;
  if (lr->imgdata.idata.colors == 3) {
    const float (&cam)[4] = lr->imgdata.rawdata.color.cam_mul, (&pre)[4] = lr->imgdata.color.pre_mul;
    const bool own = cam[0] > 0 && cam[1] > 0 && cam[2] > 0;
    double used[3], scene[3];
    for (int c = 0; c < 3; c++) used[c] = has_wb ? wb[c] : pre[c], scene[c] = own ? cam[c] : used[c];
    info.light = wb_kelvin(lr->imgdata.color.rgb_cam, pre, scene);
    if (film_wb && own) wb_matrix(lr->imgdata.color.rgb_cam, used, scene, info.to_light);
  }
  if (has_wb) {
    double least = std::min((double)wb[0] / (double)wb[1], (double)wb[2] / (double)wb[1]);
    if (least < 1) clip *= least;
  }

  // rawpy.Params(...) as darkroom.linear() gives them, applied as rawpy's apply_params does
  libraw_output_params_t& p = lr->imgdata.params;
  p.user_qual = demosaic;
  p.half_size = half ? 1 : 0;
  p.four_color_rgb = 0;
  p.dcb_iterations = 0;
  p.dcb_enhance_fl = 0;
  p.fbdd_noiserd = 0;
  p.threshold = 0.0f;
  p.med_passes = 0;
  p.use_camera_wb = has_wb && !film_wb ? 1 : 0;
  p.use_auto_wb = 0;
  for (int i = 0; i < 4; i++) p.user_mul[i] = film_wb ? wb[i] : 0;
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
  // half_size shrinks only a sensor with a colour filter pattern; LibRaw's sizes are halved then
  const int width_before = lr->imgdata.sizes.width;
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
  const int shrink = half && S.width < width_before ? 1 : 0;
  // the RAW itself is no longer needed: give its memory back before the float image
  lr->recycle();

  int IH = img->height, IW = img->width;
  const FrameCrop fc = frame_crop(IW, IH, cleft, ctop, cw, chh, left_margin, top_margin, flip, shrink);
  const int x0 = fc.x0, y0 = fc.y0, ow = fc.w, oh = fc.h;
  // 3 colours; 1 from a monochrome sensor (Leica Monochrom, Pentax K-3 III Monochrome), its grey in all three
  const int nc = img->colors;
  if ((nc != 3 && nc != 1) || img->bits != 16) throw std::runtime_error("unexpected LibRaw image");
  const uint16_t* src = (const uint16_t*)img->data;
  RGBf lin(ow, oh);
  const float k = (float)(clip / 65535.0);
  parallel_for(oh, [&](int a, int b) {
    for (int y = a; y < b; y++) {
      const uint16_t* s = src + ((size_t)(y + y0) * IW + x0) * nc;
      float* o = lin.row(y);
      if (nc == 3)
        for (int i = 0; i < ow * 3; i++) o[i] = (float)s[i] * k;
      else
        for (int x = 0; x < ow; x++) o[x * 3] = o[x * 3 + 1] = o[x * 3 + 2] = (float)s[x] * k;
    }
  });
  info.clip = clip;
  for (int c = 0; c < 3; c++) info.wb[c] = wb[c];
  info.has_wb = has_wb;
  info.black = black;
  info.white = white;
  info.orientation = exif_orientation(flip);
  return lin;
}
}  // namespace

// ------------------------------------------------------------------ any make's thumbnail and tags

namespace {
template <class F>
void on_raw_thread(F&& f) {
#ifdef MF_NO_RAW_THREAD
  f();
#else
  RawThread::get().run(f);
#endif
}
}  // namespace

std::vector<uint8_t> raw_thumbnail(const std::string& path, int* orientation) {
  std::vector<uint8_t> out;
  int orient = 1;
  on_raw_thread([&] {
    std::unique_ptr<LibRaw, LibRawDeleter> lr(new LibRaw(0));
    if (libraw_open(*lr, path) != LIBRAW_SUCCESS) return;
    orient = exif_orientation(lr->imgdata.sizes.flip);
    // the biggest JPEG of the ones the file holds that a viewer can show
    const libraw_thumbnail_list_t& tl = lr->imgdata.thumbs_list;
    std::vector<std::pair<long, int>> jpegs;  // (pixels, index)
    for (int i = 0; i < tl.thumbcount && i < LIBRAW_THUMBNAIL_MAXCOUNT; i++) {
      const libraw_thumbnail_item_t& t = tl.thumblist[i];
      if (t.tformat == LIBRAW_INTERNAL_THUMBNAIL_JPEG) jpegs.push_back({-(long)t.twidth * t.theight, i});
    }
    std::sort(jpegs.begin(), jpegs.end());
    if (jpegs.empty()) jpegs.push_back({0, -1});  // LibRaw's own choice
    for (const auto& j : jpegs) {
      int e = j.second >= 0 ? lr->unpack_thumb_ex(j.second) : lr->unpack_thumb();
      if (e != LIBRAW_SUCCESS) continue;
      const libraw_thumbnail_t& t = lr->imgdata.thumbnail;
      const uint8_t* p = (const uint8_t*)t.thumb;
      if (t.tformat != LIBRAW_THUMBNAIL_JPEG || !p || !viewable_jpeg(p, t.tlength)) continue;
      out.assign(p, p + t.tlength);
      return;
    }
  });
  if (orientation) *orientation = orient;
  return out;
}

RawMeta raw_meta(const std::string& path) {
  {
    const std::string key = meta_key(path);
    std::lock_guard<std::mutex> g(g_meta_mu);
    for (const auto& e : g_meta)
      if (e.first == key) return e.second;
  }
  RawMeta m;
  on_raw_thread([&] {
    std::unique_ptr<LibRaw, LibRawDeleter> lr(new LibRaw(0));
    if (libraw_open(*lr, path) != LIBRAW_SUCCESS) return;
    m = meta_of(lr.get());
  });
  return m;
}

}  // namespace mf
