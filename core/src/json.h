// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A minimal JSON reader (objects, arrays, strings, numbers, true/false/null), enough for
// films.json and the option objects the app passes in.
#pragma once

#include <map>
#include <memory>
#include <string>
#include <vector>

namespace mf {

struct Json {
  enum Type { Null, Bool, Number, String, Array, Object } type = Null;
  bool b = false;
  double num = 0;
  std::string str;
  std::vector<Json> arr;
  std::vector<std::pair<std::string, Json>> obj;  // in file order

  static Json parse(const std::string& text);  // throws std::runtime_error

  bool has(const std::string& k) const;
  const Json& operator[](const std::string& k) const;  // Null if missing
  double number(const std::string& k, double def) const;
  std::string string(const std::string& k, const std::string& def) const;
  bool boolean(const std::string& k, bool def) const;
  bool is_null() const { return type == Null; }
};

std::string json_escape(const std::string& s);

}  // namespace mf
