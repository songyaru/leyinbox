import SwiftUI

// ============================================================
// 歌词面板（P4/P6 沉浸态指令）：
// windowBase 底 + 专辑色氛围层（D1.3，nil 回落纯底）；
// 有词 = 沉浸态：220 封面头 + 居中标题/歌手 + 元信息一行 + 居中三档歌词流；
// 无词在播 = 曲目自证卡（120 封面 + 双行 + 两行小字）；
// 未播 = 引导空态族。滚动锚点/3s 静默/seek/hover 行为全保留。
// ============================================================

struct LyricsPanel: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            Color.lbWindowBase
            AlbumAmbient(color: store.currentAlbumColor)
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if let doc = store.lyricDoc, !doc.isEmpty {
            ImmersiveLyrics(doc: doc)
        } else if store.lyricLoading {
            lyricSkeleton
        } else if store.current == nil {
            // 未播态（P1.5 引导型）
            LBEmptyState(kind: .guide, icon: "text.quote",
                         title: "播放后这里显示歌词",
                         subtitle: "支持 .lrc 歌词，自动匹配当前曲目")
        } else {
            NoLyricsCard()
        }
    }

    /// 加载中：居中列三行 skeleton（封面头不占位，避免闪）
    private var lyricSkeleton: some View {
        VStack(spacing: LBSpacing.lg) {
            LBSkeletonBar(width: 240, height: 20)
            LBSkeletonBar(width: 320)
            LBSkeletonBar(width: 180)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .redacted(reason: .placeholder)
    }
}

// MARK: - 在播无词态（P4.3 曲目自证卡）

