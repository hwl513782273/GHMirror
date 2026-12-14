// 渲染进程主逻辑：状态管理 + 视图重建（无框架，纯 DOM）
// 调用时机：index.html 加载后立即执行；所有交互通过 event delegation 处理

let AUTODL = false;   // 验收用：自动下载首个 DMG

const S = {
  settings: null,
  repos: [],
  userMode: null,   // 非空 = 当前列表是某用户的公开项目
  saved: null,      // 进用户页前的搜索现场（repos/selectedId/status）
  selectedId: null,
  releases: [],
  releaseIdx: 0,
  assetId: null,
  searching: false,
  loadingReleases: false,
  status: '',
  statusError: false,
  quota: null,
  dl: null,
  cache: null,
  dlKey: ''
};

const $ = (sel) => document.querySelector(sel);
const el = (id) => document.getElementById(id);

// ── 工具 ───────────────────────────────────────────────
function esc(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

const fmt = {
  bytes(v) {
    const n = Math.max(0, Number(v) || 0);
    if (n < 1024) return `${n.toFixed(0)} B`;
    if (n < 1048576) return `${(n / 1024).toFixed(1)} KB`;
    if (n < 1073741824) return `${(n / 1048576).toFixed(1)} MB`;
    return `${(n / 1073741824).toFixed(2)} GB`;
  },
  speed(v) {
    const n = Math.max(0, Number(v) || 0);
    if (n < 1024) return `${n.toFixed(0)} B/s`;
    if (n < 1048576) return `${(n / 1024).toFixed(1)} KB/s`;
    return `${(n / 1048576).toFixed(1)} MB/s`;
  },
  stars(n) {
    const v = Number(n) || 0;
    if (v >= 10000) return `${(v / 1000).toFixed(1)}k`;
    if (v >= 1000) return `${(v / 1000).toFixed(2)}k`;
    return String(v);
  },
  eta(remain, bps) {
    if (!bps || bps < 512) return '--:--';
    const s = Math.floor(Math.max(0, remain) / bps);
    if (s >= 3600) return `${Math.floor(s / 3600)}:${String(Math.floor((s % 3600) / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
    return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
  }
};

// ── 错误捕获（渲染层异常不能静默）─────────────────────
function logEvent(kind, data) {
  try { window.api.debugLog(Object.assign({ t: new Date().toISOString(), kind }, data || {})); } catch (_) { /* 忽略 */ }
}
window.addEventListener('error', (e) => {
  logEvent('error', { message: String(e.message), stack: e.error && e.error.stack, file: e.filename, line: e.lineno });
  setStatus('界面异常：' + e.message, true);
});
window.addEventListener('unhandledrejection', (e) => {
  const r = e.reason;
  logEvent('rejection', { message: String((r && r.message) || r), stack: r && r.stack });
  setStatus('界面异常：' + ((r && r.message) || r), true);
});

// ── 初始化 ─────────────────────────────────────────────
async function init() {
  S.settings = await window.api.getSettings();
  applyScale(S.settings.fontScale);
  el('ver-chip').textContent = 'v' + S.settings.version;
  el('chk-forks').checked = !!S.settings.includeForks;
  el('dirpath').textContent = S.settings.downloadDir;
  el('dirpath').title = S.settings.downloadDir;
  // 网页版：没有本地下载目录，整条底栏隐藏
  if (window.api.capabilities && window.api.capabilities.systemDownload) {
    const bottom = document.querySelector('.bottom');
    if (bottom) bottom.style.display = 'none';
  }
  // Android 固定写「下载/GHMirror」，没有选目录能力时去掉按钮
  if (!(window.api.capabilities && window.api.capabilities.chooseDir)) {
    const b = el('btn-choose-dir');
    if (b && b.parentNode) b.parentNode.removeChild(b);
  }
  renderRepos();
  renderDetail();

  window.api.onProgress((p) => {
    S.dl = p;
    renderDownloadBar(p);
  });

  window.api.onAutoSearch((q) => {
    el('q').value = q;
    doSearch();
  });
  window.api.onOpenSettings(() => openSettings());
  window.api.onOpenAbout(() => openAbout());

  // 深链：?q=owner/repo 直接搜索（也方便自动化验收）
  try {
    const q = new URLSearchParams(location.search).get('q');
    if (q) {
      el('q').value = q;
      doSearch();
    }
    // 深链：?u=login 直接打开该用户公开项目（验收与分享用）
    const u = new URLSearchParams(location.search).get('u');
    if (u) { setTimeout(() => openUser(u), 300); }
  } catch (e) { /* 忽略 */ }
  window.api.onAutoDownload(() => { AUTODL = true; maybeAutoDownload(); });
}

function applyScale(scale) {
  const s = Math.min(1.3, Math.max(0.9, Number(scale) || 1));
  document.documentElement.style.fontSize = (16 * s).toFixed(2) + 'px';
}

// ── 搜索 ───────────────────────────────────────────────
async function doSearch() {
  const raw = el('q').value.trim();
  if (!raw || S.searching) return;
  S.searching = true;
  S.userMode = null;      // 新搜索一律退出「用户项目」视图
  S.saved = null;
  S.repos = [];
  S.selectedId = null;
  S.releases = [];
  S.assetId = null;
  setStatus('正在搜索…', false);
  renderRepos();
  renderDetail();
  updateSearchButton();

  try {
    const res = await window.api.search(raw);
    if (res.error) {
      setStatus(res.error, true);
    } else {
      S.repos = res.repos || [];
      S.quota = res.rate || null;
      setStatus(res.status || '', false);
      renderQuota();
      if (S.repos.length) {
        S.selectedId = S.repos[0].id;
        await loadReleases(S.repos[0]);
      }
    }
  } catch (e) {
    setStatus('搜索失败：' + (e.message || e), true);
  } finally {
    S.searching = false;
    updateSearchButton();
    renderRepos();
    renderDetail();
  }
}

function updateSearchButton() {
  el('search-spinner').classList.toggle('hidden', !S.searching);
  el('btn-search').disabled = S.searching;
}

function setStatus(text, isError) {
  S.status = text || '';
  S.statusError = !!isError;
  const node = el('status');
  node.textContent = S.status;
  node.classList.toggle('hidden', !S.status);
  node.classList.toggle('error', !!isError);
}

function renderQuota() {
  const q = el('quota');
  if (!S.quota || S.quota.remaining < 0) { q.classList.add('hidden'); return; }
  q.classList.remove('hidden');
  q.textContent = `API ${S.quota.remaining}/${S.quota.limit > 0 ? S.quota.limit : 60}`;
  q.classList.toggle('low', S.quota.remaining < 5);
}

// ── 仓库列表 ───────────────────────────────────────────
function renderRepos() {
  const box = el('repo-list');
  const titleNode = el('pane-title');
  if (titleNode) {
    titleNode.innerHTML = S.userMode
      ? `<button class="back-link" id="btn-back-search">← 搜索结果</button><span class="pane-user">@${esc(S.userMode)}</span>`
      : '仓库结果';
  }
  const count = el('repo-count');
  count.textContent = String(S.repos.length);
  count.classList.toggle('hidden', S.repos.length === 0);

  if (!S.repos.length) {
    box.innerHTML = `<div class="empty">
      <svg class="svg"><use href="#i-box"/></svg>
      <div class="empty-title">${S.searching ? '正在搜索…' : '输入仓库或关键词后回车'}</div>
      <div class="empty-hint">
        <b>owner/repo</b> 直接定位仓库<br>
        <b>github.com/owner/repo</b> 粘贴链接<br>
        <b>关键词</b> 按 Star 降序搜索
      </div>
    </div>`;
    return;
  }

  if (!S.repos.length) {
    // 空列表要有话说：否则用户只看到一片空白分栏
    box.innerHTML = S.searching
      ? `<div class="list-hint">正在加载…</div>`
      : `<div class="list-hint">${S.userMode ? `@${esc(S.userMode)} 暂无公开项目` : '输入关键词或 owner/repo 后回车搜索'}</div>`;
    return;
  }
  box.innerHTML = S.repos.map((r) => {
    const owner = (r.owner && r.owner.login) || '';
    const starred = fmt.stars(r.stargazers_count);
    const selected = r.id === S.selectedId ? ' selected' : '';
    const desc = r.description ? `<div class="repo-desc">${esc(r.description)}</div>` : '';
    const lang = r.language ? `<span class="dot"></span><span>${esc(r.language)}</span>` : '';
    const restOfName = nameOf(r);   // 行内复用上面已有的 owner（= r.owner.login）
    return `<div class="repo-row${selected}" data-id="${r.id}">
      <img class="avatar" src="${esc((r.owner && r.owner.avatar_url) || '')}" onerror="this.style.display='none'">
      <div class="repo-main">
        <div class="repo-line1">
          <span class="repo-name" title="${esc(r.full_name)}"><button class="user-link" data-user="${esc(owner)}" title="查看 @${esc(owner)} 的公开项目">${esc(owner)}</button><span class="sep">/</span>${esc(restOfName)}</span>
          ${r.fork ? '<span class="fork-tag">FORK</span>' : ''}
          <span class="repo-star"><svg class="svg"><use href="#i-star"/></svg>${starred}</span>
        </div>
        ${desc}
        <div class="repo-meta">
          ${lang}
          <button class="repo-open" data-open="${esc(r.html_url)}">浏览器打开</button>
        </div>
      </div>
    </div>`;
  }).join('');
}

// ── 版本与附件 ─────────────────────────────────────────
async function loadReleases(repo) {
  S.loadingReleases = true;
  S.releases = [];
  S.releaseIdx = 0;
  S.assetId = null;
  renderDetail();
  try {
    const res = await window.api.releases(repo.owner.login, repo.name);
    S.quota = res.rate || S.quota;
    renderQuota();
    S.releases = res.releases || [];
    logEvent('releases', { count: S.releases.length, first: S.releases[0] && S.releases[0].tag_name, assets: S.releases[0] && S.releases[0].assets.length });
    if (S.releases.length) {
      S.assetId = firstAssetId();
    }
  } catch (e) {
    setStatus('读取发布版本失败：' + (e.message || e), true);
    S.releases = [];
  } finally {
    S.loadingReleases = false;
    try { renderDetail(); } catch (err) { logEvent('renderDetail-fail', { message: String(err && err.message), stack: err && err.stack }); }
    maybeAutoDownload();
  }
}

/** 验收钩子：若开启了自动下载，且当前版本有 DMG，则直接开下 */
function maybeAutoDownload() {
  if (!AUTODL) return;
  if (S.loadingReleases || !S.releases.length) return;
  const list = currentAssets();
  const pick = list.find((a) => /\.dmg$/i.test(a.name)) || list[0];
  if (!pick) return;
  AUTODL = false;
  S.assetId = pick.id;
  renderDetail();
  startDownload();
}

function currentRelease() {
  return S.releases[S.releaseIdx] || null;
}

function currentAssets() {
  const rel = currentRelease();
  if (!rel || !Array.isArray(rel.assets)) return [];
  return rel.assets.slice().sort((a, b) => {
    const pa = (a.meta && a.meta.priority) || 50;
    const pb = (b.meta && b.meta.priority) || 50;
    if (pa !== pb) return pa - pb;
    return String(a.name).localeCompare(String(b.name));
  });
}

function firstAssetId() {
  const list = currentAssets();
  return list.length ? list[0].id : null;
}

function selectedAsset() {
  return currentAssets().find((a) => a.id === S.assetId) || null;
}

function selectedRepo() {
  return S.repos.find((r) => r.id === S.selectedId) || null;
}

function renderDetail() {
  const box = el('detail');
  const repo = selectedRepo();

  if (!repo) {
    box.innerHTML = `<div class="empty">
      <svg class="svg"><use href="#i-box"/></svg>
      <div class="empty-title">选择一个仓库，查看它的版本与文件</div>
      <div class="empty-hint">下载会按「设置 → 下载通道」里的顺序尝试，<br>某个通道报错或 12 秒无数据会自动换下一个</div>
    </div>`;
    return;
  }

  const head = `<div class="detail-head">
    <div class="detail-title">
      <button class="mobile-back" id="btn-back" title="返回">←</button>
      <span class="detail-name" title="${esc(repo.full_name)}"><button class="user-link" data-user="${esc(ownerOf(repo))}" title="查看 @${esc(ownerOf(repo))} 的公开项目">${esc(ownerOf(repo))}</button><span class="sep">/</span>${esc(nameOf(repo))}</span>
      <span class="detail-star"><svg class="svg"><use href="#i-star"/></svg>${fmt.stars(repo.stargazers_count)}</span>
      <button class="link-btn" data-open="${esc(repo.html_url)}">打开仓库<svg class="svg"><use href="#i-ext"/></svg></button>
    </div>
    ${repo.description ? `<div class="detail-desc">${esc(repo.description)}</div>` : ''}
  </div>`;

  if (S.loadingReleases) {
    box.innerHTML = head + `<div class="empty"><div class="spinner" style="margin:0"></div><div class="empty-title">正在读取发布版本…</div></div>`;
    return;
  }

  if (!S.releases.length) {
    box.innerHTML = head + `<div class="empty">
      <svg class="svg"><use href="#i-box"/></svg>
      <div class="empty-title">该仓库没有发布 Release，或只有源码包</div>
      <div class="empty-hint">只支持 Release 里上传的附件文件</div>
    </div>`;
    return;
  }

  const rel = currentRelease();
  const assets = currentAssets();
  const opts = S.releases.map((r, i) => {
    const day = (r.published_at || '').slice(0, 10);
    const label = `${r.tag_name}${r.name && r.name !== r.tag_name ? ' · ' + r.name : ''}${r.prerelease ? '  (预发布)' : ''}${day ? '   ' + day : ''}`;
    return `<option value="${i}"${i === S.releaseIdx ? ' selected' : ''}>${esc(label)}</option>`;
  }).join('');

  const assetHtml = assets.length ? assets.map((a) => {
    const m = a.meta || {};
    const selected = a.id === S.assetId ? ' selected' : '';
    const kindCls = m.kind === 'DMG' ? 'kind dmg' : 'kind';
    const chips = [];
    if (m.versionChip) chips.push(`<span class="chip${m.hasVersion ? ' hi' : ''}" title="${esc(m.tooltip || '')}">${esc(m.versionChip)}</span>`);
    if (m.archChip) chips.push(`<span class="chip" title="${esc(m.tooltip || '')}">${esc(m.archChip)}</span>`);
    return `<div class="asset-row${selected}" data-asset="${a.id}" title="${esc(m.tooltip || '')}">
      <span class="radio"></span>
      <span class="${kindCls}">${esc(m.kind || 'FILE')}</span>
      <span class="asset-name" title="${esc(a.name)}">${esc(a.name)}</span>
      ${chips.join('')}
      <span class="asset-size">${fmt.bytes(a.size)}</span>
    </div>`;
  }).join('') : `<div class="empty" style="padding:1rem"><div class="empty-title">该版本没有上传附件</div></div>`;

  const sel = selectedAsset();
  const downloading = S.dl && S.dl.state === 'downloading';

  box.innerHTML = head + `
    <div class="ver-row">
      <span class="ver-label">版本</span>
      <select id="ver-select">${opts}</select>
      <button class="ghost-sm" id="btn-refresh-rel" title="重新拉取发布版本"><svg class="svg"><use href="#i-refresh"/></svg></button>
      <span class="ver-count">共 ${S.releases.length} 个版本</span>
    </div>
    <div class="asset-head">
      <span class="asset-title">附件文件（单选）</span>
      <span class="asset-note">系统要求为推断（来自 Release 说明 / 文件名）</span>
      <span class="asset-note-right">${assets.length} 个</span>
    </div>
    <div class="asset-list">${assetHtml}</div>
    <div class="detail-foot">
      <span class="sel-info">${sel ? `已选：${esc(sel.name)} · ${fmt.bytes(sel.size)}` : '请在列表中选择一个文件'}</span>
      <div class="spacer"></div>
      <button class="ghost" id="btn-copy-url"${sel ? '' : ' disabled'}>复制直链</button>
      ${(window.api.capabilities && window.api.capabilities.channelPicker)
        ? `<select id="ch-sel" title="下载通道（网页版无法自动换道，失败请换一个）">${(S.settings.channels || [])
            .filter((c) => c.enabled)
            .map((c) => `<option value="${esc(c.id)}">${esc(c.name)}</option>`).join('')}</select>`
        : ''}
      <button class="dl-btn" id="btn-download"${sel && !downloading ? '' : ' disabled'}>
        <svg class="svg"><use href="#i-down"/></svg>${(window.api.capabilities && window.api.capabilities.systemDownload) ? '交给系统下载' : '下载所选文件'}
      </button>
    </div>`;

  // 绑定（每次都重建，直接绑在元素上最简单）
  const verSel = el('ver-select');
  if (verSel) {
    verSel.addEventListener('change', () => {
      S.releaseIdx = Number(verSel.value) || 0;
      S.assetId = firstAssetId();
      renderDetail();
    });
  }
  el('btn-refresh-rel')?.addEventListener('click', () => { if (repo) loadReleases(repo); });
  el('btn-back')?.addEventListener('click', () => window.__closeDetail());

  el('btn-copy-url')?.addEventListener('click', async () => {
    const a = selectedAsset();
    if (a) window.api.copyText(a.browser_download_url);
  });
  el('btn-download')?.addEventListener('click', startDownload);
}

// ── 下载 ───────────────────────────────────────────────
async function startDownload() {
  const asset = selectedAsset();
  if (!asset) return;
  const chSel = el('ch-sel');
  const res = await window.api.startDownload({
    name: asset.name,
    size: asset.size,
    url: asset.browser_download_url,
    channelId: chSel ? chSel.value : undefined
  });
  if (res && res.error) {
    setStatus(res.error, true);
  } else if (res && res.systemDownload) {
    // 网页版：浏览器/系统接管下载，应用内拿不到进度
    setStatus(`已交给系统下载（${res.channel}）· 完成后在「文件」App 的「下载」里查看；若失败请在下方换一个通道重试`, false);
    return;
  }
  renderDetail();
}

function renderDownloadBar(p) {
  const bar = el('dlbar');
  if (!p || p.state === 'idle') {
    bar.classList.add('hidden');
    S.dlKey = '';
    return;
  }
  bar.classList.remove('hidden');

  const key = `${p.state}|${p.name}|${p.path || ''}`;
  if (key !== S.dlKey || !el('dl-fill')) {
    S.dlKey = key;
    const pct = p.total > 0 ? Math.min(100, (p.received / p.total) * 100) : 0;
    const tint = p.state === 'finished' ? 'done' : '';
    const actionBtns = p.state === 'downloading'
      ? `<button class="ghost" id="btn-cancel">取消</button>`
      : p.state === 'finished'
        ? `<button class="ghost" id="btn-reveal">在文件夹显示</button><button class="ghost" id="btn-open-file">打开文件</button><button class="ghost" id="btn-close-dl">关闭</button>`
        : `<button class="ghost" id="btn-close-dl">关闭</button>`;
    bar.innerHTML = `
      <div class="dl-top">
        <svg class="svg"><use href="#i-${p.state === 'finished' ? 'check' : p.state === 'failed' ? 'info' : 'down'}"/></svg>
        <span class="dl-file" title="${esc(p.name)}">${esc(p.name)}</span>
        <span class="dl-speed" id="dl-speed"></span>
      </div>
      <div class="bar"><div class="bar-fill ${tint}" id="dl-fill" style="width:${pct}%"></div></div>
      <div class="dl-meta">
        <span id="dl-bytes"></span>
        <span id="dl-eta"></span>
        <span class="mirror" id="dl-mirror"></span>
        <span class="spacer"></span>
        <span id="dl-actions">${actionBtns}</span>
      </div>`;

    el('btn-cancel')?.addEventListener('click', () => window.api.cancelDownload());
    el('btn-reveal')?.addEventListener('click', () => window.api.revealFile(p.path));
    el('btn-open-file')?.addEventListener('click', () => window.api.openFile(p.path));
    el('btn-close-dl')?.addEventListener('click', () => { S.dl = null; S.dlKey = ''; bar.classList.add('hidden'); bar.innerHTML = ''; renderDetail(); });
  }

  // 数值更新（不重建 DOM，保证进度条平滑）
  const pct = p.total > 0 ? Math.min(100, (p.received / p.total) * 100) : 0;
  const fill = el('dl-fill');
  if (fill) fill.style.width = pct.toFixed(1) + '%';
  const speedNode = el('dl-speed');
  if (speedNode) {
    speedNode.className = 'dl-speed ' + (p.state === 'finished' ? 'c-green' : p.state === 'failed' ? 'c-red' : 'c-blue');
    speedNode.textContent = p.state === 'finished' ? '已完成'
      : p.state === 'failed' ? (p.message || '已中断')
        : (p.speed > 1024 ? fmt.speed(p.speed) : '连接中…');
  }
  const bytesNode = el('dl-bytes');
  if (bytesNode) {
    bytesNode.textContent = p.state === 'finished'
      ? fmt.bytes(p.received)
      : `${fmt.bytes(p.received)} / ${p.total > 0 ? fmt.bytes(p.total) : '未知大小'}`;
  }
  const etaNode = el('dl-eta');
  if (etaNode) {
    etaNode.textContent = p.state === 'downloading' && p.total > 0
      ? '剩余 ' + fmt.eta(p.total - p.received, p.speed) : '';
  }
  const mirrorNode = el('dl-mirror');
  if (mirrorNode) {
    mirrorNode.innerHTML = p.channel ? `<svg class="svg"><use href="#i-bolt"/></svg>${esc(p.channel)}` : '';
    mirrorNode.title = (p.tried && p.tried.length) ? '已尝试：\n' + p.tried.join('\n') : '当前下载通道';
  }
  if (p.state === 'finished' || p.state === 'failed') renderDetail();
}

// ── 用户公开项目（点用户名 → 该用户全部公开项目）─────────
/** 取仓库的 owner 与名字（full_name = owner/name） */
function ownerOf(repo) { return String(repo.full_name || "").split("/")[0] || "-"; }
function nameOf(repo) { const p = String(repo.full_name || "").split("/"); return p.length > 1 ? p.slice(1).join("/") : (repo.name || ""); }

/**
 * 打开某用户的公开项目列表（最近更新前 100 个）。
 * 调用时机：列表行 / 详情标题里的用户名被点。
 * 副作用：首次进入时保存当前搜索现场，返回时原样恢复，不重复请求。
 */
async function openUser(login) {
  if (!login || login === "-" || S.searching) return;
  // 老安装包的桥接里没有 userRepos：直接说清要更新，不要让用户看到 "not a function"
  if (typeof window.api.userRepos !== 'function') {
    setStatus('当前安装包不支持「查看用户项目」，请更新到最新版', true);
    return;
  }
  if (!S.userMode) S.saved = { repos: S.repos, selectedId: S.selectedId, status: S.status, statusError: S.statusError };
  S.searching = true;
  S.repos = [];
  S.selectedId = null;
  S.releases = [];
  S.assetId = null;
  setStatus(`正在获取 @${login} 的公开项目（最近更新 100 个）…`, false);
  renderRepos();
  renderDetail();
  try {
    /* 15 秒超时：桥接若卡住（网络挂起/Java 线程异常）不能一直"正在获取…" */
    const res = await Promise.race([
      window.api.userRepos(login),
      new Promise((_, rej) => setTimeout(() => rej(new Error('请求超时（15 秒无响应）')), 15000))
    ]);
    if (res && res.error) {
      setStatus('获取 @' + login + ' 的项目失败：' + res.error, true);
    } else {
      S.userMode = login;
      S.repos = (res && res.repos) || [];
      S.selectedId = S.repos.length ? S.repos[0].id : null;
      setStatus(S.repos.length
        ? `@${login} 的公开项目 ${S.repos.length} 个（按最近更新排序）`
        : `@${login} 没有公开项目`, false);
      if (S.repos.length) await loadReleases(S.repos[0]);
    }
  } catch (e) {
    setStatus('获取用户项目失败：' + (e.message || e), true);
  } finally {
    S.searching = false;
    renderRepos();
    renderDetail();
  }
}

/** 从用户项目列表回到之前的搜索结果 */
function backToSearch() {
  const snap = S.saved;
  S.saved = null;
  S.userMode = null;
  if (!snap) {
    S.repos = [];
    S.selectedId = null;
    setStatus("", false);
  } else {
    S.repos = snap.repos;
    S.selectedId = snap.selectedId;
    setStatus(snap.status || "", !!snap.statusError);
  }
  renderRepos();
  renderDetail();
}

// ── 弹层：设置 ─────────────────────────────────────────
function closeModal() {
  const root = el('modal-root');
  root.classList.add('hidden');
  root.innerHTML = '';
}

function openModal(html, narrow) {
  const root = el('modal-root');
  root.classList.remove('hidden');
  root.innerHTML = `<div class="modal${narrow ? ' narrow' : ''}">${html}</div>`;
  root.onclick = (e) => { if (e.target === root) closeModal(); };
}

async function openSettings() {
  S.cache = await window.api.cacheStats();
  const s = S.settings;
  const tiers = [['小', 0.9], ['标准', 1], ['大', 1.1], ['更大', 1.2], ['特大', 1.3]];

  const html = `
    <div class="modal-head">
      <span class="modal-title">设置</span>
      <button class="primary" id="btn-close-settings">完成</button>
    </div>
    <div class="modal-body">
      <div class="group">
        <div class="group-title">界面字体大小</div>
        <div class="group-body">
          <div class="row">
            <div class="seg" id="seg-font">
              ${tiers.map(([name, v]) => `<button data-scale="${v}" class="${Math.abs(s.fontScale - v) < 0.001 ? 'active' : ''}">${name}</button>`).join('')}
            </div>
            <span class="note" id="scale-val">×${Number(s.fontScale).toFixed(2)}</span>
          </div>
          <div class="note" style="border-top:1px solid var(--stroke);padding-top:0.4rem">
            <div style="font-size:0.78125rem;font-weight:600;color:var(--text)">owner/repo · 示例仓库</div>
            <div>共 7161 个结果，已按 Star 降序显示前 50 个</div>
            <div><span class="c-blue" style="font-weight:700">12.4 MB/s</span> &nbsp;34.5 MB / 107.2 MB · 剩余 00:08</div>
          </div>
          <div class="note">全部界面文字等比例缩放，「标准」为设计原尺寸。</div>
        </div>
      </div>

      <div class="group">
        <div class="group-title">下载目录</div>
        <div class="group-body">
          <div class="row">
            <span class="note" id="set-dirpath" style="flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(s.downloadDir)}</span>
            ${(window.api.capabilities && window.api.capabilities.chooseDir) ? '<button class="btn-sm" data-act="choose-dir">更改…</button>' : ''}
            <button class="btn-sm" data-act="open-dir">打开</button>
          </div>
          <div class="note">下载时若目录不存在会自动创建；同名文件自动追加 (1)、(2)…</div>
        </div>
      </div>

      <div class="group">
        <div class="group-title">下载通道（顺序即优先级）</div>
        <div class="group-body" id="chan-box">
          ${renderChannels()}
          <div class="row">
            <input class="input" id="new-chan-name" placeholder="名称（可留空）" style="max-width:8rem">
            <input class="input mono" id="new-chan-prefix" placeholder="前缀 https://…/">
            <button class="btn-sm" data-act="add-chan">添加</button>
          </div>
          <div class="note" id="chan-err"></div>
          <div class="note">按从上到下的顺序尝试：报错、卡住超 12 秒或文件不完整就自动换下一个。内置通道只能停用、不能删除。</div>
        </div>
      </div>

      <div class="group">
        <div class="group-title">GitHub Token（可选）</div>
        <div class="group-body">
          <div class="row">
            <input class="input mono" id="token-input" type="password" placeholder="ghp_… 或 github_pat_…" value="${esc(s.token)}">
            <button class="btn-sm" data-act="clear-token">清空</button>
          </div>
          <div class="note">不填也能用，但未登录时 API 限制 60 次/小时、搜索 10 次/分钟；填了可提到 5000 次/小时。Token 只存本机，仅用于 api.github.com，不会发给任何镜像。</div>
        </div>
      </div>

      <div class="group">
        <div class="group-title">其他</div>
        <div class="group-body">
          <div class="row">
            <span class="note" style="flex:1">下载完成后在资源管理器中显示文件</span>
            <label class="switch"><input type="checkbox" id="chk-reveal" ${s.revealAfterDownload ? 'checked' : ''}><span class="track"></span></label>
          </div>
        </div>
      </div>

      <div class="group">
        <div class="group-title">缓存</div>
        <div class="group-body">
          <div class="row">
            <span class="note">当前占用</span>
            <span class="note" id="cache-total" style="color:var(--text);font-weight:600">${fmt.bytes(S.cache.total)}</span>
            <div style="flex:1"></div>
            <button class="btn-sm" data-act="cache-refresh">刷新</button>
            <button class="btn-sm" data-act="cache-clear">清除缓存</button>
          </div>
          <div class="note" id="cache-detail">HTTP／头像缓存 ${fmt.bytes(S.cache.http)} · 未完成下载残留 ${fmt.bytes(S.cache.parts)}${S.cache.partCount ? `（${S.cache.partCount} 个）` : ''}</div>
          <div class="note" id="cache-msg"></div>
          <div class="note">只清理本应用的浏览缓存与未完成分片，不会删除你已下载完成的文件。</div>
        </div>
      </div>
    </div>`;

  openModal(html);
  el('btn-close-settings').addEventListener('click', closeModal);

  // 字体档位
  el('seg-font').addEventListener('click', async (e) => {
    const btn = e.target.closest('button[data-scale]');
    if (!btn) return;
    const v = Number(btn.dataset.scale);
    document.querySelectorAll('#seg-font button').forEach((b) => b.classList.toggle('active', b === btn));
    el('scale-val').textContent = `×${v.toFixed(2)}`;
    applyScale(v);
    S.settings.fontScale = v;
    await window.api.patchSettings({ fontScale: v });
  });

  // Token / reveal 输入
  el('token-input').addEventListener('change', async (e) => {
    S.settings.token = e.target.value;
    await window.api.patchSettings({ token: e.target.value });
  });
  el('chk-reveal').addEventListener('change', async (e) => {
    S.settings.revealAfterDownload = e.target.checked;
    await window.api.patchSettings({ revealAfterDownload: e.target.checked });
  });

  // 通道行按钮 + 删除 + 添加
  el('chan-box').addEventListener('click', async (e) => {
    const btn = e.target.closest('[data-act]');
    if (!btn) return;
    const act = btn.dataset.act;
    const row = btn.closest('.chan-row');
    const id = row ? row.dataset.id : null;

    if (act === 'up' || act === 'down') {
      const res = await window.api.moveChannel(id, act);
      S.settings.channels = res.channels;
      rerenderSettingsChannels();
    } else if (act === 'del') {
      const res = await window.api.removeChannel(id);
      if (res.error) { el('chan-err').textContent = res.error; return; }
      S.settings.channels = res.channels;
      rerenderSettingsChannels();
    } else if (act === 'add-chan') {
      const name = el('new-chan-name').value;
      const prefix = el('new-chan-prefix').value;
      const res = await window.api.addChannel(name, prefix);
      if (res.error) { el('chan-err').textContent = res.error; return; }
      el('chan-err').textContent = '';
      el('new-chan-name').value = '';
      el('new-chan-prefix').value = '';
      S.settings.channels = res.channels;
      rerenderSettingsChannels();
    }
  });

  // 通道开关（change 事件用委托，避免重建后丢绑定）
  el('chan-box').addEventListener('change', async (e) => {
    const input = e.target.closest('input[data-chan-toggle]');
    if (!input) return;
    const row = input.closest('.chan-row');
    const res = await window.api.toggleChannel(row.dataset.id, input.checked);
    S.settings.channels = res.channels;
    rerenderSettingsChannels();
  });

  // 目录 / 缓存
  document.querySelector('.modal').addEventListener('click', async (e) => {
    const btn = e.target.closest('[data-act]');
    if (!btn) return;
    const act = btn.dataset.act;
    if (act === 'choose-dir') {
      const res = await window.api.chooseDir();
      if (!res.canceled) {
        S.settings.downloadDir = res.path;
        el('dirpath').textContent = res.path;
        el('dirpath').title = res.path;
        el('set-dirpath').textContent = res.path;
      }
    } else if (act === 'open-dir') {
      window.api.openDir();
    } else if (act === 'clear-token') {
      el('token-input').value = '';
      S.settings.token = '';
      await window.api.patchSettings({ token: '' });
    } else if (act === 'cache-refresh') {
      S.cache = await window.api.cacheStats();
      updateCacheUI('');
    } else if (act === 'cache-clear') {
      const res = await window.api.clearCache();
      S.cache = res.after;
      updateCacheUI(res.freed > 0 ? `已清除 ${fmt.bytes(res.freed)}` : '缓存已经是空的');
      S.repos = [];
      S.selectedId = null;
      S.releases = [];
      renderRepos();
      renderDetail();
      setStatus('已清除缓存，列表已重置', false);
    }
  });
}

function renderChannels() {
  const list = (S.settings && S.settings.channels) || [];
  return list.map((c, i) => `
    <div class="chan-row" data-id="${esc(c.id)}">
      <div class="chan-line">
        <button class="arrow-btn" data-act="up" ${i === 0 ? 'disabled' : ''} title="上移（提高优先级）"><svg class="svg"><use href="#i-up"/></svg></button>
        <button class="arrow-btn" data-act="down" ${i === list.length - 1 ? 'disabled' : ''} title="下移（降低优先级）"><svg class="svg"><use href="#i-downsm"/></svg></button>
        <span class="chan-idx">${i + 1}</span>
        <span class="chan-name ${c.enabled ? '' : 'off'}" title="${esc(c.name)}">${esc(c.name)}</span>
        <span class="chan-tag ${c.builtin ? '' : 'custom'}">${c.builtin ? '内置' : '自定义'}</span>
        <div style="flex:1"></div>
        ${c.builtin ? '' : `<button class="btn-sm danger" data-act="del" title="删除这个自定义镜像">删除</button>`}
        <label class="switch" title="${c.prefix ? '停用后不再尝试这个镜像' : '停用后下载将不再回落到直连'}">
          <input type="checkbox" data-chan-toggle="1" ${c.enabled ? 'checked' : ''}><span class="track"></span>
        </label>
      </div>
      ${c.builtin ? '' : `<div class="chan-prefix" title="${esc(c.prefix)}">${esc(c.prefix)}</div>`}
    </div>`).join('');
}

/** 通道列表原地重绘（保留输入框与说明） */
function rerenderSettingsChannels() {
  const box = el('chan-box');
  if (!box) return;
  const firstRow = box.querySelector('.chan-row');
  const holder = document.createElement('div');
  holder.innerHTML = renderChannels();
  if (firstRow) {
    // 移除旧的通道行
    box.querySelectorAll('.chan-row').forEach((n) => n.remove());
    // 插到最前面
    const frag = document.createDocumentFragment();
    while (holder.firstChild) frag.appendChild(holder.firstChild);
    box.insertBefore(frag, box.firstChild);
  }
}

function updateCacheUI(msg) {
  const total = el('cache-total');
  const detail = el('cache-detail');
  const msgNode = el('cache-msg');
  if (total) total.textContent = fmt.bytes(S.cache.total);
  if (detail) detail.textContent = `HTTP／头像缓存 ${fmt.bytes(S.cache.http)} · 未完成下载残留 ${fmt.bytes(S.cache.parts)}${S.cache.partCount ? `（${S.cache.partCount} 个）` : ''}`;
  if (msgNode) msgNode.textContent = msg || '';
  if (msgNode && msg) msgNode.style.color = 'var(--green)';
}

// 关于页按平台拼运行环境文案（桌面是 Electron，Android 是系统版本 + ABI）
function buildLabel(info) {
  // 有 build 号就带上，方便区分「同一版本号的不同修复包」
  return info.build ? ` (build ${info.build})` : '';
}
function runtimeLine(info) {
  if (info.android) return `GHMirror v${info.version}${buildLabel(info)} · Android ${info.android}`;
  if (info.platform === 'web') return `GHMirror v${info.version} · 网页版（PWA）`;
  if (info.electron) return `GHMirror v${info.version} · Windows ${info.arch}`;
  return `GHMirror v${info.version}`;
}
function envLine(info) {
  if (info.android) return `${info.device || ""} · ${info.abi || ""}`.trim();
  if (info.platform === 'web') return '在 Safari / 浏览器中运行，可「添加到主屏幕」当 App 用';
  if (info.electron) return `Electron ${info.electron} · Chromium ${info.chrome} · Node ${info.node}`;
  return "";
}

// ── 弹层：关于 ─────────────────────────────────────────
async function openAbout() {
  const info = await window.api.appInfo();
  openModal(`
    <div class="modal-head">
      <span class="modal-title">关于</span>
      <button class="primary" id="btn-close-about">关闭</button>
    </div>
    <div class="about">
      <img src="icon.png" alt="GHMirror">
      <h2>GitHub 镜像下载器</h2>
      <div class="ver-line">${esc(runtimeLine(info))}</div>
      <div class="desc">${esc(envLine(info))}</div>
      <div class="desc">原生风格的 GitHub Releases 镜像加速下载器<br>支持 ghfast.top / gh-proxy.com / ghproxy.net 与自定义镜像</div>
      <div class="copy">${esc(info.copyright)}</div>
    </div>`, true);
  el('btn-close-about').addEventListener('click', closeModal);
}

// 移动端返回：退出详情回到列表（Android 返回键也走这里）
window.__closeDetail = function () {
  S.selectedId = null;
  S.assetId = null;
  S.releases = [];
  document.body.classList.remove('detail-open');
  if (window.Android) Android.setDetailOpen(false);
  renderRepos();
  renderDetail();
};

// ── 全局事件 ───────────────────────────────────────────
el('btn-search').addEventListener('click', doSearch);
el('q').addEventListener('keydown', (e) => { if (e.key === 'Enter') doSearch(); });
el('q').addEventListener('input', () => {
  el('btn-clear').classList.toggle('hidden', !el('q').value);
});
el('btn-clear').addEventListener('click', () => { el('q').value = ''; el('btn-clear').classList.add('hidden'); el('q').focus(); });
document.querySelector('.pane-head').addEventListener('click', (e) => {
  if (e.target.closest('#btn-back-search')) backToSearch();
});
el('btn-settings').addEventListener('click', openSettings);
el('btn-about').addEventListener('click', openAbout);
el('chk-forks').addEventListener('change', async (e) => {
  S.settings.includeForks = e.target.checked;
  await window.api.patchSettings({ includeForks: e.target.checked });
  if (S.repos.length) doSearch();
});
el('btn-choose-dir').addEventListener('click', async () => {
  const res = await window.api.chooseDir();
  if (!res.canceled) {
    S.settings.downloadDir = res.path;
    el('dirpath').textContent = res.path;
    el('dirpath').title = res.path;
  }
});
el('btn-open-dir').addEventListener('click', () => window.api.openDir());
el('repo-list').addEventListener('click', (e) => {
  const userBtn = e.target.closest('[data-user]');
  if (userBtn) { e.stopPropagation(); openUser(userBtn.dataset.user); return; }
  const openBtn = e.target.closest('[data-open]');
  if (openBtn) {
    window.api.openExternal(openBtn.dataset.open);
    return;
  }
  const row = e.target.closest('.repo-row');
  if (!row) return;
  const id = Number(row.dataset.id);
  if (id === S.selectedId) {
    // 已经选中但详情还没展开（移动端首屏自动选中会走到这里）→ 直接展开
    document.body.classList.add('detail-open');
    if (window.Android) Android.setDetailOpen(true);
    renderDetail();
    return;
  }
  S.selectedId = id;
  S.assetId = null;
  S.releases = [];
  document.body.classList.add('detail-open');
  if (window.Android) Android.setDetailOpen(true);
  renderRepos();
  const repo = selectedRepo();
  if (repo) loadReleases(repo);
});
el('detail').addEventListener('click', (e) => {
  const userBtn = e.target.closest('[data-user]');
  if (userBtn) { e.stopPropagation(); openUser(userBtn.dataset.user); return; }
  const openBtn = e.target.closest('[data-open]');
  if (openBtn) { window.api.openExternal(openBtn.dataset.open); return; }
  const row = e.target.closest('.asset-row');
  if (!row) return;
  S.assetId = Number(row.dataset.asset);
  renderDetail();
});
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') closeModal();
  if ((e.ctrlKey || e.metaKey) && e.key === 'f') { e.preventDefault(); el('q').focus(); }
});

init();

// ?diag=1 时持续把关键宽度写进标题（自动化诊断用）
if (new URLSearchParams(location.search).has('diag')) {
  setInterval(() => {
    const de = document.documentElement;
    const sp = document.querySelector('.searchbar');
    const dt = document.querySelector('.detail');
    const fn = (n) => (n ? Math.round(n.getBoundingClientRect().width) : -1);
    document.title = `vw=${de.clientWidth} sw=${de.scrollWidth} bar=${fn(sp)} detail=${fn(dt)}`;
  }, 1000);
}
