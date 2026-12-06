"use strict";
const { app, BrowserWindow, ipcMain } = require("electron");
const fs = require("fs");
const path = require("path");

const AUDIO_EXTS = new Set([".mp3", ".m4a", ".wav", ".flac", ".ogg", ".oga", ".opus", ".aac", ".webm"]);

let win = null;
let rendererReady = false;
const pendingFiles = [];

function collectAudioFiles(argv) {
  return (argv || []).filter((a) => {
    if (typeof a !== "string") return false;
    if (!AUDIO_EXTS.has(path.extname(a).toLowerCase())) return false;
    try { return fs.existsSync(a) && fs.statSync(a).isFile(); } catch (e) { return false; }
  });
}

function queueFiles(list) {
  if (!list || !list.length) return;
  if (rendererReady && win && !win.isDestroyed()) {
    win.webContents.send("open-files", list);
  } else {
    pendingFiles.push(...list);
  }
}

function createWindow() {
  win = new BrowserWindow({
    width: 1280,
    height: 860,
    backgroundColor: "#000000",
    title: "RCK Stage Player",
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false
    }
  });
  win.webContents.on("did-finish-load", () => {
    rendererReady = true;
    if (pendingFiles.length) {
      const batch = pendingFiles.splice(0, pendingFiles.length);
      win.webContents.send("open-files", batch);
    }
  });
  win.on("closed", () => { win = null; rendererReady = false; });
  win.loadFile(path.join(__dirname, "index.html"));
}

/* Files opened with the app arrive as argv (Windows/Linux) or 'open-file' (macOS). */
queueFiles(collectAudioFiles(process.argv.slice(1)));
app.on("open-file", (event, filePath) => {
  event.preventDefault();
  queueFiles([filePath]);
});

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
} else {
  app.on("second-instance", (event, argv) => {
    queueFiles(collectAudioFiles(argv));
    if (win && !win.isDestroyed()) {
      if (win.isMinimized()) win.restore();
      win.focus();
    }
  });
  app.whenReady().then(createWindow);
  app.on("window-all-closed", () => { if (process.platform !== "darwin") app.quit(); });
  app.on("activate", () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
}

/* Renderer asks for the raw bytes of a file it only has a path for. */
ipcMain.handle("read-file", async (event, filePath) => {
  const buf = await fs.promises.readFile(filePath);
  return buf; // arrives in the renderer as a Uint8Array
});
