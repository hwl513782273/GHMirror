// Electron 主进程：窗口、菜单、IPC 路由、下载器生命周期
// 调用时机：electron 启动入口（package.json main）
const { app, BrowserWindow, ipcMain, dialog, shell, Menu, session, nativeTheme } = require('electron');
const path = require('path');
const fs = require('fs');

const store = require('./src/store');
const channels = require('./src/channels');
const gh = require('./src/github');
const cache = require('./src/cache');
const { Downloader } = require('./src/downloader');
const assetmeta = require('./src/assetmeta');

let win = null;
let downloader = null;

function createWindow() {
  win = new BrowserWindow({
    width: 1280,
    height: 840,
    minWidth: 1080,
    minHeight: 700,
    backgroundColor: '#0E1116',
    title: 'GitHub 镜像下载器',
    icon: path.join(__dirname, 'assets', 'icon.png'),
    autoHideMenuBar: true,
    show: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      spellcheck: false
    }
  });

  Menu.setApplicationMenu(null);          // 去掉默认菜单栏，保持界面干净
  win.setMenuBarVisibility(false);
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  win.once('ready-to-show', () => {
    win.show();
    // 验收通道：GHTEST_AUTOSEARCH 启动即搜索；GHTEST_OPENSETTINGS=1 打开设置
    const auto = process.env.GHTEST_AUTOSEARCH;
    if (auto) win.webContents.send('test:autosearch', auto);
    if (process.env.GHTEST_OPENSETTINGS === '1') win.webContents.send('test:opensettings');
    if (process.env.GHTEST_OPENABOUT === '1') win.webContents.send('test:openabout');
    if (process.env.GHTEST_AUTODOWNLOAD === '1') {
      setTimeout(() => { if (win && !win.isDestroyed()) win.webContents.send('test:autodownload'); }, 1500);
    }
  });
  win.on('closed', () => { win = null; });
}

app.whenReady().then(() => {
  // Windows 11 上让原生标题栏跟随深色，避免白条破坏整体观感
  nativeTheme.themeSource = 'dark';
  store.init();
  createWindow();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  if (downloader) downloader.cancel();
  app.quit();
});

// ── IPC：设置 ────────────────────────────────────────────────
ipcMain.handle('settings:get', () => {
  const s = store.get();
  return Object.assign({}, s, {
    version: app.getVersion(),
    platform: process.platform,
    arch: process.arch,
    channels: s.channels.map((c) => ({ ...c }))
  });
});

ipcMain.handle('settings:patch', (_e, patch) => {
  if (patch && typeof patch.downloadDir === 'string') {
    store.patch({ downloadDir: patch.downloadDir });
    delete patch.downloadDir;
  }
  return Object.assign({}, store.patch(patch || {}));
});

ipcMain.handle('settings:addChannel', (_e, { name, prefix }) => {
  const norm = channels.normalizePrefix(prefix);
  if (norm.error) return { error: norm.error };
  const s = store.get();
  if (s.channels.some((c) => (c.prefix || '').toLowerCase() === norm.value.toLowerCase())) {
    return { error: '这个镜像已经在列表里了' };
  }
  let host = '';
  try { host = new URL(norm.value).hostname; } catch (_) { host = ''; }
  const finalName = String(name || '').trim() || host || norm.value;
  const list = s.channels.concat([{
    id: `custom-${Date.now()}`,
    name: finalName,
    prefix: norm.value,
    enabled: true,
    builtin: false
  }]);
  store.patch({ channels: list });
  return { ok: true, channels: list };
});

ipcMain.handle('settings:removeChannel', (_e, id) => {
  const s = store.get();
  const target = s.channels.find((c) => c.id === id);
  if (!target || target.builtin) return { error: '内置通道不能删除（可停用）' };
  const list = s.channels.filter((c) => c.id !== id);
  store.patch({ channels: list });
  return { ok: true, channels: list };
});

ipcMain.handle('settings:moveChannel', (_e, { id, dir }) => {
  const s = store.get();
  const list = s.channels.slice();
  const i = list.findIndex((c) => c.id === id);
  const j = i + (dir === 'up' ? -1 : 1);
  if (i < 0 || j < 0 || j >= list.length) return { channels: list };
  [list[i], list[j]] = [list[j], list[i]];
  store.patch({ channels: list });
  return { ok: true, channels: list };
});

ipcMain.handle('settings:toggleChannel', (_e, { id, enabled }) => {
  const s = store.get();
  const list = s.channels.map((c) => (c.id === id ? { ...c, enabled: !!enabled } : c));
  store.patch({ channels: list });
  return { ok: true, channels: list };
});

