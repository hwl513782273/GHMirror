package com.banqiu.ghmirror;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * 设置存储：SharedPreferences 保存 token / 字体档位 / 通道列表。
 * 调用时机：应用启动、设置面板读写时。
 */
public class Store {

    private static final String PREF = "ghmirror_settings";
    private final SharedPreferences sp;

    public Store(Context ctx) {
        sp = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE);
        if (!sp.contains("channels")) {
            try {
                sp.edit().putString("channels", defaultChannels().toString()).apply();
            } catch (JSONException ignored) {
            }
        }
    }

    /** 内置通道：三个加速镜像 + GitHub 直连（顺序即优先级） */
    public static JSONArray defaultChannels() throws JSONException {
        JSONArray arr = new JSONArray();
        arr.put(channel("ghfast", "ghfast.top", "https://ghfast.top/", true, true));
        arr.put(channel("ghproxy", "gh-proxy.com", "https://gh-proxy.com/", true, true));
        arr.put(channel("ghnet", "ghproxy.net", "https://ghproxy.net/", true, true));
        arr.put(channel("direct", "GitHub 直连", "", true, true));
        return arr;
    }

    private static JSONObject channel(String id, String name, String prefix, boolean enabled, boolean builtin)
            throws JSONException {
        JSONObject o = new JSONObject();
        o.put("id", id);
        o.put("name", name);
        o.put("prefix", prefix);
        o.put("enabled", enabled);
        o.put("builtin", builtin);
        return o;
    }

    public JSONObject get() throws JSONException {
        JSONObject o = new JSONObject();
        o.put("downloadDir", "下载/GHMirror");
        o.put("token", sp.getString("token", ""));
        o.put("fontScale", (double) sp.getFloat("fontScale", 1f));
        o.put("includeForks", sp.getBoolean("includeForks", false));
        o.put("revealAfterDownload", sp.getBoolean("revealAfterDownload", false));
        o.put("channels", channels());
        return o;
    }

    public JSONArray channels() throws JSONException {
        String raw = sp.getString("channels", null);
        if (raw == null || raw.isEmpty()) return defaultChannels();
        try {
            JSONArray arr = new JSONArray(raw);
            return arr.length() == 0 ? defaultChannels() : arr;
        } catch (JSONException e) {
            return defaultChannels();
        }
    }

    public void patch(JSONObject p) {
        SharedPreferences.Editor e = sp.edit();
        if (p.has("token")) e.putString("token", p.optString("token", ""));
        if (p.has("fontScale")) e.putFloat("fontScale", (float) p.optDouble("fontScale", 1.0));
        if (p.has("includeForks")) e.putBoolean("includeForks", p.optBoolean("includeForks", false));
        if (p.has("revealAfterDownload")) e.putBoolean("revealAfterDownload", p.optBoolean("revealAfterDownload", false));
        if (p.has("channels")) e.putString("channels", p.optJSONArray("channels") == null
                ? "[]" : p.optJSONArray("channels").toString());
        e.apply();
    }

    public void setChannels(JSONArray arr) {
        sp.edit().putString("channels", arr.toString()).apply();
    }

    /** 实际参与下载的通道（保持顺序） */
    public JSONArray activeChannels() throws JSONException {
        JSONArray all = channels();
        JSONArray out = new JSONArray();
        for (int i = 0; i < all.length(); i++) {
            JSONObject c = all.getJSONObject(i);
            if (c.optBoolean("enabled", true)) out.put(c);
        }
        return out;
    }

    public String token() {
        return sp.getString("token", "");
    }

    public boolean includeForks() {
        return sp.getBoolean("includeForks", false);
    }
}
