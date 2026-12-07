import Foundation
import AppKit
import Combine

// 下载管理器：镜像自动探测/择优、流式写盘、实时速度与进度、失败自动切换下一个镜像。
// 调用时机：详情面板点「下载」时调用 start(asset:)；底部进度条订阅其 @Published 状态。
final class DownloadManager: NSObject, ObservableObject {

    /// 下载阶段
    enum Phase: Equatable {
        case idle           // 空闲
        case downloading    // 下载中
        case finished       // 已完成
        case failed(String) // 失败（附带原因）
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var received: Int64 = 0        // 已下载字节
    @Published private(set) var total: Int64 = 0           // 总字节
    @Published private(set) var speed: Double = 0          // 实时速度（字节/秒）
    @Published private(set) var mirrorName: String = ""     // 当前使用的通道
    @Published private(set) var fileName: String = ""       // 文件名
    @Published private(set) var savedURL: URL?              // 落地路径
    @Published private(set) var triedLog: [String] = []     // 已尝试通道记录

    /// 进度（0~1）
    var progress: Double {
        guard total > 0 else { return 0 }
        return min(1.0, Double(received) / Double(total))
    }

    private var candidates: [(name: String, url: String)] = []
    private var attemptIndex = 0
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var handle: FileHandle?
    private var partURL: URL?
    private var userCancelled = false
    private var badStatus: Int?
    private var lastDataAt = Date()
    private var lastTickReceived: Int64 = 0
    private var timer: Timer?
    private var pendingSize: Int64 = 0

    // MARK: - 对外接口

    /// 通道候选：加速镜像优先（用户指定顺序），最后回落 GitHub 直连
    static func mirrorCandidates(for raw: String) -> [(name: String, url: String)] {
        // 顺序严格按设置里的通道列表（已启用的），第一个即最高优先级
        AppSettings.shared.activeChannels.map { ($0.name, $0.wrap(raw)) }
    }

    /// 开始下载某个发布附件
    func start(asset: GHAsset) {
        userCancelled = false
        triedLog = []
        savedURL = nil
        fileName = asset.name
        pendingSize = Int64(asset.size)
        total = pendingSize
        received = 0
        speed = 0
        attemptIndex = 0
        candidates = DownloadManager.mirrorCandidates(for: asset.downloadURL)
        AppSettings.shared.ensureDir()
        guard !candidates.isEmpty else {
            phase = .failed("没有启用任何下载通道：请在「设置 → 下载通道」里启用至少一个（或添加自定义镜像）")
            return
        }
        startAttempt(0)
    }

    /// 用户取消下载
    func cancel() {
        userCancelled = true
        stopTimer()
        closeCurrentSession()
        cleanupPartFile()
        speed = 0
        received = 0
        phase = .idle
        mirrorName = ""
    }

    /// 失败后按同一目标重新尝试（候选通道从头再来）
    func retry() {
        guard !candidates.isEmpty else { return }
        userCancelled = false
        triedLog = []
        speed = 0
        received = 0
        total = pendingSize
        attemptIndex = 0
        startAttempt(0)
    }

    /// 复位为初始态（清空进度条）
    func reset() {
        if phase == .downloading { cancel() }
        phase = .idle
        received = 0
        total = 0
        speed = 0
        fileName = ""
        savedURL = nil
        triedLog = []
        mirrorName = ""
    }

    /// 在访达中显示已下载文件
    func revealSavedFile() {
        guard let u = savedURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([u])
    }

    // MARK: - 单次尝试

