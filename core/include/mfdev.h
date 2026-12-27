// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
/* The developing core's C interface (used by lib/engine/native_engine.dart through dart:ffi
 * and by the host tool test_native/mfdev).
 *
 * Every call that works on a frame blocks until it is done: call it from a worker thread
 * (a Dart isolate). Progress, cancelling and the result go through a job object that
 * another thread may read at any time.
 */
#ifndef MFDEV_H
#define MFDEV_H

#include <stdint.h>

#if defined(_WIN32)
#define MFDEV_API __declspec(dllexport)
#else
#define MFDEV_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct mfdev_job mfdev_job;

MFDEV_API const char* mfdev_version(void);

/* where films.json and tables/ are; also accepted per call as "data_dir" in the options */
MFDEV_API int32_t mfdev_init(const char* data_dir);
/* worker threads for the pixel work (0 = the CPU count, at most 8) */
MFDEV_API void mfdev_set_threads(int32_t n);

MFDEV_API mfdev_job* mfdev_job_new(void);
MFDEV_API void mfdev_job_free(mfdev_job* job);
MFDEV_API double mfdev_job_fraction(mfdev_job* job);      /* 0..1 */
MFDEV_API const char* mfdev_job_stage(mfdev_job* job);    /* "raw", "chroma", ..., "jpeg", "done" */
MFDEV_API void mfdev_job_cancel(mfdev_job* job);
MFDEV_API const char* mfdev_job_error(mfdev_job* job);    /* "" unless the call failed */
MFDEV_API const char* mfdev_job_info(mfdev_job* job);     /* JSON: what develop found (w, h, ev, clip, ...) */
MFDEV_API const uint8_t* mfdev_job_result(mfdev_job* job);/* preview / embedded JPEG bytes */
MFDEV_API int64_t mfdev_job_result_size(mfdev_job* job);

/* darkroom.develop + develop.py's JPEG with EXIF to out_path. options: JSON object
 *   {"film": "portra400", "ev": 0, "half": false, "quality": 95, "dust": false,
 *    "border": false, "date": false, "when": "", "demosaic": "AHD", "film_note": "",
 *    "seed": null, "frame_name": "", "data_dir": null, "film_def": null,
 *    "lut": "", "lut_input": "", "lut_max_size": 256}
 * film_def: a films.json entry to develop as in place of the "film" key's (e.g. other values)
 * date: the date in the frame's corner, as the camera's back exposes it; when: that date ("YYYY-MM-DD ..."),
 * "" the RAW's capture time
 * lut, lut_input: an own LUT in place of the film's colour table (see mfdev_lut_check)
 * returns 0 on success, -1 on failure (mfdev_job_error), -2 if cancelled */
MFDEV_API int32_t mfdev_develop(mfdev_job* job, const char* raw_path, const char* out_path,
                                const char* options_json);

/* gui_api.preview: the frame read small (at half size, mfdev_preview_linear) and developed as
 * film_key; the RAW read small is cached, so another exposure of the same frame is quick.
 * long_edge <= 0 gives gui_api's PREVIEW_W (1296) on the longer side, upright frames too. The JPEG
 * is in mfdev_job_result. */
MFDEV_API int32_t mfdev_preview(mfdev_job* job, const char* raw_path, const char* film_key,
                                double ev, int32_t long_edge);

/* gui_api.embedded_jpeg: the camera's JPEG inside the RAW, in mfdev_job_result (size 0 if
 * there is none). Returns the orientation tag (1 = upright) or -1 on failure. */
MFDEV_API int32_t mfdev_embedded_jpeg(mfdev_job* job, const char* raw_path);

/* ---- the darkroom in pieces: the desktop app (Python through ctypes, core/python/) and
 * tools/filmcheck.py, which develop a frame read once as many films and try other settings ---- */

/* darkroom.linear: the RAW as scene-linear sRGB, h x w x 3 float32, kept in the job
 * (mfdev_job_pixels); what was found ({"clip", "wb", "has_wb", "black", "white", "orientation": how the
 * camera was held, EXIF 1, 3, 6 or 8, "light": the light its white balance was for, K, "to_light": the 3 x 3 matrix to
 * the picture balanced to that light, for a filter}) in mfdev_job_info. demosaic: "AHD", "DHT", "AAHD", "VNG", "PPG" or "LINEAR". */
