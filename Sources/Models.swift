import Foundation

// GitHub REST API 的数据模型。
// 调用时机：GitHubAPI 解码 JSON 后供列表/详情视图渲染使用。

/// 仓库作者
struct GHOwner: Decodable {
    let login: String
    let avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case login
        case avatarURL = "avatar_url"
    }
}

/// 仓库
struct GHRepo: Identifiable, Decodable, Hashable {
    let id: Int
    let name: String
    let fullName: String
    let ownerLogin: String
    let avatarURL: String?
    let summary: String?
    let stars: Int
    let htmlURL: String
    let language: String?
    let fork: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, owner, language, fork
        case fullName = "full_name"
        case summary = "description"
        case stars = "stargazers_count"
        case htmlURL = "html_url"
    }

    enum OwnerKeys: String, CodingKey {
        case login
        case avatarURL = "avatar_url"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? "unknown"
        fullName = (try? c.decode(String.self, forKey: .fullName)) ?? name
        summary = try? c.decodeIfPresent(String.self, forKey: .summary)
        stars = (try? c.decodeIfPresent(Int.self, forKey: .stars)) ?? 0
        htmlURL = (try? c.decodeIfPresent(String.self, forKey: .htmlURL)) ?? ""
        language = try? c.decodeIfPresent(String.self, forKey: .language)
        fork = (try? c.decodeIfPresent(Bool.self, forKey: .fork)) ?? false
        if let o = try? c.nestedContainer(keyedBy: OwnerKeys.self, forKey: .owner) {
            ownerLogin = (try? o.decode(String.self, forKey: .login)) ?? "-"
            avatarURL = try? o.decodeIfPresent(String.self, forKey: .avatarURL)
        } else {
            ownerLogin = "-"
            avatarURL = nil
        }
    }
}

/// Release 里的单个附件文件
struct GHAsset: Identifiable, Decodable, Hashable {
    let id: Int
    let name: String
    let size: Int
    let downloadURL: String
    let downloadCount: Int

    enum CodingKeys: String, CodingKey {
        case id, name, size
        case downloadURL = "browser_download_url"
        case downloadCount = "download_count"
    }

    /// 是否 DMG 安装包
    var isDMG: Bool { name.lowercased().hasSuffix(".dmg") }

    /// 文件类型短标签（只认常见后缀，避免 "asc_7.15.0_linux_amd64" 这类被误判）
    var kindLabel: String {
        let n = name.lowercased()
        if n.hasSuffix(".dmg") { return "DMG" }
        if n.hasSuffix(".pkg") { return "PKG" }
        if n.hasSuffix(".zip") { return "ZIP" }
        if n.hasSuffix(".tar.gz") || n.hasSuffix(".tgz") { return "TGZ" }
        if n.hasSuffix(".tar.xz") { return "TXZ" }
        if n.hasSuffix(".7z") { return "7Z" }
        if n.hasSuffix(".app") { return "APP" }
        if n.hasSuffix(".exe") { return "EXE" }
        if n.hasSuffix(".msi") { return "MSI" }
        if n.hasSuffix(".apk") { return "APK" }
        if n.hasSuffix(".deb") { return "DEB" }
        if n.hasSuffix(".rpm") { return "RPM" }
        if n.hasSuffix(".txt") { return "TXT" }
        if n.hasSuffix(".md") { return "MD" }
        if n.hasSuffix(".asc") { return "ASC" }
        if n.hasSuffix(".sig") { return "SIG" }
        if n.hasSuffix(".json") { return "JSON" }
        let ext = (n as NSString).pathExtension
        if ext.count <= 4, ext.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) {
            return ext.uppercased()
        }
        return "FILE"
    }

    /// 下载优先级（数字越小越优先）：DMG 永远第一，其次按「类型 + 平台 + 本机架构」综合打分
    var priority: Int {
        let n = name.lowercased()

        // 1) 校验文件/说明文件垫底
        if n.hasSuffix(".sha256") || n.hasSuffix(".sha512") || n.hasSuffix(".txt")
            || n.hasSuffix(".md") || n.hasSuffix(".asc") || n.hasSuffix(".sig")
            || n.hasSuffix(".json") || n.contains("checksum") || n.contains("sha256sum") {
            return 900
        }
        // 2) Windows 安装包排后
        if n.hasSuffix(".exe") || n.hasSuffix(".msi") || n.contains("windows") { return 800 }

        // 3) 类型分
        var type = 50
        if n.hasSuffix(".dmg") { type = 0 }
        else if n.hasSuffix(".pkg") { type = 10 }
        else if n.hasSuffix(".zip") { type = 20 }
        else if n.hasSuffix(".tar.gz") || n.hasSuffix(".tgz") || n.hasSuffix(".tar.xz") || n.hasSuffix(".7z") { type = 30 }

        // 4) 平台分：macOS 提前，Linux 押后
        var plat = 0
        if n.contains("macos") || n.contains("darwin") || n.contains("osx") || n.contains("apple") || n.contains("universal") || n.contains("mac") {
            plat -= 5
        }
        if n.contains("linux") || n.contains("android") { plat += 20 }

        // 5) 架构分：本机是 arm64 时，Intel 包往后放
        var arch = 0
        let isArm = n.contains("arm64") || n.contains("aarch64")
        let isIntel = n.contains("x86_64") || n.contains("amd64") || n.contains("intel")
        #if arch(arm64)
        if isIntel && !isArm { arch += 5 }
        #endif

        return type + plat + arch
    }
}

/// 一个发布版本
struct GHRelease: Identifiable, Decodable, Hashable {
    let id: Int
    let tagName: String
    let title: String?
    let publishedAt: String?
    let prerelease: Bool
    let draft: Bool
    let assets: [GHAsset]
    /// Release 说明正文（用于推断最低系统版本）
    let body: String?

    enum CodingKeys: String, CodingKey {
        case id, prerelease, draft, assets, body
        case tagName = "tag_name"
        case title = "name"
        case publishedAt = "published_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        tagName = (try? c.decode(String.self, forKey: .tagName)) ?? "-"
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        publishedAt = try? c.decodeIfPresent(String.self, forKey: .publishedAt)
        prerelease = (try? c.decodeIfPresent(Bool.self, forKey: .prerelease)) ?? false
        draft = (try? c.decodeIfPresent(Bool.self, forKey: .draft)) ?? false
        assets = (try? c.decodeIfPresent([GHAsset].self, forKey: .assets)) ?? []
        body = try? c.decodeIfPresent(String.self, forKey: .body)
    }

    /// 版本展示名：优先 tag
    var displayName: String {
        var s = tagName
        if let t = title, !t.isEmpty, t != tagName { s += " · \(t)" }
        if prerelease { s += "  (预发布)" }
        if draft { s += "  (草稿)" }
        return s
    }

    /// 发布日期 yyyy-MM-dd
    var publishedDay: String {
        guard let p = publishedAt, p.count >= 10 else { return "" }
        return String(p.prefix(10))
    }
}

/// 搜索接口返回体
struct GHSearchResult: Decodable {
    let totalCount: Int
    let items: [GHRepo]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case items
    }
}
