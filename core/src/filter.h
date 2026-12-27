// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The colour filters for black-and-white film (data/filters.json, data/filters.bin; core/tools/filter_table.py
// makes them): the picture as the film gets it through a filter in front of the lens.
//
// A filter is one number a pixel: the film's exposure with the filter over its exposure without it, both of the
// same spectrum. The three channels are multiplied by it before the film, so the film stays what it is, and so
// does the paper after it. The number depends on the pixel's colour, on the light it was shot in, on the film's
// sensitivity to colours and on the filter, not on how bright the pixel is; the tables hold it (its log2) by
// chromaticity, each worked out from whole spectra: light x reflectance x filter x film. A grey keeps its tone:
// the exposure was judged without the filter and nothing is made up for.
//
// The colour is taken as it is in white light, so the picture must be balanced to the light of the scene: the
// camera's own white balance says what light that was. A picture read with a film's white balance goes back to the
// camera's by a matrix (LinearInfo::to_light), without reading the RAW again.
//
// Only a black-and-white film has filters. With none the step does not run: the print is, bit for bit, the one
// without this option.
#pragma once

#include <string>
#include <vector>

#include "common.h"
#include "films.h"
#include "raw.h"

namespace mf {

struct Filter {
  std::string key, name;   // the Wratten number, or "collodion"; the English name for the EXIF
  double factor = 1;       // the maker's filter factor, for the apps to show (nothing is worked out with it)
  // its Wratten number; empty for what is no filter but another plate (wet collodion)
  std::string number() const { return !key.empty() && key[0] >= '0' && key[0] <= '9' ? key : ""; }
};

// one filter on one film: the log2 of the ratio by chromaticity, in each of the file's lights
struct FilterTable {
  int n = 0;                                // nodes a side: n x n, the red share u by rows, the blue share v along them
  double u0 = 0, u1 = 1, v0 = 0, v1 = 1;    // the shares of the first and the last node
  double basis[3][3] = {};                  // linear sRGB -> the three numbers whose shares they are
  double dark = 0;                          // added to each of them: a colour that is almost black counts as grey
  std::vector<double> kelvin;               // of each light, rising
  std::vector<std::vector<float>> stops;    // n * n of each light
};

// true for a film that a filter can be put on: black and white, not a slide
bool takes_filter(const Film& film);

// the filters of data_dir/filters.json for this film, in its order; none for a film that takes none or whose
// sensitivity the file does not have. Throws when the file cannot be used.
std::vector<Filter> load_filters(const std::string& data_dir, const Film& film);

// the filter to develop through: false when there is none (key empty or "none", or a film that takes none: the files
// are not opened then). Throws when there is no such filter, or none for this film. about: which one it is.
bool filter_for(const std::string& data_dir, const std::string& key, const Film& film, FilterTable& out,
                Filter* about = nullptr);

// the table of one light: straight lines between the file's lights in reciprocal kelvin, the nearest beyond them
std::vector<float> filter_stops(const FilterTable& t, double kelvin);

// lin, exposed, through the filter. top: the level where the picture is cut. A channel that is cut there is known only
// to be that much at least: with a picture read in the camera's balance nothing is done about it (what is cut is white,
// and a white goes through as it is); with another one it is taken for what a white of the scene would have there.
// diff: two planes, red and blue less the brightness, to go by in place of the pixel's own colour: the colour without
// the sensor's noise (darkroom.cpp, colour_filter). lin itself is only multiplied
void through_filter(RGBf& lin, const FilterTable& t, const LinearInfo& info, double top, const Plane* diff = nullptr);

// what the EXIF description says of it: " through a red filter", " like wet collodion"
std::string filter_note(const Filter& f);

// for the apps' choice: {"filters": [{"key": "25", "name": "red", "number": "25", "factor": 8}, ...]}
std::string filters_json(const std::string& data_dir, const Film& film);

}  // namespace mf
