import Foundation

/// 乐音盒服务端进程托管（launchd KeepAlive 的 app 内替代）：
/// - serverDir = leno 二进制 + app/ 所在（bundle 内嵌目录）；dataDir = library/ + data/ 所在
///   spawn 时灌 LEYINBOX_LIBRARY_DIR / LEYINBOX_DATA_DIR，服务端 config ENV 覆盖生效（零改服务端）
/// - 启动探活通 → adopt：外部已有 API（孤儿进程 / dev 实例），不 spawn、退出不带走
/// - 探活不通 → spawn：runtime/leno app/server.leno（cwd=serverDir，stdout/err → dataDir/data/server.log）
/// - owned 态养活：进程死 → 2s 后重启（连败 5 次 → toast）；进程活但 health 连挂 3 次 → SIGTERM 交重启链
/// - 外部态养活：health 连挂 2 次 → 升级 owned 自己拉起（防孤儿漂移：前任 owner 死后无人接管）
/// - 退出：willTerminate → SIGTERM → 最多等 4s → SIGKILL。
///   app 被 kill -9（无 willTerminate）由下次启动的 adopt/promote 路径兜住；
///   终端 Ctrl-C 是进程组信号，子进程同组随死。
@MainActor
final class APISupervisor {
    /// 启动/重启/升级 ready 后，Store 重跑四项刷新（启动窗内的失败调用静默 + 健康条红点）
    var onReady: (() -> Void)?
    /// 连败 5 次拉起失败：(标题, 正文) → Store 推 error toast
    var onFailure: ((String, String?) -> Void)?

    private let serverDir: URL
    private let dataDir: URL
    private let healthURL = URL(string: "http://127.0.0.1:18080/api/health")!
    private var process: Process?
    /// false = 外部 API 在位（adopt）；true = 自己拉起的子进程
    private(set) var owned = false
    private(set) var ready = false
    /// 总闸（⌘, 设置）：开 = 不在就 spawn + 外部死亡升级接管；关 = 只用已在运行的
    var autoStart = true {
        didSet { log("autoStart=\(autoStart)") }
    }
    private var stopping = false
    private var restarts = 0
    private var probeFails = 0
    private var loop: Task<Void, Never>?

    private let logLimitBytes: Int64 = 64 * 1024 * 1024
    private let supervisorLogLimitBytes: Int64 = 1 * 1024 * 1024
    private let maxRestarts = 5
    private let hangFails = 3
    private let promoteFails = 2
    private static let logDate: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    init(serverDir: URL, dataDir: URL) {
        self.serverDir = serverDir
        self.dataDir = dataDir
    }

    /// 事件日志 → data/supervisor.log（NSLog 在 open 启动的 app 里进不了统一日志流；
    /// 1MB 截断）。spawn/重启/升级/挂死判定全在这，出事先看这个文件。
    private func log(_ msg: String) {
        let url = dataDir.appendingPathComponent("data/supervisor.log")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int64, size > supervisorLogLimitBytes,
           let fh = FileHandle(forWritingAtPath: url.path) {
            try? fh.truncate(atOffset: 0)
            try? fh.close()
        }
        let line = Self.logDate.string(from: Date()) + " " + msg + "\n"
        if let fh = FileHandle(forWritingAtPath: url.path) {
            fh.seekToEndOfFile()
            fh.write(Data(line.utf8))
            try? fh.close()
        } else {
            try? line.data(using: .utf8)?.write(to: url)
        }
    }

    // ---- 启动 ----

    func start() {
        Task { [weak self] in
            guard let self else { return }
            if await self.probe() {
                log("external API healthy, adopt")
            } else if self.autoStart, self.spawn() {
                self.owned = true
                self.ready = await self.awaitReady(timeout: 30)
            } else if !self.autoStart {
                log("API down, autoStart off — idle")
            }
            if self.ready {
                self.restarts = 0
                self.onReady?()
            }
            self.startLoop()
        }
    }

    // ---- 子进程 ----

