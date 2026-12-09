// 下载内核：镜像按序试、流式写盘、实时速度、失败自动换道（与 macOS 版同策略）
// 调用时机：用户点「下载所选文件」时 new Downloader() 并 start()；进度通过 EventEmitter 上抛
const { EventEmitter } = require('events');
const https = require('https');
const http = require('http');
const fs = require('fs');
const path = require('path');

const STALL_MS = 12000;   // 12 秒无数据判定卡死
const TICK_MS = 400;      // 进度/速度刷新间隔

class Downloader extends EventEmitter {
  constructor() {
    super();
    this.reset();
  }

  reset() {
    this.state = 'idle';
    this.name = '';
    this.dir = '';
    this.total = 0;
    this.received = 0;
    this.speed = 0;
    this.channel = '';
    this.tried = [];
    this.attempt = 0;
    this.candidates = [];
    this.part = null;
    this.fd = null;
    this.req = null;
    this.timer = null;
    this.finalPath = null;
    this.message = '';
    this.cancelled = false;
    this.attemptActive = false;
    this.lastDataAt = Date.now();
    this.lastTickAt = Date.now();
    this.lastTickBytes = 0;
  }

  /** payload: {name, size, candidates:[{name,url}], dir} */
  start({ name, size, candidates, dir }) {
    this.reset();
    this.name = String(name || 'download.bin');
    this.total = Number(size) || 0;
    this.candidates = Array.isArray(candidates) ? candidates.slice() : [];
    this.dir = dir;
    this.state = 'downloading';
    this.emitProgress();
    if (!this.candidates.length) {
      this.fail('没有启用任何下载通道：请在「设置 → 下载通道」里启用至少一个');
      return;
    }
    this.next(0);
  }

  cancel() {
    this.cancelled = true;
    this.stopTimer();
    this.closeAttempt();
    this.cleanupPart();
    this.state = 'idle';
    this.received = 0;
    this.speed = 0;
    this.channel = '';
    this.emitProgress();
  }

  // ── 单次尝试 ───────────────────────────────────────────────
  next(index) {
    if (this.cancelled) return;
    if (index >= this.candidates.length) {
      const detail = this.tried.length ? '：' + this.tried.join('、') : '';
      this.fail('所有下载通道均失败' + detail);
      return;
    }
    this.attempt = index;
    const cand = this.candidates[index];
    this.channel = cand.name;
    this.received = 0;
    this.speed = 0;
    this.lastTickBytes = 0;
    this.lastTickAt = Date.now();
    this.lastDataAt = Date.now();
    this.attemptActive = true;

    try {
      this.openPart();
    } catch (e) {
      this.fail('无法写入下载目录：' + e.message);
      return;
    }

    this.emitProgress();
    this.request(cand.url, 0, 0);
    this.startTimer();
  }

  openPart() {
    this.closeAttempt(true);
    fs.mkdirSync(this.dir, { recursive: true });
    this.part = path.join(this.dir, `.${this.name}.ghpart`);
    try { fs.unlinkSync(this.part); } catch (_) { /* 不存在即忽略 */ }
    this.fd = fs.openSync(this.part, 'w');
  }

  request(url, depth, redirects) {
    if (this.cancelled || !this.attemptActive) return;
    let u;
    try { u = new URL(url); } catch (_) { return this.attemptFail('地址非法'); }
    const mod = u.protocol === 'http:' ? http : https;

    const req = mod.get(u, {
      headers: {
        'User-Agent': 'GHMirror/1.1 (Windows)',
        Accept: '*/*'
      }
    }, (res) => {
      // 跟随重定向（GitHub 资产会 302 到 objects.githubusercontent.com）
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        res.resume();
        if (redirects >= 6) return this.attemptFail('重定向过多');
        let nextUrl;
        try { nextUrl = new URL(res.headers.location, u).toString(); } catch (_) { return this.attemptFail('重定向地址非法'); }
        return this.request(nextUrl, depth + 1, redirects + 1);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        res.resume();
        return this.attemptFail(`HTTP ${res.statusCode}`);
      }
      const len = Number(res.headers['content-length'] || 0);
      if (len > 0) this.total = len;
      this.lastDataAt = Date.now();

      res.on('data', (chunk) => {
        if (this.cancelled || !this.attemptActive) return;
        try {
          if (this.fd !== null) fs.writeSync(this.fd, chunk);
        } catch (e) {
          return this.attemptFail('写盘失败：' + e.message);
        }
        this.received += chunk.length;
        this.lastDataAt = Date.now();
      });
      res.on('end', () => this.completeAttempt());
      res.on('error', (e) => this.attemptFail(e.message || '连接中断'));
      res.on('aborted', () => this.attemptFail('连接被中断'));
    });

