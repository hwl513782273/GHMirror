// 附件元信息：平台 / 架构 / 最低系统版本的推断（与 macOS 版同口径）
// 调用时机：渲附件列表时为每个文件调一次；数据源 = 文件扩展名 + 文件名关键词 + Release 说明正文
// 注意：GitHub 附件本身没有「系统要求」字段，这里全部是推断，界面必须标明来源

const SKIP_KINDS = new Set(['ASC', 'SIG', 'TXT', 'MD', 'JSON', 'SHA256', 'SHA512']);

/** 文件类型短标签（只认常见后缀，避免 asc_7.15.0_linux_amd64 被误判） */
function kindLabel(name) {
  const n = String(name || '').toLowerCase();
  const table = [
    ['.dmg', 'DMG'], ['.pkg', 'PKG'], ['.zip', 'ZIP'], ['.tar.gz', 'TGZ'], ['.tgz', 'TGZ'],
    ['.tar.xz', 'TXZ'], ['.7z', '7Z'], ['.app', 'APP'], ['.exe', 'EXE'], ['.msi', 'MSI'],
    ['.apk', 'APK'], ['.deb', 'DEB'], ['.rpm', 'RPM'], ['.txt', 'TXT'], ['.md', 'MD'],
    ['.asc', 'ASC'], ['.sig', 'SIG'], ['.json', 'JSON']
  ];
  for (const [ext, label] of table) if (n.endsWith(ext)) return label;
  const m = n.match(/\.([a-z0-9]{1,4})$/);
  if (m) return m[1].toUpperCase();
  return 'FILE';
}

/** 排序优先级：DMG 最前，校验/说明文件垫底，并考虑平台与本机架构 */
function priority(name, hostArm) {
  const n = String(name || '').toLowerCase();
  if (/(\.sha256|\.sha512|\.txt|\.md|\.asc|\.sig|\.json)$/.test(n) || n.includes('checksum') || n.includes('sha256sum')) return 900;
  if (n.endsWith('.exe') || n.endsWith('.msi') || n.includes('windows')) return 800;

  let type = 50;
  if (n.endsWith('.dmg')) type = 0;
  else if (n.endsWith('.pkg')) type = 10;
  else if (n.endsWith('.zip')) type = 20;
  else if (/(\.tar\.gz|\.tgz|\.tar\.xz|\.7z)$/.test(n)) type = 30;

  let plat = 0;
  // Windows 版优先 *.exe，其次 macOS 包，最后 Linux
  if (n.endsWith('.exe') || n.endsWith('.msi')) plat -= 6;
  if (/macos|darwin|osx|apple|universal/.test(n)) plat -= 4;
  if (/linux|android/.test(n)) plat += 20;

  let arch = 0;
  const isArm = /arm64|aarch64/.test(n);
  const isIntel = /x86_64|amd64|intel|x64|i386/.test(n);
  if (hostArm && isIntel && !isArm) arch += 5;

  return type + plat + arch;
}

function platformOf(name) {
  const n = String(name || '').toLowerCase();
  if (n.endsWith('.dmg') || n.endsWith('.pkg')) return 'macOS';
  if (n.endsWith('.exe') || n.endsWith('.msi')) return 'Windows';
  if (n.endsWith('.deb') || n.endsWith('.rpm') || n.endsWith('.appimage')) return 'Linux';
  if (n.endsWith('.apk')) return 'Android';
  if (n.endsWith('.ipa')) return 'iOS';
  if (/macos|osx|darwin|mac[._-]/.test(n)) return 'macOS';
  if (n.includes('linux')) return 'Linux';
  if (/windows|win32|win64|win[._-]/.test(n)) return 'Windows';
  if (n.includes('android')) return 'Android';
  return null;
}

function archOf(name, body) {
  const n = String(name || '').toLowerCase();
  if (n.includes('universal')) return 'universal';
  if (/arm64|aarch64|apple-silicon|applesilicon|silicon/.test(n)) return 'arm64';
  if (/x86_64|amd64|x64|intel|i386|x86/.test(n)) return 'x86';
  const b = String(body || '').toLowerCase();
  if (/intel and apple silicon|apple silicon and intel|universal binary/.test(b)) return 'universal';
  if (b.includes('apple silicon')) return 'arm64';
  return null;
}