    private func startAttempt(_ i: Int) {
        guard i < candidates.count else {
            phase = .failed("所有下载通道均失败" + (triedLog.isEmpty ? "" : "：\(triedLog.joined(separator: "、"))"))
            speed = 0
            stopTimer()
            cleanupPartFile()
            return
        }

        attemptIndex = i
        let c = candidates[i]
        mirrorName = c.name
        received = 0
        lastTickReceived = 0
        speed = 0
        badStatus = nil
        lastDataAt = Date()
        total = pendingSize

        // 重建临时文件
        cleanupPartFile()
        AppSettings.shared.ensureDir()
        let dir = AppSettings.shared.downloadURL
        let p = dir.appendingPathComponent(".\(fileName).ghpart")
        FileManager.default.createFile(atPath: p.path, contents: nil)
        guard let fh = try? FileHandle(forWritingTo: p) else {
            phase = .failed("无法写入下载目录，请检查目录权限：\(dir.path)")
            return
        }
        handle = fh
        partURL = p

        guard let url = URL(string: c.url) else {
            triedLog.append("\(c.name)（地址非法）")
            startAttempt(i + 1)
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue("GHMirror/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 60 * 60 * 8
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let s = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
        session = s
        let t = s.dataTask(with: req)
        task = t
        phase = .downloading
        startTimer()
        t.resume()
    }

    /// 当前通道不可用，换下一个
    private func advance(reason: String) {
        triedLog.append("\(mirrorName)（\(reason)）")
        closeCurrentSession()
        startAttempt(attemptIndex + 1)
    }

    private func closeCurrentSession() {
        task?.cancel()
        task = nil
        session?.invalidateAndCancel()
        session = nil
        try? handle?.close()
        handle = nil
    }

    private func cleanupPartFile() {
        if let p = partURL { try? FileManager.default.removeItem(at: p) }
        partURL = nil
    }

    // MARK: - 计时器：速度与卡死检测

    private func startTimer() {
        stopTimer()
        lastTickReceived = 0
        lastDataAt = Date()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard phase == .downloading else { return }
        let delta = received - lastTickReceived
        lastTickReceived = received
        let inst = Double(delta) / 0.5
        // 指数平滑，避免速度数字疯狂跳动
        speed = speed <= 0 ? inst : speed * 0.55 + inst * 0.45
        if inst <= 0 { speed *= 0.8 }
        // 12 秒完全无数据 → 判定该通道卡死，自动换下一个
        if Date().timeIntervalSince(lastDataAt) > 12 {
            advance(reason: "无数据传输")
        }
    }

    // MARK: - 落盘

    private func finalizeFile() {
        guard let p = partURL else { return }
        let dir = AppSettings.shared.downloadURL
        let dest = DownloadManager.uniqueURL(in: dir, name: fileName)
        do {
            try FileManager.default.moveItem(at: p, to: dest)
        } catch {
            phase = .failed("保存文件失败：\(error.localizedDescription)")
            return
        }
        partURL = nil
        savedURL = dest
        if total <= 0 { total = received }
        received = total
        speed = 0
        phase = .finished
        if AppSettings.shared.revealAfterDownload {
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        }
    }

    /// 同名文件已存在时追加 (1)、(2)…
    static func uniqueURL(in dir: URL, name: String) -> URL {
        let fm = FileManager.default
        var target = dir.appendingPathComponent(name)
        if !fm.fileExists(atPath: target.path) { return target }
        let ns = name as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        var i = 1
        while i < 500 {
            let candidate = ext.isEmpty
                ? "\(base) (\(i))"
                : "\(base) (\(i)).\(ext)"
            target = dir.appendingPathComponent(candidate)
            if !fm.fileExists(atPath: target.path) { return target }
            i += 1
        }
        return dir.appendingPathComponent("\(base)-\(Int(Date().timeIntervalSince1970)).\(ext.isEmpty ? "bin" : ext)")
    }
}

// MARK: - URLSession 回调

extension DownloadManager: URLSessionDataDelegate {

    // 收到响应：校验状态码与总大小
    func urlSession(_ session: URLSession,
                    dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard dataTask === self.task else { completionHandler(.cancel); return }
        guard let http = response as? HTTPURLResponse else {
            badStatus = -1
            completionHandler(.cancel)
            return
        }
        guard (200..<300).contains(http.statusCode) else {
            badStatus = http.statusCode
            completionHandler(.cancel)
            return
        }
        if http.expectedContentLength > 0 {
            total = http.expectedContentLength
        }
        lastDataAt = Date()
        completionHandler(.allow)
    }

    // 收到数据块：直接写盘
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask === self.task else { return }
        if let h = handle { try? h.write(contentsOf: data) }
        received += Int64(data.count)
        lastDataAt = Date()
    }

    // 结束：成功、失败、或换通道
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task === self.task else { return }

        if userCancelled { return }

        // 非 2xx → 该通道不可用
        if let st = badStatus {
            badStatus = nil
            triedLog.append("\(mirrorName)（HTTP \(st)）")
            closeCurrentSession()
            startAttempt(attemptIndex + 1)
            return
        }

        if let e = error {
            let ns = e as NSError
            closeCurrentSession()
            triedLog.append("\(mirrorName)（\(ns.localizedDescription)）")
            startAttempt(attemptIndex + 1)
            return
        }

        // 文件完整性校验：字节数明显不足说明拿到的是错误页/被截断
        if total > 0 && received < total {
            closeCurrentSession()
            triedLog.append("\(mirrorName)（文件不完整 \(Fmt.bytes(received))/\(Fmt.bytes(total))）")
            startAttempt(attemptIndex + 1)
            return
        }

        closeCurrentSession()
        stopTimer()
        finalizeFile()
    }
}
