// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
//
// Steps 1-4: the RAW read by LibRaw as darkroom.linear() reads it through rawpy.
#pragma once

#include <functional>
#include <string>

#include "common.h"

namespace mf {

struct LinearInfo {
  double clip = 1.0;
  double wb[3] = {0, 0, 0};
  bool has_wb = false;
  double black = 0, white = 0;
};

// "AHD", "DHT", "AAHD", "VNG", "PPG", "LINEAR" -> LibRaw user_qual (rawpy.DemosaicAlgorithm)
int demosaic_code(const std::string& name);

// The frame as scene-linear sRGB (1.0 = the white level, cut at the frame's clip), H x W x 3.
// progress(f) is called with 0..1 while LibRaw works; returning false cancels.
RGBf linear(const std::string& path, int demosaic, LinearInfo& info,
            const std::function<bool(double)>& progress = {});

}  // namespace mf
