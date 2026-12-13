// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#include "exif.h"


#include <cstdio>
#include <cstring>
#include <cmath>
#include <ctime>
#include <memory>

#include "fileio.h"
#include "raw.h"

namespace mf {

static int type_size(uint16_t t) {
  switch (t) {
    case 1: case 2: case 6: case 7: return 1;
    case 3: case 8: return 2;
    case 4: case 9: case 11: case 13: return 4;
    case 5: case 10: case 12: return 8;
    default: return 0;
  }
}

namespace {
struct File {
  FILE* f = nullptr;
  long size = 0;
  explicit File(const std::string& p) {
    f = open_file(p, "rb");
    if (f) {
      std::fseek(f, 0, SEEK_END);
      size = std::ftell(f);
    }
  }
  ~File() { if (f) std::fclose(f); }
  bool read(long off, void* buf, size_t n) {
    if (!f || off < 0 || off + (long)n > size) return false;
    std::fseek(f, off, SEEK_SET);
    return std::fread(buf, 1, n, f) == n;
  }
};

uint16_t get16(const uint8_t* p, bool le) { return le ? p[0] | p[1] << 8 : p[1] | p[0] << 8; }
uint32_t get32(const uint8_t* p, bool le) {
  return le ? (uint32_t)p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24
            : (uint32_t)p[3] | p[2] << 8 | p[1] << 16 | (uint32_t)p[0] << 24;
}

bool read_dir(File& f, uint32_t off, bool le, TiffDir& d) {
  uint8_t b2[2];
  if (!f.read(off, b2, 2)) return false;
  int n = get16(b2, le);
  if (n <= 0 || n > 1000) return false;
  std::vector<uint8_t> ents((size_t)n * 12);
  if (!f.read(off + 2, ents.data(), ents.size())) return false;
  for (int i = 0; i < n; i++) {
    const uint8_t* p = &ents[(size_t)i * 12];
    TiffEntry e;
    uint16_t tag = get16(p, le);
    e.type = get16(p + 2, le);
    e.count = get32(p + 4, le);
    int ts = type_size(e.type);
    if (!ts || e.count > (1u << 24)) continue;
    size_t len = (size_t)ts * e.count;
    e.data.resize(len);
    if (len <= 4) std::memcpy(e.data.data(), p + 8, len);
    else if (!f.read(get32(p + 8, le), e.data.data(), len)) continue;
    d.e[tag] = std::move(e);
  }
  return true;
}
}  // namespace

std::string TiffDir::ascii(uint16_t t) const {
  auto it = e.find(t);
  if (it == e.end()) return "";
  std::string s(it->second.data.begin(), it->second.data.end());
  size_t z = s.find('\0');
  if (z != std::string::npos) s.resize(z);
  return s;
}

bool TiffDir::first_uint(uint16_t t, uint32_t& v, bool le) const {
  auto it = e.find(t);
  if (it == e.end() || it->second.data.empty()) return false;
  const TiffEntry& x = it->second;
  if (x.type == 3) v = get16(x.data.data(), le);
  else if (x.type == 4 || x.type == 13) v = get32(x.data.data(), le);
  else if (x.type == 1) v = x.data[0];
  else return false;
  return true;
}

namespace {
TiffEntry ascii_tag(const std::string& s);
TiffEntry short_tag(uint16_t v, bool le);
TiffEntry rational_tag(uint32_t num, uint32_t den, bool le);

// a rational close to v: 1/n for short times, else tenths
TiffEntry rational_of(double v, bool time, bool le) {
  if (time && v > 0 && v < 1) {
    double n = std::round(1.0 / v);
    if (std::fabs(1.0 / n - v) <= 0.02 * v) return rational_tag(1, (uint32_t)n, le);
  }
  return rational_tag((uint32_t)std::lround(v * 10), 10, le);
}

// The tags LibRaw reads, for a RAW that is not a TIFF (CR3, RAF, ...): Make, Model, the capture
// time, exposure time, f-number, ISO, focal length and lens, as make_exif copies them on; written
// in the byte order le (a TIFF's own, when they fill in what it lacks).
RawTags tags_from_libraw(const std::string& path, bool le = true) {
  RawTags t;
  RawMeta m = raw_meta(path);
  if (!m.ok) return t;
  t.ok = true;
  t.little = le;
  if (!m.make.empty()) t.ifd0.e[0x010F] = ascii_tag(m.make);
  if (!m.model.empty()) t.ifd0.e[0x0110] = ascii_tag(m.model);
  if (m.timestamp > 0) {
    time_t tt = (time_t)m.timestamp;
    struct tm tmv;
    localtime_r(&tt, &tmv);
    char b[32];
    std::strftime(b, sizeof b, "%Y:%m:%d %H:%M:%S", &tmv);
    t.ifd0.e[0x0132] = ascii_tag(b);
    t.exif.e[0x9003] = ascii_tag(b);
  }
  if (m.shutter > 0) t.exif.e[0x829A] = rational_of(m.shutter, true, le);
  if (m.aperture > 0) t.exif.e[0x829D] = rational_of(m.aperture, false, le);
  if (m.iso > 0 && m.iso < 65536) t.exif.e[0x8827] = short_tag((uint16_t)std::lround(m.iso), le);
  if (m.focal > 0) t.exif.e[0x920A] = rational_of(m.focal, false, le);
  if (!m.lens.empty()) t.exif.e[0xA434] = ascii_tag(m.lens);
  return t;
}
}  // namespace

RawTags read_raw_tags(const std::string& path) {
  RawTags t;
  File f(path);
  uint8_t h[8];
  if (!f.read(0, h, 8)) return tags_from_libraw(path);
  if (h[0] == 'I' && h[1] == 'I') t.little = true;
  else if (h[0] == 'M' && h[1] == 'M') t.little = false;
  else return tags_from_libraw(path);
  // 42: TIFF (CR2, NEF, ARW, PEF, DNG, ...); Olympus ORF has "RO" or "RS", Panasonic RW2 (and
  // Leica RWL) 0x55 in its place, with TIFF directories after it
  uint16_t magic = get16(h + 2, t.little);
  if (magic != 42 && magic != 0x4F52 && magic != 0x5352 && magic != 0x55) return tags_from_libraw(path);
  if (!read_dir(f, get32(h + 4, t.little), t.little, t.ifd0)) return t;
  t.ok = true;
  uint32_t off;
  if (t.ifd0.first_uint(0x8769, off, t.little)) read_dir(f, off, t.little, t.exif);
  if (t.ifd0.first_uint(0x8825, off, t.little)) read_dir(f, off, t.little, t.gps);
  // some makes keep the capture time and exposure elsewhere (Panasonic RW2 in a JPEG of its
  // own, some DNGs nowhere in IFD0): what LibRaw read, for the tags missing here (a CR2 has them)
  if (capture_time(t).empty()) {
    RawTags l = tags_from_libraw(path, t.little);
    for (auto& kv : l.ifd0.e)
      if (!t.ifd0.has(kv.first)) t.ifd0.e[kv.first] = kv.second;
    for (auto& kv : l.exif.e)
      if (!t.exif.has(kv.first)) t.exif.e[kv.first] = kv.second;
  }
  return t;
}

// ------------------------------------------------------------------ writing

namespace {
struct Writer {
  bool le;
  std::vector<uint8_t> b;
  void put16(uint32_t at, uint16_t v) {
    if (le) { b[at] = v & 0xff; b[at + 1] = v >> 8; }
    else { b[at] = v >> 8; b[at + 1] = v & 0xff; }
  }
  void put32(uint32_t at, uint32_t v) {
    for (int i = 0; i < 4; i++) b[at + (le ? i : 3 - i)] = (v >> (8 * i)) & 0xff;
  }
};

TiffEntry ascii_entry(const std::string& s) {
  TiffEntry e;
  e.type = 2;
  e.data.assign(s.begin(), s.end());
  e.data.push_back(0);
  e.count = (uint32_t)e.data.size();
  return e;
}

TiffEntry ascii_tag(const std::string& s) { return ascii_entry(s); }

TiffEntry uint_entry(uint16_t type, uint32_t v, bool le);

TiffEntry short_tag(uint16_t v, bool le) { return uint_entry(3, v, le); }

TiffEntry rational_tag(uint32_t num, uint32_t den, bool le) {
  TiffEntry e;
  e.type = 5;
  e.count = 1;
  for (uint32_t v : {num, den})
    for (int i = 0; i < 4; i++) e.data.push_back((uint8_t)((v >> (8 * (le ? i : 3 - i))) & 0xff));
  return e;
}

TiffEntry uint_entry(uint16_t type, uint32_t v, bool le) {
  TiffEntry e;
  e.type = type;
  e.count = 1;
  int n = type == 3 ? 2 : 4;
  e.data.resize(n);
  for (int i = 0; i < n; i++) e.data[le ? i : n - 1 - i] = (v >> (8 * i)) & 0xff;
  return e;
}

// writes the directory at the end of w.b (offsets relative to base); pointers holds
// tag -> where its LONG value sits, to be patched by the caller
uint32_t write_dir(Writer& w, uint32_t base, const std::map<uint16_t, TiffEntry>& d,
                   std::map<uint16_t, uint32_t>* pointers) {
  uint32_t at = (uint32_t)w.b.size();
  size_t n = d.size();
  w.b.resize(at + 2 + n * 12 + 4, 0);
  w.put16(at, (uint16_t)n);
  uint32_t i = 0;
  for (auto& kv : d) {
    uint32_t p = at + 2 + i * 12;
    w.put16(p, kv.first);
    w.put16(p + 2, kv.second.type);
    w.put32(p + 4, kv.second.count);
    if (kv.second.data.size() <= 4) {
      std::memcpy(&w.b[p + 8], kv.second.data.data(), kv.second.data.size());
      if (pointers) (*pointers)[kv.first] = p + 8;
    } else {
      uint32_t off = (uint32_t)w.b.size();
      if (off & 1) { w.b.push_back(0); off++; }
      w.b.insert(w.b.end(), kv.second.data.begin(), kv.second.data.end());
      w.put32(p + 8, off - base);
    }
    i++;
  }
  return at - base;
}
}  // namespace

std::vector<uint8_t> make_exif(const RawTags& src, const std::string& description,
                               const std::string& software, const std::string& when_fallback,
                               int width, int height) {
  const bool le = src.ok ? src.little : true;
  std::map<uint16_t, TiffEntry> ifd0, exif, gps;
  for (uint16_t t : {0x010F, 0x0110, 0x013B, 0x8298, 0x0131})  // Make, Model, Artist, Copyright
    if (src.ifd0.has(t)) ifd0[t] = src.ifd0.e.at(t);
  ifd0[0x010E] = ascii_entry(description);                       // ImageDescription
  ifd0[0x0131] = ascii_entry(software);                          // Software
  ifd0[0x0112] = uint_entry(3, 1, le);                           // Orientation: upright
  std::string dt = src.ifd0.ascii(0x0132);
  if (dt.empty()) dt = src.exif.ascii(0x9003);  // RW2, RWL and some DNGs have only DateTimeOriginal
  if (dt.empty()) {
    dt = when_fallback;
    for (auto& c : dt)
      if (c == '-') c = ':';
  }
  ifd0[0x0132] = ascii_entry(dt);                                // DateTime
  for (auto& kv : src.exif.e) {
    uint16_t t = kv.first;
    if (t == 0x927C || t == 0x9286 || t == 0xA005 || t == 0xA002 || t == 0xA003) continue;
    exif[t] = kv.second;
  }
  exif[0xA002] = uint_entry(4, (uint32_t)width, le);
  exif[0xA003] = uint_entry(4, (uint32_t)height, le);
  for (auto& kv : src.gps.e) gps[kv.first] = kv.second;
  ifd0[0x8769] = uint_entry(4, 0, le);
  if (!gps.empty()) ifd0[0x8825] = uint_entry(4, 0, le);

  Writer w{le, {}};
  const char hdr[6] = {'E', 'x', 'i', 'f', 0, 0};
  w.b.insert(w.b.end(), hdr, hdr + 6);
  const uint32_t base = 6;
  w.b.resize(base + 8);
  w.b[base] = w.b[base + 1] = le ? 'I' : 'M';
  w.put16(base + 2, 42);
  w.put32(base + 4, 8);
  std::map<uint16_t, uint32_t> ptr;
  write_dir(w, base, ifd0, &ptr);
  if (w.b.size() & 1) w.b.push_back(0);
  uint32_t exif_off = write_dir(w, base, exif, nullptr);
  w.put32(ptr[0x8769], exif_off);
  if (!gps.empty()) {
    if (w.b.size() & 1) w.b.push_back(0);
    uint32_t gps_off = write_dir(w, base, gps, nullptr);
    w.put32(ptr[0x8825], gps_off);
  }
  return w.b;
}

static std::vector<uint8_t> ifd0_jpeg(const std::string& path, int* orientation);

std::vector<uint8_t> embedded_jpeg(const std::string& path, int* orientation) {
  std::vector<uint8_t> out = ifd0_jpeg(path, orientation);
  // other makes keep it elsewhere (NEF and DNG in a sub-IFD, ORF and RW2 in their maker
  // data, CR3 in a box): as LibRaw finds it
  if (out.empty()) out = raw_thumbnail(path, orientation);
  return out;
}

bool viewable_jpeg(const uint8_t* p, size_t n) {
  if (n < 4 || p[0] != 0xff || p[1] != 0xd8) return false;
  size_t i = 2;
  while (i + 4 <= n) {
    if (p[i] != 0xff) return false;
    uint8_t m = p[i + 1];
    if (m == 0xff) {
      i++;
      continue;
    }
    if (m == 0xc0 || m == 0xc1 || m == 0xc2) return true;
    if ((m >= 0xc3 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc) || m == 0xda || m == 0xd9) return false;
    i += 2 + ((size_t)p[i + 2] << 8 | p[i + 3]);
  }
  return false;
}

// the big JPEG Canon keeps in IFD0 of a CR2 (a DNG may keep the frame itself there, as a lossless
// JPEG: not that)
static std::vector<uint8_t> ifd0_jpeg(const std::string& path, int* orientation) {
  RawTags t = read_raw_tags(path);
  std::vector<uint8_t> out;
  if (!t.ok) return out;
  uint32_t off = 0, n = 0, o = 1;
  if (orientation) *orientation = t.ifd0.first_uint(0x0112, o, t.little) ? (int)o : 1;
  if (!t.ifd0.first_uint(0x0111, off, t.little) || !t.ifd0.first_uint(0x0117, n, t.little)) return out;
  if (!off || !n) return out;
  File f(path);
  out.resize(n);
  if (!f.read(off, out.data(), n) || !viewable_jpeg(out.data(), out.size())) out.clear();
  return out;
}

std::string capture_time(const RawTags& t) {
  std::string s = t.exif.ascii(0x9003);
  if (s.size() < 10) s = t.ifd0.ascii(0x0132);
  if (s.size() < 10) return "";
  if (s[4] == ':') s[4] = '-';
  if (s[7] == ':') s[7] = '-';
  return s;
}

std::string file_mtime_local(const std::string& path) {
  FileInfo st = file_info(path);
  if (!st.ok) return "";
  time_t tt = (time_t)st.mtime;
  struct tm tmv;
  localtime_r(&tt, &tmv);
  char buf[32];
  std::strftime(buf, sizeof buf, "%Y-%m-%d %H:%M:%S", &tmv);
  return buf;
}

}  // namespace mf
