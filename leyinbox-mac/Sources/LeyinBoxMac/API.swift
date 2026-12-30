import Foundation

struct Song: Decodable, Identifiable, Hashable {
    let ref: String
    let index: Int
    let title: String
    let artist: String
    let album: String
    let durationSec: Int
    let durationText: String
    let format: String
    let quality: String
    let sizeBytes: Int
    let sizeText: String
    let source: String
    let download: Bool
    let localPath: String
    /// C1：封面 URL（音源透传；数据未兑现恒 nil → 降级块）
    let cover: String?

    var id: String { ref }

    enum CodingKeys: String, CodingKey {
        case ref, index, title, artist, album, source, download
        case format, quality
        case durationSec = "duration_sec"
        case durationText = "duration_text"
        case sizeBytes = "size_bytes"
        case sizeText = "size_text"
        case localPath = "local_path"
        case cover
    }
}

struct SongTask: Decodable, Identifiable, Hashable {
    let id: String
    let state: String
    let ref: String
    let title: String
    let artist: String
    let bytesDone: Int
    let bytesTotal: Int
    let percent: Int
    let error: String
    let fileUrl: String
    let source: String
    let createdAt: String
    /// C2：队列任务封面透传（数据未兑现恒 nil → 降级块）
    let cover: String?

    var isActive: Bool {
        ["queued", "resolving", "downloading", "cancelling"].contains(state)
    }

    enum CodingKeys: String, CodingKey {
        case id, state, ref, title, artist, error, source, percent
        case bytesDone = "bytes_done"
        case bytesTotal = "bytes_total"
        case fileUrl = "file_url"
        case createdAt = "created_at"
        case cover
    }
}

struct SearchResponse: Decodable { let ok: Bool; let songs: [Song] }
struct TaskListResponse: Decodable { let tasks: [SongTask] }
struct TaskSubmitResponse: Decodable { let task: SongTask }
struct LyricResponse: Decodable { let text: String }

// ---- S1/S2 新端点模型（feature-plan v2 §8 契约表）----

/// 曲库目录行（GET /api/library 的 dirs[]；dir="main" 或 "d1"…）
struct LibDir: Decodable, Hashable, Identifiable {
    let key: String
    let name: String
    let path: String
    let available: Bool
    let count: Int
    var id: String { key }
}

/// 合并歌曲行（dir + name 联合定位；path = 磁盘绝对路径，Finder 定位用）
struct LibSong: Decodable, Hashable {
    let dir: String
    let name: String
    let size: Int
    let hasLrc: Bool
    let path: String
}

struct LibraryResponse: Decodable {
    let ok: Bool
    let dirs: [LibDir]
    let count: Int
    let songs: [LibSong]
}

/// POST /api/library/dirs 响应（{key, path, count}）
struct DirAdded: Decodable, Hashable {
    let key: String
    let path: String
    let count: Int
}
struct DirAddResponse: Decodable { let ok: Bool; let dir: DirAdded }

/// GET/POST /api/fx/preset
struct FxPresetResponse: Decodable { let ok: Bool; let preset: Int; let name: String }

/// GET /api/fx（dir+name 解析音效版 URL；preset=0 → 原生 URL）
struct FxResolveResponse: Decodable {
    let ok: Bool
    let url: String
    let codec: String
    let cached: Bool
}

/// GET /api/lyric/local（dir 歌歌词：sidecar 命中 / kugou 先搜后查 / LRCLIB 兜底）
struct LocalLyricResponse: Decodable {
    let ok: Bool
    let text: String
    let source: String
    let saved: Bool
}

struct HealthResponse: Decodable {
    let ok: Bool
    let version: String
    let uptimeSec: Int
    /// 存档目录真值（server.leno 恒有；optional 兼容旧外部实例不回该字段）
    let libraryDir: String?
    /// 下载目录指针回显（可选兼容旧外部实例）
    let downloadDir: String?
    /// 下载目录的 /media 键（"main"/"dN"；可选兼容旧外部实例）
    let downloadKey: String?
    let sources: [String]

    enum CodingKeys: String, CodingKey {
        case ok, version, sources
        case uptimeSec = "uptime_sec"
        case libraryDir = "library_dir"
        case downloadDir = "download_dir"
        case downloadKey = "download_key"
    }
}

/// POST /api/config/download-dir 响应（{ok, key, path}）
struct DownloadDirResponse: Decodable {
    let ok: Bool
    let key: String
    let path: String
}

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum API {
    private static let formAllowed: CharacterSet = {
        var cs = CharacterSet.alphanumerics
        cs.insert(charactersIn: "-._~")
        return cs
    }()

    static func request(_ url: URL, method: String = "GET", form: [String: String]? = nil, timeout: TimeInterval = 60) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        // D5（规格 §6-D5/§10.3）：去掉 Accept-Encoding，绕开服务端坏 gzip（P17）。
        // 翻转备注位：拍板改 A（后端补 zlib_native.so）或 C（都不动）→ 删这一行。
        req.setValue("", forHTTPHeaderField: "Accept-Encoding")
        if let form {
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let body = form.map { k, v in
                let ek = k.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? k
                let ev = v.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? v
                return "\(ek)=\(ev)"
            }.joined(separator: "&")
            req.httpBody = body.data(using: .utf8)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw APIError(message: errorMessage(data) ?? "HTTP \(http.statusCode)")
        }
        return data
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw APIError(message: "响应解析失败：\(error.localizedDescription)") }
    }

    private static func errorMessage(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let msg = obj["message"] as? String ?? ""
        let hint = obj["hint"] as? String ?? ""
        if msg.isEmpty && hint.isEmpty { return nil }
        return hint.isEmpty ? msg : "\(msg)（\(hint)）"
    }
}