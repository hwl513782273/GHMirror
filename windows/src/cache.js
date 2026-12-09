// 缓存统计与清理：Electron 会话缓存 + 未完成的下载分片
// 调用时机：打开设置面板、点「清除缓存」时
const fs = require('fs');
const path = require('path');

/** 扫描下载目录里的 .ghpart 残留 */
function scanParts(dir) {
  let bytes = 0;
  let count = 0;
  try {
    for (const name of fs.readdirSync(dir)) {
      if (name.startsWith('.') && name.endsWith('.ghpart')) {
        try {
          bytes += fs.statSync(path.join(dir, name)).size;
          count += 1;
        } catch (_) { /* 文件刚消失，忽略 */ }
      }
    }
  } catch (_) { /* 目录不存在 */ }
  return { bytes, count };
}

async function stats(session, dir) {
  let http = 0;
  try { http = await session.getCacheSize(); } catch (_) { http = 0; }
  const parts = scanParts(dir);
  return {
    http,
    parts: parts.bytes,
    partCount: parts.count,
    total: http + parts.bytes
  };
}

async function clear(session, dir) {
  const before = await stats(session, dir);
  try { await session.clearCache(); } catch (_) { /* 忽略 */ }
  try {
    for (const name of fs.readdirSync(dir)) {
      if (name.startsWith('.') && name.endsWith('.ghpart')) {
        try { fs.unlinkSync(path.join(dir, name)); } catch (_) { /* 占用中则跳过 */ }
      }
    }
  } catch (_) { /* 目录不存在 */ }
  const after = await stats(session, dir);
  return { freed: Math.max(0, before.total - after.total), before, after };
}

module.exports = { stats, clear, scanParts };
