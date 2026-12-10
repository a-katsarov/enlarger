// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#include "exif.h"

#include <sys/stat.h>

#include <cstdio>
#include <cstring>
#include <ctime>
#include <memory>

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
    f = std::fopen(p.c_str(), "rb");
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

RawTags read_raw_tags(const std::string& path) {
  RawTags t;
  File f(path);
  uint8_t h[8];
  if (!f.read(0, h, 8)) return t;
  if (h[0] == 'I' && h[1] == 'I') t.little = true;
  else if (h[0] == 'M' && h[1] == 'M') t.little = false;
  else return t;
  if (get16(h + 2, t.little) != 42) return t;
  if (!read_dir(f, get32(h + 4, t.little), t.little, t.ifd0)) return t;
  t.ok = true;
  uint32_t off;
  if (t.ifd0.first_uint(0x8769, off, t.little)) read_dir(f, off, t.little, t.exif);
  if (t.ifd0.first_uint(0x8825, off, t.little)) read_dir(f, off, t.little, t.gps);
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

std::vector<uint8_t> embedded_jpeg(const std::string& path, int* orientation) {
  RawTags t = read_raw_tags(path);
  std::vector<uint8_t> out;
  if (!t.ok) return out;
  uint32_t off = 0, n = 0, o = 1;
  if (orientation) *orientation = t.ifd0.first_uint(0x0112, o, t.little) ? (int)o : 1;
  if (!t.ifd0.first_uint(0x0111, off, t.little) || !t.ifd0.first_uint(0x0117, n, t.little)) return out;
  if (!off || !n) return out;
  File f(path);
  out.resize(n);
  if (!f.read(off, out.data(), n) || out.size() < 2 || out[0] != 0xff || out[1] != 0xd8) out.clear();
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
  struct stat st;
  if (stat(path.c_str(), &st) != 0) return "";
  time_t tt = st.st_mtime;
  struct tm tmv;
  localtime_r(&tt, &tmv);
  char buf[32];
  std::strftime(buf, sizeof buf, "%Y-%m-%d %H:%M:%S", &tmv);
  return buf;
}

}  // namespace mf
