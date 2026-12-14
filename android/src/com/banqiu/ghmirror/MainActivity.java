package com.banqiu.ghmirror;

import android.Manifest;
import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.json.JSONArray;
import org.json.JSONTokener;
import org.json.JSONObject;

import java.io.File;

/**
 * 唯一 Activity：承载 WebView（界面复用桌面版 HTML/CSS/JS），并暴露 JS 桥。
 * 调用时机：应用启动；所有业务能力通过 @JavascriptInterface 方法提供给前端。
 */
public class MainActivity extends Activity {

    private static final String TAG = "GHMirror";
    private WebView webView;
    private Store store;
    private GithubApi api;
    private Downloader downloader;
    private boolean pageReady = false;
    private volatile boolean detailOpen = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        store = new Store(this);
        api = new GithubApi(store);
        downloader = new Downloader(this);

        webView = new WebView(this);
        webView.setBackgroundColor(0xFF0E1116);
        WebSettings s = webView.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setTextZoom(100);
        s.setUserAgentString(s.getUserAgentString() + " GHMirror/1.1");
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        webView.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                pageReady = true;
                runLaunchHooks();
            }
        });
        webView.addJavascriptInterface(new Bridge(), "Android");
        setContentView(webView);
        webView.loadUrl("file:///android_asset/web/index.html");
    }

    /** 验收/调试通道：am start -e autosearch "iina/iina" -e autodownload 1 -e opensettings 1 */
    private void runLaunchHooks() {
        Intent it = getIntent();
        if (it == null) return;
        String auto = it.getStringExtra("autosearch");
        if (auto != null && !auto.isEmpty()) emit("__onAutoSearch", JSONObject.quote(auto));
        if ("1".equals(it.getStringExtra("opensettings"))) js("window.__onOpenSettings && window.__onOpenSettings()");
        if ("1".equals(it.getStringExtra("openabout"))) js("window.__onOpenAbout && window.__onOpenAbout()");
        /* 探针：直接调前端 api.userRepos 并写日志，用来验「桥接→Java→GitHub」全链路
           （不依赖点击坐标，模拟器/真机都能自动化） */
        String probeUser = it.getStringExtra("probeuser");
        if (probeUser != null && !probeUser.isEmpty()) {
            final String q = JSONObject.quote(probeUser);
            webView.postDelayed(() -> js("(function(){var f=window.api&&window.api.userRepos;"
                    + "if(typeof f!=='function'){Android.log('probeuser: NO-BRIDGE');return;}"
                    + "f(" + q + ").then(function(r){Android.log('probeuser: '+(r&&r.error?('ERR '+r.error):('OK n='+(r.repos?r.repos.length:0))));})"
                    + ".catch(function(e){Android.log('probeuser: THROW '+e);});})();"), 1200);
        }
        if ("1".equals(it.getStringExtra("autodownload"))) {
            webView.postDelayed(() -> js("window.__onAutoDownload && window.__onAutoDownload()"), 1500);
        }
        it.removeExtra("autosearch");
        it.removeExtra("probeuser");
        it.removeExtra("autodownload");
        it.removeExtra("opensettings");
        it.removeExtra("openabout");
    }

    // ── 与 WebView 通信 ─────────────────────────────────
    private void js(final String code) {
        runOnUiThread(() -> {
            if (webView != null) webView.evaluateJavascript(code, null);
        });
    }

    private void emit(final String fn, final String jsonLiteral) {
        js("window." + fn + " && window." + fn + "(" + jsonLiteral + ")");
    }

    private void resolve(final int id, final String json) {
        js("window.__bridgeResolve && window.__bridgeResolve(" + id + ", " + json + ")");
    }

    private static String err(String msg) {
        try {
            JSONObject o = new JSONObject();
            o.put("error", msg);
            return o.toString();
        } catch (Exception e) {
            return "{\"error\":\"未知错误\"}";
        }
    }

    @Override
    public void onBackPressed() {
        if (detailOpen) {
            js("window.__closeDetail && window.__closeDetail()");
            return;
        }
        super.onBackPressed();
    }

    @Override
    protected void onDestroy() {
        if (downloader != null) downloader.cancel();
        if (webView != null) {
            webView.removeJavascriptInterface("Android");
            webView.destroy();
        }
        super.onDestroy();
    }

    // ── 目录扫描（缓存统计用）─────────────────────────────
    private static long dirSize(File f) {
        if (f == null || !f.exists()) return 0;
        if (f.isFile()) return f.length();
        long sum = 0;
        File[] kids = f.listFiles();
        if (kids != null) for (File k : kids) sum += dirSize(k);
        return sum;
    }

    /** JS 桥：前端调用 window.api（bridge.js 封装）最终落到这里 */
    private class Bridge {

        // —— 设置 ——
        @JavascriptInterface
        public String getSettings() {
            try {
                JSONObject o = store.get();
                o.put("version", versionName());
                o.put("platform", "android");
                o.put("arch", Build.SUPPORTED_ABIS.length > 0 ? Build.SUPPORTED_ABIS[0] : "unknown");
                return o.toString();
            } catch (Exception e) {
                return err("读取设置失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String patchSettings(String json) {
            try {
                store.patch(new JSONObject(json));
                return getSettings();
            } catch (Exception e) {
                return err("保存设置失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String addChannel(String json) {
            try {
                JSONObject p = new JSONObject(json);
                String name = p.optString("name", "").trim();
                String prefix = p.optString("prefix", "").trim();
                if (prefix.isEmpty()) return err("前缀不能为空");
                String lower = prefix.toLowerCase();
                if (!lower.startsWith("http://") && !lower.startsWith("https://")) {
                    return err("前缀必须以 http:// 或 https:// 开头");
                }
                if (!prefix.endsWith("/")) prefix += "/";
                JSONArray list = store.channels();
                for (int i = 0; i < list.length(); i++) {
                    if (prefix.equalsIgnoreCase(list.getJSONObject(i).optString("prefix", ""))) {
                        return err("这个镜像已经在列表里了");
                    }
                }
                String host = "";
                try {
                    host = new Uri.Builder().build().parse(prefix).getHost();
                    if (host == null) host = new java.net.URL(prefix).getHost();
                } catch (Exception ignored) {
                }
                JSONObject c = new JSONObject();
                c.put("id", "custom-" + System.currentTimeMillis());
                c.put("name", name.isEmpty() ? (host == null ? prefix : host) : name);
                c.put("prefix", prefix);
                c.put("enabled", true);
                c.put("builtin", false);
                list.put(c);
                store.setChannels(list);
                JSONObject out = new JSONObject();
                out.put("ok", true);
                out.put("channels", list);
                return out.toString();
            } catch (Exception e) {
                return err("添加镜像失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String removeChannel(String id) {
            try {
                JSONArray list = store.channels();
                JSONArray out = new JSONArray();
                for (int i = 0; i < list.length(); i++) {
                    JSONObject c = list.getJSONObject(i);
                    if (c.optString("id").equals(id)) {
                        if (c.optBoolean("builtin", false)) return err("内置通道不能删除（可停用）");
                        continue;
                    }
                    out.put(c);
                }
                store.setChannels(out);
                JSONObject r = new JSONObject();
                r.put("ok", true);
                r.put("channels", out);
                return r.toString();
            } catch (Exception e) {
                return err("删除失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String moveChannel(String json) {
            try {
                JSONObject p = new JSONObject(json);
                String id = p.optString("id");
                int dir = "up".equals(p.optString("dir")) ? -1 : 1;
                JSONArray list = store.channels();
                java.util.List<JSONObject> arr = new java.util.ArrayList<>();
                for (int i = 0; i < list.length(); i++) arr.add(list.getJSONObject(i));
                int idx = -1;
                for (int i = 0; i < arr.size(); i++) if (arr.get(i).optString("id").equals(id)) idx = i;
                int j = idx + dir;
                if (idx >= 0 && j >= 0 && j < arr.size()) {
                    JSONObject tmp = arr.get(idx);
                    arr.set(idx, arr.get(j));
                    arr.set(j, tmp);
                }
                JSONArray out = new JSONArray();
                for (JSONObject o : arr) out.put(o);
                store.setChannels(out);
                JSONObject r = new JSONObject();
                r.put("ok", true);
                r.put("channels", out);
                return r.toString();
            } catch (Exception e) {
                return err("排序失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String toggleChannel(String json) {
            try {
                JSONObject p = new JSONObject(json);
                String id = p.optString("id");
                boolean enabled = p.optBoolean("enabled", true);
                JSONArray list = store.channels();
                for (int i = 0; i < list.length(); i++) {
                    JSONObject c = list.getJSONObject(i);
                    if (c.optString("id").equals(id)) c.put("enabled", enabled);
                }
                store.setChannels(list);
                JSONObject r = new JSONObject();
                r.put("ok", true);
                r.put("channels", list);
                return r.toString();
            } catch (Exception e) {
                return err("切换失败：" + e.getMessage());
            }
        }

        // —— GitHub（异步，结果用 __bridgeResolve 回传）——
        @JavascriptInterface
        public void search(final int id, final String raw) {
            new Thread(() -> {
                String out;
                try {
                    JSONObject parsed = GithubApi.parseInput(raw);
                    if (parsed == null) {
                        out = err("请输入仓库或关键词");
                    } else if ("repo".equals(parsed.optString("kind"))) {
                        String owner = parsed.getString("owner");
                        String name = parsed.getString("name");
                        JSONObject r = api.repo(owner, name);
                        if (r.has("error")) {
                            // 精确坐标失败时退回关键词搜索
                            JSONObject s = api.search(owner + "/" + name, store.includeForks());
                            if (s.has("error")) {
                                out = s.toString();
                            } else {
                                s.put("mode", "query");
                                s.put("status", s.optJSONArray("repos").length() > 0
                                        ? "精确匹配失败，显示相近结果" : "未找到仓库 " + owner + "/" + name);
                                out = s.toString();
                            }
                        } else {
                            JSONObject o = new JSONObject();
                            JSONArray arr = new JSONArray();
                            arr.put(r.getJSONObject("repo"));
                            o.put("mode", "repo");
                            o.put("repos", arr);
                            o.put("total", 1);
                            o.put("rate", r.optJSONObject("rate"));
                            o.put("status", "已定位仓库 " + owner + "/" + name);
                            out = o.toString();
                        }
                    } else {
                        JSONObject r = api.search(parsed.getString("query"), store.includeForks());
                        if (r.has("error")) {
                            out = r.toString();
                        } else {
                            r.put("mode", "query");
                            int n = r.optJSONArray("repos") == null ? 0 : r.optJSONArray("repos").length();
                            int total = r.optInt("total", n);
                            r.put("status", n == 0 ? "没有找到匹配的仓库"
                                    : "共 " + total + " 个结果，已按 Star 降序"
                                    + (store.includeForks() ? "（已包含 Fork）" : ""));
                            out = r.toString();
                        }
                    }
                } catch (Exception e) {
                    out = err("搜索失败：" + (e.getMessage() == null ? "网络错误" : e.getMessage()));
                }
                resolve(id, out);
            }, "ghmirror-search").start();
        }

        @JavascriptInterface
        public void userRepos(final int id, final String payload) {
            new Thread(() -> {
                String out;
                try {
                    /* payload 是 JSON：新写法 {"login":"x"}；兼容旧的裸字符串（带引号也能取出来） */
                    String login;
                    try {
                        login = new JSONObject(payload).optString("login", "");
                    } catch (Exception notObj) {
                        login = new JSONTokener(payload).nextValue().toString();
                    }
                    if (login == null || login.trim().isEmpty()) {
                        resolve(id, err("缺少用户名"));
                        return;
                    }
                    out = api.userRepos(login.trim()).toString();
                } catch (Exception e) {
                    out = err("获取用户项目失败：" + (e.getMessage() == null ? "网络错误" : e.getMessage()));
                }
                resolve(id, out);
            }, "ghmirror-user").start();
        }

        @JavascriptInterface
        public void releases(final int id, final String json) {
            new Thread(() -> {
                String out;
                try {
                    JSONObject p = new JSONObject(json);
                    JSONObject r = api.releases(p.optString("owner"), p.optString("name"));
                    out = r.toString();
                } catch (Exception e) {
                    out = err("读取版本失败：" + (e.getMessage() == null ? "网络错误" : e.getMessage()));
                }
                resolve(id, out);
            }, "ghmirror-releases").start();
        }

        // —— 下载 ——
        @JavascriptInterface
        public void startDownload(final int id, final String json) {
            try {
                JSONObject p = new JSONObject(json);
                final String name = p.optString("name");
                final long size = p.optLong("size", 0);
                final String url = p.optString("url");
                if (downloader.isRunning()) {
                    resolve(id, err("已有下载任务在进行"));
                    return;
                }
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
                        && checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                        != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(new String[]{Manifest.permission.WRITE_EXTERNAL_STORAGE}, 1001);
                    resolve(id, err("需要存储权限才能保存到「下载」目录，请授权后重试"));
                    return;
                }
                JSONArray channels = store.activeChannels();
                if (channels.length() == 0) {
                    resolve(id, err("没有启用任何下载通道，请在设置里启用至少一个"));
                    return;
                }
                JSONArray cands = new JSONArray();
                for (int i = 0; i < channels.length(); i++) {
                    JSONObject c = channels.getJSONObject(i);
                    String prefix = c.optString("prefix", "");
                    JSONObject item = new JSONObject();
                    item.put("name", c.optString("name"));
                    item.put("url", prefix.isEmpty() ? url : prefix + url);
                    cands.put(item);
                }
                downloader.start(name, size, cands, progress -> emit("__onProgress", progress.toString()));
                JSONObject ok = new JSONObject();
                ok.put("ok", true);
                ok.put("candidates", cands.length());
                resolve(id, ok.toString());
            } catch (Exception e) {
                resolve(id, err("启动下载失败：" + e.getMessage()));
            }
        }

        @JavascriptInterface
        public void cancelDownload(int id, String ignored) {
            downloader.cancel();
            resolve(id, "{\"ok\":true}");
        }

        @JavascriptInterface
        public void revealFile(int id, String path) {
            openDownloads();
            resolve(id, "{\"ok\":true}");
        }

        @JavascriptInterface
        public void openDir(int id) {
            openDownloads();
            resolve(id, "{\"ok\":true}");
        }

        // —— 缓存 ——
        @JavascriptInterface
        public String cacheStats() {
            try {
                long cache = dirSize(getCacheDir()) + dirSize(getExternalCacheDir());
                JSONObject o = new JSONObject();
                o.put("http", cache);
                o.put("parts", 0);
                o.put("partCount", 0);
                o.put("total", cache);
                return o.toString();
            } catch (Exception e) {
                return "{\"http\":0,\"parts\":0,\"partCount\":0,\"total\":0}";
            }
        }

        @JavascriptInterface
        public String clearCache() {
            try {
                JSONObject before = new JSONObject(cacheStats());
                runOnUiThread(() -> {
                    if (webView != null) {
                        webView.clearCache(true);
                        webView.clearHistory();
                    }
                });
                deleteChildren(getCacheDir());
                if (getExternalCacheDir() != null) deleteChildren(getExternalCacheDir());
                JSONObject after = new JSONObject(cacheStats());
                JSONObject o = new JSONObject();
                o.put("freed", Math.max(0, before.optLong("total") - after.optLong("total")));
                o.put("before", before);
                o.put("after", after);
                return o.toString();
            } catch (Exception e) {
                return "{\"freed\":0}";
            }
        }

        // —— 系统能力 ——
        @JavascriptInterface
        public String appInfo() {
            try {
                JSONObject o = new JSONObject();
                o.put("version", versionName());
                o.put("name", "GitHub 镜像下载器");
                o.put("android", Build.VERSION.RELEASE + " (API " + Build.VERSION.SDK_INT + ")");
                o.put("abi", Build.SUPPORTED_ABIS.length > 0 ? Build.SUPPORTED_ABIS[0] : "unknown");
                o.put("device", Build.MANUFACTURER + " " + Build.MODEL);
                /* build = versionCode：同一版本号的不同修复包靠它区分 */
                try {
                    o.put("build", getPackageManager().getPackageInfo(getPackageName(), 0).versionCode);
                } catch (Exception ignore) { }
                o.put("copyright", "Copyright © 2026 banqiu. Released under the MIT License.");
                return o.toString();
            } catch (Exception e) {
                return "{}";
            }
        }

        @JavascriptInterface
        public void openExternal(final int id, final String url) {
            try {
                Uri u = Uri.parse(url);
                if ("https".equals(u.getScheme()) && u.getHost() != null && u.getHost().endsWith("github.com")) {
                    startActivity(new Intent(Intent.ACTION_VIEW, u));
                    resolve(id, "{\"ok\":true}");
                } else {
                    resolve(id, err("仅支持打开 github.com 链接"));
                }
            } catch (Exception e) {
                resolve(id, err("打开链接失败"));
            }
        }

        @JavascriptInterface
        public void copyText(String text) {
            try {
                ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                cm.setPrimaryClip(ClipData.newPlainText("GHMirror", text));
            } catch (Exception ignored) {
            }
        }

        @JavascriptInterface
        public void setDetailOpen(boolean open) {
            detailOpen = open;
        }

        @JavascriptInterface
        public void log(String message) {
            Log.d(TAG, "[js] " + message);
        }
    }

    private void deleteChildren(File dir) {
        if (dir == null || !dir.exists()) return;
        File[] kids = dir.listFiles();
        if (kids == null) return;
        for (File k : kids) {
            if (k.isDirectory()) deleteChildren(k);
            else k.delete();
        }
    }

    private void openDownloads() {
        try {
            Intent i = new Intent(Intent.ACTION_VIEW);
            i.setDataAndType(Uri.parse("content://com.android.externalstorage.documents/root/primary"),
                    "vnd.android.document/root");
            startActivity(i);
        } catch (Exception e) {
            try {
                startActivity(new Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS));
            } catch (Exception ignored) {
            }
        }
    }

    private String versionName() {
        try {
            PackageInfo pi = getPackageManager().getPackageInfo(getPackageName(), 0);
            return pi.versionName;
        } catch (Exception e) {
            return "1.1.0";
        }
    }
}
