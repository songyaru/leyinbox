import Foundation
import AVFoundation
import SwiftUI
import AppKit

struct LibFile: Identifiable, Hashable {
    /// 所属目录键（"main" 主库 / "d1"… 登记目录）——S1 多目录 re-key 主轴
    let dirKey: String
    let fileName: String
    let sizeBytes: Int
    /// 同目录同名 .lrc/.lrcx 存在（服务端扫描判定，S1 起零本地扫盘）
    let hasLyrics: Bool
    /// 文件创建时间（F3/R6：byAdded 排序键；服务端列表暂无 → nil 沉底按名）
    let created: Date?
    /// C3：库目录同名 .jpg/.png 存在则接上（没有 → 降级块；本地路径探测）
    let coverURL: URL?
    /// 磁盘绝对路径（Finder 定位用，S1 列表响应带 path）
    let path: String

    /// S1 re-key：dirKey + "/" + fileName（两目录同名文件天然隔离；
    /// durationCache/currentLibraryFile/libraryHighlight 全部按新 id）
    var id: String { dirKey + "/" + fileName }

    /// 播放路径：main → /music/<name>；目录 → /media/<key>/<name>（S1 动态路由）
    var mediaPath: String {
        dirKey == "main" ? "/music/\(fileName)" : "/media/\(dirKey)/\(fileName)"
    }

    /// 「歌名 - 歌手」拆分；拆不出「-」则整串当歌名、歌手空（§4.3，P16）
    var title: String {
        let base = (fileName as NSString).deletingPathExtension
        return splitTitleArtist(base).title
    }
    var artist: String {
        let base = (fileName as NSString).deletingPathExtension
        return splitTitleArtist(base).artist
    }
    /// 时长缓存（AVURLAsset 懒加载，读不到 nil → 视图显示 --:--；MainActor 隔离保并发安全）
    @MainActor static var durationCache: [String: Double] = [:]

    /// 扩展名大写展示（R6：副行不再硬编码 FLAC）
    var extLabel: String { (fileName as NSString).pathExtension.uppercased() }