struct NoLyricsCard: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let cur = store.current
        VStack(spacing: 0) {
            if let cur {
                let seed = "\(cur.title)|\(cur.artist)"
                LBArtwork(seed: seed, title: cur.title,
                          coverURL: lbCoverURL(cur.cover, base: store.apiBase),
                          size: LBSize.coverNoLyrics, variant: .bare)
                Spacer().frame(height: LBSpacing.xxxl)
                Text(cur.title)
                    .font(.lbEmptyTitle)
                    .lineLimit(1)
                if !cur.artist.isEmpty {
                    Text(cur.artist)
                        .font(.lbBody)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer().frame(height: LBSpacing.xxxl)
            }
            Text("这首歌没有歌词")
                .font(.lbBody)
                .foregroundStyle(.secondary)
            Text("纯音乐的话，就安心听")
                .font(.lbCallout)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 沉浸态（P4.2 核心页）

struct ImmersiveLyrics: View {
    @EnvironmentObject var store: Store
    let doc: LRCDocument

    /// 手动滚动 3s 静默期：滚动手势打时间戳，3s 内不自动跟随（行为保留）
    @State private var lastManualScroll = Date.distantPast

    var body: some View {
        let current = doc.index(at: store.lyricPosition)
        ScrollViewReader { proxy in
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        TrackHeader(doc: doc)
                            .id(-1)   // 曲目头锚点：首行歌词滚到头顶部
                        // 顶部垫片 15% 视高（曲目头已占顶部语境，40% 会把首行推到屏外）
                        Color.clear.frame(height: max(geo.size.height * 0.15, 120))
                        LazyVStack(spacing: 0) {
                            ForEach(doc.entries) { entry in
                                LyricsRow(
                                    entry: entry,
                                    isCurrent: entry.id == current,
                                    isNearby: isNearby(entry.id, current: current),
                                    onSeek: { store.seek(to: entry.time) },
                                    onManualScroll: { lastManualScroll = Date() }
                                )
                                .id(entry.id)
                            }
                        }
                        // 底部垫片 120
                        Color.clear.frame(height: LBSize.lyricBottomPad)
                    }
                    // R1：当前行切换三档高亮 0.25s 过渡
                    .animation(.easeInOut(duration: 0.25), value: current)
                    .frame(maxWidth: LBSize.lyricColumnMax)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, LBSize.lyricSidePad)
                }
                .scrollIndicators(.hidden)
                // R5：播放条 64 收进 safeAreaInset（歌词视口不钻播放条下沿）
                // + 底部 contentPadding 一行高（末行不贴 hairline）
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // R5 + 命中修补：垫片不吸播放条按钮（详情列 x 段曾被挡）
                    Color.clear.frame(height: LBSize.playerBarHeight)
                        .allowsHitTesting(false)
                }
                .contentMargins(.bottom, LBSize.lyricContentPad, for: .scrollContent)
                .onChange(of: current) { _, id in
                    guard let id else { return }
                    // 手动滚动 3s 静默期
                    guard Date().timeIntervalSince(lastManualScroll) > 3 else { return }
                    withAnimation(.easeInOut(duration: 0.35)) {
                        // 沉浸页：当前行=首行时锚曲目头顶部（封面头可见），其余锚行中心
                        if id == doc.entries.first?.id {
                            proxy.scrollTo(-1, anchor: .top)
                        } else {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
                // D5.5：播放条曲目块点击 → 滚到当前行 + 解除静默期
                .onReceive(NotificationCenter.default.publisher(for: .lbLyricScrollRequest)) { _ in
                    guard let id = current else { return }
                    lastManualScroll = .distantPast
                    withAnimation(.easeInOut(duration: 0.35)) {
                        if id == doc.entries.first?.id {
                            proxy.scrollTo(-1, anchor: .top)
                        } else {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func isNearby(_ id: Int, current: Int?) -> Bool {
        guard let current else { return false }
        return abs(id - current) == 1
    }
}

/// 顶部曲目头（P4.2）：220 封面居中（圆角 12 artShadow）→ 24 →
/// 歌名 20 semibold 居中 → 歌手 15 secondary 居中 → 元信息 12 tertiary → 32 入歌词流
struct TrackHeader: View {
    @EnvironmentObject var store: Store
    let doc: LRCDocument

    var body: some View {
        let cur = store.current
        let seed = cur.map { "\($0.title)|\($0.artist)" } ?? "lyrics"
        VStack(spacing: 0) {
            LBArtwork(seed: seed, title: cur?.title ?? "",
                      coverURL: cur.flatMap { lbCoverURL($0.cover, base: store.apiBase) },
                      size: LBSize.coverImmersive, variant: .immersive)
            Spacer().frame(height: LBSpacing.xxxl)                    // 24
            Text(cur?.title ?? "")
                .font(.lbEmptyTitle)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let artist = cur?.artist, !artist.isEmpty {
                Text(artist)
                    .font(.lbBody)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, LBSpacing.xs)
            }
            if let meta = metaLine(current: cur) {
                Text(meta)
                    .font(.lbCaption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.top, LBSpacing.sm)
            }
            Spacer().frame(height: LBSpacing.hero)                    // 32
        }
        .frame(maxWidth: .infinity)
    }

    /// F3 元信息行（展示层后处理，不动 LRC 解码层）：
    /// 与曲目头重复的 标题/歌手 对剔除，余按「词 · 曲 · 编曲」序 + 其余原序拼一行。
    private func metaLine(current: NowPlaying?) -> String? {
        let map: [String: String] = [
            "ti": "标题", "ar": "歌手", "au": "歌手", "al": "专辑",
            "by": "词", "ly": "词", "la": "曲", "comp": "曲",
        ]
        let rank: [String: Int] = ["词": 0, "曲": 1, "编曲": 2]
        var seen = Set<String>()
        var items: [(rank: Int, order: Int, text: String)] = []
        for (i, (k, v)) in doc.meta.enumerated() {
            let label = map[k.lowercased()] ?? k
            guard !v.isEmpty else { continue }
            // 与曲目头重复即剔除（标题↔歌名、歌手↔歌手，trim + 大小写不敏感）
            if label == "标题" || label == "歌手" {
                let head = (label == "标题" ? current?.title : current?.artist)?
                    .trimmingCharacters(in: .whitespaces)
                let val = v.trimmingCharacters(in: .whitespaces)
                if let head, !head.isEmpty, !val.isEmpty,
                   val.caseInsensitiveCompare(head) == .orderedSame { continue }
            }
            guard !seen.contains(label) else { continue }
            seen.insert(label)
            items.append((rank[label] ?? 3, i, "\(label)：\(v)"))
        }
        guard !items.isEmpty else { return nil }
        return items.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }
            .map(\.text).joined(separator: " · ")
    }
}

struct LyricsRow: View {
    let entry: LRCEntry
    let isCurrent: Bool
    let isNearby: Bool
    let onSeek: () -> Void
    let onManualScroll: () -> Void
    @State private var hovering = false

    var body: some View {
        // 当前 20 semibold label / 相邻 lyricNear 17 secondary 80% / 其余 15 secondary 50%
        VStack(alignment: .center, spacing: LBSpacing.xs) {
            Text(entry.texts[0])
                .font(isCurrent ? .lbTitleHero : (isNearby ? .lyricNear : .lbBody))
                .fontWeight(isCurrent ? .semibold : .regular)
                .foregroundStyle(
                    isCurrent ? Color.primary
                    : isNearby ? Color.lbLyricNearby
                    : Color.lbLyricDistant)
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            // 多行合并行译文：13 tertiary 居中
            if entry.texts.count > 1 {
                Text(entry.texts.dropFirst().joined(separator: "\n"))
                    .font(.lbCallout)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, LBSize.lyricRowPaddingY)
        .background(
            RoundedRectangle(cornerRadius: LBRadius.control)
                .fill(hovering ? Color.lbHoverFill : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSeek)
        .onHover { hovering = $0 }
        // 滚动手势检测：拖拽歌词区打时间戳（3s 静默）
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { _ in onManualScroll() }
        )
    }
}