package com.banqiu.ghmirror;

import android.content.Context;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/**
 * 下载内核：通道按序试、流式写盘、实时速度、失败自动换道（与桌面版同策略）。
 * 调用时机：JS 发起下载时 start()；进度通过 Listener 回传，由 Activity 转发给 WebView。
 */
public class Downloader {

    private static final String TAG = "GHMirror";

    public interface Listener {
        void onProgress(JSONObject p);
    }

    private static final int STALL_MS = 12000;    // 12 秒无数据判定卡死
    private static final int BUFFER = 64 * 1024;

    private final Context ctx;
    private volatile boolean cancelled;
    private volatile HttpURLConnection conn;
    private Thread thread;

    private String name;
    private long declaredSize;
    private long received;
    private long total;
    private volatile long lastDataAt;
    private long lastTickAt;
    private long lastTickBytes;
    private double speed;
    private String channel = "";
    private final JSONArray tried = new JSONArray();
    private String state = "idle";
    private String message = "";
    private String savedPath = "";
    private Listener listener;

    public Downloader(Context ctx) {
        this.ctx = ctx;
    }

    public boolean isRunning() {
        return thread != null && thread.isAlive();
    }

    public void start(String assetName, long size, JSONArray candidates, Listener l) {
        if (isRunning()) return;
        reset();
        name = assetName;
        declaredSize = size > 0 ? size : 0;
        total = declaredSize;
        listener = l;
        state = "downloading";
        emit();
        final JSONArray cands = candidates == null ? new JSONArray() : candidates;
        thread = new Thread(() -> run(cands), "ghmirror-dl");
        thread.start();
        startWatchdog();
    }

    /**
     * 看门狗：独立线程盯「多久没收到数据」。
     * 关键原因：卡死检测原本写在读循环里，一旦 read() 阻塞就永远执行不到，
     * 所以必须用外部线程兜底 —— 超时直接 disconnect，让阻塞的 read 抛异常走换道逻辑。
     */
    private void startWatchdog() {
        Thread w = new Thread(() -> {
            while (!cancelled && isRunning()) {
                try {
                    Thread.sleep(1000);
                } catch (InterruptedException e) {
                    return;
                }
                if (!"downloading".equals(state)) return;
                long idle = System.currentTimeMillis() - lastDataAt;
                if (idle > STALL_MS) {
                    Log.d(TAG, "watchdog: 已 " + idle + "ms 无数据，断开并换道");
                    HttpURLConnection c = conn;
                    if (c != null) {
                        try {
                            c.disconnect();
                        } catch (Exception ignored) {
                        }
                    }
                    return;
                }
            }
        }, "ghmirror-watchdog");
        w.setDaemon(true);
        w.start();
    }

    public void cancel() {
        cancelled = true;
        HttpURLConnection c = conn;
        if (c != null) {
            try {
                c.disconnect();
            } catch (Exception ignored) {
            }
        }
        state = "idle";
        speed = 0;
        emit();
    }

    private void reset() {
        cancelled = false;
        received = 0;
        total = 0;
        speed = 0;
        channel = "";
        message = "";
        savedPath = "";
        state = "idle";
        while (tried.length() > 0) tried.remove(0);
    }

    private void run(JSONArray candidates) {
        for (int i = 0; i < candidates.length(); i++) {
            if (cancelled) return;
            JSONObject cand;
            try {
                cand = candidates.getJSONObject(i);
            } catch (Exception e) {
                continue;
            }
            String chName = cand.optString("name", "通道");
            String url = cand.optString("url", "");
            if (url.isEmpty()) continue;
            channel = chName;
            received = 0;
            speed = 0;
            lastTickBytes = 0;
            lastTickAt = System.currentTimeMillis();
            lastDataAt = System.currentTimeMillis();
            emit();

            SaveTarget target = null;
            try {
                Log.d(TAG, "尝试通道 " + (i + 1) + "/" + candidates.length() + "：" + chName);
                target = SaveTarget.create(ctx, name, SaveTarget.mimeOf(name));
                HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
                conn = c;
                c.setConnectTimeout(20000);
                c.setReadTimeout(15000);
                c.setInstanceFollowRedirects(true);
                c.setRequestProperty("User-Agent", "GHMirror/1.1 (Android)");
                c.setRequestProperty("Accept", "*/*");
                c.setRequestProperty("Accept-Encoding", "identity");

                int code = c.getResponseCode();
                if (code < 200 || code >= 300) {
                    failed(target, "HTTP " + code);
                    continue;
                }
                Log.d(TAG, "通道通，开始接收 len=" + c.getContentLengthLong());
                long len = c.getContentLengthLong();
                if (len > 0) total = len;

                InputStream is = c.getInputStream();
                OutputStream os = target.stream();
                byte[] buf = new byte[BUFFER];
                String stallReason = null;
                while (true) {
                    if (cancelled) {
                        target.abort();
                        state = "idle";
                        emit();
                        return;
                    }
                    int n = is.read(buf);
                    if (n < 0) break;
                    if (n == 0) continue;
                    os.write(buf, 0, n);
                    received += n;
                    long now = System.currentTimeMillis();
                    lastDataAt = now;
                    if (now - lastTickAt >= 400) {
                        double dt = (now - lastTickAt) / 1000.0;
                        long delta = received - lastTickBytes;
                        lastTickBytes = received;
                        lastTickAt = now;
                        double inst = dt > 0 ? delta / dt : 0;
                        speed = speed <= 0 ? inst : speed * 0.55 + inst * 0.45;
                        if (inst <= 0) speed *= 0.8;
                        emit();
                    }
                    if (now - lastDataAt > STALL_MS) {
                        stallReason = "无数据传输";
                        break;
                    }
                }
                try {
                    is.close();
                } catch (Exception ignored) {
                }

                if (stallReason != null) {
                    failed(target, stallReason);
                    continue;
                }
                if (total > 0 && received < total) {
                    failed(target, "文件不完整");
                    continue;
                }
                target.commit();
                savedPath = target.displayPath();
                total = total > 0 ? total : received;
                received = total;
                speed = 0;
                state = "finished";
                emit();
                return;
            } catch (Exception e) {
                failed(target, e.getMessage() == null ? "网络错误" : e.getMessage());
            } finally {
                conn = null;
            }
        }
        // 所有通道都失败
        state = "failed";
        message = "所有下载通道均失败" + (tried.length() > 0 ? "：" + tried.toString() : "");
        speed = 0;
        emit();
    }

    private void failed(SaveTarget target, String reason) {
        Log.d(TAG, "通道失败：" + channel + " / " + reason + "，已收 " + received);
        if (target != null) target.abort();
        try {
            tried.put(channel + "（" + reason + "）");
        } catch (Exception ignored) {
        }
        message = reason;
        emit();
    }

    private void emit() {
        if (listener == null) return;
        try {
            JSONObject p = new JSONObject();
            p.put("state", state);
            p.put("name", name == null ? "" : name);
            p.put("received", received);
            p.put("total", total);
            p.put("speed", speed);
            p.put("channel", channel);
            p.put("tried", tried);
            p.put("path", savedPath);
            p.put("message", message);
            listener.onProgress(p);
        } catch (Exception ignored) {
        }
    }
}
