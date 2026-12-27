// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Own LUTs: a .cube file (Adobe Cube LUT Specification 1.0) in place of a film's colour table.
//
// The darkroom keeps everything else of the film (exposure, softness, edge effect, halation,
// grain, dust, border): only the table at step 8 changes. The .cube is turned into a table of the
// darkroom's own kind (GRID^3 points over the Cineon positions cineon_pos() gives, values 0..255),
// so develop() works on it exactly as on a film's table: the grain and the dust still move the
// Cineon position before the table, and grain_strength() measures the new table's slope.
//
// For every point of that grid the scene-linear light it stands for (sRGB / BT.709 primaries,
// 0.18 = mid grey, as LibRaw gives the RAW) is encoded the way the .cube expects its input:
//   logc3   ARRI LogC3 (EI 800, exposure values), ALEXA Wide Gamut 3 primaries
//   slog3   Sony S-Log3, S-Gamut3.Cine primaries
//   slog3sg3  Sony S-Log3, S-Gamut3 primaries
//   cineon  Kodak Cineon printing density (the darkroom's own cineon_pos), primaries kept
//   rec709  ITU-R BT.709 OETF, primaries kept
//   srgb    IEC 61966-2-1 sRGB encoding, primaries kept
//   linear  scene-linear, primaries kept
// then looked up in the .cube (tetrahedral for 3D, linear for 1D, inside its DOMAIN); its output
// (0..1) is taken as the print's sRGB, x 255.
#pragma once

#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

#include "films.h"

namespace mf {

enum class LutInput { LogC3, SLog3, SLog3SG3, Cineon, Rec709, SRGB, Linear };

constexpr int LUT_NINPUTS = 7;
extern const char* const LUT_INPUT_NAMES[LUT_NINPUTS];  // "logc3", "slog3", ... in LutInput order

// "logc3" etc. (case ignored); false if unknown
bool lut_input_from_name(const std::string& name, LutInput& out);
const char* lut_input_name(LutInput in);

// A .cube that cannot be used: code is short and stable (for the apps' own texts), what() is
// English for logs; line is the file's line (1-based), 0 when it is about the whole file.
//   open, too_big, no_memory, number, size_missing, size_range, both_sizes, domain, data_count,
//   keyword_after_data, unknown_keyword, input
struct CubeError : std::runtime_error {
  std::string code;
  int line;
  CubeError(const std::string& code_, int line_, const std::string& msg)
      : std::runtime_error(msg), code(code_), line(line_) {}
};

constexpr int CUBE_MAX_1D = 65536;  // the specification's limits
constexpr int CUBE_MAX_3D = 256;    // 256^3 takes 201 MB as floats: a caller short of memory gives a lower max_size
constexpr long long CUBE_MAX_FILE = 2LL << 30;

struct Cube {
  std::string title;
  bool is3d = true;
  int size = 0;                       // N: N entries (1D) or N^3 (3D)
  double dmin[3] = {0, 0, 0}, dmax[3] = {1, 1, 1};
  std::vector<float> v;               // 1D: N x 3; 3D: N^3 x 3, red fastest, then green, then blue
};

// read and check a .cube; throws CubeError. A 3D table of more than max_size points a side is
// refused (too_big) before its memory is taken. store false: read and checked only, without its
// entries (cube_bytes says what loading it takes).
Cube parse_cube(const std::string& text, int max_size = CUBE_MAX_3D);
Cube load_cube(const std::string& path, int max_size = CUBE_MAX_3D, bool store = true);

// the memory loading a .cube takes: its entries as floats and the darkroom's table made from it
long long cube_bytes(const Cube& c);

// the .cube at one point (in: the encoded input, out: its output)
void cube_apply(const Cube& c, const double in[3], double out[3]);

// scene-linear light (sRGB primaries) as the input the .cube expects (primaries changed for
// logc3 and slog3)
void lut_encode(LutInput in, const double lin[3], double out[3]);

// the darkroom's table (films.h Table) made from the .cube
Table table_from_cube(const Cube& c, LutInput in);

// table_from_cube(load_cube(path), input), kept for the last few files (by path, size, mtime and
// input), so a preview made again and again does not read the file each time. Throws CubeError.
std::shared_ptr<const Table> lut_table(const std::string& path, const std::string& input,
                                       int max_size = CUBE_MAX_3D);

// the colour table to develop with: the own LUT if lut is set (the options "lut" and
// "lut_input"), else the film's table at table_path (load_table)
Table film_or_lut_table(const std::string& table_path, const std::string& lut, const std::string& lut_input,
                        int max_size = CUBE_MAX_3D);

// how much of the colour of the film's own table an own LUT leaves: 1 all of it (or more), 0 none (a black-and-white
// LUT, toned or not)
double lut_colour(const Table& lut, const Table& own);

// what the apps show of a checked .cube: {"title", "kind": "3d"|"1d", "size", "domain_min",
// "domain_max", "bytes"}
std::string cube_info_json(const Cube& c);

// ["logc3", "slog3", ...] as JSON
std::string lut_inputs_json();

}  // namespace mf
