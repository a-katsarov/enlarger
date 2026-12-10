// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#include "json.h"

#include <cstdlib>
#include <stdexcept>

namespace mf {

namespace {

struct Parser {
  const std::string& s;
  size_t i = 0;
  explicit Parser(const std::string& t) : s(t) {}

  [[noreturn]] void fail(const char* what) {
    throw std::runtime_error(std::string("json: ") + what + " at " + std::to_string(i));
  }
  void ws() {
    while (i < s.size() && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r')) i++;
  }
  bool lit(const char* w) {
    size_t n = std::char_traits<char>::length(w);
    if (s.compare(i, n, w) == 0) {
      i += n;
      return true;
    }
    return false;
  }
  static void utf8(std::string& o, unsigned cp) {
    if (cp < 0x80) {
      o += (char)cp;
    } else if (cp < 0x800) {
      o += (char)(0xc0 | (cp >> 6));
      o += (char)(0x80 | (cp & 0x3f));
    } else if (cp < 0x10000) {
      o += (char)(0xe0 | (cp >> 12));
      o += (char)(0x80 | ((cp >> 6) & 0x3f));
      o += (char)(0x80 | (cp & 0x3f));
    } else {
      o += (char)(0xf0 | (cp >> 18));
      o += (char)(0x80 | ((cp >> 12) & 0x3f));
      o += (char)(0x80 | ((cp >> 6) & 0x3f));
      o += (char)(0x80 | (cp & 0x3f));
    }
  }
  unsigned hex4() {
    if (i + 4 > s.size()) fail("bad \\u");
    unsigned v = (unsigned)std::strtoul(s.substr(i, 4).c_str(), nullptr, 16);
    i += 4;
    return v;
  }
  std::string string() {
    if (s[i] != '"') fail("expected string");
    i++;
    std::string o;
    while (i < s.size() && s[i] != '"') {
      char c = s[i++];
      if (c != '\\') {
        o += c;
        continue;
      }
      if (i >= s.size()) fail("bad escape");
      char e = s[i++];
      switch (e) {
        case 'n': o += '\n'; break;
        case 't': o += '\t'; break;
        case 'r': o += '\r'; break;
        case 'b': o += '\b'; break;
        case 'f': o += '\f'; break;
        case 'u': {
          unsigned cp = hex4();
          if (cp >= 0xd800 && cp < 0xdc00 && s.compare(i, 2, "\\u") == 0) {
            i += 2;
            unsigned lo = hex4();
            cp = 0x10000 + ((cp - 0xd800) << 10) + (lo - 0xdc00);
          }
          utf8(o, cp);
          break;
        }
        default: o += e;
      }
    }
    if (i >= s.size()) fail("unterminated string");
    i++;
    return o;
  }
  Json value() {
    ws();
    if (i >= s.size()) fail("unexpected end");
    Json j;
    char c = s[i];
    if (c == '{') {
      j.type = Json::Object;
      i++;
      ws();
      if (s[i] == '}') { i++; return j; }
      for (;;) {
        ws();
        std::string k = string();
        ws();
        if (s[i] != ':') fail("expected :");
        i++;
        j.obj.emplace_back(k, value());
        ws();
        if (s[i] == ',') { i++; continue; }
        if (s[i] == '}') { i++; return j; }
        fail("expected , or }");
      }
    }
    if (c == '[') {
      j.type = Json::Array;
      i++;
      ws();
      if (s[i] == ']') { i++; return j; }
      for (;;) {
        j.arr.push_back(value());
        ws();
        if (s[i] == ',') { i++; continue; }
        if (s[i] == ']') { i++; return j; }
        fail("expected , or ]");
      }
    }
    if (c == '"') {
      j.type = Json::String;
      j.str = string();
      return j;
    }
    if (lit("true")) { j.type = Json::Bool; j.b = true; return j; }
    if (lit("false")) { j.type = Json::Bool; j.b = false; return j; }
    if (lit("null")) return j;
    char* end = nullptr;
    j.num = std::strtod(s.c_str() + i, &end);
    if (end == s.c_str() + i) fail("bad value");
    i = end - s.c_str();
    j.type = Json::Number;
    return j;
  }
};

const Json kNull;

}  // namespace

Json Json::parse(const std::string& text) {
  Parser p(text);
  Json j = p.value();
  return j;
}

bool Json::has(const std::string& k) const {
  for (auto& kv : obj)
    if (kv.first == k) return true;
  return false;
}

const Json& Json::operator[](const std::string& k) const {
  for (auto& kv : obj)
    if (kv.first == k) return kv.second;
  return kNull;
}

double Json::number(const std::string& k, double def) const {
  const Json& v = (*this)[k];
  if (v.type == Number) return v.num;
  if (v.type == Bool) return v.b ? 1 : 0;
  return def;
}

std::string Json::string(const std::string& k, const std::string& def) const {
  const Json& v = (*this)[k];
  return v.type == String ? v.str : def;
}

bool Json::boolean(const std::string& k, bool def) const {
  const Json& v = (*this)[k];
  if (v.type == Bool) return v.b;
  if (v.type == Number) return v.num != 0;
  return def;
}

std::string json_escape(const std::string& s) {
  std::string o;
  for (unsigned char c : s) {
    if (c == '"' || c == '\\') { o += '\\'; o += (char)c; }
    else if (c == '\n') o += "\\n";
    else if (c < 0x20) { char b[8]; snprintf(b, sizeof b, "\\u%04x", c); o += b; }
    else o += (char)c;
  }
  return o;
}

}  // namespace mf
