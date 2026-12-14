<p align="center">
  <img src="app-icon.png" width="128" alt="GHMirror">
</p>

<h1 align="center">GHMirror / GitHub 镜像下载器</h1>

<p align="center">
  <b>中文</b> | <a href="#english">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2012%2B%20%7C%20Windows%2010%2B%20%7C%20Android%208%2B%20%7C%20iOS-black" alt="platform">
  <img src="https://img.shields.io/badge/arch-universal%20%7C%20x64%2Farm64%2Fx86-blue" alt="arch">
  <img src="https://img.shields.io/badge/engine-SwiftUI%20%7C%20Electron%20%7C%20WebView-orange" alt="engine">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="license">
</p>
<p align="center">
  <img src="https://img.shields.io/badge/network-online-8250df" alt="network">
  <img src="https://img.shields.io/badge/released-2026--12--08-0969da" alt="released">
  <img src="https://img.shields.io/github/last-commit/hwl513782273/GHMirror" alt="last commit">
  <a href="https://github.com/hwl513782273/GHMirror/releases/latest"><img src="https://img.shields.io/github/v/release/hwl513782273/GHMirror?sort=semver" alt="release"></a>
</p>

---

<p align="center">
  <a href="https://github.com/hwl513782273/GHMirror/releases/latest">下载最新版 / Download</a>
  ·
  <a href="https://github.com/hwl513782273/GHMirror/issues">问题反馈 / Issues</a>
</p>

> 一个专治「GitHub 下不动」的原生 macOS 下载器：搜索仓库 → 挑一个 Release 文件 → 走加速镜像下载，全程看得见速度 / 进度 / 当前通道，类似给 GitHub Releases 套了一层 Turbo。 / A native macOS downloader for GitHub Releases: search a repo, pick one asset, and download it through switchable mirrors with live speed, progress, and channel info — like a turbo layer for GitHub Releases.
>
> **作者 Author：banqiu** **许可证 License：MIT**（详见 LICENSE）。可自由使用、修改与再分发，须保留版权与许可声明。

## 中文

### 主要功能

- **三栏一眼看全**：左侧仓库列表（按 Star 降序）、右侧版本与附件清单、底部常驻下载条，搜索到下载不用换窗口。
- **三种输入直接命中**：`owner/repo`、`https://github.com/owner/repo`（带不带协议都行）、纯关键词搜索；精确坐标取不到时自动退回关键词搜索，不会只丢一个报错。
- **附件一眼看出能不能用**：每个文件带类型徽标（DMG / PKG / ZIP / EXE …），并在文件名后标注 **平台 / 架构 / 最低系统版本**（如 `macOS 12+` `universal`），悬停可看推断依据；DMG 自动排第一、校验文件排最后。
- **镜像说了算**：内置 `ghfast.top`、`gh-proxy.com`、`ghproxy.net` 三条加速镜像与 GitHub 直连，**都能单独开关、上下排序（顺序即优先级）**，还能手动添加自己的镜像前缀（可删除，内置通道只能停用）。
- **失败自动换道，不傻等**：某个通道报错、**12 秒无数据**、或落盘字节少于声明大小（拿到的是错误页），自动切下一条；进度条上方直接显示实时速度。
- **点用户名看该作者的全部项目**：列表行与详情标题里的用户名都可点（蓝青色），点了就切到该用户最近更新的公开项目（前 100 个），点任一项目直接看它的版本与附件；列表头「← 搜索结果」原样返回之前的搜索现场，不重复请求。
- **界面按你的眼睛调**：字体五档（0.9×–1.3×）全界面等比例缩放、下载目录可换、一键清除缓存（HTTP/头像缓存 + 应用缓存 + 未完成分片）。
- **Windows 版功能对齐**：同一套交互与下载内核用 Electron 重写，搜索结果、附件徽标、通道管理、进度与速度全部一致，并提供 x64 / arm64 / ia32 三个便携包。