MFDEV_API int32_t mfdev_linear(mfdev_job* job, const char* raw_path, const char* demosaic);

/* mfdev_linear with a film's white balance in place of the camera's: light of kelvin (K) comes
 * out grey (see "film_wb" below); kelvin <= 0: the camera's, as mfdev_linear */
MFDEV_API int32_t mfdev_linear_kelvin(mfdev_job* job, const char* raw_path, const char* demosaic,
                                      double kelvin);

/* the exposure preview's picture as mfdev_preview reads it: the RAW at half size (LibRaw's
 * half_size; a sensor less than twice as wide as the preview, or one without a colour filter
 * pattern, whole), LINEAR, shrunk to long_edge on its longer side (<= 0: PREVIEW_W), at
 * kelvin's white balance as mfdev_linear_kelvin (<= 0: the camera's). h x w x 3 float32 in
 * mfdev_job_pixels, what was read in mfdev_job_info. mfdev_develop_linear then develops the same
 * print as mfdev_preview_opts (the desktop's preview keeps these in memory for a roll). */
MFDEV_API int32_t mfdev_preview_linear(mfdev_job* job, const char* raw_path, int32_t long_edge,
                                       double kelvin);

/* LibRaw reads that may run at once, each on a thread of its own that never ends (LibRaw's
 * OpenMP must not be torn down, core/src/raw.cpp): 1 at first, never fewer than asked before,
 * at most 16. Calls that read a RAW wait for a free one. */
MFDEV_API void mfdev_set_raw_threads(int32_t n);

/* darkroom.develop(frame_path, Film.of(film), load_table(table_path), linear_image=(lin, info)):
 * lin is h x w x 3 float32 and is not changed; info_json as mfdev_job_info gave it; film_json one
 * entry of films.json. frame_path names the frame: its grain comes from it, unless options give
 * a "seed" (or "frame_name", the RAW's own name when frame_path is a copy). A film with "grain_table" has
 * its grain from grain.json in the option "data_dir", else mfdev_init's (core/src/grain.h). options: JSON object
 *   {"ev": 0, "seed": null, "frame_name": "", "dust": false, "border": false, "when": "",
 *    "lut": "", "lut_input": "",
 *    "knobs": {"GRAIN_SHARED": 0.97, "GRAIN_SCALES": [[0.25, 0.9], [0.45, 0.35]],
 *              "GRAIN_RGB": [1, 1, 1.3], "CHROMA_SIGMA": 6, "SENSOR_QUIET": 2}}
 * (any knob left out keeps the darkroom's value; "lut", "lut_input": an own LUT in place of
 * table_path's table, see mfdev_lut_check). The print, h x w x 3 uint8, is in
 * mfdev_job_pixels, {"ev": the scanner's judgement} in mfdev_job_info. */
MFDEV_API int32_t mfdev_develop_linear(mfdev_job* job, const char* frame_path, const float* lin,
                                       int32_t w, int32_t h, const char* info_json,
                                       const char* film_json, const char* table_path,
                                       const char* options_json);

/* the job's picture: float32 (bytes_per_sample 4) after mfdev_linear, uint8 (1) after
 * mfdev_develop_linear; NULL if there is none. Valid until the job is freed or used again. */
MFDEV_API const void* mfdev_job_pixels(mfdev_job* job, int32_t* w, int32_t* h,
                                       int32_t* bytes_per_sample);

/* darkroom.shrink: lin (h x w x 3 float32) to ow x oh into out (oh x ow x 3), Pillow's BOX */
MFDEV_API int32_t mfdev_shrink(const float* lin, int32_t w, int32_t h, float* out, int32_t ow,
                               int32_t oh);