function versionInName(lower) {
  const pats = [
    /macos[ _.-]?(\d{1,2})(?:[._](\d{1,2}))?/,
    /osx[ _.-]?(\d{1,2})(?:[._](\d{1,2}))?/,
    /mac[ _.-]?1([0-5])(?:[._](\d{1,2}))?/
  ];
  for (let i = 0; i < pats.length; i++) {
    const m = lower.match(pats[i]);
    if (!m) continue;
    let major = parseInt(m[1], 10);
    if (i === 2) major = 10 + major;
    const minor = m[2] ? parseInt(m[2], 10) : 0;
    if (major >= 10 && major <= 30) return { major, minor };
  }
  return null;
}

function versionInNotes(body) {
  const b = String(body || '');
  if (!b) return null;
  const pats = [
    /(?:requires?|required|needs?|minimum|at\s+least|支持|需要|最低)[^\n]{0,26}?mac\s?os(?:\s?x)?\s*(\d{1,2})(?:\.(\d{1,2}))?/gi,
    /mac\s?os(?:\s?x)?\s*(\d{1,2})(?:\.(\d{1,2}))?\s*(?:\+|or\s+(?:later|above|newer)|and\s+(?:later|above)|及以上|以上)/gi,
    /支持\s*mac\s?os\s*(\d{1,2})(?:\.(\d{1,2}))?/gi
  ];
  const found = [];
  for (const re of pats) {
    let m;
    while ((m = re.exec(b)) !== null) {
      const major = parseInt(m[1], 10);
      if (!(major >= 10 && major <= 30)) continue;
      found.push({ major, minor: m[2] ? parseInt(m[2], 10) : 0 });
    }
  }
  if (!found.length) return null;
  // 取最小：说明里既有「要求 12」又有「推荐 13」时，最低要求是 12
  found.sort((a, z) => (a.major - z.major) || (a.minor - z.minor));
  return found[0];
}

/**
 * 推断单个附件
 * @returns {{versionChip:string|null, archChip:string|null, hasVersion:boolean, tooltip:string, kind:string, priority:number}}
 */
function inspect(assetName, releaseBody, hostArch) {
  const hostArm = hostArch === 'arm64';
  const kind = kindLabel(assetName);
  const out = {
    kind,
    priority: priority(assetName, hostArm),
    versionChip: null,
    archChip: null,
    hasVersion: false,
    tooltip: ''
  };
  if (SKIP_KINDS.has(kind)) {
    out.tooltip = '校验/说明文件，不适用系统要求';
    return out;
  }

  const lower = String(assetName || '').toLowerCase();
  const platform = platformOf(lower);
  out.archChip = archOf(lower, releaseBody);

  let version = versionInName(lower);
  let source = '文件名';
  if (!version) {
    version = versionInNotes(releaseBody);
    source = 'Release 说明';
  }

  if (platform) {
    if (platform === 'macOS' && version) {
      out.versionChip = version.minor > 0 ? `macOS ${version.major}.${version.minor}+` : `macOS ${version.major}+`;
      out.hasVersion = true;
    } else {
      out.versionChip = platform;
    }
  } else {
    out.versionChip = '平台未标注';
  }

  const lines = [`平台：${platform || '无法从文件名判断'}`];
  if (out.archChip) lines.push(`架构：${out.archChip}`);
  if (version) {
    const v = version.minor > 0 ? `${version.major}.${version.minor}` : `${version.major}`;
    lines.push(`最低系统：macOS ${v}+（推断自${source}）`);
  } else if (platform === 'macOS') {
    lines.push('最低系统：附件名与 Release 说明均未标注');
  }
  lines.push('GitHub 附件不含系统要求字段，此处为推断');
  out.tooltip = lines.join('\n');
  return out;
}

// 浏览器版：挂到 window.AssetMeta（逻辑与桌面/Android 完全一致）
window.AssetMeta = { kindLabel, priority, inspect };
