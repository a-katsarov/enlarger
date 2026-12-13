// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// How a new version is put in place on each system, for updates.js. updates.js finds the release, fetches the
// package and checks its SHA-256 and minisign signature the same way everywhere; what differs is here:
//
//   Linux    the AppImage ($APPIMAGE) is replaced in place: the new one is written beside it, then renamed over
//            it, so a download cut short never leaves a broken AppImage, and a desktop entry pointing at it
//            (tools/install_desktop.sh) still works. Restart: the AppImage started again.
//   Windows  the release's NSIS installer (Enlarger-Setup-X.Y.Z-x64.exe, electron-builder; installed for the
//            user alone, so no administrator) is fetched into the app's data. Restart: the window quits and the
//            installer runs silently (/S --updated --force-run: it closes what is left of the old one, installs
//            and starts the new). If the window is closed instead, it runs silently then, without starting it.
//            Only an Enlarger installed by that installer is updated ("Uninstall Enlarger.exe" beside it).
//   macOS    the release's zip of the app (Enlarger-X.Y.Z-mac-ARCH.zip) is unpacked with ditto beside the app,
//            and the new Enlarger.app takes the old one's place by renaming (the old one is put back if that
//            fails). Its code signature is checked when the app running is signed with a Developer ID: then the
//            new one must be sound (codesign --verify --deep --strict) and signed by the same team (its
//            TeamIdentifier). A build without a Developer ID (no CSC_LINK: unsigned or signed ad hoc) has no team
//            to hold the new one to, so codesign is not asked: minisign has already checked the zip. Restart: the
//            app started again from the same place. An app run from the disk image or from where macOS moved it
//            to run it (App Translocation) is not updated: it must be in Applications first.
//
// NOT YET TRIED on Windows and macOS (written to electron-builder's NSIS options and Apple's ditto and
// codesign); tests/update_platforms.test.js runs every path with stand-ins for the system's commands.
//
// Each system: asset(arch) the package's name; where(ctx) { target } or { why } (why it cannot update here);
// part(ctx, asset, target) where the download goes; dirs(ctx, target) the folders that must be writable;
// install(ctx, part, target, asset) puts it in place and returns the restart plan for main.js:
// { relaunch: true } (Electron's app.relaunch) or { cmd, args, cleanEnv } (a program started, the window quits),
// and for Windows also onQuit (run as the window closes, when there was no restart).
// ctx: { env, execPath, packaged, argv, cacheDir, run }; run(cmd, args) -> { code, stdout, stderr }.
const fs = require('fs');
const path = require('path');
const { execFile } = require('child_process');

const VER = '\\d+\\.\\d+\\.\\d+';

function codeError(code, message) {
  const e = new Error(message);
  e.code = code;
  return e;
}

// a command, without a shell: { code, stdout, stderr }
function run(cmd, args) {
  return new Promise((resolve, reject) => {
    execFile(cmd, args, { windowsHide: true }, (err, stdout, stderr) => {
      if (err && typeof err.code !== 'number') return reject(err);         // not started at all
      resolve({ code: err ? err.code : 0, stdout: String(stdout), stderr: String(stderr) });
    });
  });
}

const exists = (p) => { try { fs.accessSync(p); return true; } catch { return false; } };

const linux = {
  asset: (arch) => new RegExp(`^Enlarger-${VER}-${arch === 'arm64' ? 'arm64' : 'x86_64'}\\.AppImage$`),
  // the AppImage running; none when run from the source
  where: (ctx) => (ctx.env.APPIMAGE ? { target: ctx.env.APPIMAGE } : { why: 'not_packaged' }),
  part: (_ctx, _asset, target) => `${target}.update-part`,
  dirs: (_ctx, target) => [path.dirname(target)],
  async install(ctx, part, target) {
    await fs.promises.chmod(part, 0o755);
    await fs.promises.rename(part, target);
    // the new AppImage sets these itself
    return { cmd: target, args: ctx.argv || [], cleanEnv: ['APPIMAGE', 'APPDIR', 'ARGV0', 'OWD'] };
  },
};

