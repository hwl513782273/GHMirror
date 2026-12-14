import Foundation
import Combine

// GitHub REST API 客户端 + 输入解析。
// 调用时机：搜索框提交时调用 search / repo；详情面板出现时调用 releases。

/// API 错误类型（带中文可读描述）
enum APIError: LocalizedError {
    case rateLimited(reset: Date?)
    case http(Int)
    case network(String)
    case decode(String)

    var errorDescription: String? {
        switch self {
        case .rateLimited(let reset):
            if let r = reset {
                let f = DateFormatter()
                f.dateFormat = "HH:mm"
                return "GitHub API 速率已达上限（未登录每小时 60 次，搜索每分钟 10 次）。请在「设置」里填入 Personal Access Token，或于 \(f.string(from: r)) 后重试。"
            }
            return "GitHub API 速率已达上限。请在「设置」里填入 Personal Access Token 后重试。"
        case .http(let code):
            if code == 404 { return "仓库或版本不存在（404）" }
            if code == 401 { return "Token 无效（401），请检查设置里的 Personal Access Token" }
            return "GitHub 返回错误状态码 \(code)"
        case .network(let m):
            return "网络错误：\(m)"
        case .decode(let m):
            return "数据解析失败：\(m)"
        }
    }
}

/// 用户输入的解析结果
enum ParsedInput {
    case repo(owner: String, name: String)   // 直接定位到某个仓库
    case query(String)                       // 关键词搜索
}

final class GitHubAPI: ObservableObject {
    static let shared = GitHubAPI()

    /// 剩余 API 配额（-1 表示未知）
    @Published var remaining: Int = -1
    /// 总配额
    @Published var limit: Int = -1

    private let session = URLSession.shared

    // MARK: - 输入解析

    /// 把用户输入解析成「仓库坐标」或「搜索关键词」。
    /// 支持：owner/repo、https://github.com/owner/repo、github.com/owner/repo、纯关键词。
    static func parse(_ raw: String) -> ParsedInput? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }

        // 1) 完整/精简 URL
        if s.contains("://") || s.lowercased().hasPrefix("github.com/") || s.lowercased().hasPrefix("www.github.com/") {
            var t = s
            if !t.contains("://") { t = "https://" + t }
            if let u = URL(string: t), let host = u.host?.lowercased(), host.hasSuffix("github.com") {
                let parts = u.path.split(separator: "/").map(String.init)
                if parts.count >= 2 { return .repo(owner: parts[0], name: stripGit(parts[1])) }
                if parts.count == 1 { return .query(parts[0]) }
            }
        }

        // 2) owner/repo 形式
        let segs = s.split(separator: "/").map(String.init)
        if segs.count == 2, isRepoToken(segs[0]), isRepoToken(segs[1]) {
            return .repo(owner: segs[0], name: stripGit(segs[1]))
        }

        // 3) 其余一律当关键词搜索
        return .query(s)
    }

    private static func stripGit(_ s: String) -> String {
        s.hasSuffix(".git") ? String(s.dropLast(4)) : s
    }

    private static func isRepoToken(_ s: String) -> Bool {
        if s.isEmpty || s.count > 100 { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return s.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    // MARK: - 接口

    /// 关键词搜索仓库，按 Star 降序
    /// 注意：GitHub 搜索默认**不返回 fork**，勾选「含 Fork」时补 fork:true 限定词
    func searchRepos(_ query: String, completion: @escaping (Result<(repos: [GHRepo], total: Int), APIError>) -> Void) {
        var comps = URLComponents(string: "https://api.github.com/search/repositories")!
        let q = AppSettings.shared.includeForks ? "\(query) fork:true" : query
        comps.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "sort", value: "stars"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "per_page", value: "50")
        ]
        request(comps.url!) { (result: Result<GHSearchResult, APIError>) in
            switch result {
            case .success(let r):
                // 二次排序，确保界面严格按 Star 降序
                let sorted = r.items.sorted { $0.stars > $1.stars }
                completion(.success((sorted, r.totalCount)))
            case .failure(let e):
                completion(.failure(e))
            }
        }
    }

    /// 某个用户的公开项目（按最近更新，前 100 个）
    /// 用途：点仓库行/详情标题里的用户名时，列出该用户的全部公开仓库
    /// 注意：未登录只能拿到 public；type=owner 排除「作为成员」的组织仓库
    func userRepos(login: String, completion: @escaping (Result<[GHRepo], APIError>) -> Void) {
        var comps = URLComponents(string: "https://api.github.com/users/\(login)/repos")!
        comps.queryItems = [
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "per_page", value: "100"),
            URLQueryItem(name: "type", value: "owner")
        ]
        request(comps.url!) { (result: Result<[GHRepo], APIError>) in
            switch result {
            case .success(let list):
                completion(.success(list))
            case .failure(let e):
                completion(.failure(e))
            }
        }
    }

    /// 按 owner/repo 精确获取仓库
    func repo(owner: String, name: String, completion: @escaping (Result<GHRepo, APIError>) -> Void) {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(name)")!
        request(url, completion: completion)
    }

    /// 获取发布版本列表（含所有附件）
    func releases(owner: String, name: String, completion: @escaping (Result<[GHRelease], APIError>) -> Void) {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(name)/releases?per_page=30")!
        request(url) { (result: Result<[GHRelease], APIError>) in
            switch result {
            case .success(let list):
                // 过滤草稿，保留全部正式/预发布版本
                completion(.success(list.filter { !$0.draft }))
            case .failure(let e):
                completion(.failure(e))
            }
        }
    }

    // MARK: - 统一请求

    private func request<T: Decodable>(_ url: URL, completion: @escaping (Result<T, APIError>) -> Void) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("GHMirror/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        let tk = AppSettings.shared.token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tk.isEmpty { req.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization") }

        session.dataTask(with: req) { data, resp, err in
            let deliver: (Result<T, APIError>) -> Void = { r in
                DispatchQueue.main.async { completion(r) }
            }

            if let e = err {
                deliver(.failure(.network(e.localizedDescription)))
                return
            }
            guard let http = resp as? HTTPURLResponse else {
                deliver(.failure(.network("无响应")))
                return
            }
            // 记录配额
            let remain = http.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap { Int($0) }
            let limit = http.value(forHTTPHeaderField: "X-RateLimit-Limit").flatMap { Int($0) }
            let resetTS = http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap { TimeInterval($0) }
            DispatchQueue.main.async {
                if let r = remain { self.remaining = r }
                if let l = limit { self.limit = l }
            }

            // 403/429 基本就是限流
            if http.statusCode == 403 || http.statusCode == 429 {
                let reset = resetTS.map { Date(timeIntervalSince1970: $0) }
                deliver(.failure(.rateLimited(reset: reset)))
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                deliver(.failure(.http(http.statusCode)))
                return
            }
            guard let data = data else {
                deliver(.failure(.network("响应为空")))
                return
            }
            do {
                let decoded = try JSONDecoder().decode(T.self, from: data)
                deliver(.success(decoded))
            } catch {
                deliver(.failure(.decode(error.localizedDescription)))
            }
        }.resume()
    }
}
