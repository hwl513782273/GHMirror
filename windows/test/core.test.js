// 核心逻辑单测（不依赖 Electron）：通道拼接、输入解析、附件推断、文件名去重
// 调用时机：npm test / CI
const test = require('node:test');
const assert = require('node:assert');

const channels = require('../src/channels');
const assetmeta = require('../src/assetmeta');
const { uniquePath, formatBytes } = require('../src/downloader');
const path = require('path');
const fs = require('fs');
const os = require('os');

// ── 通道 ────────────────────────────────────────────────
test('通道拼接：加前缀与直连', () => {
  const fast = { name: 'ghfast.top', prefix: 'https://ghfast.top/', enabled: true };
  const direct = { name: '直连', prefix: '', enabled: true };
  const raw = 'https://github.com/a/b/releases/download/v1/x.zip';
  assert.strictEqual(channels.wrap(fast, raw), 'https://ghfast.top/' + raw);
  assert.strictEqual(channels.wrap(direct, raw), raw);
});

test('候选列表：按顺序、跳过停用', () => {
  const list = [
    { name: 'A', prefix: 'https://a/', enabled: true },
    { name: 'B', prefix: 'https://b/', enabled: false },
    { name: 'C', prefix: '', enabled: true }
  ];
  const cands = channels.candidates(list, 'https://github.com/x');
  assert.deepStrictEqual(cands.map((c) => c.name), ['A', 'C']);
  assert.strictEqual(cands[1].url, 'https://github.com/x');
});

test('前缀规范化：补斜杠 / 拒绝非法 / 空值报错', () => {
  assert.deepStrictEqual(channels.normalizePrefix('https://ghproxy.net'), { value: 'https://ghproxy.net/' });
  assert.ok(channels.normalizePrefix('ftp://x').error);
  assert.ok(channels.normalizePrefix('   ').error);
  assert.strictEqual(channels.normalizePrefix('http://h/').value, 'http://h/');
});

// ── 附件类型与优先级 ─────────────────────────────────────
test('类型标签：常见后缀 + 长扩展名回落 FILE', () => {
  assert.strictEqual(assetmeta.kindLabel('App.dmg'), 'DMG');
  assert.strictEqual(assetmeta.kindLabel('app-1.0.zip'), 'ZIP');
  assert.strictEqual(assetmeta.kindLabel('setup.exe'), 'EXE');
  assert.strictEqual(assetmeta.kindLabel('asc_7.15.0_linux_amd64'), 'FILE');
});

test('优先级：DMG 最前、校验文件垫底、Windows exe 提前', () => {
  const dmg = assetmeta.priority('App.dmg', true);
  const zip = assetmeta.priority('App.zip', true);
  const sha = assetmeta.priority('App.sha256', true);
  const exe = assetmeta.priority('App-Setup.exe', false);
  assert.ok(dmg < zip, 'DMG 应优先于 ZIP');
  assert.ok(zip < sha, 'ZIP 应优先于校验文件');
  assert.ok(exe < sha, 'exe 应优先于校验文件');
});

// ── 系统要求推断 ────────────────────────────────────────
test('版本：从 Release 说明取 requires macOS 12', () => {
  const m = assetmeta.inspect('IINA.v1.5.2.dmg', 'IINA 1.5.2 requires macOS 12 Monterey for both Intel and Apple Silicon Macs.', 'arm64');
  assert.strictEqual(m.versionChip, 'macOS 12+');
  assert.strictEqual(m.hasVersion, true);
  assert.strictEqual(m.archChip, 'universal');
});

test('版本：不把「兼容 macOS 27」误判为最低要求', () => {
  const m = assetmeta.inspect('MonitorControl.4.4.0.dmg', 'This is a maintenance update addressing compatibility issues with macOS 27 Golden Gate.', 'arm64');
  assert.strictEqual(m.versionChip, 'macOS');
  assert.strictEqual(m.hasVersion, false);
});

test('版本：多个命中取最小值', () => {
  const m = assetmeta.inspect('X.dmg', 'Requires macOS 12. Recommended on macOS 13 or later.', 'arm64');
  assert.strictEqual(m.versionChip, 'macOS 12+');
});

test('平台：裸二进制靠关键词识别', () => {
  assert.strictEqual(assetmeta.inspect('asc_7.15.0_linux_amd64', null, 'x64').versionChip, 'Linux');
  assert.strictEqual(assetmeta.inspect('asc_7.15.0_macos_arm64', null, 'arm64').versionChip, 'macOS');
  assert.strictEqual(assetmeta.inspect('asc_7.15.0_windows_amd64.exe', null, 'x64').versionChip, 'Windows');
});

test('校验文件不标注系统要求', () => {
  const m = assetmeta.inspect('SHA256SUMS.txt', 'requires macOS 12', 'arm64');
  assert.strictEqual(m.versionChip, null);
  assert.ok(m.tooltip.includes('校验'));
});

// ── 文件落盘 ────────────────────────────────────────────
test('同名文件自动追加序号', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ghmirror-test-'));
  const p1 = uniquePath(dir, 'a.dmg');
  assert.strictEqual(path.basename(p1), 'a.dmg');
  fs.writeFileSync(p1, 'x');
  const p2 = uniquePath(dir, 'a.dmg');
  assert.strictEqual(path.basename(p2), 'a (1).dmg');
  fs.writeFileSync(p2, 'x');
  assert.strictEqual(path.basename(uniquePath(dir, 'a.dmg')), 'a (2).dmg');
});

test('字节格式化', () => {
  assert.strictEqual(formatBytes(512), '512 B');
  assert.strictEqual(formatBytes(1536), '1.5 KB');
  assert.strictEqual(formatBytes(8 * 1024 * 1024), '8.0 MB');
});
