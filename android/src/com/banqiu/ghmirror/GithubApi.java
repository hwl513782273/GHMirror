package com.banqiu.ghmirror;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

/**
 * GitHub REST API 客户端 + 输入解析（口径与桌面版一致）。
 * 调用时机：搜索框提交、选中仓库后拉版本。
 */
public class GithubApi {

    private static final String UA = "GHMirror/1.1 (Android; +https://github.com/hwl513782273/GHMirror)";
    private final Store store;

    public GithubApi(Store store) {
        this.store = store;
    }

    private static class Resp {
        int code;
        String body;
        int remain = -1;
        int limit = -1;
    }

    private Resp get(String url) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(20000);
        c.setReadTimeout(25000);
        c.setRequestProperty("Accept", "application/vnd.github+json");
        c.setRequestProperty("X-GitHub-Api-Version", "2022-11-28");
        c.setRequestProperty("User-Agent", UA);
        c.setRequestProperty("Accept-Encoding", "identity");
        String tk = store.token();
        if (tk != null && !tk.isEmpty()) c.setRequestProperty("Authorization", "Bearer " + tk);

        Resp r = new Resp();
        r.code = c.getResponseCode();
        r.remain = c.getHeaderFieldInt("x-ratelimit-remaining", -1);
        r.limit = c.getHeaderFieldInt("x-ratelimit-limit", -1);
        InputStream is = r.code >= 400 ? c.getErrorStream() : c.getInputStream();
        r.body = readAll(is);
        c.disconnect();
        return r;
    }

    private static String readAll(InputStream is) throws IOException {
        if (is == null) return "";
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = is.read(buf)) > 0) bos.write(buf, 0, n);
        is.close();
        return new String(bos.toByteArray(), StandardCharsets.UTF_8);
    }

    private static JSONObject rate(Resp r) throws Exception {
        JSONObject o = new JSONObject();
        o.put("remaining", r.remain);
        o.put("limit", r.limit);
        return o;
    }

    private String errorMessage(Resp r) {
        if (r.code == 403 || r.code == 429) {
            return "GitHub API 速率已达上限（未登录 60 次/小时、搜索 10 次/分钟）。可在设置里填 Personal Access Token 后重试。";
        }
        if (r.code == 404) return "仓库或版本不存在（404）";
        if (r.code == 401) return "Token 无效（401），请检查设置里的 Personal Access Token";
        return "GitHub 返回错误状态码 " + r.code;
    }

    /** 输入解析：owner/repo、GitHub 链接、纯关键词 */
    public static JSONObject parseInput(String raw) throws Exception {
        String s = raw == null ? "" : raw.trim();
        if (s.isEmpty()) return null;

        if (s.contains("://") || s.toLowerCase().startsWith("github.com/") || s.toLowerCase().startsWith("www.github.com/")) {
            String t = s.contains("://") ? s : "https://" + s;
            try {
                URL u = new URL(t);
                String host = u.getHost() == null ? "" : u.getHost().toLowerCase();
                if (host.endsWith("github.com")) {
                    String[] parts = u.getPath().split("/");
                    java.util.List<String> seg = new java.util.ArrayList<>();
                    for (String p : parts) if (!p.isEmpty()) seg.add(p);
                    if (seg.size() >= 2) {
                        JSONObject o = new JSONObject();
                        o.put("kind", "repo");
                        o.put("owner", seg.get(0));
                        o.put("name", stripGit(seg.get(1)));
                        return o;
                    }
                    if (seg.size() == 1) {
                        JSONObject o = new JSONObject();
                        o.put("kind", "query");
                        o.put("query", seg.get(0));
                        return o;
                    }
                }
            } catch (Exception ignored) {
            }
        }

        String[] segs = s.split("/");
        if (segs.length == 2 && isToken(segs[0]) && isToken(segs[1])) {
            JSONObject o = new JSONObject();
            o.put("kind", "repo");
            o.put("owner", segs[0]);
            o.put("name", stripGit(segs[1]));
            return o;
        }

        JSONObject o = new JSONObject();
        o.put("kind", "query");
        o.put("query", s);
        return o;
    }

    private static String stripGit(String s) {
        return s.endsWith(".git") ? s.substring(0, s.length() - 4) : s;
    }

    private static boolean isToken(String s) {
        return !s.isEmpty() && s.length() <= 100 && s.matches("[A-Za-z0-9._-]+");
    }

    /** 关键词搜索，按 Star 降序；includeForks 时补 fork:true */
    public JSONObject search(String query, boolean includeForks) throws Exception {
        String q = includeForks ? query + " fork:true" : query;
        String url = "https://api.github.com/search/repositories?q=" + URLEncoder.encode(q, "UTF-8")
                + "&sort=stars&order=desc&per_page=50";
        Resp r = get(url);
        JSONObject out = new JSONObject();
        if (r.code < 200 || r.code >= 300) {
            out.put("error", errorMessage(r));
            return out;
        }
        JSONObject json = new JSONObject(r.body);
        JSONArray items = json.optJSONArray("items");
        if (items == null) items = new JSONArray();
        // 二次排序，确保严格按 Star 降序
        JSONArray sorted = sortByStars(items);
        out.put("repos", sorted);
        out.put("total", json.optInt("total_count", sorted.length()));
        out.put("rate", rate(r));
        return out;
    }

    private static JSONArray sortByStars(JSONArray items) throws Exception {
        java.util.List<JSONObject> list = new java.util.ArrayList<>();
        for (int i = 0; i < items.length(); i++) list.add(items.getJSONObject(i));
        list.sort((a, b) -> b.optInt("stargazers_count", 0) - a.optInt("stargazers_count", 0));
        JSONArray out = new JSONArray();
        for (JSONObject o : list) out.put(o);
        return out;
    }

    public JSONObject repo(String owner, String name) throws Exception {
        Resp r = get("https://api.github.com/repos/" + owner + "/" + name);
        JSONObject out = new JSONObject();
        if (r.code < 200 || r.code >= 300) {
            out.put("error", errorMessage(r));
            return out;
        }
        out.put("repo", new JSONObject(r.body));
        out.put("rate", rate(r));
        return out;
    }

    /** 某用户的公开项目（最近更新前 100 个）；未登录只返回 public，type=owner 排除组织成员仓库 */
    public JSONObject userRepos(String login) throws Exception {
        String url = "https://api.github.com/users/" + login
                + "/repos?sort=updated&direction=desc&per_page=100&type=owner";
        Resp r = get(url);
        JSONObject out = new JSONObject();
        if (r.code < 200 || r.code >= 300) {
            out.put("error", errorMessage(r));
            return out;
        }
        out.put("repos", new JSONArray(r.body));
        out.put("rate", rate(r));
        return out;
    }

    /** 拉发布版本，并给每个附件补 meta（平台/架构/最低系统推断） */
    public JSONObject releases(String owner, String name) throws Exception {
        Resp r = get("https://api.github.com/repos/" + owner + "/" + name + "/releases?per_page=30");
        JSONObject out = new JSONObject();
        if (r.code < 200 || r.code >= 300) {
            out.put("error", errorMessage(r));
            return out;
        }
        JSONArray list = new JSONArray(r.body);
        JSONArray result = new JSONArray();
        for (int i = 0; i < list.length(); i++) {
            JSONObject rel = list.getJSONObject(i);
            if (rel.optBoolean("draft", false)) continue;
            String body = rel.optString("body", "");
            JSONArray assets = rel.optJSONArray("assets");
            JSONArray enriched = new JSONArray();
            if (assets != null) {
                for (int j = 0; j < assets.length(); j++) {
                    JSONObject a = assets.getJSONObject(j);
                    a.put("meta", AssetMeta.inspect(a.optString("name", ""), body));
                    enriched.put(a);
                }
            }
            rel.put("assets", enriched);
            result.put(rel);
        }
        out.put("releases", result);
        out.put("rate", rate(r));
        return out;
    }
}
