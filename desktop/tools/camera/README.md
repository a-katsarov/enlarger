# Enlarger's camera helper (macOS, Windows)

A camera on a USB cable is never a folder on macOS or Windows: macOS hands it to ImageCaptureCore, Windows to
Windows Portable Devices (WPD). `desktop/cameras.py` reads it through a small native program, built with the
package of that system. On Linux there is no helper: gvfs opens the camera as a folder, and gphoto2 (the command,
if installed) copies it when gvfs cannot.

| System | Helper | Built by | Second way |
|---|---|---|---|
| macOS 11+ | `enlarger-camera.swift` (ImageCaptureCore) | `build_mac.sh` (Xcode command line tools) | gphoto2 from Homebrew, only when the build has no helper |
| Windows 10+ | `enlarger-camera.cpp` (WPD) | `build_win.cmd` (MSVC with the Windows SDK) | none |

Why these: on macOS ImageCaptureCore is the system's own way to a camera (ptpcamerad holds it, so libgphoto2
usually cannot claim it) and a Swift program needs nothing beyond the Xcode tools; PyObjC is not among the
project's dependencies and would add about 20 MB to the frozen backend. On Windows WPD is the only way to a
camera that is not a drive; its COM interfaces are not scriptable (no IDispatch), so PowerShell would need a
C# interop assembly built anyway, and the Shell's copy (Shell.Application) shows dialogs and cannot be followed.
A C++ program on the documented WPD API needs only the Windows SDK and no runtime.

Both only read: macOS downloads with `deleteAfterSuccessfulDownload = false` and asks for nothing else; Windows
opens the device with `WPD_CLIENT_DESIRED_ACCESS = GENERIC_READ` and reads only resources.

## What they answer (JSON lines on stdout)

    enlarger-camera list                      {"cameras": [{"id": "...", "name": "Canon EOS 650D"}]}
    enlarger-camera files --id ID             {"files": [{"path": "/SD/DCIM/100CANON/IMG_0001.CR2", "size": 25123456, "mtime": 1765000000}]}
    enlarger-camera get --id ID --dest DIR    the paths on stdin (UTF-8, one a line); for each
                                              {"saved": PATH, "file": "DIR/3-IMG_0001.CR2"} or {"failed": PATH, "text": "..."},
                                              then {"done": true}
    failing                                   {"error": "no_device" | "denied" | "busy" | "failed", "text": "..."}, exit 1

`files` lists only what is in a DCIM folder of each storage; `mtime` is seconds since 1970 (UTC). `get` writes
each file whole into DIR before saying so; cameras.py moves it into the cache from there.

## In the packages (electron-builder)

The helper goes into `resources/camera/` and main.js sets `ENLARGER_CAMERA_HELPER` to it; run from the source,
cameras.py finds it in `tools/camera/build/`. In `desktop/gui/package.json` (`build`), with the helper built
before electron-builder runs:

```json
"mac": { "extraResources": [{ "from": "../tools/camera/build/enlarger-camera", "to": "camera/enlarger-camera" }] },
"win": { "extraResources": [{ "from": "../tools/camera/build/enlarger-camera.exe", "to": "camera/enlarger-camera.exe" }] }
```

macOS: electron-builder signs what is in the package with the app's identity and hardened runtime; the helper
needs no entitlement of its own outside the sandbox. If the app is ever sandboxed it needs
`com.apple.security.device.usb`.