const win32 = {
  asset: (arch) => new RegExp(`^Enlarger-Setup-${VER}-${arch === 'arm64' ? 'arm64' : 'x64'}\\.exe$`),
  where(ctx) {
    if (!ctx.packaged) return { why: 'not_packaged' };
    const dir = path.dirname(ctx.execPath);
    // installed by our NSIS installer, not an unpacked or portable copy
    if (!exists(path.join(dir, 'Uninstall Enlarger.exe'))) return { why: 'not_installed' };
    return { target: dir };
  },
  part: (ctx, asset) => path.join(ctx.cacheDir, `${asset.name}.part`),
  dirs: (ctx) => [ctx.cacheDir],
  async install(ctx, part, _target, asset) {
    const exe = path.join(ctx.cacheDir, asset.name);
    await fs.promises.rename(part, exe);
    return { cmd: exe, args: ['/S', '--updated', '--force-run'], onQuit: { cmd: exe, args: ['/S', '--updated'] } };
  },
};

// an app's code signature (codesign -dv): { devId: signed with a Developer ID, team: its TeamIdentifier or null }.
// Unsigned (codesign fails) or signed ad hoc (TeamIdentifier=not set): no Developer ID and no team
async function codeSigner(ctx, app) {
  const r = await ctx.run('codesign', ['-dv', '--verbose=2', app]);
  if (r.code !== 0) return { devId: false, team: null };
  const text = `${r.stdout}\n${r.stderr}`;
  const team = (/^TeamIdentifier=(\S+)\s*$/m.exec(text) || [])[1] || null;
  return { devId: /^Authority=Developer ID Application: /m.test(text), team: team && team !== 'not set' ? team : null };
}

const darwin = {
  asset: (arch) => new RegExp(`^Enlarger-${VER}-mac-${arch === 'arm64' ? 'arm64' : 'x64'}\\.zip$`),
  where(ctx) {
    if (!ctx.packaged) return { why: 'not_packaged' };
    const app = path.resolve(ctx.execPath, '..', '..', '..');        // .../Enlarger.app/Contents/MacOS/Enlarger
    if (!app.endsWith('.app')) return { why: 'not_packaged' };
    if (app.includes('/AppTranslocation/') || app.startsWith('/Volumes/')) return { why: 'not_installed' };
    return { target: app };
  },
  part: (ctx, asset) => path.join(ctx.cacheDir, `${asset.name}.part`),
  dirs: (ctx, target) => [ctx.cacheDir, path.dirname(target)],
  async install(ctx, part, target) {
    const parent = path.dirname(target), name = path.basename(target);
    const stage = path.join(parent, `.${name}.update`), old = path.join(parent, `.${name}.old`);
    const rm = (p) => fs.promises.rm(p, { recursive: true, force: true });
    // the app running: signed with a Developer ID (a release build), or not (built without CSC_LINK)
    const mine = await codeSigner(ctx, target);
    await rm(stage);
    try {
      const x = await ctx.run('ditto', ['-x', '-k', part, stage]);
      if (x.code !== 0) throw codeError('bad_package', `ditto: ${x.stderr.trim()}`);
      const apps = (await fs.promises.readdir(stage)).filter((n) => n.endsWith('.app'));
      if (apps.length !== 1) throw codeError('bad_package', 'the zip does not hold one app');
      const fresh = path.join(stage, apps[0]);
      if (mine.devId && mine.team) {
        const v = await ctx.run('codesign', ['--verify', '--deep', '--strict', fresh]);
        if (v.code !== 0) throw codeError('bad_package', `codesign: ${v.stderr.trim()}`);
        const theirs = await codeSigner(ctx, fresh);
        if (!theirs.devId || theirs.team !== mine.team) {
          throw codeError('bad_package', `the new app is signed by ${theirs.team || 'no team'}, not by ${mine.team}`);
        }
      }
      await rm(old);
      await fs.promises.rename(target, old);
      try {
        await fs.promises.rename(fresh, target);
      } catch (e) {
        await fs.promises.rename(old, target);                          // the old one back in its place
        throw e;
      }
      await rm(old);
    } finally {
      await rm(stage);
    }
    await fs.promises.unlink(part);
    return { relaunch: true };
  },
};

const PLATFORMS = { linux, win32, darwin };

module.exports = { PLATFORMS, run, codeSigner };
