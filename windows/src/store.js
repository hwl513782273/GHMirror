// 设置存储：JSON 落盘到 %APPDATA%/GHMirror/settings.json
// 调用时机：main 进程启动时 init()，任何设置变更后 save()
const fs = require('fs');
const path = require('path');
const { app } = require('electron');

let cache = null;

function filePath() {
  return path.join(app.getPath('userData'), 'settings.json');
}

// 内置通道：三个加速镜像 + GitHub 直连（顺序即优先级）
function defaultChannels() {
  return [
    { id: 'ghfast', name: 'ghfast.top', prefix: 'https://ghfast.top/', enabled: true, builtin: true },
    { id: 'ghproxy', name: 'gh-proxy.com', prefix: 'https://gh-proxy.com/', enabled: true, builtin: true },
    { id: 'ghnet', name: 'ghproxy.net', prefix: 'https://ghproxy.net/', enabled: true, builtin: true },
    { id: 'direct', name: 'GitHub 直连', prefix: '', enabled: true, builtin: true }
  ];
}

function defaults() {
  return {
    downloadDir: path.join(app.getPath('downloads'), 'GitHub下载'),
    token: '',
    fontScale: 1,
    includeForks: false,
    revealAfterDownload: false,
    channels: defaultChannels()
  };
}

function init() {
  const d = defaults();
  try {
    const raw = fs.readFileSync(filePath(), 'utf8');
    const saved = JSON.parse(raw);
    cache = Object.assign(d, saved);
    // 通道列表为空（历史脏数据）时回落到默认
    if (!Array.isArray(cache.channels) || cache.channels.length === 0) cache.channels = d.channels;
  } catch (_) {
    cache = d;
    save();
  }
  return cache;
}

function get() {
  if (!cache) init();
  return cache;
}

function save() {
  try {
    fs.mkdirSync(path.dirname(filePath()), { recursive: true });
    fs.writeFileSync(filePath(), JSON.stringify(cache, null, 2), 'utf8');
  } catch (e) {
    console.error('[store] 保存设置失败', e);
  }
}

function patch(p) {
  cache = Object.assign(get(), p);
  save();
  return cache;
}

// 实际参与下载的通道（保持列表顺序）
function activeChannels() {
  return get().channels.filter((c) => c.enabled);
}

function ensureDownloadDir() {
  const dir = get().downloadDir;
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

module.exports = {
  init, get, patch, save, activeChannels, ensureDownloadDir, defaultChannels, filePath
};