/* darkroom.print_size: the camera's print size for a w x h frame */
MFDEV_API void mfdev_print_size(int32_t w, int32_t h, int32_t* pw, int32_t* ph);
/* the print a RAW gives, from its tags (LibRaw opens it without unpacking; a RAW just read for its preview
 * is not opened again): w x h, the frame as mfdev_develop develops it before "border" and "half" (the
 * camera's crop, an upright frame upright), and border, the width "border" adds on each side. The print
 * is then (w + 2 border) x (h + 2 border) with the border, and each side halved, rounded up, with "half".
 * Returns 0, or -1 when the size cannot be told (not a RAW LibRaw opens). */
MFDEV_API int32_t mfdev_frame_size(const char* raw_path, int32_t* w, int32_t* h, int32_t* border);
/* darkroom.scanner_ev on a print-sized linear picture (h x w x 3 float32) as this film */
MFDEV_API double mfdev_scanner_ev(const float* small, int32_t w, int32_t h, const char* film_json);
/* darkroom._gauss_here on one h x w float32 plane, into out */
MFDEV_API int32_t mfdev_gauss_here(const float* in, int32_t w, int32_t h, double sigma, float* out);
/* film_extras.edge_for: the edge effect of a process */
MFDEV_API double mfdev_edge_for(const char* process, int32_t mono);

/* ---- own LUTs: a .cube file (Adobe Cube LUT 1.0, 1D or 3D) in place of a film's colour table;
 * the rest of the film (exposure, softness, halation, grain, ...) stays. The .cube's input is
 * one of mfdev_lut_inputs(); its output is taken as the print's sRGB, 0..1. ---- */

/* the input encodings a .cube may expect, as JSON:
 * ["logc3", "slog3", "slog3sg3", "cineon", "rec709", "srgb", "linear"]
 *   logc3: ARRI LogC3 EI 800 with ALEXA Wide Gamut 3; slog3: Sony S-Log3 with S-Gamut3.Cine;
 *   slog3sg3: Sony S-Log3 with S-Gamut3;
 *   cineon: Kodak Cineon printing density; rec709: ITU-R BT.709; srgb: IEC 61966-2-1; linear */
MFDEV_API const char* mfdev_lut_inputs(void);

/* reads and checks a .cube, and input (unless NULL or ""), without loading its entries. 0: it can
 * be used, and mfdev_job_info is {"title": "...", "kind": "3d" | "1d", "size": 33,
 * "domain_min": [0, 0, 0], "domain_max": [1, 1, 1], "bytes": 1-2 x 10^8 for 256 points}, "bytes"
 * the memory developing with it takes (its entries as floats, 12 x size^3, and the darkroom's
 * table made from it): a phone compares it with its free memory. -1: it cannot be used;
 * mfdev_job_error says why (English) and mfdev_job_info is {"error": CODE, "line": N} (N the
 * file's line, 0 for the whole file), CODE one of open, too_big, no_memory, number,
 * size_missing, size_range, both_sizes, domain, data_count, keyword_after_data, unknown_keyword,
 * input, other. 3D tables of 2..256 points a side (the specification's), 1D of 2..65536. The
 * develop and preview calls take "lut_max_size" (default 256): a bigger 3D .cube fails there with
 * too_big before its memory is taken. Does not use the job's progress. */
MFDEV_API int32_t mfdev_lut_check(mfdev_job* job, const char* cube_path, const char* input);

/* mfdev_preview with an own LUT in place of the film's colour table (lut_path NULL or "": the
 * film's own, as mfdev_preview) */
MFDEV_API int32_t mfdev_preview_lut(mfdev_job* job, const char* raw_path, const char* film_key,
                                    double ev, int32_t long_edge, const char* lut_path,
                                    const char* lut_input);

