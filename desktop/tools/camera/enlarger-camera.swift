// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// enlarger-camera (macOS): Enlarger's camera helper. It reads a camera on a USB cable through ImageCaptureCore
// (macOS takes such a camera for itself, so it is never a folder) and answers in JSON lines (README.md here):
//
//     enlarger-camera list                      {"cameras": [{"id", "name"}]}
//     enlarger-camera files --id ID             {"files": [{"path", "size", "mtime"}]}  (DCIM only)
//     enlarger-camera get --id ID --dest DIR    paths on stdin; {"saved", "file"} or {"failed", "text"}; {"done"}
//
// Only reads: no delete, no upload, nothing sent to the camera but the reading; deleteAfterSuccessfulDownload
// is set false. Built by build_mac.sh (swiftc, macOS 11 or newer), shipped in the package's resources/camera/.
// UNTESTED: written on Linux; see README.md for what to check on a Mac.

import Foundation
import ImageCaptureCore

setvbuf(stdout, nil, _IOLBF, 0)

func emit(_ o: [String: Any]) {
    if let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) {
        print(s)
        fflush(stdout)
    }
}

func fail(_ code: String, _ text: String) -> Never {
    emit(["error": code, "text": text])
    exit(1)
}

/// Runs the run loop (ImageCaptureCore answers through it) until done() or timeout seconds.
func spin(_ timeout: TimeInterval, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while !done() && Date() < end {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    return done()
}

final class Helper: NSObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate, ICCameraDeviceDownloadDelegate {
    let browser = ICDeviceBrowser()
    var cameras: [ICCameraDevice] = []
    var enumerated = false
    var opened = false
    var openError: Error?
    var ready = false
    var lastDownload: (done: Bool, error: Error?, name: String?) = (false, nil, nil)

    override init() {
        super.init()
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(
            rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)
    }

    // ---- the browser
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        if let cam = device as? ICCameraDevice { cameras.append(cam) }
        if !moreComing { enumerated = true }
    }
    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        cameras.removeAll { $0 == device }
    }
    func deviceBrowserDidEnumerateLocalDevices(_ browser: ICDeviceBrowser) { enumerated = true }

    // ---- the device
    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) { opened = true; openError = error }
    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {}
    func didRemove(_ device: ICDevice) { fail("no_device", "the camera went away") }
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) { ready = true }
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem,
                      error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem,
                      error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}

    // ---- downloading
    @objc func didDownloadFile(_ file: ICCameraFile, error: Error?, options: [String: Any] = [:],
                               contextInfo: UnsafeMutableRawPointer?) {
        let saved = options[ICDownloadOption.savedFilename.rawValue] as? String
        lastDownload = (true, error, saved)
    }

    // ---- what the commands use
    func find() -> [ICCameraDevice] {
        if #available(macOS 11.0, *) {
            if browser.contentsAuthorizationStatus() == .denied || browser.contentsAuthorizationStatus() == .restricted {
                fail("denied", "macOS does not allow this app to read cameras")
            }
            if browser.contentsAuthorizationStatus() == .notDetermined {
                var asked = false
                browser.requestContentsAuthorization { _ in asked = true }
                _ = spin(60) { asked }
                if browser.contentsAuthorizationStatus() != .authorized {
                    fail("denied", "macOS does not allow this app to read cameras")
                }
            }
        }
        browser.start()
        _ = spin(4) { enumerated }
        _ = spin(0.5) { false }                  // a camera announced just after the first ones
        return cameras
    }

    func camera(_ id: String) -> ICCameraDevice {
        guard let cam = find().first(where: { ($0.uuidString ?? $0.name ?? "") == id }) else {
            fail("no_device", "no camera \(id)")
        }
        cam.delegate = self
        cam.requestOpenSession()
        if !spin(30, until: { opened }) { fail("busy", "the camera did not open") }
        if let e = openError { fail("busy", e.localizedDescription) }
        if !spin(300, until: { ready }) { fail("failed", "the camera did not list its files") }
        return cam
    }

    /// Every file in DCIM: (path as /TOP/DCIM/100CANON/IMG_0001.CR2, the file).
    func walk(_ items: [ICCameraItem]?, _ prefix: String, _ out: inout [(String, ICCameraFile)]) {
        for item in items ?? [] {
            let path = prefix + "/" + (item.name ?? "")
            if let folder = item as? ICCameraFolder {
                walk(folder.contents, path, &out)
            } else if let file = item as? ICCameraFile, path.uppercased().contains("/DCIM/") {
                out.append((path, file))
            }
        }
    }
}

let args = CommandLine.arguments
func arg(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

let helper = Helper()
switch args.count > 1 ? args[1] : "" {
case "list":
    emit(["cameras": helper.find().map { ["id": $0.uuidString ?? $0.name ?? "", "name": $0.name ?? "Camera"] }])
case "files":
    guard let id = arg("--id") else { fail("failed", "--id is needed") }
    let cam = helper.camera(id)
    var files: [(String, ICCameraFile)] = []
    helper.walk(cam.contents, "", &files)
    emit(["files": files.map { (path, f) -> [String: Any] in
        var o: [String: Any] = ["path": path, "size": f.fileSize]
        if let d = f.modificationDate ?? f.creationDate { o["mtime"] = Int(d.timeIntervalSince1970) }
        return o
    }])
    cam.requestCloseSession()
case "get":
    guard let id = arg("--id"), let dest = arg("--dest") else { fail("failed", "--id and --dest are needed") }
    var wanted: [String] = []
    while let line = readLine() { if !line.isEmpty { wanted.append(line) } }
    let cam = helper.camera(id)
    var files: [(String, ICCameraFile)] = []
    helper.walk(cam.contents, "", &files)
    let byPath = Dictionary(files, uniquingKeysWith: { a, _ in a })
    let dir = URL(fileURLWithPath: dest, isDirectory: true)
    for (i, path) in wanted.enumerated() {
        guard let f = byPath[path] else { emit(["failed": path, "text": "not on the camera"]); continue }
        // the device's name for it, as a file's name in dest: no folder in it (no / or :), no leading dots
        let raw = String((f.name ?? "").map { c -> Character in (c == "/" || c == ":" || (c.asciiValue ?? 32) < 32) ? "_" : c })
        let cleaned = raw.drop(while: { $0 == "." })
        let name = "\(i)-\(cleaned.isEmpty ? "file" : String(cleaned))"
        helper.lastDownload = (false, nil, nil)
        cam.requestDownloadFile(f, options: [
            .downloadsDirectoryURL: dir, .saveAsFilename: name, .overwrite: true,
            .deleteAfterSuccessfulDownload: false,
        ], downloadDelegate: helper,
        didDownloadSelector: #selector(Helper.didDownloadFile(_:error:options:contextInfo:)), contextInfo: nil)
        if !spin(600, until: { helper.lastDownload.done }) {
            emit(["failed": path, "text": "timed out"])
            continue
        }
        if let e = helper.lastDownload.error {
            emit(["failed": path, "text": e.localizedDescription])
        } else {
            emit(["saved": path, "file": dir.appendingPathComponent(helper.lastDownload.name ?? name).path])
        }
    }
    cam.requestCloseSession()
    emit(["done": true])
default:
    fail("failed", "usage: enlarger-camera list | files --id ID | get --id ID --dest DIR")
}
