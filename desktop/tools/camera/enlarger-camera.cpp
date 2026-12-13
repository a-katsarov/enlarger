// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// enlarger-camera.exe (Windows): Enlarger's camera helper. Windows shows a camera on a USB cable as a portable
// device (WPD), never as a drive; this reads it through the WPD API and answers in JSON lines (README.md here):
//
//     enlarger-camera list                      {"cameras": [{"id", "name", "type"}]}
//     enlarger-camera files --id ID             {"files": [{"path", "size", "mtime"}]}  (each storage's DCIM)
//     enlarger-camera get --id ID --dest DIR    paths on stdin (UTF-8); {"saved", "file"} or {"failed", "text"};
//                                               {"done": true}
//
// Only reads: the device is opened with WPD_CLIENT_DESIRED_ACCESS = GENERIC_READ, and only resources are read.
// Built by build_win.cmd (MSVC, Windows SDK), shipped in the package's resources/camera/.
// UNTESTED: written on Linux; see README.md for what to check on Windows.

// the whole windows.h (not WIN32_LEAN_AND_MEAN): PortableDevice.h needs PROPERTYKEY from ole2.h's wtypes.h
#include <windows.h>
#include <PortableDeviceApi.h>
#include <PortableDevice.h>
#include <propvarutil.h>
#include <wrl/client.h>

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <map>
#include <string>
#include <vector>

#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "oleaut32.lib")
#pragma comment(lib, "propsys.lib")
#pragma comment(lib, "PortableDeviceGUIDs.lib")

using Microsoft::WRL::ComPtr;

static std::string utf8(const std::wstring& w) {
  if (w.empty()) return {};
  int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
  std::string s(n, '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), s.data(), n, nullptr, nullptr);
  return s;
}

static std::wstring wide(const std::string& s) {
  if (s.empty()) return {};
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
  std::wstring w(n, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), n);
  return w;
}

static std::string js(const std::wstring& w) {
  std::string s = utf8(w), o = "\"";
  for (unsigned char c : s) {
    if (c == '"' || c == '\\') { o += '\\'; o += (char)c; }
    else if (c < 0x20) { char b[8]; snprintf(b, sizeof b, "\\u%04x", c); o += b; }
    else o += (char)c;
  }
  return o + "\"";
}

static void line(const std::string& s) {
  fwrite(s.data(), 1, s.size(), stdout);
  fputc('\n', stdout);
  fflush(stdout);
}

[[noreturn]] static void fail(const char* code, const std::wstring& text) {
  line(std::string("{\"error\": \"") + code + "\", \"text\": " + js(text) + "}");
  CoUninitialize();
  exit(1);
}

static std::wstring hrtext(HRESULT hr) {
  wchar_t b[32];
  swprintf(b, 32, L"0x%08lx", (unsigned long)hr);
  return b;
}

// ---- the devices

struct Device { std::wstring id, name; };

static std::vector<Device> devices(ComPtr<IPortableDeviceManager>& mgr) {
  std::vector<Device> out;
  DWORD n = 0;
  mgr->RefreshDeviceList();
  if (FAILED(mgr->GetDevices(nullptr, &n)) || n == 0) return out;
  std::vector<PWSTR> ids(n);
  if (FAILED(mgr->GetDevices(ids.data(), &n))) return out;
  for (DWORD i = 0; i < n; i++) {
    DWORD len = 0;
    std::wstring name;
    if (SUCCEEDED(mgr->GetDeviceFriendlyName(ids[i], nullptr, &len)) && len) {
      name.resize(len);
      if (SUCCEEDED(mgr->GetDeviceFriendlyName(ids[i], name.data(), &len))) name.resize(wcslen(name.c_str()));
      else name.clear();
    }
    out.push_back({ids[i], name.empty() ? L"Portable device" : name});
    CoTaskMemFree(ids[i]);
  }
  return out;
}

