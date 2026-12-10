// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// mfdev_stress: the C API (core/include/mfdev.h) used the way the app's isolates use it: every
// job on a fresh, short-lived thread, develops, previews, embedded-JPEG reads and a cancelled
// develop all at once, round after round. Each frame's develop must give the same bytes every time.
//
//   mfdev_stress DATA_DIR OUT_DIR RAW1 [RAW2 ...] [--rounds N]
//
// Built plain and with -DMF_SANITIZE=address / thread (tools/stress_host.sh).
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "mfdev.h"

using Clock = std::chrono::steady_clock;

static std::atomic<int> g_fail{0};
static std::mutex g_mu;
static double g_max_embedded = 0, g_max_preview = 0;

static double secs_since(Clock::time_point t) {
  return std::chrono::duration<double>(Clock::now() - t).count();
}

static std::string slurp(const std::string& p) {
  std::ifstream f(p, std::ios::binary);
  return std::string((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
}

static void fail(const char* what, const std::string& raw, mfdev_job* j) {
  std::fprintf(stderr, "FAIL %s %s: %s\n", what, raw.c_str(), j ? mfdev_job_error(j) : "");
  g_fail++;
}

// runs f on a new thread and waits for it, as Isolate.run does
template <class F>
static void on_fresh_thread(F f) {
  std::thread t(f);
  t.join();
}

int main(int argc, char** argv) {
  if (argc < 4) {
    std::fprintf(stderr, "usage: mfdev_stress DATA_DIR OUT_DIR RAW1 [RAW2 ...] [--rounds N]\n");
    return 2;
  }
  std::string data = argv[1], out = argv[2];
  std::vector<std::string> raws;
  int rounds = 6;
  for (int i = 3; i < argc; i++) {
    if (!std::strcmp(argv[i], "--rounds") && i + 1 < argc) rounds = std::atoi(argv[++i]);
    else raws.push_back(argv[i]);
  }
  if (mfdev_init(data.c_str()) != 0) return 1;
  std::map<std::string, std::string> first;  // raw -> its first develop's bytes
  const int n = (int)raws.size();
  auto t_all = Clock::now();
  for (int r = 0; r < rounds; r++) {
    auto t0 = Clock::now();
    std::vector<std::thread> ts;
    // a develop (half size), compared with the frame's first develop
    ts.emplace_back([&, r] {
      const std::string& raw = raws[r % n];
      std::string dst = out + "/stress_" + std::to_string(r) + ".jpg";
      mfdev_job* j = mfdev_job_new();
      int s = mfdev_develop(j, raw.c_str(), dst.c_str(), "{\"film\": \"portra400\", \"half\": true}");
      if (s != 0) fail("develop", raw, j);
      mfdev_job_free(j);
      if (s == 0) {
        std::string b = slurp(dst);
        std::remove(dst.c_str());
        std::lock_guard<std::mutex> g(g_mu);
        auto it = first.find(raw);
        if (it == first.end()) first[raw] = b;
        else if (it->second != b) {
          std::fprintf(stderr, "FAIL develop %s: bytes differ from its first develop\n", raw.c_str());
          g_fail++;
        }
      }
    });
    // a develop cancelled while LibRaw works
    ts.emplace_back([&, r] {
      const std::string& raw = raws[(r + 1) % n];
      std::string dst = out + "/cancel_" + std::to_string(r) + ".jpg";
      mfdev_job* j = mfdev_job_new();
      std::thread c([j, r] {
        std::this_thread::sleep_for(std::chrono::milliseconds(200 + 150 * (r % 4)));
        mfdev_job_cancel(j);
      });
      int s = mfdev_develop(j, raw.c_str(), dst.c_str(), "{\"film\": \"trix400\"}");
      c.join();
      if (s != -2 && s != 0) fail("cancelled develop", raw, j);
      std::remove(dst.c_str());
      mfdev_job_free(j);
    });
    // two previews, each a few times on fresh threads (other frames, so the cache misses too)
    for (int k = 0; k < 2; k++) {
      ts.emplace_back([&, r, k] {
        for (int m = 0; m < 3; m++) {
          on_fresh_thread([&] {
            const std::string& raw = raws[(r + 2 + k + m) % n];
            mfdev_job* j = mfdev_job_new();
            auto t = Clock::now();
            int s = mfdev_preview(j, raw.c_str(), k ? "velvia50" : "hp5", 0.25 * m, 1296);
            double d = secs_since(t);
            if (s != 0 || mfdev_job_result_size(j) < 1000) fail("preview", raw, j);
            mfdev_job_free(j);
            std::lock_guard<std::mutex> g(g_mu);
            g_max_preview = std::max(g_max_preview, d);
          });
        }
      });
    }
    // thumbnails: embedded JPEGs, each on a fresh thread
    for (int k = 0; k < 3; k++) {
      ts.emplace_back([&, k] {
        for (int m = 0; m < 12; m++) {
          on_fresh_thread([&] {
            const std::string& raw = raws[(k + m) % n];
            mfdev_job* j = mfdev_job_new();
            auto t = Clock::now();
            int o = mfdev_embedded_jpeg(j, raw.c_str());
            double d = secs_since(t);
            if (o < 0 || mfdev_job_result_size(j) < 1000) fail("embedded", raw, j);
            mfdev_job_free(j);
            std::lock_guard<std::mutex> g(g_mu);
            g_max_embedded = std::max(g_max_embedded, d);
          });
        }
      });
    }
    for (auto& t : ts) t.join();
    std::printf("round %d: %.2f s, failures so far %d\n", r + 1, secs_since(t0), g_fail.load());
    std::fflush(stdout);
    // a pause, so that the threads that used LibRaw are gone before the next round
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
  }
  std::printf("{\"rounds\": %d, \"secs\": %.1f, \"failures\": %d, \"max_preview_s\": %.2f, \"max_embedded_s\": %.3f}\n",
              rounds, secs_since(t_all), g_fail.load(), g_max_preview, g_max_embedded);
  return g_fail ? 1 : 0;
}