    private nonisolated func splitTitleArtist(_ base: String) -> (title: String, artist: String) {
        // 按「 - 」（两侧带连字符）拆一次；拆不出整串当歌名
        if let r = base.range(of: " - ") {
            let t = String(base[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            let a = String(base[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !t.isEmpty && !a.isEmpty { return (t, a) }
        }
        return (base, "")
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case byName = "按名称"
    case byArtist = "按歌手"
    case bySize = "按大小"
    case byAdded = "按添加顺序"
    var id: String { rawValue }
}

struct NowPlaying: Identifiable, Equatable {
    let title: String
    let artist: String
    let streamURL: URL
    /// 封面（C1/C3 数据；nil → 三处封面统一降级块）
    let cover: String?
    /// C3：fx 重解析用（当前曲目属于哪个目录哪首歌；下载直连链也可回填）
    let dirKey: String?
    let fileName: String?
    /// C2：歌词来源（ref 态 = tasks 反查 / local 态 = /api/lyric/local）
    let lyricSource: LyricSource?

    var id: String { streamURL.absoluteString }
}

/// 歌词来源两态（C2）：ref 走 /api/lyric（现有链）；local 走 /api/lyric/local（目录歌）
enum LyricSource: Equatable {
    case ref(String)
    case local(dir: String, name: String)
}

struct PendingPlay {
    let taskID: String
    let title: String
    let artist: String
    /// 下载完成自动播时带上歌词 ref（§5.5；不修则金路径「下载→自动播→歌词」必断）
    let lyricRef: String?
    let cover: String?
}

/// 右下角 toast：语义分色（D5.8）——信息类灰勾 / 错误类橙三角
enum ToastStyle {
    case info
    case error
}

/// 右下角 toast：下载/取消/pendingPlay 错误通道 + 入队提示
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let body: String?
    var style: ToastStyle = .info
}

@MainActor
final class Store: ObservableObject {
    // ---- 配置 ----
    var apiBase = URL(string: "http://127.0.0.1:18080")!
    /// 托管目录对（init 解析）：serverDir = runtime/leno + app/；dataDir = library/ + data/
    private let serverDir: URL
    private let dataDir: URL
    /// D4 双候选 tasks.json 路径（§6-D4 推荐 A）：新标签实例在前、旧标签实例兜底。
    /// 不存在的候选静默 miss，风险不对称偏低。
    var tasksJSONCandidates: [String]

    // ---- 状态 ----
    @Published var health: HealthResponse?
    /// 搜索错误 → 搜索面板内联 errorBanner（§4.2 通道 1）
    @Published var searchError: String?
    /// 下载/取消/pendingPlay 错误 + 入队提示 → 右下角 toast（§4.2 通道 2）
    @Published var toasts: [Toast] = []

    @Published var searchSource = "all"
    @Published var results: [Song] = []
    @Published var searching = false
    /// ⌘R 重搜用：最近一次提交过的查询词
    private(set) var lastQuery = ""
    /// 当前面板（§5.1 ⌘1-3 可切）
    @Published var section: Section? = .search
    /// 歌词列实测宽（detail 列 GeometryReader 上报）——principal 工具条居中补偿用
    @Published var detailColumnWidth: CGFloat = LBSize.detailIdeal
    /// 侧栏列/窗口/胶囊组实测宽（GeometryReader 上报）——补偿垫片夹取上限用
    @Published var sidebarColumnWidth: CGFloat = LBSize.sidebarIdeal
    @Published var windowWidth: CGFloat = 1120
    @Published var toolbarGroupWidth: CGFloat = 380
    /// 库面板「在音乐库中显示」高亮：1.2s 蓝底淡出（§5.2）
    @Published var libraryHighlight: String?
    /// 当前播放来自库面板哪一行（当前播放行标题蓝）
    @Published var currentLibraryFile: String?

    @Published var tasks: [SongTask] = []
    @Published var library: [LibFile] = []
    /// S1：登记目录清单（GET /api/library 的 dirs；main 行也在内）
    @Published var libraryDirs: [LibDir] = []

    /// C3：全局音效预设（服务端全局态——app 与音箱共享；启动同步 + 切换回写）
    @Published var fxPreset = 0
    @Published var fxPresetName = "原音"

    @Published var current: NowPlaying?
    /// D1.3 专辑色（C4 客户端取样/后端透传，数据未到恒 nil → 沉浸页回落 windowBase）
    var currentAlbumColor: AlbumColor?
    @Published var lyricDoc: LRCDocument?
    @Published var lyricPosition: Double = 0
    @Published var playbackTime: Double = 0
    @Published var duration: Double = 0
    @Published var isPlaying = false
    @Published var isMuted = false
    /// 进度拖拽冻结观察器回写（§5.4；观察器不摘除，闭包内判标志）
    @Published var isSeeking = false
    @Published var lyricLoading = false
    @Published var volume: Double = 0.8 {
        didSet { player.volume = Float(volume) }
    }

    let player = AVPlayer()
    private var timeObserver: Any?
    /// FIX-1（BUG-03）：缓冲态（KVO playbackBufferEmpty + 看门狗）→ PlayerBar 转圈
    @Published var isBuffering = false
    /// FIX-1：当前 item 的 KVO 句柄（replace 后重挂）
    private var itemObservations: [NSKeyValueObservation] = []
    /// FIX-1：停滞看门狗——播放中媒体时钟 ≥6s 不走 → 保位重 replace 恢复
    private var stallSeconds = 0
    private var lastWatchTime: Double = -1
    private var recoverAttempts = 0
    /// fx 重解析/停滞恢复：新 item readyToPlay 后 seek 回此位置（零容差）
    private var pendingSeekAfterReplace: Double?
    /// FIX-3（BUG-01）：歌词加载世代——切歌后旧重试链失效
    private var lyricGen = 0
    private var pendingPlay: PendingPlay?
    /// 进程托管：lenomusic-api 内部子进程（APISupervisor：探活 adopt / spawn / 升级接管）
    private(set) var apiSupervisor: APISupervisor
    /// API 自动拉起总闸（⌘, 设置，持久化）：开 = 不在就拉起并看护（含外部死亡升级）；
    /// 关 = 只用已在运行的服务（子进程被摘下、升级暂停）
    var autoStartAPI: Bool {
        didSet { UserDefaults.standard.set(autoStartAPI, forKey: Self.autoStartKey) }
    }

    private static let autoStartKey = "api.autoStart"

    init() {
        // 目录解析：LEYINBOX_API_DIR（开发覆盖，数据与服务同目录）
        //   > bundle 内嵌服务（数据落 Application Support/LeyinBox）
        //   > ~/leyinbox-api（老部署布局兜底）
        let envDir = ProcessInfo.processInfo.environment["LEYINBOX_API_DIR"]
            .map { URL(fileURLWithPath: $0) }
        let bundleServer = Bundle.main.resourceURL?.appendingPathComponent("server")
        if let envDir {
            serverDir = envDir
            dataDir = envDir
        } else if let bundleServer,
                  FileManager.default.isExecutableFile(atPath: bundleServer.appendingPathComponent("runtime/leno").path) {
            serverDir = bundleServer
            dataDir = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Application Support/LeyinBox")
        } else {
            serverDir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("leyinbox-api")
            dataDir = serverDir
        }
        // 新装首启：铺数据目录 + 空登记表种子（library_dirs.json 缺失时
        // 服务端种子按 script_dir 相对解析会指进 bundle 内）
        let libRoot = dataDir.appendingPathComponent("library")
        let dataRoot = dataDir.appendingPathComponent("data")
        try? FileManager.default.createDirectory(at: libRoot, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true)
        let dirsJSON = dataRoot.appendingPathComponent("library_dirs.json")
        if !FileManager.default.fileExists(atPath: dirsJSON.path) {
            try? Data("[]".utf8).write(to: dirsJSON)
        }
        tasksJSONCandidates = [
            dataRoot.appendingPathComponent("tasks.json").path,
            NSHomeDirectory() + "/leyinbox-api/data/tasks.json",
            // 全代码唯一豁免 "leno" 的字符串（§6-D4：旧标签实例数据目录）
            NSHomeDirectory() + "/lenomusic-api/data/tasks.json",
        ]
        apiSupervisor = APISupervisor(serverDir: serverDir, dataDir: dataDir)
        autoStartAPI = (UserDefaults.standard.object(forKey: Self.autoStartKey) as? Bool) ?? true
        apiSupervisor.autoStart = autoStartAPI
        apiSupervisor.onReady = { [weak self] in
            self?.refreshHealth()
            self?.refreshLibrary()
            self?.refreshTasks()
            self?.refreshFxPreset()
        }
        apiSupervisor.onFailure = { [weak self] title, body in
            self?.pushToast(title, body: body, style: .error)
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apiSupervisor.stop() }
        }
        apiSupervisor.start()
        addTimeObserver()
        // FIX-1：1s 停滞看门狗（periodic time observer 挂媒体时钟——停滞时不触发，须独立计时）
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchdogTick() }
        }
        refreshHealth()
        refreshLibrary()
        refreshTasks()
        refreshFxPreset()
        // 2.5s：tasks 轮询 + pendingPlay 检查（现有循环不动）
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard let self else { return }
                self.refreshTasks()
                self.checkPendingPlay()
            }
        }
        // 30s：health 独立轮询（P9，§3.2）
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self else { return }
                self.refreshHealth()
            }
        }
    }

    // ---- 基础刷新 ----

    /// 设置开关（⌘,）：持久化 + supervisor 总闸（关 = 摘子进程；开 = 不在就拉起）
    func setAutoStart(_ on: Bool) {
        autoStartAPI = on
        apiSupervisor.applyAutoStart(on)
    }

    // ---- 下载目录指针（⌘, 设置）：切换 = 服务端校验+登记+落盘指针，零文件搬运 ----

    /// 生效下载目录的 /media 键（health 回显优先；缺 ⇒ "main"）
    var downloadKey: String { health?.downloadKey ?? "main" }

    /// 当前下载目录真相：health 回显优先，离线回落本地默认值
    var currentDownloadDirURL: URL {
        if let p = health?.downloadDir, !p.isEmpty { return URL(fileURLWithPath: p) }
        if let p = health?.libraryDir, !p.isEmpty { return URL(fileURLWithPath: p) }
        return dataDir.appendingPathComponent("library")
    }

    /// 指针切换：新歌立刻落新目录；已提交任务按快照 libdir 写完原目录（不迁移是设计）
    func setDownloadDir(_ url: URL) async {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            pushToast("切换下载目录失败", body: "目录不存在：\(url.path)", style: .error)
            return
        }
        if url.resolvingSymlinksInPath() == currentDownloadDirURL.resolvingSymlinksInPath() {
            pushToast("下载目录已经是这个")
            return
        }
        do {
            _ = try await API.request(
                apiBase.appendingPathComponent("api/config/download-dir"),
                method: "POST", form: ["path": url.path])
            pushToast("下载目录已换成「\(url.lastPathComponent)」", body: url.path)
        } catch {
            pushToast("切换下载目录失败", body: error.localizedDescription, style: .error)
        }
        refreshHealth()
        refreshLibrary()
    }

    func refreshHealth() {
        Task { health = await fetchHealth() }
    }

    func fetchHealth() async -> HealthResponse? {
        do {
            let data = try await API.request(apiBase.appendingPathComponent("api/health"))
            return try API.decode(HealthResponse.self, data)
        } catch {
            return nil
        }
    }

    /// S1：改拉 GET /api/library（服务端真相：main + 登记目录合并列表）。
    /// 失败静默保留旧列表（服务离线 → 面板空列表 + 健康条红点既有机制）。
    func refreshLibrary() {
        Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await API.request(self.apiBase.appendingPathComponent("api/library"))
                let resp = try API.decode(LibraryResponse.self, data)
                self.libraryDirs = resp.dirs
                var files: [LibFile] = []
                for s in resp.songs {
                    let url = URL(fileURLWithPath: s.path)
                    // C3：同目录同名 .jpg/.png 探测（无则 nil 走降级）
                    let base = url.deletingPathExtension()
                    var cover: URL?
                    for ext in ["jpg", "png"] {
                        let cand = base.appendingPathExtension(ext)
                        if FileManager.default.fileExists(atPath: cand.path) { cover = cand; break }
                    }
                    files.append(LibFile(dirKey: s.dir, fileName: s.name, sizeBytes: s.size,
                                         hasLyrics: s.hasLrc, created: nil, coverURL: cover,
                                         path: s.path))
                    self.loadDuration(s.path, id: s.dir + "/" + s.name)
                }
                self.library = files
                self.sortLibrary()
            } catch {
                // 轮询/手动刷新失败不打扰（面板保留上一次列表）
            }
        }
    }

    // ---- S1：目录管理（登记/移除；NSOpenPanel 在视图侧，登记走服务端）----

    func addDir(_ path: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await API.request(
                    self.apiBase.appendingPathComponent("api/library/dirs"),
                    method: "POST", form: ["path": path])
                let resp = try API.decode(DirAddResponse.self, data)
                let nm = (path as NSString).lastPathComponent
                self.pushToast("已添加目录「\(nm)」", body: "\(resp.dir.count) 首")
                self.refreshLibrary()
            } catch {
                let nm = (path as NSString).lastPathComponent
                self.pushToast("添加目录失败", body: "「\(nm)」：\(error.localizedDescription)",
                               style: .error)
            }
        }
    }

    func removeDir(_ key: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await API.request(
                    self.apiBase.appendingPathComponent("api/library/dirs/remove"),
                    method: "POST", form: ["key": key])
                self.pushToast("已移除目录")
                self.refreshLibrary()
            } catch {
                self.pushToast("移除目录失败", body: error.localizedDescription, style: .error)
            }
        }
    }

    /// AVURLAsset 懒加载读时长（本地路径，网络 URL 亦可但本地更省）；读不到不进缓存
    private func loadDuration(_ path: String, id: String) {
        guard LibFile.durationCache[id] == nil else { return }
        Task { [weak self] in
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
            guard let d = try? await asset.load(.duration), d.isValid,
                  !d.isIndefinite, d.seconds > 0 else { return }
            LibFile.durationCache[id] = d.seconds
            guard let self else { return }
            // 触发视图刷新
            self.library = self.library
        }
    }

    /// 排序由库面板设置驱动（默认按名称）
    var librarySort: LibrarySort = .byName
    func sortLibrary() {
        switch librarySort {
        case .byName:
            library.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .byArtist:
            // 按歌手名升序；文件名拆不出歌手段的（歌手空）沉底，同歌手内按歌名
            library.sort { a, b in
                if a.artist.isEmpty != b.artist.isEmpty { return b.artist.isEmpty }
                let cmp = a.artist.localizedStandardCompare(b.artist)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        case .bySize:
            library.sort { $0.sizeBytes > $1.sizeBytes }
        case .byAdded:
            // F3：按文件创建时间升序（最早添加在前）；created 为 nil 的沉底、组内按文件名
            library.sort { a, b in
                switch (a.created, b.created) {
                case let (x?, y?): return x < y
                case (.none, .none): return a.fileName < b.fileName
                case (.some, .none): return true
                case (.none, .some): return false
                }
            }
        }
    }

    func refreshTasks() {
        Task {
            do {
                let data = try await API.request(apiBase.appendingPathComponent("api/tasks").appending(query: "state=all"))
                let list = try API.decode(TaskListResponse.self, data).tasks
                    .filter { !self.dismissedTaskIDs.contains($0.id) }
                // 活跃置顶，组内 createdAt 倒序（§4.4）
                tasks = list.sorted { a, b in
                    if a.isActive != b.isActive { return a.isActive }
                    return a.createdAt > b.createdAt
                }
            } catch {
                // 轮询失败不打扰用户，下一轮再试
            }
        }
    }

    // ---- 清空列表 / 移除单条（仅清列表不动文件，Apple「清除」同构）----

    /// 移除本地隐藏集合：轮询回来的同 id 任务被过滤
    private var dismissedTaskIDs: Set<String> = []

    /// 可清条数 = 非活跃任务（done/failed/cancelled）
    var clearableTaskCount: Int {
        tasks.filter { !$0.isActive }.count
    }

    func clearFinishedTasks() {
        dismiss(ids: tasks.filter { !$0.isActive }.map { $0.id })
    }

    /// 单条移除：终态任务从列表消失（文件留着，重下同 ref 走 find_local 去重）
    func removeTask(_ task: SongTask) {
        guard !task.isActive else { return }
        dismiss(ids: [task.id])
    }

    private func dismiss(ids: [String]) {
        for id in ids { dismissedTaskIDs.insert(id) }
        let drop = Set(ids)
        tasks.removeAll { drop.contains($0.id) }
    }

    // ---- Toast（D5.8）----

    /// 入队：同屏最多 3 条（超出丢最旧），4s 自动消失；hover 暂停由视图置位标志
    func pushToast(_ title: String, body: String? = nil, style: ToastStyle = .info) {
        let t = Toast(title: title, body: body, style: style)
        toasts.append(t)
        if toasts.count > 3 {
            let dropped = Array(toasts.prefix(toasts.count - 3))
            for d in dropped {
                toastTimers[d.id]?.cancel()
                toastTimers[d.id] = nil
            }
            toasts.removeFirst(toasts.count - 3)
        }
        startToastTimer(t)
    }

    /// 到期时若 hover 暂停中则推迟（每 0.5s 轮询暂停标志）
    private func startToastTimer(_ t: Toast) {
        toastTimers[t.id]?.cancel()
        toastTimers[t.id] = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self else { return }
                if self.toastPaused[t.id] == true { continue }
                self.toasts.removeAll { $0.id == t.id }
                self.toastTimers[t.id] = nil
                return
            }
        }
    }

    func dismissToast(_ t: Toast) {
        toastTimers[t.id]?.cancel()
        toastTimers[t.id] = nil
        toasts.removeAll { $0.id == t.id }
    }

    /// 视图 onHover 置位：hover 期间到期不消失，离开后重新计 4s
    func toastHoverBegin(_ t: Toast) { toastPaused[t.id] = true }
    func toastHoverEnd(_ t: Toast) {
        toastPaused[t.id] = false
        guard toasts.contains(where: { $0.id == t.id }) else { return }
        startToastTimer(t)
    }

    private var toastTimers: [UUID: Task<Void, Never>] = [:]
    private var toastPaused: [UUID: Bool] = [:]

    // ---- 搜索 ----

    // 全源搜索会被 yinyueku 拖到 30s+（实测），所以"全部"= 按源回退链：
    // 首中即停，单源限时（yinyueku 20s、其余 12s），与音箱桥接同款策略。
    func search(_ q: String) {
        let trimmed = q.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        lastQuery = trimmed
        searching = true
        searchError = nil
        Task {
            defer { searching = false }
            let sources: [String]
            if searchSource == "all" {
                sources = ["kuwo", "kugou", "netease", "qq", "yinyueku"]
            } else {
                sources = [searchSource]
            }
            var lastErr: String?
            for src in sources {
                do {
                    let songs = try await searchSourceOnce(trimmed, src, timeout: src == "yinyueku" ? 20 : 12)
                    if !songs.isEmpty {
                        results = songs
                        return
                    }
                } catch {
                    lastErr = Self.searchErrorText(error)
                }
            }
            results = []
            if let lastErr { searchError = lastErr }
        }
    }

    /// 错误卡人话化：URLError 直吃 localizedDescription 会漏英文 NSURLError 原文
    /// （服务离线是最常见故障）；APIError 的 message 已是服务端中文，原样放行。
    private static func searchErrorText(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut:
                return "响应超时，稍后再试"
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                 NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet,
                 NSURLErrorDNSLookupFailed:
                return "连不上乐音盒服务，确认它在跑再重试"
            default:
                break
            }
        }
        return error.localizedDescription
    }

    private func searchSourceOnce(_ q: String, _ src: String, timeout: TimeInterval) async throws -> [Song] {
        var comps = URLComponents(url: apiBase.appendingPathComponent("api/search"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "limit", value: "20"),
            URLQueryItem(name: "source", value: src),
        ]
        let data = try await API.request(comps.url!, timeout: timeout)
        return try API.decode(SearchResponse.self, data).songs
    }

    // ---- 下载 ----

    func download(_ song: Song) {
        Task {
            do {
                let data = try await API.request(
                    apiBase.appendingPathComponent("api/download"), method: "POST", form: ["ref": song.ref])
                let task = try API.decode(TaskSubmitResponse.self, data).task
                refreshTasks()
                if task.state == "done", let fu = nonEmpty(task.fileUrl) {
                    playStream(fu, title: task.title, artist: task.artist,
                               lyricSource: .ref(song.ref), cover: task.cover ?? song.cover,
                               dirKey: "main", fileName: (fu as NSString).lastPathComponent)
                }
            } catch {
                pushToast("下载失败", body: error.localizedDescription, style: .error)
            }
        }
    }

    func downloadAndPlay(_ song: Song) {
        // 本地已有 → 直接播；没有 → 提交下载，完成后自动播
        Task {
            if !song.localPath.isEmpty,
               FileManager.default.fileExists(atPath: song.localPath) {
                let fileName = (song.localPath as NSString).lastPathComponent
                // F4：直连分支可观测——先 HEAD 探 /music/ 流；
                // 404（目录不一致等）→ toast 反馈并回退下载链，不再无声失败。
                NSLog("[LeyinBox] downloadAndPlay 直连分支 localPath=\(song.localPath)")
                if let url = musicURL("/music/\(fileName)") {
                    var req = URLRequest(url: url)
                    req.httpMethod = "HEAD"
                    req.timeoutInterval = 5
                    let resp = try? await URLSession.shared.data(for: req)
                    let streamOK = ((resp?.1 as? HTTPURLResponse)?.statusCode ?? 0) < 400
                    if streamOK {
                        playStream("/music/\(fileName)", title: song.title, artist: song.artist,
                                   lyricSource: .ref(song.ref), cover: song.cover,
                                   dirKey: "main", fileName: fileName)
                        return
                    }
                }
                pushToast("本地文件不在了，重新下载后播放", body: song.title)
            }
            do {
                let data = try await API.request(
                    apiBase.appendingPathComponent("api/download"), method: "POST", form: ["ref": song.ref])
                let task = try API.decode(TaskSubmitResponse.self, data).task
                refreshTasks()
                if task.state == "done", let fu = nonEmpty(task.fileUrl) {
                    playStream(fu, title: task.title, artist: task.artist,
                               lyricSource: .ref(song.ref), cover: task.cover ?? song.cover,
                               dirKey: "main", fileName: (fu as NSString).lastPathComponent)
                } else {
                    pendingPlay = PendingPlay(taskID: task.id, title: song.title, artist: song.artist,
                                              lyricRef: song.ref, cover: task.cover ?? song.cover)
                    pushToast("已加入队列，完成后自动播放")
                }
            } catch {
                pushToast("下载失败", body: error.localizedDescription, style: .error)
            }
        }
    }

    /// 失败行重试：用 task 记忆的 ref 重新 POST download（§4.4）
    func retry(_ task: SongTask) {
        Task {
            do {
                _ = try await API.request(
                    apiBase.appendingPathComponent("api/download"), method: "POST", form: ["ref": task.ref])
                refreshTasks()
            } catch {
                pushToast("下载失败", body: error.localizedDescription, style: .error)
            }
        }
    }

    func cancel(_ task: SongTask) {
        Task {
            do {
                _ = try await API.request(
                    apiBase.appendingPathComponent("api/tasks/\(task.id)/cancel"), method: "POST")
                refreshTasks()
            } catch {
                pushToast("取消失败", body: error.localizedDescription, style: .error)
            }
        }
    }

    private func checkPendingPlay() {
        guard let p = pendingPlay, let t = tasks.first(where: { $0.id == p.taskID }) else { return }
        switch t.state {
        case "done":
            guard let fu = nonEmpty(t.fileUrl) else { return }
            pendingPlay = nil
            playStream(fu, title: p.title, artist: p.artist,
                       lyricSource: .ref(p.lyricRef ?? t.ref), cover: t.cover ?? p.cover,
                       dirKey: "main", fileName: (fu as NSString).lastPathComponent)
        case "failed", "cancelled":
            pendingPlay = nil
            pushToast("《\(p.title)》下载\(t.state == "failed" ? "失败" : "已取消")",
                      body: t.error.isEmpty ? nil : t.error, style: .error)
        default:
            break
        }
    }

    // ---- 播放 ----

    /// S1/C3：库行播放——dirKey 分流 URL；歌词 main 走 ref 反查、目录走 local 态。
    /// preset≠0 时先经 /api/fx 解析音效版（首放未渲染允许 0.3-6s 等待，不锁 UI）。
    func playLibrary(_ file: LibFile) {
        // 供行选中/当前播放判定（re-key 后的新 id）
        currentLibraryFile = file.id
        let src: LyricSource
        if file.dirKey == "main" {
            src = lyricRefForLibraryFile(file.fileName).map { LyricSource.ref($0) }
                  ?? LyricSource.local(dir: "main", name: file.fileName)
        } else {
            src = .local(dir: file.dirKey, name: file.fileName)
        }
        Task { [weak self] in
            guard let self else { return }
            let path = await self.resolveStream(file.dirKey, file.fileName)
            self.playStream(path, title: file.title, artist: file.artist,
                            lyricSource: src, cover: file.coverURL?.path,
                            dirKey: file.dirKey, fileName: file.fileName)
        }
    }

    /// C3：dir+name → 播放路径。preset=0 短路原生 URL；≠0 走 /api/fx 解析
    /// （未渲染首放等一次渲染；解析失败兜底原生，不因音效阻断播放）。
    private func resolveStream(_ dirKey: String, _ fileName: String) async -> String {
        if fxPreset == 0 {
            return dirKey == "main" ? "/music/\(fileName)" : "/media/\(dirKey)/\(fileName)"
        }
        do {
            var comps = URLComponents(url: apiBase.appendingPathComponent("api/fx"),
                                      resolvingAgainstBaseURL: false)!
            comps.queryItems = [
                URLQueryItem(name: "dir", value: dirKey),
                URLQueryItem(name: "name", value: fileName),
                URLQueryItem(name: "preset", value: String(fxPreset)),
            ]
            let data = try await API.request(comps.url!, timeout: 30)
            let r = try API.decode(FxResolveResponse.self, data)
            if r.ok, !r.url.isEmpty { return r.url }
            return dirKey == "main" ? "/music/\(fileName)" : "/media/\(dirKey)/\(fileName)"
        } catch {
            return dirKey == "main" ? "/music/\(fileName)" : "/media/\(dirKey)/\(fileName)"
        }
    }

    private func playStream(_ path: String, title: String, artist: String,
                            lyricSource: LyricSource?, cover: String? = nil,
                            dirKey: String? = nil, fileName: String? = nil) {
        guard let url = musicURL(path) else { return }
        current = NowPlaying(title: title, artist: artist, streamURL: url,
                             cover: cover,
                             dirKey: dirKey, fileName: fileName, lyricSource: lyricSource)
        playbackTime = 0
        duration = 0
        isSeeking = false
        // FIX-1：换曲重置停滞/恢复状态
        stallSeconds = 0
        lastWatchTime = -1
        recoverAttempts = 0
        pendingSeekAfterReplace = nil
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        observeCurrentItem(item)
        player.play()
        isPlaying = true
        isBuffering = false
        loadLyrics(lyricSource)
    }

    // ---- FIX-1（BUG-03）：item KVO + 停滞看门狗 + 恢复 ----

    /// replaceCurrentItem 后重挂 KVO：playbackBufferEmpty（转圈）+ status（ready 后补 seek）
    private func observeCurrentItem(_ item: AVPlayerItem) {
        for o in itemObservations { o.invalidate() }
        itemObservations = []
        itemObservations.append(item.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.updateBuffering() }
        })
        itemObservations.append(item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
            MainActor.assumeIsolated {
                guard item.status == .readyToPlay, let self else { return }
                // fx 重解析/停滞恢复保进度：新 item ready 后 seek 回原位置（零容差）
                if let at = self.pendingSeekAfterReplace, at > 0.5 {
                    self.pendingSeekAfterReplace = nil
                    self.player.seek(to: CMTime(seconds: at, preferredTimescale: 600),
                                     toleranceBefore: .zero, toleranceAfter: .zero)
                }
            }
        })
    }

    private func updateBuffering() {
        guard current != nil, isPlaying, !isSeeking else {
            isBuffering = false
            return
        }
        isBuffering = (player.currentItem?.isPlaybackBufferEmpty ?? false) || stallSeconds >= 2
    }

    /// 看门狗（1s 一拍）：播放中未拖拽、媒体时钟 ≥6s 不走 → 判停滞
    /// （AVPlayer 网络 underrun 挂死：0.4s periodic observer 挂媒体时钟，停时哑火）。
    /// 恢复 = 保位重 replace 同 URL + ready 后 seek 回；每曲 ≤3 次，超限只留转圈不循环。
    private func watchdogTick() {
        guard current != nil, isPlaying, !isSeeking else { return }
        let ct = player.currentTime().seconds
        if ct.isFinite, lastWatchTime >= 0, abs(ct - lastWatchTime) > 0.05 {
            lastWatchTime = ct
            stallSeconds = 0
            updateBuffering()
            return
        }
        if ct.isFinite { lastWatchTime = ct }
        stallSeconds += 1
        updateBuffering()
        guard stallSeconds >= 6, recoverAttempts < 3, let url = current?.streamURL else { return }
        recoverAttempts += 1
        stallSeconds = 0
        NSLog("[LeyinBox] stall recover #%d at %.1fs", recoverAttempts, ct)
        let item = AVPlayerItem(url: url)
        pendingSeekAfterReplace = ct
        player.replaceCurrentItem(with: item)
        observeCurrentItem(item)
        player.play()
    }

    /// 队列 done 行「播放」：fileUrl 直播（已烘焙 /fx 或 /music/）；lyricRef 用 task.ref（§4.4）。
    /// fileUrl 是 /music/ 且 preset≠0 → 现解析音效版；已是 /fx/ 或外链 → 原样。
    func playTask(_ task: SongTask) {
        guard let fu = nonEmpty(task.fileUrl) else { return }
        let base = (fu as NSString).lastPathComponent
        if fu.hasPrefix("/music/"), fxPreset != 0 {
            Task { [weak self] in
                guard let self else { return }
                let path = await self.resolveStream("main", base)
                self.playStream(path, title: task.title, artist: task.artist,
                                lyricSource: .ref(task.ref), cover: task.cover,
                                dirKey: "main", fileName: base)
            }
            return
        }
        playStream(fu, title: task.title, artist: task.artist,
                   lyricSource: .ref(task.ref), cover: task.cover,
                   dirKey: "main", fileName: base)
    }

    private func musicURL(_ path: String) -> URL? {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .pathAllowed) ?? path
        return URL(string: apiBase.absoluteString + encoded)
    }

    private nonisolated func nonEmpty(_ s: String) -> String? { s.isEmpty ? nil : s }

    func togglePlay() {
        guard current != nil else { return }
        if isPlaying {
            player.pause()
        } else {
            // 播完停末尾后再按：AVPlayer ended 态 play() 不回卷（实测），显式回 0（§5.5 从头语义）
            if duration > 0, playbackTime >= duration - 0.25 {
                seek(to: 0)
            }
            player.play()
        }
        isPlaying.toggle()
        isBuffering = false   // FIX-1：暂停清转圈；恢复播放由 KVO/看门狗重判
    }

    /// ⌘←/⌘→ ±5s（D2 无 prev/next 接口的替代，§5.1）
    func skip(delta: Double) {
        guard current != nil else { return }
        let d = player.currentItem?.duration
        let upper = (d != nil && d!.isValid && !d!.isIndefinite) ? d!.seconds : .infinity
        let target = min(max(playbackTime + delta, 0), upper)
        seek(to: target)
    }

    func toggleMute() {
        player.volume = isMuted ? Float(volume) : 0
        isMuted.toggle()
    }

    func seek(to t: Double) {
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600))
    }

    private func addTimeObserver() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.4, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                // 拖拽期间观察器不摘除，冻结回写（计划风险 2）
                if !self.isSeeking {
                    self.playbackTime = time.seconds
                    self.lyricPosition = time.seconds
                }
                if let d = self.player.currentItem?.duration, d.isValid, !d.isIndefinite {
                    self.duration = d.seconds
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isPlaying = false }
        }
    }

    // ---- 歌词 ----

    /// C2 两态：ref → /api/lyric（现有链）；local → /api/lyric/local（目录歌，
    /// 服务端 sidecar 命中/kugou 先搜后查/LRCLIB 兜底）。
    /// FIX-3（BUG-01）：单次静默失败 → NoLyricsCard 过早落 / 骨架屏 40s+。
    /// 改 3 次尝试（空文本也当可重试——服务端源搜索缓存预热窗口），2s/4s 退避、
    /// 单次 25s 限时；全部落空才归「确定无词」→ 骨架屏上限 ~81s；
    /// 世代护栏：切歌后旧重试链不再回写。
    private func loadLyrics(_ source: LyricSource?) {
        lyricDoc = nil
        lyricLoading = false
        guard let source else { return }
        lyricLoading = true
        lyricGen += 1
        let gen = lyricGen
        Task { [weak self] in
            guard let self else { return }
            var url: URL
            switch source {
            case let .ref(ref):
                guard !ref.isEmpty else { lyricLoading = false; return }
                url = apiBase.appendingPathComponent("api/lyric").appending(
                    query: "ref=\(ref.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ref)")
            case let .local(dir, name):
                var comps = URLComponents(url: apiBase.appendingPathComponent("api/lyric/local"),
                                          resolvingAgainstBaseURL: false)!
                var items = [URLQueryItem(name: "dir", value: dir),
                             URLQueryItem(name: "name", value: name)]
                // 时长带上（LRCLIB duration ±2s 匹配用；缓存有则给）
                if let d = LibFile.durationCache[dir + "/" + name], d > 0 {
                    items.append(URLQueryItem(name: "duration", value: String(Int(d))))
                }
                comps.queryItems = items
                url = comps.url ?? apiBase
            }
            for attempt in 0..<3 {
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000 * UInt64(1 << (attempt - 1)))
                }
                if gen != self.lyricGen { return }   // 已切歌/重选，旧链作废
                do {
                    let data = try await API.request(url, timeout: 25)
                    let text: String
                    if case .local = source {
                        text = try API.decode(LocalLyricResponse.self, data).text
                    } else {
                        text = try API.decode(LyricResponse.self, data).text
                    }
                    if gen != self.lyricGen { return }
                    let doc = LRC.parse(text)
                    if !doc.isEmpty {
                        self.lyricDoc = doc
                        self.lyricLoading = false
                        return
                    }
                    // 空文本 → 继续重试（首播取词时序家族）
                } catch {
                    // 瞬时失败 → 继续重试；三连败归「确定无词」（静默，不打扰）
                }
            }
            if gen == self.lyricGen { self.lyricLoading = false }
        }
    }

    /// 「在音乐库中显示」：切库面板 + 1.2s 蓝底淡出高亮（§5.2）
    /// re-key 后高亮键 = 行 id；SearchPanel 传来的是主库文件名 → 先查行拿 id。
    func revealInLibrary(fileName: String) {
        section = .library
        libraryHighlight = library.first(where: { $0.fileName == fileName })?.id
            ?? ("main/" + fileName)
        let key = libraryHighlight
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, self.libraryHighlight == key else { return }
            self.libraryHighlight = nil   // 行侧 .animation 完成淡出
        }
    }

    // ---- C3：全局音效预设 ----

    func refreshFxPreset() {
        Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await API.request(self.apiBase.appendingPathComponent("api/fx/preset"))
                let r = try API.decode(FxPresetResponse.self, data)
                self.fxPreset = r.preset
                self.fxPresetName = r.name
            } catch {
                // 服务离线 → 保留显示（下次启动/切换再同步）
            }
        }
    }

    /// 切换预设：POST 全局生效（音箱同步）→ 当前曲目重解析（保持进度）。
    /// 连点以最后一次为准（resolveStream 竞态由播放时间戳收敛，v1 接受）。
    func setFxPreset(_ p: Int) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await API.request(
                    self.apiBase.appendingPathComponent("api/fx/preset"),
                    method: "POST", form: ["preset": String(p)])
                let r = try API.decode(FxPresetResponse.self, data)
                self.fxPreset = r.preset
                self.fxPresetName = r.name
                self.pushToast("音效：\(r.name)")
            } catch {
                self.pushToast("音效切换失败", body: error.localizedDescription, style: .error)
                return
            }
            // 当前曲目重解析（有 dirKey/fileName 才可重解析）
            guard let cur = self.current, let dk = cur.dirKey, let fn = cur.fileName else { return }
            let wasPlaying = self.isPlaying
            // FIX-1 子案：取实时进度（playbackTime 在观察者饿死时会陈旧）
            let liveTime = self.player.currentTime().seconds
            let at = liveTime.isFinite ? liveTime : self.playbackTime
            let path = await self.resolveStream(dk, fn)
            guard let url = self.musicURL(path) else { return }
            // 保进度：新 item readyToPlay 后 seek 回 at（零容差；ready 前裸 seek 有竞态）
            self.pendingSeekAfterReplace = at
            let item = AVPlayerItem(url: url)
            self.player.replaceCurrentItem(with: item)
            self.observeCurrentItem(item)
            if wasPlaying { self.player.play() }
        }
    }

    // 库内文件 → ref：从 tasks.json 反查（文件名对 file_url）；双候选目录依次尝试（§6-D4）
    private func lyricRefForLibraryFile(_ fileName: String) -> String? {
        for path in tasksJSONCandidates {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            for t in arr.reversed() {
                if let fu = t["file_url"] as? String, (fu as NSString).lastPathComponent == fileName,
                   let ref = t["ref"] as? String, !ref.isEmpty {
                    return ref
                }
            }
        }
        return nil
    }
}

// ---- 小工具 ----

extension URL {
    func appending(query: String) -> URL {
        var comps = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        comps.query = query
        return comps.url ?? self
    }
}

extension CharacterSet {
    // 与音箱桥接同款白名单：/ 留字面，其余非白名单转 %XX
    static let pathAllowed = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._~-/")
}