static ComPtr<IPortableDevice> open_device(const std::wstring& id) {
  ComPtr<IPortableDeviceValues> info;
  if (FAILED(CoCreateInstance(CLSID_PortableDeviceValues, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&info))))
    fail("failed", L"no WPD values");
  info->SetStringValue(WPD_CLIENT_NAME, L"Enlarger");
  info->SetUnsignedIntegerValue(WPD_CLIENT_MAJOR_VERSION, 1);
  info->SetUnsignedIntegerValue(WPD_CLIENT_MINOR_VERSION, 0);
  info->SetUnsignedIntegerValue(WPD_CLIENT_REVISION, 0);
  info->SetUnsignedIntegerValue(WPD_CLIENT_SECURITY_QUALITY_OF_SERVICE, SECURITY_IMPERSONATION);
  info->SetUnsignedIntegerValue(WPD_CLIENT_DESIRED_ACCESS, GENERIC_READ);      // only reading
  ComPtr<IPortableDevice> dev;
  if (FAILED(CoCreateInstance(CLSID_PortableDeviceFTM, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dev))))
    fail("failed", L"no WPD");
  HRESULT hr = dev->Open(id.c_str(), info.Get());
  if (hr == E_ACCESSDENIED) fail("denied", L"Windows does not allow reading this device");
  if (hr == HRESULT_FROM_WIN32(ERROR_BUSY)) fail("busy", L"another program holds the camera");
  if (FAILED(hr)) fail("no_device", L"the device did not open: " + hrtext(hr));
  return dev;
}

static std::wstring device_type(const std::wstring& id) {
  ComPtr<IPortableDeviceValues> info;
  ComPtr<IPortableDevice> dev;
  if (FAILED(CoCreateInstance(CLSID_PortableDeviceValues, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&info))) ||
      FAILED(CoCreateInstance(CLSID_PortableDeviceFTM, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dev))))
    return L"";
  info->SetStringValue(WPD_CLIENT_NAME, L"Enlarger");
  info->SetUnsignedIntegerValue(WPD_CLIENT_DESIRED_ACCESS, GENERIC_READ);
  if (FAILED(dev->Open(id.c_str(), info.Get()))) return L"";
  ComPtr<IPortableDeviceContent> content;
  ComPtr<IPortableDeviceProperties> props;
  ComPtr<IPortableDeviceValues> v;
  DWORD t = 0;
  if (SUCCEEDED(dev->Content(&content)) && SUCCEEDED(content->Properties(&props)) &&
      SUCCEEDED(props->GetValues(WPD_DEVICE_OBJECT_ID, nullptr, &v)))
    v->GetUnsignedIntegerValue(WPD_DEVICE_TYPE, &t);
  dev->Close();
  switch (t) {
    case WPD_DEVICE_TYPE_CAMERA: return L"camera";
    case WPD_DEVICE_TYPE_MEDIA_PLAYER: return L"media_player";
    case WPD_DEVICE_TYPE_PHONE: return L"phone";
    case WPD_DEVICE_TYPE_VIDEO: return L"video";
    default: return L"generic";
  }
}

// ---- the objects

struct Obj {
  std::wstring id, name;
  GUID type{};
  ULONGLONG size = 0;
  long long mtime = 0;
};

static Obj object(ComPtr<IPortableDeviceProperties>& props, ComPtr<IPortableDeviceKeyCollection>& keys,
                  const std::wstring& id) {
  Obj o;
  o.id = id;
  ComPtr<IPortableDeviceValues> v;
  if (FAILED(props->GetValues(id.c_str(), keys.Get(), &v))) return o;
  PWSTR s = nullptr;
  if (SUCCEEDED(v->GetStringValue(WPD_OBJECT_ORIGINAL_FILE_NAME, &s)) ||
      SUCCEEDED(v->GetStringValue(WPD_OBJECT_NAME, &s))) {
    o.name = s;
    CoTaskMemFree(s);
  }
  v->GetGuidValue(WPD_OBJECT_CONTENT_TYPE, &o.type);
  v->GetUnsignedLargeIntegerValue(WPD_OBJECT_SIZE, &o.size);
  PROPVARIANT pv;
  PropVariantInit(&pv);
  if (SUCCEEDED(v->GetValue(WPD_OBJECT_DATE_MODIFIED, &pv)) && pv.vt == VT_DATE) {
    SYSTEMTIME local, utc;
    FILETIME ft;
    if (VariantTimeToSystemTime(pv.date, &local) && TzSpecificLocalTimeToSystemTime(nullptr, &local, &utc) &&
        SystemTimeToFileTime(&utc, &ft)) {
      ULARGE_INTEGER u;
      u.LowPart = ft.dwLowDateTime;
      u.HighPart = ft.dwHighDateTime;
      o.mtime = (long long)((u.QuadPart - 116444736000000000ULL) / 10000000ULL);
    }
  }
  PropVariantClear(&pv);
  return o;
}

