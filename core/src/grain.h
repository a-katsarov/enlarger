// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The grain of a film's layers (data/grain.json), for a film whose films.json entry has "grain_table"; it
// takes the place of the film's other grain (grain_fp, the parametric grain), which stays for all others.
//
// The grain is the negative's: each layer has its own, as strong as the density that layer has at this pixel.
// So every pixel of the finished, ungrained print goes back to the negative that prints as it (the film's
// "print"), and that density to its layers (the kind's "mix"); each layer's density moves by its own noise,
// as its table says (a standard deviation and a skewness at that density); and the negative with the grain
// goes through the paper again. What that moved is the grain on the print, kept free of any mean (the
// curve of the paper would lighten the shadows a little) and, in the dark, as strong as a scan shows it: a scan
// stretches every channel by that channel's own level, so each colour's grain is stronger by its OWN level.
//
// A black-and-white silver film has one layer: the same grain in the three colours, by the brightness of the pixel.
// How a scan shows the grain (the file's "scan") is one set of numbers for every kind of film.
//
// An own LUT in place of the film's table may show less colour than the film does, or none. The grain's colour goes
// with the picture's: its brightness stays, and of its colour is left the share that the LUT leaves of the table's.
// So a black-and-white LUT, toned or not, has one grain in the three colours, as strong as the grey of the film's.
//
// The size is the film's, in micrometres, whatever the picture's size. The noise of a layer is one gaussian
// number a pixel through a small filter whose spectrum is the grain's as pixels of this size see it: the
// neighbours' likeness from the film's table and the scan's spread. A pixel larger than those the strength
// was set at averages more grains, so its grain is weaker and more gaussian by just that much; both are
// worked out from the filter, so one table serves every size, a preview's and a whole RAW's.
//
// Every number depends only on the seed and the pixel's place in the frame: a crop of the frame, any number of
// threads, one row at a time or all of them give the same grain. No picture-sized memory is taken.
#pragma once

#include <array>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

#include "films.h"

namespace mf {

// a film of data/grain.json with the constants of its kind and of the scan, as they stand in the file
struct GrainTable {
  int n = 0;                              // layers and colours of the negative: 3, or 1 (black and white)
  double strength = 1, own[3] = {1, 1, 1}, mix[3][3] = {}, reader = 0, spread_um = 0, px_per_mm = 0;
  std::vector<std::array<double, 2>> tone;
  double base[3] = {0, 0, 0};
  double colour = 1;                      // the grain's colour that an own LUT leaves: 1 the film's, 0 none
  std::vector<std::array<double, 4>> print;   // level, density of each colour
  struct Layer {
    double neighbour = 0;
    std::vector<std::array<double, 3>> tones;   // density, standard deviation, skewness
  } layer[3];
};

// the table of this film: false when it has none, or no grain (the file is not opened then); throws when the one it
// names is missing or cannot be used. lut: the own LUT it is developed with, if not its own table (none: null)
bool grain_table_for(const std::string& data_dir, const Film& film, GrainTable& out, const Table* lut = nullptr);

class LayerGrain {
 public:
  // px_per_mm: the picture's pixels a millimetre of film; size, amount: an own profile's
  LayerGrain(const GrainTable& t, double px_per_mm, double size, double amount, uint64_t seed);

  // One stretch of rows, from left to right of the picture and one after another; each thread has its own.
  class Rows {
   public:
    // x0: the picture's first column in its frame; w: its width
    Rows(const LayerGrain& g, int x0, int w);
    // the grain of the frame's row y onto its ungrained print, w x 3 levels (not rounded)
    void add(int y, float* rgb);

   private:
    void noise(int y);                    // the frame's row y, filtered across, into its place of the ring
    template <int N> void onto(const float* const* z, float* rgb) const;
    const LayerGrain& g_;
    int x0_, w_, next_ = 0;
    bool begun_ = false;
    std::vector<float> ring_[3], raw_[3], z_[3];
  };

 private:
  struct Read {                           // a curve sampled at even steps, straight lines between, flat beyond
    float from = 0, per = 1;
    std::vector<float> v;
    float at(float x) const {
      const float t = (x - from) * per, last = (float)(v.size() - 1);
      if (!(t > 0)) return v.front();
      if (t >= last) return v.back();
      const int i = (int)t;
      return v[i] + (t - i) * (v[i + 1] - v[i]);
    }
  };
  struct Tone { float sd, skew; };        // of a layer at a density: its grain is sd (z + skew (z^2 - 1))
  int n_;
  float colour_;
  uint64_t seed_;
  int r_ = 0;                             // the filter's reach, pixels
  std::vector<float> k_[3];               // each layer's filter, from the middle out
  float base_[3], mix_[3][3], unmix_[3][3], see_[3][3];   // see: the grain of each layer (columns) in each colour
  float lo_[3], per_[3], hi_[3];          // the densities of each layer's tones
  std::vector<Tone> tone_[3];
  Read density_[3], level_[3], dark_;     // level -> density of the negative and back; the strength by a colour's level
  Read lift_[3];                          // the mean the grain moves, over the grain's variance, by level
};

}  // namespace mf
