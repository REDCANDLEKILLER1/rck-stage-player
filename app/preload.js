"use strict";
const { contextBridge, ipcRenderer, webUtils } = require("electron");

contextBridge.exposeInMainWorld("stageAPI", {
  /* Real filesystem path for a File picked/dropped in the renderer. */
  getPath(file) {
    try { return webUtils.getPathForFile(file) || ""; } catch (e) { return ""; }
  },
  /* Read a file's bytes by path. Resolves to a Uint8Array. */
  readFile(filePath) {
    return ipcRenderer.invoke("read-file", filePath);
  },
  /* Subscribe to files opened with the app (double-click / second instance). */
  onOpenFiles(cb) {
    ipcRenderer.on("open-files", (event, paths) => { try { cb(paths); } catch (e) {} });
  }
});