static std::vector<std::wstring> children(ComPtr<IPortableDeviceContent>& content, const std::wstring& parent) {
  std::vector<std::wstring> out;
  ComPtr<IEnumPortableDeviceObjectIDs> e;
  if (FAILED(content->EnumObjects(0, parent.c_str(), nullptr, &e))) return out;
  PWSTR ids[64];
  ULONG got = 0;
  while (SUCCEEDED(e->Next(64, ids, &got)) && got) {
    for (ULONG i = 0; i < got; i++) { out.push_back(ids[i]); CoTaskMemFree(ids[i]); }
    got = 0;
  }
  return out;
}

static bool is_folder(const Obj& o) {
  return IsEqualGUID(o.type, WPD_CONTENT_TYPE_FOLDER) || IsEqualGUID(o.type, WPD_CONTENT_TYPE_FUNCTIONAL_OBJECT);
}

// every file in each storage's DCIM (and its folders), by path: /STORAGE/DCIM/100CANON/IMG_0001.CR2
static void walk(ComPtr<IPortableDeviceContent>& content, ComPtr<IPortableDeviceProperties>& props,
                 ComPtr<IPortableDeviceKeyCollection>& keys, const std::wstring& parent, const std::wstring& path,
                 int depth, bool in_dcim, std::vector<std::pair<std::wstring, Obj>>& out) {
  if (depth > 6) return;
  for (auto& id : children(content, parent)) {
    Obj o = object(props, keys, id);
    std::wstring p = path + L"/" + o.name;
    if (is_folder(o)) {
      if (in_dcim) walk(content, props, keys, id, p, depth + 1, true, out);
      else if (_wcsicmp(o.name.c_str(), L"DCIM") == 0) walk(content, props, keys, id, p, depth + 1, true, out);
      else if (depth == 0) walk(content, props, keys, id, p, depth + 1, false, out);   // a storage
    } else if (in_dcim) {
      out.push_back({p, o});
    }
  }
}

static std::vector<std::pair<std::wstring, Obj>> files_of(ComPtr<IPortableDevice>& dev) {
  ComPtr<IPortableDeviceContent> content;
  ComPtr<IPortableDeviceProperties> props;
  ComPtr<IPortableDeviceKeyCollection> keys;
  if (FAILED(dev->Content(&content)) || FAILED(content->Properties(&props)) ||
      FAILED(CoCreateInstance(CLSID_PortableDeviceKeyCollection, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&keys))))
    fail("failed", L"no WPD content");
  for (auto& k : {WPD_OBJECT_NAME, WPD_OBJECT_ORIGINAL_FILE_NAME, WPD_OBJECT_CONTENT_TYPE, WPD_OBJECT_SIZE,
                  WPD_OBJECT_DATE_MODIFIED})
    keys->Add(k);
  std::vector<std::pair<std::wstring, Obj>> out;
  walk(content, props, keys, WPD_DEVICE_OBJECT_ID, L"", 0, false, out);
  return out;
}

// a name the device gives an object, as a file's name in --dest: no folder in it (no \\, / or :, so no "..\\",
// no "C:" and no absolute path), nothing else Windows refuses in a name, no dots or spaces at its ends
static std::wstring safe_name(const std::wstring& n) {
  std::wstring s;
  for (wchar_t c : n) s += (c < 32 || wcschr(L"\\/:*?\"<>|", c)) ? L'_' : c;
  while (!s.empty() && (s.back() == L'.' || s.back() == L' ')) s.pop_back();
  for (size_t k = 0; k < s.size() && s[k] == L'.'; k++) s[k] = L'_';
  return s.empty() ? L"file" : s;
}

static std::wstring arg(int argc, wchar_t** argv, const wchar_t* name) {
  for (int i = 1; i + 1 < argc; i++)
    if (wcscmp(argv[i], name) == 0) return argv[i + 1];
  return L"";
}

