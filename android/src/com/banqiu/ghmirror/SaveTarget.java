package com.banqiu.ghmirror;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;

/**
 * 保存目标：把下载流写到系统的「下载 / GHMirror」目录。
 * Android 10（API 29）及以上走 MediaStore（免存储权限）；9 及以下直接写公共目录（需写权限）。
 * 调用时机：Downloader 每次尝试通道时 create 一个，成功后 commit，失败 abort。
 */
public class SaveTarget {

    private final Context ctx;
    private final boolean legacy;
    private Uri uri;          // MediaStore 行
    private File file;        // 旧系统直接文件
    private OutputStream os;
    private String displayName;
    private String relPath = "Download/GHMirror";

    private SaveTarget(Context ctx) {
        this.ctx = ctx;
        this.legacy = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q;
    }

    public static SaveTarget create(Context ctx, String name, String mime) throws IOException {
        SaveTarget t = new SaveTarget(ctx);
        t.displayName = t.uniqueName(name);
        try {
            if (t.legacy) {
                File dir = new File(Environment.getExternalStoragePublicDirectory(
                        Environment.DIRECTORY_DOWNLOADS), "GHMirror");
                if (!dir.exists() && !dir.mkdirs()) throw new IOException("无法创建下载目录");
                t.file = new File(dir, t.displayName);
                t.os = new FileOutputStream(t.file);
            } else {
                ContentResolver cr = ctx.getContentResolver();
                ContentValues cv = new ContentValues();
                cv.put(MediaStore.Downloads.DISPLAY_NAME, t.displayName);
                cv.put(MediaStore.Downloads.MIME_TYPE, mime);
                cv.put(MediaStore.Downloads.RELATIVE_PATH, t.relPath);
                cv.put(MediaStore.Downloads.IS_PENDING, 1);
                t.uri = cr.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv);
                if (t.uri == null) throw new IOException("无法在下载目录创建文件");
                t.os = cr.openOutputStream(t.uri);
                if (t.os == null) throw new IOException("无法写入下载目录");
            }
        } catch (SecurityException se) {
            throw new IOException("没有写入「下载」目录的权限");
        }
        return t;
    }

    /** 同名文件自动追加 (1)、(2)… */
    private String uniqueName(String name) {
        String base = name;
        String ext = "";
        int dot = name.lastIndexOf('.');
        if (dot > 0) {
            base = name.substring(0, dot);
            ext = name.substring(dot);
        }
        String candidate = name;
        int i = 1;
        while (exists(candidate) && i < 500) {
            candidate = base + " (" + i + ")" + ext;
            i++;
        }
        return candidate;
    }

    private boolean exists(String name) {
        if (legacy) {
            File dir = new File(Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS), "GHMirror");
            return new File(dir, name).exists();
        }
        ContentResolver cr = ctx.getContentResolver();
        Cursor c = null;
        try {
            c = cr.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    new String[]{MediaStore.Downloads._ID},
                    MediaStore.Downloads.DISPLAY_NAME + "=? AND " + MediaStore.Downloads.RELATIVE_PATH + "=?",
                    new String[]{name, relPath + "/"}, null);
            return c != null && c.moveToFirst();
        } catch (Exception e) {
            return false;
        } finally {
            if (c != null) c.close();
        }
    }

    public OutputStream stream() {
        return os;
    }

    public String displayPath() {
        return relPath + "/" + displayName;
    }

    /** 成功：关闭流并结束 pending 状态 */
    public void commit() {
        closeQuietly();
        if (!legacy && uri != null) {
            ContentValues cv = new ContentValues();
            cv.put(MediaStore.Downloads.IS_PENDING, 0);
            try {
                ctx.getContentResolver().update(uri, cv, null, null);
            } catch (Exception ignored) {
            }
        }
        // 通知媒体库（旧系统需要）
        if (legacy && file != null) {
            android.media.MediaScannerConnection.scanFile(ctx,
                    new String[]{file.getAbsolutePath()}, null, null);
        }
    }

    /** 失败/取消：删掉半成品 */
    public void abort() {
        closeQuietly();
        try {
            if (!legacy && uri != null) ctx.getContentResolver().delete(uri, null, null);
            if (legacy && file != null && file.exists()) file.delete();
        } catch (Exception ignored) {
        }
    }

    private void closeQuietly() {
        if (os != null) {
            try {
                os.close();
            } catch (Exception ignored) {
            }
            os = null;
        }
    }

    public static String mimeOf(String name) {
        String n = name.toLowerCase();
        if (n.endsWith(".apk")) return "application/vnd.android.package-archive";
        if (n.endsWith(".zip")) return "application/zip";
        if (n.endsWith(".dmg")) return "application/octet-stream";
        if (n.endsWith(".exe") || n.endsWith(".msi")) return "application/octet-stream";
        if (n.endsWith(".txt") || n.endsWith(".md")) return "text/plain";
        return "application/octet-stream";
    }
}
