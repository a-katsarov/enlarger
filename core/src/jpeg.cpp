// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#include "jpeg.h"

#include <csetjmp>
#include <cstdio>

extern "C" {
#include <jpeglib.h>
}

namespace mf {

namespace {
struct ErrMgr {
  jpeg_error_mgr pub;
  jmp_buf jb;
  char msg[JMSG_LENGTH_MAX];
};

void on_error(j_common_ptr c) {
  ErrMgr* e = (ErrMgr*)c->err;
  (*c->err->format_message)(c, e->msg);
  longjmp(e->jb, 1);
}
}  // namespace

std::vector<uint8_t> encode_jpeg(const RGB8& img, int quality, const std::vector<uint8_t>& exif,
                                 bool optimize, bool s444) {
  jpeg_compress_struct ci;
  ErrMgr err;
  ci.err = jpeg_std_error(&err.pub);
  err.pub.error_exit = on_error;
  unsigned char* buf = nullptr;
  unsigned long len = 0;
  if (setjmp(err.jb)) {
    jpeg_destroy_compress(&ci);
    if (buf) free(buf);
    throw std::runtime_error(std::string("jpeg: ") + err.msg);
  }
  jpeg_create_compress(&ci);
  jpeg_mem_dest(&ci, &buf, &len);
  ci.image_width = img.w;
  ci.image_height = img.h;
  ci.input_components = 3;
  ci.in_color_space = JCS_RGB;
  jpeg_set_defaults(&ci);
  jpeg_set_quality(&ci, quality, TRUE);
  if (s444)
    for (int i = 0; i < 3; i++) ci.comp_info[i].h_samp_factor = ci.comp_info[i].v_samp_factor = 1;
  ci.smoothing_factor = 0;
  ci.optimize_coding = optimize ? TRUE : FALSE;
  ci.restart_interval = 0;
  ci.restart_in_rows = 0;
  jpeg_start_compress(&ci, TRUE);
  if (!exif.empty()) {
    if (exif.size() > 65533) throw std::runtime_error("EXIF too large");
    jpeg_write_marker(&ci, JPEG_APP0 + 1, exif.data(), (unsigned)exif.size());
  }
  while (ci.next_scanline < ci.image_height) {
    JSAMPROW row = (JSAMPROW)img.row(ci.next_scanline);
    jpeg_write_scanlines(&ci, &row, 1);
  }
  jpeg_finish_compress(&ci);
  jpeg_destroy_compress(&ci);
  std::vector<uint8_t> out(buf, buf + len);
  free(buf);
  return out;
}

RGB8 decode_jpeg(const std::vector<uint8_t>& data) {
  jpeg_decompress_struct ci;
  ErrMgr err;
  ci.err = jpeg_std_error(&err.pub);
  err.pub.error_exit = on_error;
  if (setjmp(err.jb)) {
    jpeg_destroy_decompress(&ci);
    throw std::runtime_error(std::string("jpeg: ") + err.msg);
  }
  jpeg_create_decompress(&ci);
  jpeg_mem_src(&ci, data.data(), (unsigned long)data.size());
  jpeg_read_header(&ci, TRUE);
  ci.out_color_space = JCS_RGB;
  jpeg_start_decompress(&ci);
  RGB8 out(ci.output_width, ci.output_height);
  while (ci.output_scanline < ci.output_height) {
    JSAMPROW row = out.row(ci.output_scanline);
    jpeg_read_scanlines(&ci, &row, 1);
  }
  jpeg_finish_decompress(&ci);
  jpeg_destroy_decompress(&ci);
  return out;
}

void write_file_atomic(const std::string& path, const std::vector<uint8_t>& data) {
  std::string tmp = path;
  size_t dot = tmp.find_last_of('.'), slash = tmp.find_last_of('/');
  if (dot != std::string::npos && (slash == std::string::npos || dot > slash)) tmp.resize(dot);
  tmp += ".part";
  FILE* f = std::fopen(tmp.c_str(), "wb");
  if (!f) throw std::runtime_error("cannot write " + tmp);
  bool ok = std::fwrite(data.data(), 1, data.size(), f) == data.size();
  ok = (std::fclose(f) == 0) && ok;
  if (!ok || std::rename(tmp.c_str(), path.c_str()) != 0) {
    std::remove(tmp.c_str());
    throw std::runtime_error("cannot write " + path);
  }
}

}  // namespace mf
