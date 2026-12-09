// 通道拼接与候选列表（纯函数，便于单测）
// 调用时机：每次开始下载前由 downloader 调用，生成按优先级排好的候选地址

/**
 * 把 GitHub 原始下载地址按通道前缀拼接
 * prefix 为空 = GitHub 直连
 */
function wrap(channel, rawUrl) {
  if (!channel || !channel.prefix) return rawUrl;
  return channel.prefix + rawUrl;
}

/** 生成候选列表：[{name, url}]，顺序即优先级 */
function candidates(channels, rawUrl) {
  return (channels || []).filter((c) => c && c.enabled !== false).map((c) => ({
    name: c.name,
    url: wrap(c, rawUrl)
  }));
}

/** 校验并规范化用户填的前缀：必须 http(s)://，自动补末尾 / */
function normalizePrefix(input) {
  let p = String(input || '').trim();
  if (!p) return { error: '前缀不能为空' };
  const lower = p.toLowerCase();
  if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
    return { error: '前缀必须以 http:// 或 https:// 开头' };
  }
  if (!p.endsWith('/')) p += '/';
  return { value: p };
}

module.exports = { wrap, candidates, normalizePrefix };
