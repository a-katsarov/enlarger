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
 *    "seed": null, "frame_name": "", "data_dir": null, "film_def": null}
 * film_def: a films.json entry to develop as in place of the "film" key's (e.g. other values)
 * returns 0 on success, -1 on failure (mfdev_job_error), -2 if cancelled */
MFDEV_API int32_t mfdev_develop(mfdev_job* job, const char* raw_path, const char* out_path,
                                const char* options_json);

/* gui_api.preview: the frame read small (LINEAR demosaic) and developed as film_key; the RAW
 * read small is cached, so another exposure of the same frame is quick. long_edge <= 0 gives
 * gui_api's PREVIEW_W (1296 wide). The JPEG is in mfdev_job_result. */
MFDEV_API int32_t mfdev_preview(mfdev_job* job, const char* raw_path, const char* film_key,
                                double ev, int32_t long_edge);

/* gui_api.embedded_jpeg: the camera's JPEG inside the RAW, in mfdev_job_result (size 0 if
 * there is none). Returns the orientation tag (1 = upright) or -1 on failure. */
MFDEV_API int32_t mfdev_embedded_jpeg(mfdev_job* job, const char* raw_path);

/* ---- the darkroom in pieces: the desktop app (Python through ctypes, core/python/) and
 * tools/filmcheck.py, which develop a frame read once as many films and try other settings ---- */

/* darkroom.linear: the RAW as scene-linear sRGB, h x w x 3 float32, kept in the job
 * (mfdev_job_pixels); what was found ({"clip", "wb", "has_wb", "black", "white"}) in
 * mfdev_job_info. demosaic: "AHD", "DHT", "AAHD", "VNG", "PPG" or "LINEAR". */
MFDEV_API int32_t mfdev_linear(mfdev_job* job, const char* raw_path, const char* demosaic);

/* darkroom.develop(frame_path, Film.of(film), load_table(table_path), linear_image=(lin, info)):
 * lin is h x w x 3 float32 and is not changed; info_json as mfdev_job_info gave it; film_json one
 * entry of films.json. frame_path names the frame: its grain comes from it, unless options give
 * a "seed" (or "frame_name", the RAW's own name when frame_path is a copy). options: JSON object
 *   {"ev": 0, "seed": null, "frame_name": "", "dust": false, "border": false, "when": "",
 *    "knobs": {"GRAIN_SHARED": 0.97, "GRAIN_SCALES": [[0.25, 0.9], [0.45, 0.35]],
 *              "GRAIN_RGB": [1, 1, 1.3], "CHROMA_SIGMA": 6, "SENSOR_QUIET": 2}}
 * (any knob left out keeps the darkroom's value). The print, h x w x 3 uint8, is in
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
/* darkroom.scanner_ev on a print-sized linear picture (h x w x 3 float32) as this film */
MFDEV_API double mfdev_scanner_ev(const float* small, int32_t w, int32_t h, const char* film_json);
/* darkroom._gauss_here on one h x w float32 plane, into out */
MFDEV_API int32_t mfdev_gauss_here(const float* in, int32_t w, int32_t h, double sigma, float* out);
/* film_extras.edge_for: the edge effect of a process */
MFDEV_API double mfdev_edge_for(const char* process, int32_t mono);

/* memory for strings passed in from Dart (no package:ffi needed) */
MFDEV_API void* mfdev_alloc(int64_t size);
MFDEV_API void mfdev_free(void* p);

#ifdef __cplusplus
}
#endif

#endif
