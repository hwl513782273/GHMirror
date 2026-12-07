import Foundation

// 附件「平台 / 架构 / 最低系统版本」推断。
// 调用时机：DetailPane 渲染每个附件行时调用；依据 = 文件扩展名 + 文件名关键词 + Release 说明正文。
// 重要：GitHub 附件**本身没有系统要求字段**，所以这里的一切都是推断，界面必须标明来源，不能编造。
struct AssetMeta {
    /// 平台与版本合并展示的徽标，如 "macOS 12+"、"macOS"、"Windows"、"平台未标注"
    var versionChip: String?
    /// 架构徽标，如 "arm64"、"universal"、"Intel"
    var archChip: String?
    /// 版本是真实推断出来的（false = 只知道平台，版本未标注）
    var hasVersion = false
    /// 悬停提示：说明来源与依据
    var tooltip = ""

    /// 无需标注的文件类型（校验/说明文件）
    static let skipKinds: Set<String> = ["ASC", "SIG", "TXT", "MD", "JSON", "SHA256", "SHA512"]

    static func inspect(asset: GHAsset, release: GHRelease?) -> AssetMeta {
        var meta = AssetMeta()

        // 校验文件、说明文件不标注系统要求，避免噪声
        if skipKinds.contains(asset.kindLabel) {
            meta.tooltip = "校验/说明文件，不适用系统要求"
            return meta
        }

        let name = asset.name
        let lower = name.lowercased()

        // ── 1) 平台：扩展名优先，其次文件名关键词
        var platform: String? = nil
        if asset.isDMG || lower.hasSuffix(".pkg") {
            platform = "macOS"
        } else if lower.hasSuffix(".exe") || lower.hasSuffix(".msi") {
            platform = "Windows"
        } else if lower.hasSuffix(".deb") || lower.hasSuffix(".rpm") || lower.hasSuffix(".appimage") {
            platform = "Linux"
        } else if lower.hasSuffix(".apk") {
            platform = "Android"
        } else if lower.hasSuffix(".ipa") {
            platform = "iOS"
        }

        // 扩展名判不出来时（含 .zip / 无扩展名的裸二进制），按文件名关键词兜底
        if platform == nil {
            let l = lower
            if l.range(of: "macos|osx|darwin|mac[-_.]|apple[-_.]?silicon", options: .regularExpression) != nil {
                platform = "macOS"
            } else if l.contains("linux") {
                platform = "Linux"
            } else if l.range(of: "windows|win32|win64|win[-_.]|\\.exe", options: .regularExpression) != nil {
                platform = "Windows"
            } else if l.contains("android") {
                platform = "Android"
            }
        }

        // ── 2) 架构：先看文件名，再看 Release 说明（"Intel and Apple Silicon" 这类表述）
        if lower.contains("universal") {
            meta.archChip = "universal"
        } else if lower.contains("arm64") || lower.contains("aarch64")
                    || lower.contains("apple-silicon") || lower.contains("applesilicon")
                    || lower.contains("silicon") {
            meta.archChip = "arm64"
        } else if lower.contains("x86_64") || lower.contains("amd64") || lower.contains("x64")
                    || lower.contains("intel") || lower.contains("i386") {
            meta.archChip = "Intel"
        }

        if meta.archChip == nil, let b = release?.body?.lowercased() {
            let both = b.contains("intel and apple silicon") || b.contains("apple silicon and intel")
                || b.contains("universal binary") || b.contains("universal2") || b.contains("二者都支持")
            if both {
                meta.archChip = "universal"
            } else if b.contains("apple silicon") {
                meta.archChip = "arm64"
            }
        }

        // ── 3) 最低系统版本（先看文件名，再看 Release 说明正文）
        var version: (major: Int, minor: Int)? = nil
        var source = ""

        if let v = versionInName(lower) {
            version = v
            source = "文件名"
        } else if let v = versionInNotes(release?.body) {
            version = v
            source = "Release 说明"
        }

        // ── 4) 组装徽标
        if let p = platform {
            if p == "macOS", let v = version {
                meta.versionChip = v.minor > 0 ? "macOS \(v.major).\(v.minor)+" : "macOS \(v.major)+"
                meta.hasVersion = true
            } else if p == "macOS" {
                meta.versionChip = "macOS"
            } else {
                meta.versionChip = p
            }
        } else {
            meta.versionChip = "平台未标注"
        }

        // ── 5) tooltip：把依据讲清楚
        var lines: [String] = []
        lines.append("平台：\(platform ?? "无法从文件名判断")")
        if let a = meta.archChip { lines.append("架构：\(a)") }
        if let v = version {
            let vs = v.minor > 0 ? "\(v.major).\(v.minor)" : "\(v.major)"
            lines.append("最低系统：macOS \(vs)+（推断自\(source)）")
        } else if platform == "macOS" {
            lines.append("最低系统：附件名与 Release 说明均未标注")
        }
        lines.append("GitHub 附件不含系统要求字段，此处为推断")
        meta.tooltip = lines.joined(separator: "\n")

        return meta
    }

