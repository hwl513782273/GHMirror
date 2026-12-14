// 网页版桥接层：把桌面 Electron / Android 的 window.api 换成浏览器 fetch + localStorage
// 调用时机：必须在 app.js 之前加载。全部接口返回 Promise（与桌面版一致），app.js 无需感知平台。
//
// 关键差异（必须让用户知道）：
//   1. 下载不能自己流式接收 —— GitHub 资产与镜像站不返回 CORS 头，fetch 读不到字节流。
//      所以「下载」= 把拼接好的镜像地址交给浏览器/系统，由 Safari 自己的下载器接盘（落到「文件」App）。
//   2. 通道自动换道在网页版做不到（无法感知下载失败），改为展示当前通道名 + 失败时可手动换通道。
(function () {
  const KEY = 'ghmirror-web-settings';

  const defaultChannels = () => ([
    { id: 'ghfast', name: 'ghfast.top', prefix: 'https://ghfast.top/', enabled: true, builtin: true },
    { id: 'ghproxy', name: 'gh-proxy.com', prefix: 'https://gh-proxy.com/', enabled: true, builtin: true },
    { id: 'ghnet', name: 'ghproxy.net', prefix: 'https://ghproxy.net/', enabled: true, builtin: true },
    { id: 'direct', name: 'GitHub 直连', prefix: '', enabled: true, builtin: true }
  ]);

  function defaults() {
    return {
      token: '',
      fontScale: 1,
      includeForks: false,
      revealAfterDownload: false,
      channels: defaultChannels()
    };
  }

  function load() {
    try {
      const raw = localStorage.getItem(KEY);
      if (!raw) return defaults();
      const s = JSON.parse(raw);
      const base = defaults();
      if (!Array.isArray(s.channels) || s.channels.length === 0) s.channels = base.channels;
      return Object.assign(base, s);
    } catch (e) {
      return defaults();
    }
  }

  let settings = load();

  function save() {
    try {
      localStorage.setItem(KEY, JSON.stringify(settings));
    } catch (e) {
      /* 隐私模式下可能失败，忽略 */
    }
  }

  function authHeaders() {
    const h = {
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28'
    };
    if (settings.token) h.Authorization = 'Bearer ' + settings.token;
    return h;
  }

  /**
   * 带降级的 fetch：
   * 某些浏览器/代理会因自定义头（X-GitHub-Api-Version / Authorization）导致预检失败，
   * 因此按「完整头 → 仅 Accept → 完全默认」逐级重试，并把真实错误带出来。
   */
  async function ghFetch(url) {
    const attempts = [];
    const full = authHeaders();
    attempts.push(full);
    attempts.push({ Accept: 'application/vnd.github+json' });
    attempts.push(null);
    let lastErr = null;
    for (const h of attempts) {
      try {
        return await fetch(url, h ? { headers: h } : undefined);
      } catch (e) {
        lastErr = e;
      }
    }
    throw new Error('网络不可达：' + (lastErr && lastErr.message ? lastErr.message : 'fetch 被拦截'));
  }

  async function gh(path) {
    const res = await ghFetch('https://api.github.com' + path);
    const rate = {
      remaining: res.headers.get('x-ratelimit-remaining') === null ? -1 : Number(res.headers.get('x-ratelimit-remaining')),
      limit: res.headers.get('x-ratelimit-limit') === null ? -1 : Number(res.headers.get('x-ratelimit-limit'))
    };
    if (res.status === 403 || res.status === 429) {
      throw new Error('GitHub API 速率已达上限（未登录 60 次/小时、搜索 10 次/分钟）。可在设置里填 Personal Access Token 后重试。');
    }
    if (res.status === 404) throw new Error('仓库或版本不存在（404）');
    if (res.status === 401) throw new Error('Token 无效（401），请检查设置里的 Personal Access Token');
    if (!res.ok) throw new Error('GitHub 返回错误状态码 ' + res.status);
    return { json: await res.json(), rate };
  }

  /** 输入解析：owner/repo、GitHub 链接、关键词（与桌面版同口径） */
  function parseInput(raw) {
    const s = String(raw || '').trim();
    if (!s) return null;
    const stripGit = (t) => (t.endsWith('.git') ? t.slice(0, -4) : t);
    const isToken = (t) => t.length > 0 && t.length <= 100 && /^[A-Za-z0-9._-]+$/.test(t);

    if (s.includes('://') || /^github\.com\//i.test(s) || /^www\.github\.com\//i.test(s)) {
      let t = s;
      if (!t.includes('://')) t = 'https://' + t;
      try {
        const u = new URL(t);
        if ((u.hostname || '').toLowerCase().endsWith('github.com')) {
          const parts = u.pathname.split('/').filter(Boolean);
          if (parts.length >= 2) return { kind: 'repo', owner: parts[0], name: stripGit(parts[1]) };
          if (parts.length === 1) return { kind: 'query', query: parts[0] };
        }
      } catch (e) { /* 落到关键词 */ }
    }

    const segs = s.split('/');
    if (segs.length === 2 && isToken(segs[0]) && isToken(segs[1])) {
      return { kind: 'repo', owner: segs[0], name: stripGit(segs[1]) };
    }
    return { kind: 'query', query: s };
  }

  const meta = (name, body) => (window.AssetMeta ? window.AssetMeta.inspect(name, body, 'arm64') : {});

  async function searchRepos(raw) {
    const parsed = parseInput(raw);
    if (!parsed) return { error: '请输入仓库或关键词' };

    if (parsed.kind === 'repo') {
      try {
        const r = await gh(`/repos/${encodeURIComponent(parsed.owner)}/${encodeURIComponent(parsed.name)}`);
        return {
          mode: 'repo',
          repos: [r.json],
          total: 1,
          rate: r.rate,
          status: `已定位仓库 ${parsed.owner}/${parsed.name}`
        };
      } catch (e) {
        // 精确坐标失败退回关键词，避免直接撞死
        const kw = `${parsed.owner}/${parsed.name}`;
        const q = settings.includeForks ? `${kw} fork:true` : kw;
        const r = await gh(`/search/repositories?q=${encodeURIComponent(q)}&sort=stars&order=desc&per_page=50`);
        const repos = (r.json.items || []).slice().sort((a, b) => (b.stargazers_count || 0) - (a.stargazers_count || 0));
        return {
          mode: 'query',
          repos,
          total: r.json.total_count || repos.length,
          rate: r.rate,
          status: repos.length ? '精确匹配失败，显示相近结果' : `未找到仓库 ${kw}`
        };
      }
    }

    const q = settings.includeForks ? `${parsed.query} fork:true` : parsed.query;
    const r = await gh(`/search/repositories?q=${encodeURIComponent(q)}&sort=stars&order=desc&per_page=50`);
    const repos = (r.json.items || []).slice().sort((a, b) => (b.stargazers_count || 0) - (a.stargazers_count || 0));
    const total = r.json.total_count || repos.length;
    return {
      mode: 'query',
      repos,
      total,
      rate: r.rate,
      status: repos.length
        ? `共 ${total} 个结果，已按 Star 降序${settings.includeForks ? '（已包含 Fork）' : ''}`
        : `没有找到与「${parsed.query}」匹配的仓库`
    };
  }

  async function releases(owner, name) {
    const r = await gh(`/repos/${encodeURIComponent(owner)}/${encodeURIComponent(name)}/releases?per_page=30`);
    const list = (Array.isArray(r.json) ? r.json : []).filter((x) => !x.draft).map((rel) => {
      const body = rel.body || '';
      return Object.assign({}, rel, {
        assets: (rel.assets || []).map((a) => Object.assign({}, a, { meta: meta(a.name, body) }))
      });
    });
    return { releases: list, rate: r.rate };
  }

  /** 取第一条启用通道拼接地址 */
  function wrapWithChannel(rawUrl, channelId) {
    const list = settings.channels || [];
    let ch = channelId ? list.find((c) => c.id === channelId && c.enabled) : list.find((c) => c.enabled);
    if (!ch) ch = { name: 'GitHub 直连', prefix: '' };
    return { name: ch.name, prefix: ch.prefix || '', url: (ch.prefix || '') + rawUrl };
  }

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

  window.api = {
    // openDir / chooseDir 在网页版没有意义；systemDownload=true 让界面换一套下载文案
    capabilities: { chooseDir: false, openDir: false, systemDownload: true, platform: 'web', channelPicker: true },

    getSettings: () => Promise.resolve(Object.assign({
      downloadDir: '交给系统「文件」App',
      version: '1.1.0'
    }, settings, { channels: settings.channels.map((c) => Object.assign({}, c)) })),

    patchSettings: (patch) => {
      Object.assign(settings, patch || {});
      save();
      return Promise.resolve(settings);
    },

    addChannel: (name, prefix) => {
      const norm = normalizePrefix(prefix);
      if (norm.error) return Promise.resolve({ error: norm.error });
      if ((settings.channels || []).some((c) => (c.prefix || '').toLowerCase() === norm.value.toLowerCase())) {
        return Promise.resolve({ error: '这个镜像已经在列表里了' });
      }
      let host = '';
      try { host = new URL(norm.value).hostname; } catch (e) { host = ''; }
      const list = (settings.channels || []).concat([{
        id: 'custom-' + Date.now(),
        name: String(name || '').trim() || host || norm.value,
        prefix: norm.value,
        enabled: true,
        builtin: false
      }]);
      settings.channels = list;
      save();
      return Promise.resolve({ ok: true, channels: list });
    },

    removeChannel: (id) => {
      const list = settings.channels || [];
      const target = list.find((c) => c.id === id);
      if (!target || target.builtin) return Promise.resolve({ error: '内置通道不能删除（可停用）' });
      settings.channels = list.filter((c) => c.id !== id);
      save();
      return Promise.resolve({ ok: true, channels: settings.channels });
    },

    moveChannel: (id, dir) => {
      const list = (settings.channels || []).slice();
      const i = list.findIndex((c) => c.id === id);
      const j = i + (dir === 'up' ? -1 : 1);
      if (i >= 0 && j >= 0 && j < list.length) {
        const t = list[i];
        list[i] = list[j];
        list[j] = t;
      }
      settings.channels = list;
      save();
      return Promise.resolve({ ok: true, channels: list });
    },

    toggleChannel: (id, enabled) => {
      settings.channels = (settings.channels || []).map((c) => (c.id === id ? Object.assign({}, c, { enabled: !!enabled }) : c));
      save();
      return Promise.resolve({ ok: true, channels: settings.channels });
    },

    search: (raw) => searchRepos(raw).catch((e) => ({ error: e.message || String(e) })),
    releases: (owner, name) => releases(owner, name).catch((e) => ({ error: e.message || String(e) })),

    /** 某用户公开项目（最近更新前 100 个）：点用户名时调用 */
    userRepos: (login) => gh(`/users/${encodeURIComponent(login)}/repos?sort=updated&direction=desc&per_page=100&type=owner`)
      .then((r) => ({ repos: Array.isArray(r.json) ? r.json : [], rate: r.rate }))
      .catch((e) => ({ error: e.message || String(e) })),

    /**
     * 网页版下载：把镜像地址交给系统。
     * 不用 fetch 流式接收，是因为 GitHub 资产与镜像站都没有 CORS 头，浏览器读不到字节。
     */
    startDownload: ({ name, url, channelId }) => {
      const ch = wrapWithChannel(url, channelId);
      try {
        const a = document.createElement('a');
        a.href = ch.url;
        a.rel = 'noopener';
        a.target = '_blank';
        document.body.appendChild(a);
        a.click();
        a.remove();
      } catch (e) {
        return Promise.resolve({ error: '无法唤起下载：' + e.message });
      }
      return Promise.resolve({ ok: true, channel: ch.name, systemDownload: true });
    },

    cancelDownload: () => Promise.resolve({ error: '网页版由系统接管下载，请在浏览器的下载列表中取消' }),

    // 浏览器没有本地下载目录概念
    chooseDir: () => Promise.resolve({ canceled: true }),
    openDir: () => Promise.resolve({ ok: false }),
    revealFile: () => Promise.resolve({ ok: false }),
    openFile: () => Promise.resolve({ ok: false }),

    cacheStats: () => Promise.resolve({ http: 0, parts: 0, partCount: 0, total: 0 }),
    clearCache: () => Promise.resolve({ freed: 0, before: { total: 0 }, after: { http: 0, parts: 0, partCount: 0, total: 0 } }),

    appInfo: () => Promise.resolve({
      version: '1.1.0',
      name: 'GitHub 镜像下载器',
      platform: 'web',
      web: navigator.userAgent,
      copyright: 'Copyright © 2026 banqiu. Released under the MIT License.'
    }),

    openExternal: (url) => {
      try {
        const u = new URL(url);
        if (u.protocol === 'https:' && u.hostname.endsWith('github.com')) {
          window.open(u.toString(), '_blank', 'noopener');
          return Promise.resolve({ ok: true });
        }
      } catch (e) { /* 忽略 */ }
      return Promise.resolve({ error: '仅支持打开 github.com 链接' });
    },
    openRepo: () => Promise.resolve({ ok: true }),

    copyText: (t) => {
      try {
        if (navigator.clipboard) navigator.clipboard.writeText(String(t));
      } catch (e) { /* 忽略 */ }
    },
    debugLog: () => {},

    // 网页版没有主进程推送，这些注册函数保留空实现，保证 app.js 不用改
    onProgress: () => {},
    onAutoSearch: () => {},
    onOpenSettings: () => {},
    onOpenAbout: () => {},
    onAutoDownload: () => {}
  };
})();
