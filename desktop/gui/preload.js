// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the page may ask of the main process, and nothing more.
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('dr', {
  env: () => ipcRenderer.invoke('env'),
  saveSettings: (s) => ipcRenderer.invoke('settings:save', s),
  cards: () => ipcRenderer.invoke('cards'),
  scan: (card, out) => ipcRenderer.invoke('scan', { card, out }),
  // the sources (sources.py): every card, the photos folder, a camera on USB, the rolls loaded by hand
  sources: () => ipcRenderer.invoke('sources'),
  scanComputer: (out) => ipcRenderer.invoke('scan-computer', { out }),
  scanCamera: (id) => ipcRenderer.invoke('scan-camera', { id }),
  onCameraSync: (fn) => ipcRenderer.on('camera-sync', (_e, d) => fn(d)),   // a camera copied into the cache
  cameraDiag: () => ipcRenderer.invoke('camera-diag'),
  loadRoll: (source, { film, files } = {}) => ipcRenderer.invoke('load-roll', { source, film, files }),
  unloadRoll: (source, id) => ipcRenderer.invoke('unload-roll', { source, id }),
  // [{ files, film, ev, key, filmWb, date, large, profile }]: film a stock film's key or 'custom:<id>'; date the day for the
  // frame's corner, or ''; profile one not kept yet
  preview: (groups) => ipcRenderer.invoke('preview', { groups }),
  // the roll in the enlarger read small in the background: { files, focus, film, filmWb } ({ files: [] } stops it)
  prefetch: (g) => ipcRenderer.invoke('prefetch', g),
  onPreview: (fn) => ipcRenderer.on('preview', (_e, d) => fn(d)),
  // the print size of frames (RAW paths), from their tags: each comes back through onFrameSize as { cr2, frame }
  frameSize: (files) => ipcRenderer.invoke('frame-size', files),
  onFrameSize: (fn) => ipcRenderer.on('frame-size', (_e, d) => fn(d)),
  thumbs: (files, size) => ipcRenderer.invoke('thumbs', { files, size }),
  pickFolder: (title, start) => ipcRenderer.invoke('pick-folder', { title, start }),
  openPath: (p) => ipcRenderer.invoke('open-path', p),
  showItem: (p) => ipcRenderer.invoke('show-item', p),
  develop: (req) => ipcRenderer.invoke('develop', req),   // jobs[].film, jobs[].ev; settings.speed, settings.contactSheet
  rewindRoll: (card, roll, dry) => ipcRenderer.invoke('rewind-roll', { card, roll, dry }),
  reopenRoll: (card, roll, out, dry) => ipcRenderer.invoke('reopen-roll', { card, roll, out, dry }),
  keepRolls: (card, out, rolls) => ipcRenderer.invoke('keep-rolls', { card, out, rolls }),
  onKeep: (fn) => ipcRenderer.on('keep', (_e, d) => fn(d)),
  trashRoll: (dir, out, what) => ipcRenderer.invoke('trash-roll', { dir, out, what }),
  deleteRolls: (card, rolls, dry, out) => ipcRenderer.invoke('delete-rolls', { card, rolls, dry, out }),
  stop: (now) => ipcRenderer.invoke('stop', { now: now !== false }),   // false: after the frames in the tray
  onThumb: (fn) => ipcRenderer.on('thumb', (_e, d) => fn(d)),
  onDev: (fn) => ipcRenderer.on('dev', (_e, d) => fn(d)),
  // developing: the speed, own profiles, a new version
  speedInfo: () => ipcRenderer.invoke('speed-info'),                                  // { light, medium, fast, ... }
  pickFile: (title, filters) => ipcRenderer.invoke('pick-file', { title, filters }),   // filters: [{ name, extensions }]
  // an own profile made or changed: { id?, name, base, iso, colors, grainSize, grainAmount, halation, softness, kelvin,
  // noGrain, lutFile?, lutInput?, dropLut? } -> { ok, profile, profiles } | { error, line, detail }
  saveProfile: (p) => ipcRenderer.invoke('profile:save', p),
  removeProfile: (id) => ipcRenderer.invoke('profile:remove', id),
  checkUpdate: () => ipcRenderer.invoke('update:check'),
  applyUpdate: () => ipcRenderer.invoke('update:apply'),
  restartUpdate: () => ipcRenderer.invoke('update:restart'),
  onUpdate: (fn) => ipcRenderer.on('update', (_e, d) => fn(d)),
});