// ── IPC：GitHub ─────────────────────────────────────────────
ipcMain.handle('gh:search', async (_e, raw) => {
  const parsed = gh.parseInput(raw);
  if (!parsed) return { error: '请输入仓库或关键词' };
  if (parsed.kind === 'repo') {
    try {
      const { repo, rate } = await gh.getRepo(parsed.owner, parsed.name);
      return { mode: 'repo', repos: [repo], total: 1, rate, status: `已定位仓库 ${repo.full_name}` };
    } catch (e) {
      // 精确坐标失败时退回关键词搜索，不让用户撞死
      const kw = `${parsed.owner}/${parsed.name}`;
      const r = await gh.searchRepos(kw, store.get().includeForks);
      return {
        mode: 'query',
        repos: r.repos,
        total: r.total,
        rate: r.rate,
        status: r.repos.length ? `精确匹配失败，显示 ${r.repos.length} 个相近结果` : `未找到仓库 ${kw}`
      };
    }
  }
  const r = await gh.searchRepos(parsed.query, store.get().includeForks);
  return {
    mode: 'query',
    repos: r.repos,
    total: r.total,
    rate: r.rate,
    status: r.repos.length
      ? `共 ${r.total} 个结果，已按 Star 降序${store.get().includeForks ? '（已包含 Fork）' : ''}`
      : `没有找到与「${parsed.query}」匹配的仓库`
  };
});

ipcMain.handle('gh:userRepos', async (_e, login) => {
  const { repos, rate } = await gh.userRepos(login);
  return { repos, rate };
});

ipcMain.handle('gh:releases', async (_e, { owner, name }) => {
  const { releases, rate } = await gh.getReleases(owner, name);
  // 给每个附件补上「平台/架构/最低系统」推断结果，渲染进程直接用
  const enriched = releases.map((r) => ({
    ...r,
    assets: (r.assets || []).map((a) => ({
      ...a,
      meta: assetmeta.inspect(a.name, r.body, process.arch)
    }))
  }));
  return { releases: enriched, rate };
});

// ── IPC：下载 ───────────────────────────────────────────────
ipcMain.handle('dl:start', (_e, { name, size, url }) => {
  if (downloader && downloader.state === 'downloading') return { error: '已有下载任务在进行' };
  const s = store.get();
  const cands = channels.candidates(s.channels, url);
  if (!cands.length) return { error: '没有启用任何下载通道，请在设置里启用至少一个' };
  const dir = store.ensureDownloadDir();

  downloader = new Downloader();
  downloader.on('progress', (p) => {
    if (win && !win.isDestroyed()) win.webContents.send('dl:progress', p);
  });
  downloader.on('progress', (p) => {
    if (p.state === 'finished' && s.revealAfterDownload && p.path) {
      shell.showItemInFolder(p.path);
    }
  });
  downloader.start({ name, size, candidates: cands, dir });
  return { ok: true, candidates: cands.map((c) => c.name) };
});

ipcMain.handle('dl:cancel', () => {
  if (downloader) downloader.cancel();
  return { ok: true };
});

ipcMain.handle('dl:reveal', (_e, filePath) => {
  if (filePath) shell.showItemInFolder(filePath);
  return { ok: true };
});

ipcMain.handle('dl:openFile', (_e, filePath) => {
  if (filePath) shell.openPath(filePath);
  return { ok: true };
});

// ── IPC：目录与系统 ─────────────────────────────────────────
ipcMain.handle('dir:choose', async () => {
  const res = await dialog.showOpenDialog(win, {
    title: '选择 GitHub 文件保存位置',
    properties: ['openDirectory', 'createDirectory'],
    buttonLabel: '选择此目录'
  });
  if (res.canceled || !res.filePaths.length) return { canceled: true };
  store.patch({ downloadDir: res.filePaths[0] });
  return { path: res.filePaths[0] };
});

ipcMain.handle('dir:open', () => {
  const dir = store.ensureDownloadDir();
  shell.openPath(dir);
  return { ok: true };
});

ipcMain.handle('cache:stats', async () => {
  const s = store.get();
  return await cache.stats(session.defaultSession, s.downloadDir);
});

ipcMain.handle('cache:clear', async () => {
  const s = store.get();
  return await cache.clear(session.defaultSession, s.downloadDir);
});

ipcMain.handle('app:info', () => ({
  version: app.getVersion(),
  name: 'GitHub 镜像下载器',
  electron: process.versions.electron,
  chrome: process.versions.chrome,
  node: process.versions.node,
  arch: process.arch,
  copyright: 'Copyright © 2026 banqiu. Released under the MIT License.'
}));

ipcMain.handle('shell:openExternal', (_e, url) => {
  // 只允许打开 github.com 的 https 链接，避免被注入任意协议
  try {
    const u = new URL(String(url));
    if (u.protocol === 'https:' && u.hostname.endsWith('github.com')) {
      shell.openExternal(u.toString());
      return { ok: true };
    }
  } catch (_) { /* 非法 URL */ }
  return { error: '仅支持打开 github.com 链接' };
});

ipcMain.handle('clipboard:write', (_e, text) => {
  require('electron').clipboard.writeText(String(text || ''));
  return { ok: true };
});

ipcMain.handle('app:openRepo', () => {
  shell.openExternal('https://github.com/hwl513782273/GHMirror');
  return { ok: true };
});

ipcMain.handle('debug:log', (_e, payload) => {
  // 验收用：把关键状态追加写到固定文件，便于无 GUI 断言
  try {
    const target = process.platform === 'win32'
      ? path.join(app.getPath('temp'), 'ghmirror-debug.log')
      : '/tmp/ghmirror-debug.log';
    fs.appendFileSync(target, JSON.stringify(payload) + '\n');
  } catch (_) { /* 忽略 */ }
  return { ok: true };
});
