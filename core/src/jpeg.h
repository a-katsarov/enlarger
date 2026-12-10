// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// JPEG through libjpeg-turbo, set up as Pillow's JPEG writer is for
// im.save(..., "JPEG", quality=q, subsampling=0, exif=..., optimize=True).
#pragma once

#include <string>
#include <vector>

#include "common.h"

namespace mf {

std::vector<uint8_t> encode_jpeg(const RGB8& img, int quality, const std::vector<uint8_t>& exif,
                                 bool optimize = true, bool subsampling444 = true);
// written beside the target as .part, then renamed (as develop.py does)
void write_file_atomic(const std::string& path, const std::vector<uint8_t>& data);
// a JPEG decoded to RGB (for tests and the comparison tool)
RGB8 decode_jpeg(const std::vector<uint8_t>& data);

}  // namespace mf
