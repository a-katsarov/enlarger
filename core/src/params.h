// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
//
// =====================================================================================
//  THE TUNABLES OF THE DARKROOM — the one place where its constants live.
//
//  The film stocks themselves (ev, halation, grain, grain_size, soft, edge, ...) come from
//  data/films.json at runtime and are NOT here.
// =====================================================================================
#pragma once

namespace mf {
namespace P {

// ---- sizes -----------------------------------------------------------------------
constexpr int PRINT_W = 720, PRINT_H = 480;  // the camera's print: metering size
constexpr int GRID = 33;                     // LOOKnn.LUT grid
constexpr double FULL_W = 5184;              // the RAW every size is given for (650D)
constexpr double CIN_BLACK = 0.0108;         // cineon_pos()
constexpr float LUMA[3] = {0.2126f, 0.7152f, 0.0722f};
// fos_dev.c luminance (871 R + 2929 G + 296 B) >> 12
constexpr float LUMA_I[3] = {871.0f / 4096.0f, 2929.0f / 4096.0f, 296.0f / 4096.0f};

// ---- step 3: white_clip() -----------------------------------------------------------
constexpr int CLIP_BITS = 14;               // bits = 14
constexpr int CLIP_ROW_PERIOD = 16;         // two rows in every sixteen
constexpr int CLIP_NBINS = 1024;

// ---- step 5: scanner_ev() -----------------------------------------------------------
constexpr int SCAN_SUB = 4;                 // small[::4, ::4]
constexpr double SCAN_KEY = 0.11;           // the frame's key brought to 0.11
constexpr float SCAN_EPS = 1e-4f;           // log(l + 1e-4)
constexpr double SCAN_EV_MIN = -2.0, SCAN_EV_MAX = 3.5;
constexpr float LIN_MAX = 16.0f;            // np.minimum(lin, 16)

// ---- blurs: gauss() -----------------------------------------------------------------
constexpr double GAUSS_STEP_DIV = 1.5;      // step = max(1, int(sigma / 1.5))
constexpr double GAUSS_MIN_SIGMA = 0.05;    // _gauss_here: below this nothing is done

// ---- step 6a: sensor_quiet() --------------------------------------------------------
constexpr double SENSOR_QUIET = 2.0;        // 0 turns the step off
constexpr double SENSOR_SIGMAS[3] = {0.8, 1.6, 3.2};
constexpr int SENSOR_NSIGMAS = 3;
constexpr int SENSOR_QUIET_Q = 8;           // np.percentile(v, 8)
constexpr int SENSOR_BINS = 12;
constexpr double SENSOR_LEVEL_SIGMA = 6.0;  // gauss(y, 6.0 * scale)
constexpr float SENSOR_LEVEL_FLOOR = 1e-5f; // np.maximum(..., 1e-5)
constexpr int SENSOR_LEVEL_SUB = 7;         // lm[::7, ::7]
constexpr double SENSOR_Q_LO = 0.02, SENSOR_Q_HI = 0.98;  // np.linspace(0.02, 0.98, BINS + 1)
constexpr double SENSOR_E_SIGMA = 2.0;      // gauss(d * d, 2.0 * sig[k])
constexpr int SENSOR_E_SUB = 5;             // e[::5, ::5]
constexpr size_t SENSOR_MIN_SAMPLES = 500;  // v.size > 500
constexpr float SENSOR_E_FLOOR = 1e-12f;    // np.maximum(e, 1e-12)

// ---- step 6a: chroma_quiet() --------------------------------------------------------
constexpr double CHROMA_SIGMA = 6.0;
constexpr int CHROMA_STEP = 2;

// ---- step 6b: soften() --------------------------------------------------------------
constexpr double SOFT_RGB[3] = {1.25, 1.0, 1.1};
constexpr double SOFT_DEFAULT = 0.7;        // Film.soft default
constexpr double GRAIN_SIZE_DEFAULT = 1.0;  // Film.grain_size default

// ---- step 6c: edge_effect() + edge_for() ---------------------------------------------
constexpr double EDGE_SIGMA = 2.0;
constexpr float EDGE_EPS = 1e-3f;
constexpr float EDGE_CLIP = 0.5f;
constexpr double EDGE_C41_COLOUR = 0.3;     // edge_for(): C-41 colour
constexpr double EDGE_SLIDE = 0.15;         // E-6, K-14, X-PRO
constexpr double EDGE_OTHER = 0.2;          // everything else (b/w, ...)

// ---- step 6: vignette (develop()) ----------------------------------------------------
constexpr float VIGNETTE = 0.06f;

// ---- step 7: glow_map() --------------------------------------------------------------
constexpr double GLOW_SHRINK = 8;           // worked out an eighth of the size
constexpr int GLOW_MIN_SIZE = 8;
constexpr double GLOW_W1 = 0.7, GLOW_S1 = 30;   // weight, sigma (5184-wide pixels)
constexpr double GLOW_W2 = 0.4, GLOW_S2 = 90;

// ---- step 8a: grain ------------------------------------------------------------------
constexpr int GRAIN_REF_W = 720;
struct GrainScale { double share, weight; };
constexpr GrainScale GRAIN_SCALES[] = {{0.25, 0.9}, {0.45, 0.35}};
constexpr int GRAIN_NSCALES = sizeof(GRAIN_SCALES) / sizeof(GRAIN_SCALES[0]);
constexpr double GRAIN_STEP_DIV = 1.1;      // _field: step = max(1, int(sigma / 1.1))
constexpr double GRAIN_SHARED = 0.97;
constexpr double GRAIN_POST = 0.3;         // share of the grain added after the colour table (keeps it in deep shadows and highlights)
constexpr double GRAIN_RGB[3] = {1.0, 1.0, 1.3};
// grain_strength(): film.grain * 255 * 0.55 / sqrt(3), colour * sqrt(13) / 4
constexpr double GRAIN_LEVEL_K = 0.55;
constexpr double GRAIN_COLOUR_NUM = 13.0, GRAIN_COLOUR_DEN = 4.0;
// mid_slope(): 241 points of the grid from 2 to GRID-2, luminance weights / 256, grey 128
constexpr int MID_N = 241;
constexpr float MID_W[3] = {54.0f / 256.0f, 183.0f / 256.0f, 19.0f / 256.0f};
constexpr double MID_GREY = 128.0;
constexpr int MID_HALF = 3;                 // s[i-3 : i+4]
// grain_fp (films.json): the fingerprint is measured with the frame's long side at FP_SIDE px; its
// sigmas and blurs are in those px, at most FP_SIGMA_MAX; its probabilities at least FP_P_GAP apart
constexpr double FP_SIDE = 3068.0;
constexpr double FP_SIGMA_MAX = 64.0;
constexpr double FP_P_GAP = 1e-6;
// the grain of a film's layers (data/grain.json, grain.h)
constexpr double FRAME_MM = 36.0;           // the frame's long side on the film
constexpr int GRAIN_STEPS = 1024;           // the tables by density: so many steps from end to end
constexpr int GRAIN_REACH = 64;             // the filter of the noise at most this far, pixels ...
constexpr double GRAIN_REACH_MIN = 1e-4;    // ... and no farther than it is this share of its middle
constexpr int GRAIN_RUN = 256;              // pixels of a row from one generator
constexpr double GRAIN_RISE = 1e-6;         // what grain.json must rise by from one row to the next,
constexpr double GRAIN_SPAN = 0.1;          // ... a layer's tones from end to end (density),
constexpr double GRAIN_DET_MIN = 0.01;      // ... and the determinant of the layers' mix (about 1) be at least

// ---- another photographic paper (paper.h) ----------------------------------------------
constexpr double PAPER_GREY_D = 0.745;      // the density of the 18 % grey, the same on every paper
constexpr double PAPER_VEIL_D = 0.15;       // colour papers: below this density the white is brought to the paper's own
constexpr double PAPER_SLOPE_MAX = 2.5;     // levels a level at most (the ends of the reference's curve are flat)

// ---- a colour filter before the film: filter.h -----------------------------------------
constexpr double FILTER_SIGMAS[3] = {1.6, 3.2, 6.4};  // the sizes the colour's noise is taken away at, as SENSOR_SIGMAS
constexpr double FILTER_LIGHT_K = 5503;     // the light when nothing says what it was: CIE D55
constexpr double FILTER_CUT_FROM = 0.90, FILTER_CUT_TO = 0.99;  // of the level where the picture is cut: a channel here may be more than it says
constexpr float FILTER_STOPS_MAX = 16;      // what a table may hold at most

// ---- extras: dust_mask() -------------------------------------------------------------
// Sizes across (hair widths, the blur) are 3x the 5184-wide pixels below,
// so the hairs are about as coarse as the grain (a clump is a 720th of the frame); lengths stay as given.
constexpr double DUST_THICK = 3.0;
// the specks' radii: smaller than the hairs' widths (round specks that big read as spots)
constexpr double DUST_SPECK_THICK = 1.5;
constexpr int DUST_SPECKS = 6;    constexpr double DUST_SPECKS_LAM = 4;   // about 10 a frame
// a speck is a few overlapping blobs, not one ellipse: 1 + LOBES_MIN..LOBES_MAX lobes of
// LOBE_R_MIN..LOBE_R_MAX of its radius, up to LOBE_OFF of its radius off its centre
constexpr int DUST_LOBES_MIN = 2, DUST_LOBES_MAX = 5;
constexpr double DUST_LOBE_R_MIN = 0.3, DUST_LOBE_R_MAX = 0.6, DUST_LOBE_OFF = 1.15;
constexpr double DUST_R_SIGMA = 0.6, DUST_R_MIN = 0.5, DUST_R_MAX = 5;
constexpr double DUST_ELL_MIN = 0.6, DUST_ELL_MAX = 1.4;
constexpr double DUST_FILL_MIN = 150, DUST_FILL_MAX = 255;
constexpr int DUST_HAIRS = 1;     constexpr double DUST_HAIRS_LAM = 1.5;
constexpr double HAIR_LEN_MIN = 40, HAIR_LEN_MAX = 250, HAIR_TURN = 0.25, HAIR_STEP = 4;
constexpr double HAIR_FILL_MIN = 140, HAIR_FILL_MAX = 220, HAIR_WIDTH = 1.2;
constexpr double DUST_BLUR = 0.6;
constexpr double DUST_DEPTH = 9.0 / 255;    // grid units; + on a negative, - on a slide

// ---- extras: add_border() ------------------------------------------------------------
constexpr double BORDER_W = 70;
constexpr int BORDER_BLACK = 14;
constexpr double BORDER_CORNER = 22;

// ---- extras: add_date(), the date a camera's back exposes on the film ----------------
// Its place, in mm of a frame DATE_FRAME long: the digits' height, and how far the date is from the right and the
// bottom edge of the frame as the film lies in the camera.
constexpr double DATE_FRAME = 36.0;
constexpr double DATE_HEIGHT = 0.72;
constexpr double DATE_RIGHT = 3.5, DATE_BOTTOM = 2.1;
constexpr double DATE_GRID = 72;            // its shape is worked out at this many pixels a mm at least (a preview has fewer)
// What it looks like, all of it: an orange glow and white digits over it. Another look is other numbers in DATE_LOOK.
// Lengths are in heights of a digit; softness and spreads are a gaussian's sigma, in mm; colours are R G B.
struct DateLook {
  double width, gap, lean;                  // a digit; a segment's tip from the corner; the top's lean to the right
  double pitch, space, apostrophe;          // a digit to the next, the empty space between two numbers, the apostrophe to the year
  // the glow: the digits lit through wide slots, spread
  double glow_slot, glow_spread;
  double glow_full;                         // how much of the light is left where the glow counts as full (never more)
  double glow_light[3];                     // what it adds: laid on with Screen
  double glow_takes[3];                     // what it takes from a light ground: laid on with Multiply
  double glow_opacity;
  // the digits: narrower slots, a little soft, solid from one share of the light in a slot to another, and soft again
  double digit_slot, digit_light, digit_from, digit_to, digit_soft;
  double digit_colour[3];                   // laid on as it is (Normal)
  double digit_grain, digit_grain_soft;     // and the share of the picture's grain in it: what is finer than this, mm
  double digit_opacity;
};
constexpr DateLook DATE_LOOK = {
    0.58, 0.044, 0.10,
    0.82, 0.50, 0.45,
    0.156, 0.0781, 0.453, {0.85, 0.3825, 0.051}, {0.0, 0.306, 0.54}, 0.7,
    0.111, 0.0218, 0.2, 0.7, 0.022, {255, 252, 245}, 0.3, 0.03, 0.7};
// On black and white film the date is white light alone, in the same shapes: white digits, and round them a white glow of
// this opacity, laid on with Screen, which takes nothing from the ground. 0: the digits with no glow.
constexpr double DATE_BW_GLOW = 0.7;

// ---- develop.py / gui_api.py ---------------------------------------------------------
constexpr int JPEG_QUALITY = 95;            // develop.py --quality default
constexpr int PREVIEW_W = 1296;             // gui_api.PREVIEW_W: the preview's longer side
constexpr int PREVIEW_QUALITY = 88;         // gui_api.preview
constexpr const char* SOFTWARE = "Enlarger (M-Film)";  // develop.py exif_for (0x0131)

// work in bands of rows (develop(rows=256)); only affects memory, not the result
constexpr int ROWS = 256;

}  // namespace P
}  // namespace mf
