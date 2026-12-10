package com.banqiu.ghmirror;

import org.json.JSONObject;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 附件「平台 / 架构 / 最低系统版本」推断，口径与 macOS / Windows 版一致。
 * 调用时机：加载 Release 后为每个附件调一次；数据源 = 文件名 + Release 说明正文。
 * 注意：GitHub 附件本身没有系统要求字段，这里全部是推断，界面必须标明来源。
 */
public class AssetMeta {

    /** 文件类型短标签 */
    public static String kindLabel(String name) {
        String n = name == null ? "" : name.toLowerCase(Locale.ROOT);
        String[][] table = {
                {".dmg", "DMG"}, {".pkg", "PKG"}, {".zip", "ZIP"}, {".tar.gz", "TGZ"}, {".tgz", "TGZ"},
                {".tar.xz", "TXZ"}, {".7z", "7Z"}, {".app", "APP"}, {".exe", "EXE"}, {".msi", "MSI"},
                {".apk", "APK"}, {".deb", "DEB"}, {".rpm", "RPM"}, {".txt", "TXT"}, {".md", "MD"},
                {".asc", "ASC"}, {".sig", "SIG"}, {".json", "JSON"}
        };
        for (String[] row : table) if (n.endsWith(row[0])) return row[1];
        Matcher m = Pattern.compile("\\.([a-z0-9]{1,4})$").matcher(n);
        return m.find() ? m.group(1).toUpperCase(Locale.ROOT) : "FILE";
    }

    private static boolean isSkip(String kind) {
        return "ASC".equals(kind) || "SIG".equals(kind) || "TXT".equals(kind)
                || "MD".equals(kind) || "JSON".equals(kind);
    }

    /** 排序优先级：DMG 最前，校验文件垫底；Android 端把 .apk 也提到很前 */
    public static int priority(String name) {
        String n = name == null ? "" : name.toLowerCase(Locale.ROOT);
        if (n.matches(".*(\\.sha256|\\.sha512|\\.txt|\\.md|\\.asc|\\.sig|\\.json)$")
                || n.contains("checksum") || n.contains("sha256sum")) return 900;
        if (n.endsWith(".exe") || n.endsWith(".msi") || n.contains("windows")) return 800;

        int type = 50;
        if (n.endsWith(".apk")) type = 0;          // 手机上 APK 最有用
        else if (n.endsWith(".dmg")) type = 10;
        else if (n.endsWith(".pkg")) type = 20;
        else if (n.endsWith(".zip")) type = 30;
        else if (n.matches(".*(\\.tar\\.gz|\\.tgz|\\.tar\\.xz|\\.7z)$")) type = 40;

        int plat = 0;
        if (n.contains("android") || n.contains("arm64-v8a") || n.contains("universal")) plat -= 5;
        if (n.contains("macos") || n.contains("darwin") || n.contains("osx") || n.contains("apple")) plat -= 2;
        if (n.contains("linux")) plat += 20;

        return type + plat;
    }

    private static String platformOf(String n) {
        if (n.endsWith(".apk")) return "Android";
        if (n.endsWith(".aab")) return "Android";
        if (n.endsWith(".dmg") || n.endsWith(".pkg")) return "macOS";
        if (n.endsWith(".exe") || n.endsWith(".msi")) return "Windows";
        if (n.endsWith(".deb") || n.endsWith(".rpm") || n.endsWith(".appimage")) return "Linux";
        if (n.endsWith(".ipa")) return "iOS";
        if (n.contains("android")) return "Android";
        if (Pattern.compile("macos|osx|darwin|mac[._-]").matcher(n).find()) return "macOS";
        if (n.contains("linux")) return "Linux";
        if (Pattern.compile("windows|win32|win64|win[._-]").matcher(n).find()) return "Windows";
        return null;
    }

    private static String archOf(String n, String body) {
        if (n.contains("universal")) return "universal";
        if (Pattern.compile("arm64|aarch64|apple-silicon|applesilicon|silicon").matcher(n).find()) return "arm64";
        if (Pattern.compile("x86_64|amd64|x64|intel|i386|x86").matcher(n).find()) return "x86";
        String b = body == null ? "" : body.toLowerCase(Locale.ROOT);
        if (Pattern.compile("intel and apple silicon|apple silicon and intel|universal binary").matcher(b).find())
            return "universal";
        if (b.contains("apple silicon")) return "arm64";
        return null;
    }