    this.req = req;
    req.setTimeout(30000, () => req.destroy(new Error('30 秒无响应')));
    req.on('error', (e) => {
      if (!this.cancelled) this.attemptFail(e.message || '网络错误');
    });
  }

  completeAttempt() {
    if (!this.attemptActive) return;
    this.attemptActive = false;
    if (this.total > 0 && this.received < this.total) {
      return this.attemptFail(`文件不完整 ${formatBytes(this.received)}/${formatBytes(this.total)}`);
    }
    this.finalize();
  }

  attemptFail(reason) {
    if (!this.attemptActive || this.cancelled) return;
    this.attemptActive = false;
    this.tried.push(`${this.channel}（${reason}）`);
    this.closeAttempt();
    this.cleanupPart();
    this.emitProgress();
    // 换下一条通道
    setTimeout(() => this.next(this.attempt + 1), 150);
  }

  closeAttempt(keepPart) {
    if (this.req) {
      try { this.req.destroy(); } catch (_) { /* 已关闭 */ }
      this.req = null;
    }
    if (this.fd !== null) {
      try { fs.closeSync(this.fd); } catch (_) { /* 已关闭 */ }
      this.fd = null;
    }
    if (!keepPart) { /* 分片由 cleanupPart 处理 */ }
  }

  cleanupPart() {
    if (this.part) {
      try { fs.unlinkSync(this.part); } catch (_) { /* 不存在即忽略 */ }
    }
  }

  // ── 计时器：速度与卡死检测 ─────────────────────────────────
  startTimer() {
    this.stopTimer();
    this.timer = setInterval(() => this.tick(), TICK_MS);
  }

  stopTimer() {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
  }

  tick() {
    if (this.state !== 'downloading') return;
    const now = Date.now();
    const dt = Math.max(0.001, (now - this.lastTickAt) / 1000);
    this.lastTickAt = now;
    const delta = this.received - this.lastTickBytes;
    this.lastTickBytes = this.received;
    const inst = delta / dt;
    this.speed = this.speed <= 0 ? inst : this.speed * 0.55 + inst * 0.45;
    if (inst <= 0) this.speed *= 0.8;

    if (now - this.lastDataAt > STALL_MS) {
      return this.attemptFail('无数据传输');
    }
    this.emitProgress();
  }

  // ── 落盘 ──────────────────────────────────────────────────
  finalize() {
    this.stopTimer();
    this.closeAttempt(true);
    const dest = uniquePath(this.dir, this.name);
    try {
      fs.renameSync(this.part, dest);
    } catch (e) {
      this.part = null;
      this.fail('保存文件失败：' + e.message);
      return;
    }
    this.part = null;
    this.finalPath = dest;
    if (!this.total) this.total = this.received;
    this.received = this.total;
    this.speed = 0;
    this.state = 'finished';
    this.emitProgress();
  }

  fail(message) {
    this.stopTimer();
    this.closeAttempt();
    this.cleanupPart();
    this.state = 'failed';
    this.message = message;
    this.speed = 0;
    this.emitProgress();
  }

  emitProgress() {
    this.emit('progress', {
      state: this.state,
      name: this.name,
      received: this.received,
      total: this.total,
      speed: this.speed,
      channel: this.channel,
      tried: this.tried.slice(),
      path: this.finalPath,
      message: this.message
    });
  }
}

/** 同名文件已存在时追加 (1)、(2)… */
function uniquePath(dir, name) {
  const p = path.join(dir, name);
  if (!fs.existsSync(p)) return p;
  const ext = path.extname(name);
  const base = ext ? name.slice(0, -ext.length) : name;
  for (let i = 1; i < 500; i++) {
    const cand = path.join(dir, `${base} (${i})${ext}`);
    if (!fs.existsSync(cand)) return cand;
  }
  return path.join(dir, `${base}-${Date.now()}${ext || '.bin'}`);
}

function formatBytes(v) {
  const n = Math.max(0, Number(v) || 0);
  if (n < 1024) return `${n.toFixed(0)} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
  if (n < 1024 * 1024 * 1024) return `${(n / 1024 / 1024).toFixed(1)} MB`;
  return `${(n / 1024 / 1024 / 1024).toFixed(2)} GB`;
}

module.exports = { Downloader, uniquePath, formatBytes };