int wmain(int argc, wchar_t** argv) {
  if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) fail("failed", L"COM did not start");
  ComPtr<IPortableDeviceManager> mgr;
  if (FAILED(CoCreateInstance(CLSID_PortableDeviceManager, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&mgr))))
    fail("failed", L"no WPD on this Windows");
  std::wstring cmd = argc > 1 ? argv[1] : L"";

  if (cmd == L"list") {
    std::string o = "{\"cameras\": [";
    bool first = true;
    for (auto& d : devices(mgr)) {
      o += (first ? "" : ", ") + std::string("{\"id\": ") + js(d.id) + ", \"name\": " + js(d.name) +
           ", \"type\": " + js(device_type(d.id)) + "}";
      first = false;
    }
    line(o + "]}");
  } else if (cmd == L"files") {
    std::wstring id = arg(argc, argv, L"--id");
    if (id.empty()) fail("failed", L"--id is needed");
    auto dev = open_device(id);
    std::string o = "{\"files\": [";
    bool first = true;
    for (auto& [path, f] : files_of(dev)) {
      o += (first ? "" : ", ") + std::string("{\"path\": ") + js(path) + ", \"size\": " + std::to_string(f.size) +
           (f.mtime ? ", \"mtime\": " + std::to_string(f.mtime) : std::string()) + "}";
      first = false;
    }
    line(o + "]}");
    dev->Close();
  } else if (cmd == L"get") {
    std::wstring id = arg(argc, argv, L"--id"), dest = arg(argc, argv, L"--dest");
    if (id.empty() || dest.empty()) fail("failed", L"--id and --dest are needed");
    std::vector<std::wstring> wanted;
    std::string ln;
    while (std::getline(std::cin, ln)) {
      while (!ln.empty() && (ln.back() == '\r' || ln.back() == '\n')) ln.pop_back();
      if (!ln.empty()) wanted.push_back(wide(ln));
    }
    auto dev = open_device(id);
    std::map<std::wstring, Obj> by_path;
    for (auto& [path, f] : files_of(dev)) by_path[path] = f;
    ComPtr<IPortableDeviceContent> content;
    ComPtr<IPortableDeviceResources> res;
    if (FAILED(dev->Content(&content)) || FAILED(content->Transfer(&res))) fail("failed", L"no WPD transfer");
    for (size_t i = 0; i < wanted.size(); i++) {
      auto it = by_path.find(wanted[i]);
      if (it == by_path.end()) {
        line("{\"failed\": " + js(wanted[i]) + ", \"text\": \"not on the camera\"}");
        continue;
      }
      std::wstring local = dest + L"\\" + std::to_wstring(i) + L"-" + safe_name(it->second.name);
      DWORD optimal = 0;
      ComPtr<IStream> in;
      HRESULT hr = res->GetStream(it->second.id.c_str(), WPD_RESOURCE_DEFAULT, STGM_READ, &optimal, &in);
      if (FAILED(hr)) {
        line("{\"failed\": " + js(wanted[i]) + ", \"text\": " + js(hrtext(hr)) + "}");
        continue;
      }
      std::ofstream outf(local, std::ios::binary);
      std::vector<char> buf(optimal ? optimal : 262144);
      ULONG got = 0;
      bool ok = (bool)outf;
      while (ok) {
        hr = in->Read(buf.data(), (ULONG)buf.size(), &got);
        if (FAILED(hr)) { ok = false; break; }
        if (got == 0) break;
        outf.write(buf.data(), got);
        ok = (bool)outf;
        if (hr == S_FALSE) break;
      }
      outf.close();
      if (ok) line("{\"saved\": " + js(wanted[i]) + ", \"file\": " + js(local) + "}");
      else { DeleteFileW(local.c_str()); line("{\"failed\": " + js(wanted[i]) + ", \"text\": " + js(hrtext(hr)) + "}"); }
    }
    dev->Close();
    line("{\"done\": true}");
  } else {
    fail("failed", L"usage: enlarger-camera list | files --id ID | get --id ID --dest DIR");
  }
  CoUninitialize();
  return 0;
}