    private static int[] versionInName(String n) {
        Pattern[] pats = {
                Pattern.compile("macos[ _.-]?(\\d{1,2})(?:[._](\\d{1,2}))?"),
                Pattern.compile("osx[ _.-]?(\\d{1,2})(?:[._](\\d{1,2}))?")
        };
        for (Pattern p : pats) {
            Matcher m = p.matcher(n);
            if (!m.find()) continue;
            int major = Integer.parseInt(m.group(1));
            int minor = m.group(2) != null ? Integer.parseInt(m.group(2)) : 0;
            if (major >= 10 && major <= 30) return new int[]{major, minor};
        }
        return null;
    }

    private static int[] versionInNotes(String body) {
        if (body == null || body.isEmpty()) return null;
        Pattern[] pats = {
                Pattern.compile("(?:requires?|required|needs?|minimum|at\\s+least|支持|需要|最低)[^\\n]{0,26}?mac\\s?os(?:\\s?x)?\\s*(\\d{1,2})(?:\\.(\\d{1,2}))?", Pattern.CASE_INSENSITIVE),
                Pattern.compile("mac\\s?os(?:\\s?x)?\\s*(\\d{1,2})(?:\\.(\\d{1,2}))?\\s*(?:\\+|or\\s+(?:later|above|newer)|and\\s+(?:later|above)|及以上|以上)", Pattern.CASE_INSENSITIVE),
                Pattern.compile("支持\\s*mac\\s?os\\s*(\\d{1,2})(?:\\.(\\d{1,2}))?", Pattern.CASE_INSENSITIVE)
        };
        int[] best = null;
        for (Pattern p : pats) {
            Matcher m = p.matcher(body);
            while (m.find()) {
                int major = Integer.parseInt(m.group(1));
                if (major < 10 || major > 30) continue;
                int minor = m.group(2) != null ? Integer.parseInt(m.group(2)) : 0;
                if (best == null || major < best[0] || (major == best[0] && minor < best[1])) {
                    best = new int[]{major, minor};
                }
            }
        }
        return best;
    }

    /** 生成 attach 到 asset 上的 meta 对象 */
    public static JSONObject inspect(String name, String body) {
        JSONObject out = new JSONObject();
        try {
            String kind = kindLabel(name);
            out.put("kind", kind);
            out.put("priority", priority(name));
            if (isSkip(kind)) {
                out.put("tooltip", "校验/说明文件，不适用系统要求");
                return out;
            }
            String n = name == null ? "" : name.toLowerCase(Locale.ROOT);
            String platform = platformOf(n);
            String arch = archOf(n, body);
            int[] version = versionInName(n);
            String source = "文件名";
            if (version == null) {
                version = versionInNotes(body);
                source = "Release 说明";
            }

            String versionChip = null;
            boolean hasVersion = false;
            if (platform != null) {
                if ("macOS".equals(platform) && version != null) {
                    versionChip = version[1] > 0
                            ? "macOS " + version[0] + "." + version[1] + "+"
                            : "macOS " + version[0] + "+";
                    hasVersion = true;
                } else {
                    versionChip = platform;
                }
            } else {
                versionChip = "平台未标注";
            }
            out.put("versionChip", versionChip);
            out.put("archChip", arch);
            out.put("hasVersion", hasVersion);
            out.put("platform", platform == null ? "" : platform);

            StringBuilder tip = new StringBuilder();
            tip.append("平台：").append(platform == null ? "无法从文件名判断" : platform);
            if (arch != null) tip.append("\n架构：").append(arch);
            if (version != null) {
                String v = version[1] > 0 ? version[0] + "." + version[1] : String.valueOf(version[0]);
                tip.append("\n最低系统：macOS ").append(v).append("+（推断自").append(source).append("）");
            } else if ("macOS".equals(platform)) {
                tip.append("\n最低系统：附件名与 Release 说明均未标注");
            }
            tip.append("\nGitHub 附件不含系统要求字段，此处为推断");
            out.put("tooltip", tip.toString());
        } catch (Exception e) {
            // 推断失败不能影响列表渲染
        }
        return out;
    }
}
