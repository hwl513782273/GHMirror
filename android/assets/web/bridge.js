// Android 桥接层：把桌面的 Electron IPC（window.api 返回 Promise）映射到 Java @JavascriptInterface
// 调用时机：必须在 app.js 之前加载；app.js 只认 window.api，不关心底层是 Electron 还是 Android
(function () {
  const pending = new Map();
  let seq = 1;

  // Java 侧统一通过 __bridgeResolve(id, jsonObject) 回传异步结果
  window.__bridgeResolve = function (id, json) {
    const cb = pending.get(id);
    if (!cb) return;
    pending.delete(id);
    try { cb(json); } catch (e) { cb({ error: String(e) }); }
  };

  function ask(method, payload) {
    return new Promise((resolve) => {
      const id = seq++;
      pending.set(id, resolve);
      const arg = payload === null || payload === undefined ? '' : JSON.stringify(payload);
      try {
        window.Android[method](id, arg);
      } catch (e) {
        pending.delete(id);
        resolve({ error: '桥接调用失败：' + e });
      }
    });
  }

  const sync = (fn, fallback) => { try { return fn(); } catch (e) { return fallback; } };

  window.api = {
    // 能力声明：Android 不能选目录（固定写系统「下载/GHMirror」）
    capabilities: { chooseDir: false, reveal: true, platform: 'android' },

    getSettings: () => sync(() => JSON.parse(Android.getSettings()), {}),
    patchSettings: (p) => sync(() => JSON.parse(Android.patchSettings(JSON.stringify(p || {}))), {}),

    addChannel: (name, prefix) =>
      sync(() => JSON.parse(Android.addChannel(JSON.stringify({ name, prefix }))), { error: '桥接失败' }),
    removeChannel: (id) => sync(() => JSON.parse(Android.removeChannel(id)), { error: '桥接失败' }),
    moveChannel: (id, dir) =>
      sync(() => JSON.parse(Android.moveChannel(JSON.stringify({ id, dir }))), { error: '桥接失败' }),
    toggleChannel: (id, enabled) =>
      sync(() => JSON.parse(Android.toggleChannel(JSON.stringify({ id, enabled }))), { error: '桥接失败' }),

    search: (raw) => ask('search', raw),
    releases: (owner, name) => ask('releases', { owner, name }),
    userRepos: (login) => ask('userRepos', { login }),   // 必须传对象：标量会被 JSON.stringify 加引号，Java 端会拿到 "\"iina\""

    startDownload: (payload) => ask('startDownload', payload),
    cancelDownload: () => ask('cancelDownload', null),
    revealFile: (path) => ask('revealFile', path),
    openFile: (path) => ask('revealFile', path),

    chooseDir: () => Promise.resolve({ canceled: true }),
    openDir: () => ask('openDir', null),

    cacheStats: () => sync(() => JSON.parse(Android.cacheStats()), { total: 0, http: 0, parts: 0, partCount: 0 }),
    clearCache: () => sync(() => JSON.parse(Android.clearCache()), { freed: 0, after: { total: 0, http: 0, parts: 0, partCount: 0 } }),
    appInfo: () => sync(() => JSON.parse(Android.appInfo()), {}),
    openExternal: (url) => ask('openExternal', url),
    openRepo: () => ask('openExternal', 'https://github.com/hwl513782273/GHMirror'),
    copyText: (t) => { try { Android.copyText(String(t)); } catch (e) { /* 忽略 */ } },
    debugLog: (p) => { try { Android.log(JSON.stringify(p)); } catch (e) { /* 忽略 */ } },

    onProgress: (cb) => { window.__onProgress = cb; },
    onAutoSearch: (cb) => { window.__onAutoSearch = cb; },
    onOpenSettings: (cb) => { window.__onOpenSettings = cb; },
    onOpenAbout: (cb) => { window.__onOpenAbout = cb; },
    onAutoDownload: (cb) => { window.__onAutoDownload = cb; }
  };
})();