/* ---- own profiles: a stock film as the base (films.json is never changed), optionally with an
 * own LUT, and these keys in the options of mfdev_develop, mfdev_develop_linear and
 * mfdev_preview_opts (absent: the base film exactly as it is):
 *   "grain_size"   x the base's grain size      0.25 .. 4
 *   "grain_amount" x the base's grain strength  0 .. 4
 *   "halation"     x the base's halation        0 .. 4
 *   "softness"     x the base's softness        0 .. 4
 *   "no_grain"     true: no grain at all
 *   "film_wb"      true: the base film's white balance (its "kelvin") in place of the camera's,
 *                  for other makes' RAWs (an M-Film CR2 was shot at it already)
 *   "kelvin"       the white balance in K, 2000 .. 12000, in place of the camera's
 *   "paper"        the print on another photographic paper than the film's table is made on: a key of
 *                  papers.json of the film's kind (below); absent, or that paper itself: no change
 *   "filter"       shot through a colour filter: a key of filters.json (mfdev_filters below). Absent, "" or "none",
 *                  and any film that is not black and white: no change
 * A value out of its range fails the call ("profile: KEY must be a number from LO to HI").
 * mfdev_develop_linear cannot change the white balance (the picture is read already): read it
 * with mfdev_linear_kelvin. It finds papers.json and filters.json in the option "data_dir", else mfdev_init's. A
 * filter needs the light the frame was shot in: pass mfdev_job_info of the read on as it came ("light", "to_light");
 * without them the light is taken for daylight, the frame for balanced to it. ---- */

/* the ranges above as JSON: {"grain_size": [0.25, 4], "grain_amount": [0, 4], ...} */
MFDEV_API const char* mfdev_profile_limits(void);

/* the preview (as mfdev_preview) with all its settings in one JSON object:
 *   {"film": "portra400", "ev": 0, "long_edge": 0, "lut": "", "lut_input": "", "lut_max_size": 256,
 *    "date": false, "when": "", "data_dir": null, + the profile keys above}
 * The JPEG is in mfdev_job_result, the print's pixels (h x w x 3 uint8) in mfdev_job_pixels. */
MFDEV_API int32_t mfdev_preview_opts(mfdev_job* job, const char* raw_path, const char* options_json);

/* the papers a film can be printed on (data_dir's papers.json, core/src/paper.h), for the apps' choice of
 * one: a finished picture on the film's own paper is shown on another by these tones, colour by colour.
 *   {"film": "hp5" (or "film_def": {...}), "lut": "", "lut_input": "", "lut_max_size": 256, "data_dir": null}
 * mfdev_job_info: {"kind": "bw" | "colour" | "" (a slide, no papers), "papers": {KEY: [R, G, B]}}, each of
 * R, G, B 256 numbers 0..255: the tone on that paper of the tone 0..255. The paper of the film's own
 * table is there too, unchanged. */
MFDEV_API int32_t mfdev_papers(mfdev_job* job, const char* options_json);

/* the colour filters a film can be shot through (data_dir's filters.json, core/src/filter.h), for the apps' choice:
 *   {"film": "hp5" (or "film_def": {...}), "data_dir": null}
 * mfdev_job_info: {"filters": [{"key": "25", "name": "red", "number": "25", "factor": 8}, ...]}: key is what the
 * option "filter" takes, name the English one of the EXIF, number the Wratten number ("" for wet collodion, which is
 * no filter), factor the maker's filter factor, to show (the exposure is not changed by it). The list is empty for
 * a film that takes no filter: colour, a slide, or one whose sensitivity to colours filters.json does not have. */
MFDEV_API int32_t mfdev_filters(mfdev_job* job, const char* options_json);

/* the frame read small as mfdev_preview_opts with these options reads it ("film", "long_edge",
 * "data_dir" and the profile keys: what its white balance is; "ev" and the LUT do not matter), kept
 * for its preview without developing it. The phone reads the frames beside the one on the easel
 * ahead. The cache keeps the last four frames. mfdev_job_info: {"read": true}, or false when it was
 * kept already. Cancelling (mfdev_job_cancel) stops it after the RAW is unpacked. A preview asked
 * for meanwhile waits for it and finds the frame kept. */
MFDEV_API int32_t mfdev_preview_prefetch(mfdev_job* job, const char* raw_path, const char* options_json);

/* memory for strings passed in from Dart (no package:ffi needed) */
MFDEV_API void* mfdev_alloc(int64_t size);
MFDEV_API void mfdev_free(void* p);

#ifdef __cplusplus
}
#endif

#endif
