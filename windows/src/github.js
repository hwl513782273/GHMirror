// GitHub REST API 客户端 + 输入解析
// 调用时机：搜索框提交、选中仓库后加载版本、刷新时调用
const https = require('https');
const store = require('./store');

const UA = 'GHMirror/1.1 (Windows; +https://github.com/hwl513782273/GHMirror)';

function apiGet(url) {
  return new Promise((resolve, reject) => {
    const token = String(store.get().token || '').trim();
    const headers = {
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': UA
    };
    if (token) headers.Authorization = `Bearer ${token}`;

    const req = https.get(url, { headers }, (res) => {
      const rate = {
        remaining: res.headers['x-ratelimit-remaining'] !== undefined ? Number(res.headers['x-ratelimit-remaining']) : -1,
        limit: res.headers['x-ratelimit-limit'] !== undefined ? Number(res.headers['x-ratelimit-limit']) : -1
      };
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const body = Buffer.concat(chunks).toString('utf8');
        if (res.statusCode === 403 || res.statusCode === 429) {
          const reset = Number(res.headers['x-ratelimit-reset'] || 0) * 1000;
          const msg = reset
            ? `GitHub API 速率已达上限（未登录 60 次/小时、搜索 10 次/分钟）。可在设置里填 Personal Access Token，或于 ${new Date(reset).toLocaleTimeString()} 后重试。`
            : 'GitHub API 速率已达上限，请在设置里填 Personal Access Token 后重试。';
          const err = new Error(msg);
          err.rate = rate;
          return reject(err);
        }
        if (res.statusCode === 404) {
          const err = new Error('仓库或版本不存在（404）');
          err.status = 404;
          err.rate = rate;
          return reject(err);
        }
        if (res.statusCode === 401) {
          const err = new Error('Token 无效（401），请检查设置里的 Personal Access Token');
          err.rate = rate;
          return reject(err);
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          const err = new Error(`GitHub 返回错误状态码 ${res.statusCode}`);
          err.rate = rate;
          return reject(err);
        }
        try {
          resolve({ json: JSON.parse(body), rate });
        } catch (e) {
          reject(new Error('数据解析失败：' + e.message));
        }
      });
    });
    req.setTimeout(25000, () => req.destroy(new Error('请求超时（25 秒）')));
    req.on('error', (e) => reject(new Error('网络错误：' + e.message)));
  });
}

/** 关键词搜索仓库，按 Star 降序；GitHub 默认排除 fork，勾选后补 fork:true */
async function searchRepos(query, includeForks) {
  const q = includeForks ? `${query} fork:true` : query;
  const url = `https://api.github.com/search/repositories?q=${encodeURIComponent(q)}&sort=stars&order=desc&per_page=50`;
  const { json, rate } = await apiGet(url);
  const repos = (json.items || []).slice().sort((a, b) => (b.stargazers_count || 0) - (a.stargazers_count || 0));
  return { repos, total: json.total_count || repos.length, rate };
}

/**
 * 某用户的公开项目（最近更新前 100 个）
 * 调用时机：点列表/详情里的用户名；未登录只返回 public，type=owner 排除组织成员仓库
 */
async function userRepos(login) {
  const url = `https://api.github.com/users/${encodeURIComponent(login)}/repos?sort=updated&direction=desc&per_page=100&type=owner`;
  const { json, rate } = await apiGet(url);
  return { repos: Array.isArray(json) ? json : [], rate };
}

async function getRepo(owner, name) {
  const { json, rate } = await apiGet(`https://api.github.com/repos/${encodeURIComponent(owner)}/${encodeURIComponent(name)}`);
  return { repo: json, rate };
}

async function getReleases(owner, name) {
  const url = `https://api.github.com/repos/${encodeURIComponent(owner)}/${encodeURIComponent(name)}/releases?per_page=30`;
  const { json, rate } = await apiGet(url);
  const list = (Array.isArray(json) ? json : []).filter((r) => !r.draft);
  return { releases: list, rate };
}

/** 输入解析：owner/repo、GitHub 链接、纯关键词 */
function parseInput(raw) {
  const s = String(raw || '').trim();
  if (!s) return null;

  const stripGit = (t) => (t.endsWith('.git') ? t.slice(0, -4) : t);
  const isToken = (t) => t.length > 0 && t.length <= 100 && /^[A-Za-z0-9._-]+$/.test(t);

  // 1) 链接（带或不带协议）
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
    } catch (_) { /* 落到关键词 */ }
  }

  // 2) owner/repo
  const segs = s.split('/');
  if (segs.length === 2 && isToken(segs[0]) && isToken(segs[1])) {
    return { kind: 'repo', owner: segs[0], name: stripGit(segs[1]) };
  }

  // 3) 关键词
  return { kind: 'query', query: s };
}

module.exports = { searchRepos, getRepo, getReleases, userRepos, parseInput };