    // MARK: - 文件名里的版本号

    private static func versionInName(_ lower: String) -> (Int, Int)? {
        let patterns = [
            #"macos[ _.-]?(\d{1,2})(?:[._](\d{1,2}))?"#,
            #"osx[ _.-]?(\d{1,2})(?:[._](\d{1,2}))?"#,
            #"mac[ _.-]?1([0-5])(?:[._](\d{1,2}))?"#
        ]
        for (idx, p) in patterns.enumerated() {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) else { continue }
            let range = NSRange(lower.startIndex..., in: lower)
            guard let m = re.firstMatch(in: lower, options: [], range: range) else { continue }
            if let majorRange = Range(m.range(at: 1), in: lower), let major = Int(lower[majorRange]) {
                // 第三个模式是 "mac_11" 这类写法，major 被括号吞掉了 1 位
                let realMajor = idx == 2 ? 10 + major : major
                var minor = 0
                if m.numberOfRanges > 2, let mr = Range(m.range(at: 2), in: lower), let mv = Int(lower[mr]) {
                    minor = mv
                }
                if realMajor >= 10 && realMajor <= 30 { return (realMajor, minor) }
            }
        }
        return nil
    }

    // MARK: - Release 说明正文里的版本号（保守匹配，避免把"兼容 macOS 27"当成最低要求）

    private static func versionInNotes(_ body: String?) -> (Int, Int)? {
        guard let body = body, !body.isEmpty else { return nil }
        let patterns = [
            // requires macOS 12 / 需要 macOS 12 / minimum macOS 11 / at least macOS 10.13
            #"(?:requires?|required|needs?|minimum|at\s+least|支持|需要|最低)[^\n]{0,26}?mac\s?os(?:\s?x)?\s*(\d{1,2})(?:\.(\d{1,2}))?"#,
            // macOS 12+ / macOS 12 or later / macOS 12 及以上
            #"mac\s?os(?:\s?x)?\s*(\d{1,2})(?:\.(\d{1,2}))?\s*(?:\+|or\s+(?:later|above|newer)|and\s+(?:later|above)|及以上|以上)"#,
            // 支持 macOS 12.3
            #"支持\s*mac\s?os\s*(\d{1,2})(?:\.(\d{1,2}))?"#
        ]

        var found: [(Int, Int)] = []
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) else { continue }
            let range = NSRange(body.startIndex..., in: body)
            re.enumerateMatches(in: body, options: [], range: range) { m, _, _ in
                guard let m = m, let mr = Range(m.range(at: 1), in: body), let major = Int(body[mr]) else { return }
                guard major >= 10, major <= 30 else { return }
                var minor = 0
                if m.numberOfRanges > 2, let nr = Range(m.range(at: 2), in: body), let mv = Int(body[nr]) {
                    minor = mv
                }
                found.append((major, minor))
            }
        }
        // 取最小：说明里若既有"要求 12"又有"推荐 13"，最低要求是 12
        guard let min = found.min(by: { ($0.0, $0.1) < ($1.0, $1.1) }) else { return nil }
        return min
    }
}
