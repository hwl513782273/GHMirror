// 预加载脚本：把受控的主进程能力暴露给渲染进程（contextIsolation 保持开启）
// 调用时机：BrowserWindow 创建时由 webPreferences.preload 自动加载
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('api', {
  // 设置
  getSettings: () => ipcRenderer.invoke('settings:get'),
  patchSettings: (patch) => ipcRenderer.invoke('settings:patch', patch),
  addChannel: (name, prefix) => ipcRenderer.invoke('settings:addChannel', { name, prefix }),
  removeChannel: (id) => ipcRenderer.invoke('settings:removeChannel', id),
  moveChannel: (id, dir) => ipcRenderer.invoke('settings:moveChannel', { id, dir }),
  toggleChannel: (id, enabled) => ipcRenderer.invoke('settings:toggleChannel', { id, enabled }),

  // GitHub
  search: (raw) => ipcRenderer.invoke('gh:search', raw),
  releases: (owner, name) => ipcRenderer.invoke('gh:releases', { owner, name }),
  userRepos: (login) => ipcRenderer.invoke('gh:userRepos', login),

  // 下载
  startDownload: (payload) => ipcRenderer.invoke('dl:start', payload),
  cancelDownload: () => ipcRenderer.invoke('dl:cancel'),
  revealFile: (p) => ipcRenderer.invoke('dl:reveal', p),
  openFile: (p) => ipcRenderer.invoke('dl:openFile', p),

  // 目录 / 缓存 / 应用信息
  chooseDir: () => ipcRenderer.invoke('dir:choose'),
  openDir: () => ipcRenderer.invoke('dir:open'),
  cacheStats: () => ipcRenderer.invoke('cache:stats'),
  clearCache: () => ipcRenderer.invoke('cache:clear'),
  appInfo: () => ipcRenderer.invoke('app:info'),
  openRepo: () => ipcRenderer.invoke('app:openRepo'),
  openExternal: (url) => ipcRenderer.invoke('shell:openExternal', url),
  copyText: (text) => ipcRenderer.invoke('clipboard:write', text),
  debugLog: (payload) => ipcRenderer.invoke('debug:log', payload),

  // 事件
  onProgress: (cb) => ipcRenderer.on('dl:progress', (_e, p) => cb(p)),
  onAutoSearch: (cb) => ipcRenderer.on('test:autosearch', (_e, q) => cb(q)),
  onOpenSettings: (cb) => ipcRenderer.on('test:opensettings', () => cb()),
  onOpenAbout: (cb) => ipcRenderer.on('test:openabout', () => cb()),
  onAutoDownload: (cb) => ipcRenderer.on('test:autodownload', () => cb())
});
