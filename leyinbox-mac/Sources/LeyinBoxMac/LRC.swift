import Foundation

struct LRCEntry: Identifiable, Hashable {
    let id: Int
    let time: Double
    let texts: [String]
}

struct LRCDocument {
    let entries: [LRCEntry]
    /// P4：LRC 前导/散落元数据（[ti:]/[ar:]/[by:] 等，key ≤4 字非数字）——
    /// 折叠为曲目头下一行 12 tertiary，不当歌词行渲染、不参与 seek 高亮
    let meta: [(String, String)]

    init(entries: [LRCEntry], meta: [(String, String)] = []) {
        self.entries = entries
        self.meta = meta
    }

    var isEmpty: Bool { entries.isEmpty }

    // 当前时间对应的行号（找不到返回 nil）
    func index(at t: Double) -> Int? {
        guard !entries.isEmpty else { return nil }
        if t < entries[0].time { return 0 }
        var lo = 0, hi = entries.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if entries[mid].time <= t { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// 元信息折叠行：「词：方文山 · 曲：周杰伦」（key 中文映射，同 label 去重）
    var metaLine: String? {
        let map: [String: String] = [
            "ti": "标题", "ar": "歌手", "al": "专辑",
            "by": "词", "ly": "词", "la": "曲", "comp": "曲", "au": "歌手",
        ]
        var seen = Set<String>()
        var parts: [String] = []
        for (k, v) in meta {
            let label = map[k.lowercased()] ?? k
            guard !seen.contains(label), !v.isEmpty else { continue }
            seen.insert(label)
            parts.append("\(label)：\(v)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum LRC {
    /// 元信息行判定：首个冒号（半/全角）前 key ≤4 字非数字且值非空
    /// ——覆盖「词：方文山」「编曲: 林迈可」类行
    static func metaKV(_ s: String) -> (String, String)? {
        var bestIdx: String.Index?
        for sep in ["：", ":"] {
            guard let r = s.range(of: sep) else { continue }
            if bestIdx == nil || r.lowerBound < bestIdx! { bestIdx = r.lowerBound }
        }
        guard let idx = bestIdx else { return nil }
        let key = String(s[..<idx]).trimmingCharacters(in: .whitespaces)
        let value = String(s[s.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, key.count <= 4, !key.allSatisfy({ $0.isNumber }), !value.isEmpty else { return nil }
        return (key, value)
    }

    // 标准 LRC：[mm:ss.xx]文本；同时间多行 = 原文+译文合并；
    // [ti:]/[ar:] 等元数据标签（key ≤4 字非数字）识别为 meta（P4）；
    // 其余无时间戳行归入前组续行；<...> 逐字子标签剥掉。
    // P4 增强：带时间戳的前导元信息（t<2s 且整行为「X：v」的连续前缀）
    // 同样归入 meta——不少源把 词/曲/编曲 写成 [00:00.00]词：方文山。
    static func parse(_ text: String) -> LRCDocument {
        var groups: [(time: Double, texts: [String])] = []
        var meta: [(String, String)] = []

        for rawLine in text.components(separatedBy: .newlines) {
            var rest = Substring(rawLine)
            var time: Double?

            while let open = rest.firstIndex(of: "[") {
                guard let close = rest[rest.index(after: open)...].firstIndex(of: "]") else { break }
                let tag = rest[rest.index(after: open)..<close]
                let parts = tag.split(separator: ":", maxSplits: 1)
                if parts.count == 2,
                   let m = Int(parts[0]),
                   let s = Double(parts[1]) {
                    time = Double(m) * 60 + s
                    rest = rest[rest.index(after: close)...]
                    continue
                }
                // P4 元信息标签：[ti:发如雪]——key ≤4 字且非数字
                if parts.count == 2, parts[0].count <= 4,
                   parts[0].allSatisfy({ !$0.isNumber }) {
                    let value = parts[1].trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty {
                        meta.append((String(parts[0]), value))
                    }
                    rest = rest[rest.index(after: close)...]
                    continue
                }
                break
            }

            let content = rest
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)

            guard let t = time else {
                if !content.isEmpty, !groups.isEmpty {
                    groups[groups.count - 1].texts.append(content)
                }
                continue
            }
            guard !content.isEmpty else { continue }

            if let last = groups.last, abs(last.time - t) < 0.005 {
                groups[groups.count - 1].texts.append(content)
            } else {
                groups.append((time: t, texts: [content]))
            }
        }

        // 前导元信息剥离（真格式实证：标题行 + 连续 metaKV 行，时间戳 4.4s 错开——
        // 不能靠时间窗，按「头部连续前缀」切）：
        // 可选「X - Y」标题行 → 连续 metaKV 行（最多 8 条），首个非命中即停。
        // 代价：真歌词若紧贴头部呈「短 key：」形态会被误剥——极罕见，记案。
        var tagMeta = meta
        var cut: Set<Int> = []
        var idx = 0
        if idx < groups.count, let first = groups[idx].texts.first,
           groups[idx].time <= 1.0, first.contains(" - ") {
            cut.insert(idx)
            idx += 1
        }
        var scanned = 0
        while idx < groups.count, scanned < 8 {
            scanned += 1
            guard let first = groups[idx].texts.first, let kv = metaKV(first) else { break }
            tagMeta.append(kv)
            cut.insert(idx)
            idx += 1
        }
        let lyricGroups = groups.enumerated()
            .filter { !cut.contains($0.offset) }
            .map { $0.element }

        let entries = lyricGroups.enumerated().map { LRCEntry(id: $0.offset, time: $0.element.time, texts: $0.element.texts) }
        return LRCDocument(entries: entries, meta: tagMeta)
    }
}