> **平台说明 Platform Note：macOS 版为原生应用（SwiftUI + AppKit，`.app` / `.dmg`）；Windows 版为同功能的 Electron 重写（便携 zip，x64 / arm64 / ia32 三架构）；Android 版为 WebView 壳 + 原生下载内核（APK，Android 8.0+）；iOS 与 iPadOS 走网页版（PWA，添加到主屏幕即可）；暂无 Linux 版本。**

### 快速开始

**macOS**

1. 在 [Releases](https://github.com/hwl513782273/GHMirror/releases/latest) 下载 `12-GHMirror-1.2.0-universal.dmg`。
2. 打开 DMG，把 `GitHub镜像下载器.app` 拖入「应用程序」。
3. 首次打开：右键 → 打开（或终端执行 `xattr -dr com.apple.quarantine "/Applications/GitHub镜像下载器.app"`）。
4. 顶部搜索框输入仓库或关键词 → 右侧选版本与文件 → 点「下载所选文件」。

**Windows**

1. 按机器架构下载 `GHMirror-1.2.0-win-x64.zip`（多数 64 位 Windows）、`win-arm64.zip`（Windows on Arm）或 `win-ia32.zip`（32 位 Windows）。
2. 解压到任意目录（例如 `D:\Tools\GHMirror`），双击 `GHMirror.exe` 运行，无需安装。
3. 首次运行若被 SmartScreen 拦截，点「更多信息 → 仍要运行」。
4. 操作与 macOS 版一致：搜索 → 选版本与文件 → 下载。

**Android**

1. 下载 `GHMirror-1.2.0-android.apk`（约 0.4 MB，Android 8.0 及以上）。
2. 点开安装，若提示「未知来源」需在系统设置里允许本次安装。
3. 打开后搜索仓库 → 点进详情 → 选文件 → 下载；文件保存到系统 `下载/GHMirror`。
4. 下载中可切后台，返回后进度仍在；完成可在「在文件夹显示」里查看。

**iPhone / iPad（网页版）**

1. 直接用 Safari 打开 **https://hwl513782273.github.io/GHMirror/** 。
2. 点分享按钮 → 「添加到主屏幕」，之后像 App 一样全屏打开。
3. 搜索仓库 → 点进详情 → 选文件 → 点「交给系统下载」。
4. 文件会存到系统「文件」App 的「下载」里；若某个镜像失败，用旁边的通道下拉换一个重试。

从源码构建（需 macOS 12+ 与 Xcode 命令行工具，脚本会同时编 arm64 与 x86_64 再合成 universal）：

```
./build.sh
```

打包 DMG（需 `hdiutil`，macOS 自带）：

```
./make_dmg.sh
```

构建 Windows 版（需 Node.js 18+，在任意平台交叉打包）：

```
cd windows
npm install
npm start          # 本地调试（Windows 上直接跑）
npm run dist       # 产出 x64 / arm64 / ia32 三个便携 zip
```

构建 Android 版（需 Android SDK build-tools + JDK，不用 Gradle）：

```
cd android
./make_keystore.sh   # 首次生成自签名密钥库
./build.sh           # 产出 GHMirror-x.y.z-android.apk
```

### macOS 版本选择

- **Apple Silicon 与 Intel 通用 — 推荐**：下载 `12-GHMirror-1.2.0-universal.dmg`（universal 二进制，两个架构同一份包，最低 macOS 12.0）。
- 本项目目前只发布 universal 一个档位，没有单独的 arm64 / x86_64 分包，减少选错的可能。

> 该 DMG 为 ad-hoc 签名、**未公证（notarized）**，首次打开请右键「打开」放行 Gatekeeper。

> 仓库「发行版 / Releases」的命名格式为：`支持最低版本-GHMirror-版本-架构`（如 `12-GHMirror-1.2.0-universal.dmg`）。第一段数字为该包实际支持的最低 macOS 版本号。

### Windows 版本

- **三个架构独立打包，全部是便携版**：解压到任意目录双击 `GHMirror.exe` 即可，不写注册表、不需要管理员权限、不生成卸载残留。
- `win-x64`：绝大多数 64 位 Windows 10 / 11（推荐）；`win-arm64`：Windows on Arm 设备；`win-ia32`：32 位 Windows 10。
- 与 macOS 版同一套交互与下载内核（Electron 重写）：搜索结果排序、含 Fork、附件系统要求徽标、通道开关 / 排序 / 自定义、进度条上方实时速度、失败自动换道、字体五档、清除缓存。
- 未做代码签名，首次运行 SmartScreen 会提示「Windows 已保护你的电脑」，点「更多信息 → 仍要运行」。

### Android 版本

- **单个通用 APK**（约 0.4 MB，minSdk 24 = Android 8.0，targetSdk 34），手机与平板通用。
- 界面是同一套 HTML/CSS/JS 的**移动端单列布局**：列表点进详情整屏滑入，返回键退出；字体五档、通道排序、清除缓存与桌面版一致。
- **下载直接落到系统「下载 / GHMirror」**：Android 10+ 走 MediaStore（免存储权限），9 及以下才申请写权限。同名文件自动改名为 `名字 (1).扩展名`。
- 下载过程带 12 秒无数据看门狗：卡住立即断开换下一个镜像，不会一直挂在 0 B/s。
- APK 使用仓库内自签名密钥（`android/ghmirror-release.jks`），首次安装需允许「未知来源」。

### 网页版 / iOS（PWA）

- `docs/` 是一套纯静态文件，**不需要服务器、不需要签名**：Safari / 浏览器打开后可用「添加到主屏幕」当 App 用，iPhone、iPad 与桌面浏览器通吃。
- 搜索、版本列表、附件系统要求徽标、通道开关 / 排序 / 自定义全部与桌面版一致，同一套代码（`bridge.js` 把 Electron / Android 的桥换成浏览器 `fetch` + `localStorage`）。
- **下载由系统接管**：点「交给系统下载」后浏览器把文件下到系统的「文件 / 下载」目录；应用内拿不到进度与速度，**也无法自动换道** —— 失败时用按钮旁的通道下拉换一个镜像重试。
- **线上地址（已部署）**：https://hwl513782273.github.io/GHMirror/ 。
- 部署方式（任选）：把 `docs/` 作为 GitHub Pages 源（仓库 Settings → Pages → Branch `main` → 目录 `/docs` → Save），或本地 `cd docs && python3 -m http.server 8000` 起一个静态服务。

### 支持的功能

| 类别 | 项目 | 说明 |
|------|------|------|
| 搜索 | owner/repo | 精确命中单个仓库，不受 fork / 索引影响 |
| 搜索 | GitHub 链接 | 粘贴仓库主页地址即可，自动解析 owner/repo |
| 搜索 | 关键词 | 调 GitHub 搜索接口，取前 50 条后按 Star 降序排列 |
| 搜索 | 含 Fork | 默认关闭（GitHub 搜索默认排除 fork）；勾上即带 `fork:true`，结果行标 `FORK` |
| 下载 | 镜像加速 | 内置三条镜像 + 直连，可开关、可排序、可增删自定义前缀 |
| 下载 | 单文件选择 | 一次只勾一个附件，DMG 优先排序，实时显示大小 |
| 下载 | 进度与速度 | 进度条上方显示速度，下方显示已下载 / 总量 / 剩余时间 / 当前通道 |
| 下载 | 自动换道 | 非 2xx、请求报错、12 秒无数据、字节数不足，四种情况自动切下一条通道 |
| 信息 | 系统要求标注 | 从文件名与 Release 说明推断平台 / 架构 / 最低版本，未标注就如实留空 |
| 界面 | 字体与缓存 | 五档字体缩放、自定义下载目录、一键清除缓存并显示释放量 |

### 差异化亮点

- 🔍 **搜得到才算能用**：默认按 Star 排序，另给「含 Fork」开关 —— 自己 fork 的项目搜不到，是 GitHub 的默认过滤，不是你的关键词错了。
- 🧭 **顺序就是优先级**：镜像不是写死的三段，而是一张可排序的清单；想让直连先试，把它拖到第一行就行。
- 🚦 **12 秒判死**：卡住的镜像不会拖住整个下载，无数据超过 12 秒立即换道，速度不会一直挂在 0 B/s。
- 📏 **先看系统要求再下**：附件行直接标 `macOS 12+` / `arm64` / `Universal`，避免下了才发现不支持自己的机器。
- 🧩 **原生零依赖**：SwiftUI + AppKit 直编，无 Electron、无 Python 运行时，DMG 只有约 2 MB。
- 🪶 **不碰你的文件**：清除缓存只删自己的浏览缓存与未完成分片，已下载完成的文件一律不动。

### 已知限制

- **系统要求是推断值**：GitHub 附件本身不含「最低系统」字段，标注来自文件名与 Release 说明正文；作者没写就只显示平台（如 `macOS`），不是故障。要百分百确认，可下载后查看 App 的 `LSMinimumSystemVersion`。
- **只处理 Release 附件**：仓库只发源码、没上传二进制时，会明确提示「该版本没有上传附件」。
- **API 有额度**：未登录 60 次/小时、搜索 10 次/分钟，顶部有实时配额；在设置里填 GitHub Token 可提到 5000 次/小时。
- **镜像依赖第三方**：镜像可用性不由本工具保证，可在设置里停用或换成自己的前缀（任何 `https://.../` 形式的前缀都能用）。
- **Windows 包未签名**：三个 zip 都没做代码签名，首次运行会被 SmartScreen 拦一次；另外请按机器架构选包（32 位系统用 `ia32`，Arm 设备用 `arm64`），选错会直接无法启动。
- **网页版有功能边界**：浏览器不允许跨域读取下载字节流（GitHub 资产与镜像站都没有 CORS 头），所以没有自绘进度条与自动换道；下载交给自己系统的下载器，进度在浏览器/系统里看。iOS 上文件落在「文件」App 的「下载」目录。
- **Android 包为自签名**：不是应用商店版本，也不会上架 Google Play；安装需允许「未知来源」。下载落点是固定的 `下载/GHMirror`，应用内不能改到其他目录（Android 的分区存储限制）。

## English

### Highlights

- **Three panes, one screen**: repo list on the left (sorted by stars), releases and assets on the right, download bar pinned at the bottom.
- **Three ways to search**: `owner/repo`, a full `https://github.com/owner/repo` URL, or a plain keyword search; an exact match that fails falls back to keyword search instead of erroring out.
- **Assets tell you if they fit**: every file carries a type badge (DMG / PKG / ZIP / EXE …) plus **platform / architecture / minimum OS** chips (e.g. `macOS 12+`, `universal`), with the inference source on hover.
- **Mirrors are yours to arrange**: three built-in mirrors (`ghfast.top`, `gh-proxy.com`, `ghproxy.net`) and direct GitHub — each can be toggled, reordered (**order = priority**), and you can add your own prefix (deletable; built-ins can only be disabled).
- **Fails over instead of hanging**: on a non-2xx response, a request error, **12 seconds without data**, or fewer bytes than announced, the app switches to the next channel automatically.
- **Click a username to see all of that owner's projects**: usernames in list rows and the detail title are clickable (cyan); the list switches to that user's 100 most recently updated public repos, and clicking any of them loads its releases directly. The "← Search results" link restores the previous search state without re-requesting.
- **Tuned to your eyes**: five font scales (0.9×–1.3×) applied to the whole UI, a changeable download folder, and one-click cache clearing with the freed size reported.

> **Platform Note: the macOS build is native (SwiftUI + AppKit, `.app` / `.dmg`); the Windows build is an Electron rewrite with the same features (portable zip for x64 / arm64 / ia32), the Android build is a WebView shell with a native download core (APK, Android 8.0+), and iOS / iPadOS use the web PWA (add to Home Screen). There is no Linux build.**

### Quick start

1. Download `12-GHMirror-1.2.0-universal.dmg` from [Releases](https://github.com/hwl513782273/GHMirror/releases/latest).
2. Open the DMG and drag `GitHub镜像下载器.app` into "Applications".
3. First launch: right-click → Open (or run `xattr -dr com.apple.quarantine "/Applications/GitHub镜像下载器.app"`).
4. Type a repo or keyword in the search field, pick a release and a file on the right, then click "下载所选文件".

Build from source (requires macOS 12+ and the Xcode command line tools; the script builds arm64 and x86_64 and lipo-combines them):

```
./build.sh
```

Package the DMG (requires `hdiutil`, shipped with macOS):

```
./make_dmg.sh
```

### Choose a macOS build

- **Apple Silicon and Intel — Recommended**: download `12-GHMirror-1.2.0-universal.dmg` (universal binary, one package for both architectures, minimum macOS 12.0).
- Only the universal build is published, so there is no arm64 / x86_64 split to choose wrongly.

> The DMG is ad-hoc signed and **not notarized**. Right-click → Open on first launch to pass Gatekeeper.

> Release naming format: `minimum-macOS-version-GHMirror-version-arch` (e.g. `12-GHMirror-1.2.0-universal.dmg`).

### Windows builds

- **Three architectures, all portable**: unzip anywhere and run `GHMirror.exe`. No registry writes, no admin rights, no uninstall leftovers.
- `win-x64` for most 64-bit Windows 10/11, `win-arm64` for Windows on Arm, `win-ia32` for 32-bit Windows 10.
- Same interaction and download core as the macOS build (Electron rewrite): star sorting, include-forks, OS-requirement chips, channel toggle / reorder / custom mirrors, live speed, automatic failover, five font scales, cache clearing.
- Not code-signed: SmartScreen may warn on first run — choose "More info → Run anyway".

### Android builds

- **One universal APK** (~0.4 MB, minSdk 24 = Android 8.0, targetSdk 34) for phones and tablets.
- The UI is the same HTML/CSS/JS in a **single-column mobile layout**: tap a repo to slide in the detail screen, back button returns; five font scales, channel reordering, cache clearing all match the desktop build.
- **Downloads land in the system `Download/GHMirror` folder**: MediaStore on Android 10+ (no storage permission), legacy write permission only on Android 9 and below. Duplicate names become `name (1).ext`.
- A 12-second no-data watchdog aborts a stalled mirror and moves to the next one instead of hanging at 0 B/s.
- Signed with the self-signed key shipped in the repo (`android/ghmirror-release.jks`); the first install requires allowing "unknown sources".

### Web / iOS (PWA)

- `docs/` is a set of static files: **no server and no code signing required**. Open it in Safari / any browser and use "Add to Home Screen" to run it full screen on iPhone, iPad, or desktop.
- Search, release list, OS-requirement chips, and channel toggle / reorder / custom mirrors all match the desktop build — same code base, with `bridge.js` swapping Electron / Android IPC for browser `fetch` + `localStorage`.
- **Downloads are handed to the system**: "交给系统下载" lets the browser save the file into the system Files / Downloads folder. Progress and speed are not visible inside the app, and **automatic failover is not possible** — use the channel dropdown next to the button to retry with another mirror.
- **Live site**: https://hwl513782273.github.io/GHMirror/ .
- Deploy either by pointing GitHub Pages at `docs/` (Settings → Pages → branch `main` → folder `/docs`), or locally with `cd docs && python3 -m http.server 8000`.

### Supported features

| Category | Item | Description |
|----------|------|-------------|
| Search | owner/repo | Jumps straight to one repo, unaffected by fork filtering or search indexing |
| Search | GitHub URL | Paste a repo homepage address; owner/repo is parsed automatically |
| Search | Keyword | GitHub search API, top 50 results re-sorted by stars |
| Search | Include forks | Off by default (GitHub excludes forks); when on, adds `fork:true` and tags result rows with `FORK` |
| Download | Mirror acceleration | Three built-in mirrors plus direct GitHub; toggle, reorder, add or delete custom prefixes |
| Download | Single file | One asset selected at a time, DMGs sorted first, size shown inline |
| Download | Progress and speed | Speed above the bar; downloaded / total / ETA / current channel below it |
| Download | Auto failover | Non-2xx, request error, 12 s of silence, or short byte count all trigger the next channel |
| Info | OS requirement chips | Platform / architecture / minimum version inferred from file name and release notes, left blank when unknown |
| UI | Fonts and cache | Five font scales, custom download folder, one-click cache clearing with freed size |

### Why this tool

- 🔍 **Findable or it doesn't count**: star-sorted by default, plus an "include forks" switch — your own fork being missing is GitHub's default filter, not a typo in your keyword.
- 🧭 **Order is priority**: mirrors are an ordered list, not three hard-coded entries; put direct GitHub first if you want it tried first.
- 🚦 **Dead after 12 seconds**: a stalled mirror never blocks the download; no data for 12 s means the next channel takes over.
- 📏 **Check requirements first**: chips like `macOS 12+`, `arm64`, `Universal` sit right on the asset row.
- 🧩 **Native, zero dependencies**: SwiftUI + AppKit compiled directly — no Electron, no Python runtime, a ~2 MB DMG.
- 🪶 **Leaves your files alone**: cache clearing only touches the app's own browsing cache and unfinished chunks.

### Known limitations

- **OS requirements are inferred**: GitHub assets carry no "minimum OS" field. The chips come from the file name and the release-notes body; when the author wrote nothing, only the platform is shown (e.g. `macOS`) — that is expected behaviour, not a bug. For certainty, inspect the app's `LSMinimumSystemVersion` after downloading.
- **Release assets only**: repos that publish source code without binary attachments will show "该版本没有上传附件".
- **API quotas apply**: 60 requests/hour unauthenticated and 10 searches/minute; a live counter is shown in the title bar and a GitHub token raises it to 5000/hour.
- **Mirrors are third-party**: their availability is not guaranteed. Disable them or add your own prefix — any `https://.../` prefix works.
- **The Windows zips are unsigned**: SmartScreen will warn once on first run, and you must pick the package matching your CPU architecture (`ia32` for 32-bit systems, `arm64` for Arm devices).
- **The web build has a hard boundary**: browsers cannot read cross-origin download streams (neither GitHub assets nor mirrors send CORS headers), so there is no in-app progress bar and no automatic failover. Downloads are delegated to the browser/system downloader; on iOS the file lands in Files → Downloads.
- **The Android APK is self-signed**: it is not a store build and will not be published to Google Play; installation requires allowing "unknown sources". Downloads always go to `Download/GHMirror` and cannot be redirected inside the app (scoped storage).

## 隐私与安全 / Privacy and security

- 所有搜索、解析与下载都在本机完成（macOS / Windows / Android 三端行为一致），不上传任何仓库、文件或使用数据；网络请求只发往 `api.github.com` 与你选择的下载通道 / All searching, parsing, and downloading happen locally on all three platforms. The only outbound traffic goes to `api.github.com` and the download channel you selected.
- 若填写 GitHub Token，它只保存在本机偏好设置中，且只用于 `api.github.com` 请求，**不会**发送给任何镜像 / A GitHub token, if provided, is stored in local preferences only and is sent solely to `api.github.com` — never to a mirror.
- 应用为 ad-hoc 签名、**未公证（notarized）**，请仅从本仓库 Releases 获取，并在首次打开时右键放行 / The app is ad-hoc signed and not notarized. Please obtain it only from this repository's Releases and right-click → Open on first launch.

## 许可证 / License

> **MIT License** — 版权归 **banqiu** 所有（2026）。
>
> - 允许个人与商业免费使用、修改、再分发，须保留版权与许可声明。
> - 完整条款见 [LICENSE](https://github.com/hwl513782273/GHMirror/blob/main/LICENSE)。

## 支持 / Support

GHMirror 是一款免费开源的小工具，基于 MIT 许可发布，无广告、无遥测。如果你也觉得 GitHub 原速下载太慢，欢迎点个 Star，或者提 Issue / PR 让它更好用 —— 纯自愿。 GHMirror is free, open-source, and ad-free. If GitHub's raw download speed frustrates you too, a Star or an issue/PR is warmly welcome — entirely optional.
