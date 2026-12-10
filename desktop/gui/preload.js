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
  preview: (groups) => ipcRenderer.invoke('preview', { groups }),   // [{ files, film, ev }]
  onPreview: (fn) => ipcRenderer.on('preview', (_e, d) => fn(d)),
  thumbs: (files, size) => ipcRenderer.invoke('thumbs', { files, size }),
  pickFolder: (title, start) => ipcRenderer.invoke('pick-folder', { title, start }),
  openPath: (p) => ipcRenderer.invoke('open-path', p),
  showItem: (p) => ipcRenderer.invoke('show-item', p),
  develop: (req) => ipcRenderer.invoke('develop', req),
  rewindRoll: (card, roll, dry) => ipcRenderer.invoke('rewind-roll', { card, roll, dry }),
  reopenRoll: (card, roll, out, dry) => ipcRenderer.invoke('reopen-roll', { card, roll, out, dry }),
  keepRolls: (card, out, rolls) => ipcRenderer.invoke('keep-rolls', { card, out, rolls }),
  onKeep: (fn) => ipcRenderer.on('keep', (_e, d) => fn(d)),
  trashRoll: (dir, out, what) => ipcRenderer.invoke('trash-roll', { dir, out, what }),
  deleteRolls: (card, rolls, dry, out) => ipcRenderer.invoke('delete-rolls', { card, rolls, dry, out }),
  stop: () => ipcRenderer.invoke('stop'),
  onThumb: (fn) => ipcRenderer.on('thumb', (_e, d) => fn(d)),
  onDev: (fn) => ipcRenderer.on('dev', (_e, d) => fn(d)),
});