    /// 拉起子进程。false = 无二进制 / 起不动（外部态由 tick 重试升级）
    @discardableResult
    private func spawn() -> Bool {
        if let p = process, p.isRunning { return true }
        let leno = serverDir.appendingPathComponent("runtime/leno")
        guard FileManager.default.isExecutableFile(atPath: leno.path) else {
            log("spawn failed, no binary at \(leno.path)")
            return false
        }
        let logURL = dataDir.appendingPathComponent("data/server.log")
        try? FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        rotateLog(logURL)
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let p = Process()
        p.executableURL = leno
        p.arguments = ["app/server.leno"]
        p.currentDirectoryURL = serverDir
        var env = ProcessInfo.processInfo.environment
        env["LEYINBOX_LIBRARY_DIR"] = dataDir.appendingPathComponent("library").path
        env["LEYINBOX_DATA_DIR"] = dataDir.appendingPathComponent("data").path
        p.environment = env
        if let fh = FileHandle(forWritingAtPath: logURL.path) {
            fh.seekToEndOfFile()
            p.standardOutput = fh
            p.standardError = fh
        }
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor [weak self] in
                guard let self, self.process === proc, !self.stopping else { return }
                self.process = nil
                self.scheduleRestart(code: proc.terminationStatus)
            }
        }
        do {
            try p.run()
            process = p
            log("spawned pid=\(p.processIdentifier)")
            return true
        } catch {
            log("run failed \(error.localizedDescription)")
            return false
        }
    }

    private func scheduleRestart(code: Int32) {
        restarts += 1
        log("restart #\(restarts) after exit code=\(code)")
        if restarts > maxRestarts {
            onFailure?("lenomusic-api 拉起失败",
                      "子进程连续 \(maxRestarts) 次未就绪（退出码 \(code)），详见 data/server.log")
            return
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, !self.stopping else { return }
            guard self.spawn() else { return }
            self.ready = await self.awaitReady(timeout: 30)
            if self.ready {
                self.restarts = 0
                self.onReady?()
            }
        }
    }

    // ---- 10s 巡检环 ----

    private func startLoop() {
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self else { return }
                await self.tick()
            }
        }
    }

    private func tick() async {
        if await probe() {
            probeFails = 0
            if owned && !ready {
                // scheduleRestart 的 spawn 起来了但 awaitReady 窗口错过的晚到就绪
                ready = true
                restarts = 0
                onReady?()
            }
            return
        }
        probeFails += 1
        if owned {
            if probeFails >= hangFails, let p = process, p.isRunning {
                // 挂死：进程活但无响应 → SIGTERM，terminationHandler 接管重启
                log("hang detected, terminating pid=\(p.processIdentifier)")
                p.terminate()
            }
        } else if autoStart, probeFails >= promoteFails {
            // 外部死亡（或从未存在）→ 升级 owned 自己拉起
            probeFails = 0
            if spawn() {
                owned = true
                ready = await awaitReady(timeout: 30)
                if ready { onReady?() }
            }
        }
    }

    // ---- 探活与退出 ----

    private func probe() async -> Bool {
        do {
            _ = try await API.request(healthURL, timeout: 2)
            return true
        } catch {
            return false
        }
    }

    private func awaitReady(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await probe() { return true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return false
    }

    /// 设置开关（⌘,）：关 → 摘下子进程（巡检环保留做健康展示）；开 → 不在就拉起
    func applyAutoStart(_ on: Bool) {
        autoStart = on
        if !on {
            detachChild()
            return
        }
        Task { [weak self] in
            guard let self, !self.stopping, !self.ready else { return }
            if await self.probe() { return }
            if self.spawn() {
                self.owned = true
                self.ready = await self.awaitReady(timeout: 30)
                if self.ready {
                    self.restarts = 0
                    self.onReady?()
                }
            }
        }
    }

    /// 摘下子进程（非 app 退出）：先置 process=nil 再 terminate——
    /// terminationHandler 见 process ≠ proc 自然跳过重启链。
    private func detachChild() {
        guard let p = process else {
            owned = false
            ready = false
            return
        }
        process = nil
        owned = false
        ready = false
        guard p.isRunning else { return }
        p.terminate()
        let deadline = Date().addingTimeInterval(4)
        while p.isRunning && Date() < deadline {
            usleep(50_000)
        }
        if p.isRunning {
            kill(p.processIdentifier, SIGKILL)
            log("detach SIGKILL pid=\(p.processIdentifier)")
        }
    }

    /// willTerminate 同步退出：SIGTERM → 最多等 4s → SIGKILL
    func stop() {
        stopping = true
        loop?.cancel()
        detachChild()
    }

    private func rotateLog(_ url: URL) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64, size > logLimitBytes,
              let fh = FileHandle(forWritingAtPath: url.path) else { return }
        try? fh.truncate(atOffset: 0)
        try? fh.close()
        log("server.log rotated (was \(size) bytes)")
    }
}