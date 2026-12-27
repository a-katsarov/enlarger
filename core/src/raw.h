// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
//
// Steps 1-4: the RAW read by LibRaw as darkroom.linear() reads it through rawpy.
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

#include "common.h"

namespace mf {

struct LinearInfo {
  double clip = 1.0;
  double wb[3] = {0, 0, 0};
  bool has_wb = false;
  double black = 0, white = 0;
  int orientation = 1;  // how the camera was held (EXIF 1, 3, 6 or 8); the picture is upright already
  // for the colour filters (filter.h): the light the camera's own white balance was for, K (0: not known), and the
  // matrix from this linear sRGB to the one balanced to that light. The matrix does nothing when the frame was read
  // with the camera's balance; with a film's (kelvin) it saves reading the RAW again
  double light = 0;
  double to_light[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}};
};

// "AHD", "DHT", "AAHD", "VNG", "PPG", "LINEAR" -> LibRaw user_qual (rawpy.DemosaicAlgorithm)
int demosaic_code(const std::string& name);

// The frame as scene-linear sRGB (1.0 = the white level, cut at the frame's clip), H x W x 3.
// progress(f) is called with 0..1 while LibRaw works; returning false cancels.
// kelvin > 0: the white balance of a film made for light of that colour temperature (film_wb_mul)
// in place of the camera's; 0: the camera's (an M-Film CR2 was shot at its film's already).
// half: read at half the size (LibRaw's half_size: each 2 x 2 block of the sensor one pixel, no
// demosaicing), for the exposure preview, which is shrunk to a quarter of the width anyway; a
// sensor without a colour filter pattern is read whole. demosaic is not used then.
RGBf linear(const std::string& path, int demosaic, LinearInfo& info,
            const std::function<bool(double)>& progress = {}, double kelvin = 0, bool half = false);

// The LibRaw reads that may run at once (linear, raw_thumbnail, raw_meta), each on a thread of
// its own that lives as long as the process (raw.cpp RawThread). 1 at first: the phone reads one
// RAW at a time; the desktop's preview reads a roll's frames on several. Only ever grows.
void set_raw_threads(int n);

// f on a LibRaw thread (at once if this is one), waited for; its exception rethrown here. Work that
// checks a cache and then reads runs whole there, so a second caller for the same frame waits for the
// first and finds it kept (the phone's preview behind its prefetch).
void run_on_raw_thread(const std::function<void()>& f);

// The part of LibRaw's picture (IW x IH, after dcraw_make_mem_image) that is the frame, as rawpy
// gives it: the camera's own crop (raw_inset_crops: cleft, ctop, cw x ch, in the sensor's pixels,
// counted from the raw's corner, so less the margins), or, for a frame LibRaw has turned (flip),
// the camera's size in the middle. shrink 1: the picture is at half size (each pixel a 2 x 2
// block of the sensor's), so the crop is halved too. No crop (cw or ch 0) or one that does not
// fit: the whole picture.
struct FrameCrop {
  int x0 = 0, y0 = 0, w = 0, h = 0;
};
FrameCrop frame_crop(int IW, int IH, int cleft, int ctop, int cw, int ch, int left_margin, int top_margin,
                     int flip, int shrink);

// ---- a film's white balance on any camera

// CIE 1931 XYZ (Y = 1) of a Planckian radiator at kelvin: Planck's law (c2 = 1.4388e-2 m K) over
// 360..830 nm with the CIE 1931 2-degree colour matching functions as fitted by Wyman, Sloan and
// Shirley, "Simple Analytic Approximations to the CIE XYZ Color Matching Functions", JCGT 2(2), 2013.
void planck_xyz(double kelvin, double xyz[3]);

// CIE 1931 XYZ (Y = 1) of the white a film made for light of kelvin is balanced for: from 4000 K
// up, CIE daylight of that colour temperature (CIE 15:2004, the daylight locus; the temperature
// taken as nominal, x 1.4388 / 1.4380, so 5500 K is D55 and 6500 K D65); below, a Planckian
// radiator (planck_xyz: tungsten light, as CIE illuminant A).
void film_white_xyz(double kelvin, double xyz[3]);

// The multipliers (green 1) that make white of this XYZ neutral, for a camera whose raw response to
// linear sRGB is diag(1 / pre_mul) * inverse(rgb_cam): LibRaw's own rendering matrix (rgb_cam, the
// camera -> sRGB matrix from the camera's colour matrix) and its daylight multipliers (pre_mul),
// so that light of the film's colour comes out grey, as the DNG specification turns a white
// point's XYZ into camera neutral coordinates. false if there is no usable matrix.
bool film_wb_mul(const float rgb_cam[3][4], const float pre_mul[4], const double xyz[3], double mul[3]);

// film_wb_mul() the other way round: the correlated colour temperature (K) of the light that these multipliers make
// grey, by McCamy, "Correlated color temperature as an explicit function of chromaticity coordinates", Color
// Research and Application 17(2), 1992. 0 when it cannot be told.
double wb_kelvin(const float rgb_cam[3][4], const float pre_mul[4], const double mul[3]);

// The matrix that turns linear sRGB developed with the multipliers used into the one the multipliers wanted would have
// given (up to a scale, and but for what was cut at 0 or at white): out of the camera's matrix, the other
// multipliers, and in again. false if there is no usable matrix; m is not touched then.
bool wb_matrix(const float rgb_cam[3][4], const double used[3], const double wanted[3], double m[3][3]);

// ---- what LibRaw reads of any make's RAW, for the RAWs that are not a CR2 (exif.cpp falls back
// on these when the file's own TIFF tags do not have it)

// the biggest JPEG the camera put in the RAW, and the frame's orientation (EXIF 1, 3, 6 or 8);
// empty if there is none
std::vector<uint8_t> raw_thumbnail(const std::string& path, int* orientation = nullptr);

struct RawMeta {
  bool ok = false;
  std::string make, model, lens;
  long long timestamp = 0;           // the capture time (seconds, local time as the camera kept it)
  double iso = 0, shutter = 0, aperture = 0, focal = 0;
  // the frame as linear() reads it whole (the camera's crop, an upright frame upright): the print's size before
  // the border and the half size; 0 when it cannot be told from the tags
  int frame_w = 0, frame_h = 0;
};
// The RAW's tags (LibRaw opens it without unpacking): the ones of a RAW linear() has just read are kept, so a
// frame read for its preview is not opened again.
RawMeta raw_meta(const std::string& path);

}  // namespace mf
