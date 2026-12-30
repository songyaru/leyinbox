import SwiftUI
import AppKit

// ============================================================
// 搜索面板（P1/P2 指令）：
// G1 搜索框进标题栏（SearchToolbarView，ContentView .toolbar principal 挂）；
// 面板 = 结果行头 48 + 错误卡 + inset 列表卡片（windowBase 底上浮起）；
// 行 = 40 封面 + 双行文字 + 行尾格式段 + 时长 48 + 悬浮操作钮（不占宽）；
// 副行重组：歌手 · 专辑（永不截断）｜FLAC · MB · 音源（仅「全部」显示）。
// ============================================================

extension Notification.Name {
    /// D5.5：播放条曲目块点击 → 歌词面板滚到当前行
    static let lbLyricScrollRequest = Notification.Name("lbLyricScrollRequest")
}

// MARK: - G1 标题栏搜索工具（principal 居中：胶囊 + 音源 Menu）

struct SearchToolbarView: View {
    @EnvironmentObject var store: Store
    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    static let sourceLabels: [(String, String)] = [
        ("all", "全部"), ("kuwo", "酷我"), ("kugou", "酷狗"),
        ("netease", "网易云"), ("qq", "QQ"), ("yinyueku", "音乐库"),
    ]

    private var sourceLabel: String {
        Self.sourceLabels.first { $0.0 == store.searchSource }?.1 ?? "全部"
    }

    private var sourceBinding: Binding<String> {
        Binding(get: { store.searchSource }, set: { store.searchSource = $0 })
    }

    /// 居中补偿：系统把 principal 项居中在「侧栏右缘→窗右缘」整段（内容+歌词列），
    /// 尾挂宽 X 的垫片抵消 X/2——理想 X=歌词列宽，胶囊组恰落内容列中心（=卡片中心）。
    /// 但标题栏可用区留 ~100pt 余量，窄窗时垫片撑宽整项会被收进 >> 溢出菜单——
    /// 故夹取「可用区−组宽−pad」，窄窗舍部分补偿换不溢出。
    private var compensationWidth: CGFloat {
        let region = store.windowWidth - store.sidebarColumnWidth
        return min(store.detailColumnWidth,
                   max(0, region - store.toolbarGroupWidth - LBSize.toolbarOverflowPad))
    }

    /// 窄窗收窄（§G1：窗口窄时胶囊 min 180）：可用区−歌词列−预留 不够 300 就收，
    /// 给补偿垫片让宽，最小宽下也能满补偿不溢出
    private var fieldWidth: CGFloat {
        let region = store.windowWidth - store.sidebarColumnWidth
        return min(300, max(LBSize.spectrumMinWidth,
                            region - store.detailColumnWidth - LBSize.toolbarNarrowReserve))
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: LBSpacing.md) {
                LBSpectrumField(
                    placeholder: "歌名 / 歌手",
                    text: $text,
                    focus: $fieldFocused,
                    width: fieldWidth,
                    searching: store.searching,
                    onClear: { text = ""; store.searchError = nil },
                    onSubmit: { store.search(text) },
                    onExit: {
                        if !text.isEmpty { text = "" }
                        else { fieldFocused = false }
                    }
                )
                LBSourcePicker(options: Self.sourceLabels,
                               selection: sourceBinding)
            }
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { store.toolbarGroupWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in store.toolbarGroupWidth = w }
            })
            Color.clear
                .frame(width: compensationWidth)
                .allowsHitTesting(false)
        }
        .frame(height: LBSize.principalItemHeight)
        // F5：⌘F 聚焦广播消费（120ms 延迟在 GlobalShortcuts 侧保证面板已入层级）
        .onReceive(NotificationCenter.default.publisher(for: .lbFocusSearchRequest)) { _ in
            fieldFocused = true
        }
    }
}

// MARK: - 搜索面板

struct SearchPanel: View {
    @EnvironmentObject var store: Store
    /// F2：最近一次**提交**的查询词——空态分支/错误卡重试全读它，
    /// 不随工具栏 text 清空/改字漂移（⌘R 走 store.lastQuery 同步进来）。
    @State private var submittedQuery = ""

    private static let sourceLabels = SearchToolbarView.sourceLabels

    private var sourceLabel: String {
        Self.sourceLabels.first { $0.0 == store.searchSource }?.1 ?? "全部"
    }

    var body: some View {
        VStack(spacing: 0) {
            if showHeader {
                header
            }
            if let err = store.searchError {
                LBErrorCard(message: err) { store.search(submittedQuery) }
                    .padding(.horizontal, LBSize.toolbarInnerPad)
                    .padding(.top, LBSpacing.md)
            }
            card
        }
        .background(Color.lbWindowBase)
        // F2：⌘R 走 store.search(store.lastQuery)，同步进面板的 submittedQuery
        .onChange(of: store.lastQuery) { _, q in submittedQuery = q }
        // R1/G2：播放条 64 收进 safeAreaInset——卡片下边距 12 完整落在 hairline 之上
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // allowsHitTesting：垫片不吸播放条上的按钮命中（修复轮回归修补）
            Color.clear.frame(height: LBSize.playerBarHeight)
                .allowsHitTesting(false)
        }
    }

    /// 面板头 48：左「结果」+「N 首 · 音源：全部」；无结果不渲染
    private var showHeader: Bool { !store.results.isEmpty }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: LBSpacing.md) {
            Text("结果")
                .font(.lbRowTitle.weight(.semibold))
            Text("\(store.results.count) 首 · 音源：\(sourceLabel)")
                .font(.lbCallout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, LBSize.toolbarInnerPad)
        .frame(height: LBSize.toolbarPanel)
    }

    // MARK: inset 列表卡片（G2）

    private var card: some View {
        ZStack {
            if store.searching {
                // 加载中：顶部 skeleton 行 + 列表下沿源链小字
                VStack(spacing: 0) {
                    VStack(spacing: LBSpacing.md) {
                        ForEach(0..<6) { _ in LBSkeletonRow() }
                    }
                    .padding(.horizontal, LBSpacing.lg)
                    .padding(.top, LBSpacing.lg)
                    Spacer(minLength: 0)
                    HStack(spacing: LBSpacing.sm) {
                        ProgressView().controlSize(.mini)
                        Text("正在搜索：\(submittedQuery) …")
                            .font(.lbCallout)
                            .foregroundStyle(.secondary)
                        if store.searchSource == "all" {
                            Text("依次尝试 酷我 → 酷狗 → 网易云 → QQ → 音乐库")
                                .font(.lbCaption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, LBSpacing.lg)
                    .padding(.bottom, LBSpacing.lg)
                }
            } else {
                rows
                emptyOverlay
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: LBRadius.card)
                .fill(Color.lbListCard)
                .lbShadow1()
        )
        .clipShape(RoundedRectangle(cornerRadius: LBRadius.card))
        .padding(.horizontal, LBSize.toolbarInnerPad)
        .padding(.top, LBSpacing.md)
        // R1/G2：播放条 64 已由面板根 safeAreaInset 预留——下边距回到 12
        .padding(.bottom, LBSpacing.lg)
    }

    private var rows: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(store.results.enumerated()), id: \.element.ref) { idx, song in
                    SongRow(song: song, showSource: store.searchSource == "all",
                            edge: .edgeFor(idx: idx, count: store.results.count))
                    if idx < store.results.count - 1 {
                        Divider().overlay(Color.lbSeparator).padding(.leading, 52)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var emptyOverlay: some View {
        if store.results.isEmpty, !store.searching {
            if submittedQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                // 首搜前引导型（P1）
                LBEmptyState(kind: .guide, icon: "magnifyingglass",
                             title: "搜一首歌",
                             subtitle: "输入歌名或歌手，回车开始；音源可在搜索框旁切换",
                             cta: "开始搜索") {
                    NotificationCenter.default.post(name: .lbFocusSearchRequest, object: nil)
                }
            } else if store.searchError != nil {
                // 错误后空：反馈型（错误卡另在上方，「切换音源」留给无结果态不重复）
                LBEmptyState(kind: .feedback, icon: "magnifyingglass",
                             title: "搜索没成功",
                             subtitle: "换个关键词，或稍后再试")
            } else {
                // 无结果反馈型（P2.8）
                LBEmptyState(kind: .feedback, icon: "magnifyingglass",
                             title: "没有找到「\(submittedQuery)」",
                             subtitle: "换个关键词，或切换音源再试")
            }
        }
    }
}

// MARK: - 搜索结果行（D5.2 母题 56pt：40 封面 + 双行 + 时长 + 悬浮操作钮）

struct SongRow: View {
    @EnvironmentObject var store: Store
    let song: Song
    /// 音源名仅在「全部」搜索结果里显示（单源不重复）
    var showSource: Bool = true
    /// 卡片边位：首/末行 hover 底跟卡片圆角
    var edge: LBRowEdge = .middle
    @State private var hovering = false

    private var isCurrent: Bool {
        store.current?.title == song.title && store.current?.artist == song.artist
    }

    private var coverURL: URL? { lbCoverURL(song.cover, base: store.apiBase) }

    /// 行尾信息段（P2.3）：[格式, 大小, 音源?]——F1 渐进隐藏载体
    private var metaSegments: [String] {
        var parts: [String] = []
        if !song.format.isEmpty { parts.append(song.format.uppercased()) }
        if !song.sizeText.isEmpty { parts.append(song.sizeText) }
        if showSource, !song.source.isEmpty { parts.append(song.source.lbSourceLabel) }
        return parts
    }

    /// 副行：歌手 · 专辑（永不截断）
    private var rowSubtitle: String {
        var parts: [String] = []
        if !song.artist.isEmpty { parts.append(song.artist) }
        if !song.album.isEmpty, song.album != song.artist { parts.append(song.album) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        // F1：量行宽 → 歌手·专辑段先占，格式段渐进藏（音源→大小→整段 tooltip）
        // frame(height:) 必须显式给——LazyVStack 对 GeometryReader 提案 nil，
        // 不给高度行会塌 10pt（内容溢出照画、命中/行距全坏）。
        GeometryReader { geo in
            row(width: geo.size.width)
        }
        .frame(height: LBSize.rowHeight)
    }

    /// F1 截断预算（P2-3）：行 padding 24 + 封面 40 + 5 段距 40 + Spacer min 8
    /// + 时长 48 = 160；操作钮悬浮不占宽，文字列先取 max(标题, 副行) 宽，格式段吃剩余。
    private static let rowFixedWidth: CGFloat =
        LBSpacing.lg * 2 + LBSize.coverRow + LBSpacing.md * 5
        + LBSpacing.md + LBSize.durationColumn

    private func row(width w: CGFloat) -> some View {
        let segs = metaSegments
        let subCol = max(LBMeasure.width(song.title, size: 14, weight: .medium),
                         LBMeasure.width(rowSubtitle, size: 13))
        let metaAvail = w - Self.rowFixedWidth - subCol

        // 藏段序：音源（末位）→ 大小；格式段保留到最后。整段藏不下 → 行级 tooltip。
        var metaKept: Set<Int> = []
        var metaTooltip: String?
        if !segs.isEmpty {
            let dropOrder = segs.indices.filter { $0 > 0 }.reversed()
            let kept = LBSubline.pick(segments: segs, dropOrder: Array(dropOrder), avail: metaAvail)
            if LBSubline.width(of: segs, kept: kept) <= metaAvail {
                metaKept = kept
            } else {
                metaTooltip = LBSubline.line(segs, kept: Set(segs.indices))
            }
        }
        let metaLine = metaKept.isEmpty ? "" : LBSubline.line(segs, kept: metaKept)

        return HStack(spacing: LBSpacing.md) {
            LBArtwork(seed: song.ref, title: song.title, coverURL: coverURL,
                      size: LBSize.coverRow, variant: .row,
                      isCurrent: isCurrent, isDownloaded: !song.localPath.isEmpty)
                .help(String(format: "序号 %02d", song.index))   // 序号进 tooltip（P2：序号列删除）

            VStack(alignment: .leading, spacing: LBSpacing.xxs) {
                Text(song.title)
                    .font(.lbRowTitle)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                Text(rowSubtitle)
                    .font(.lbCallout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: LBSpacing.md)

            // 行尾信息区：格式 · 大小（· 音源）——渐进隐藏后整段尾截兜底，无中段省略号
            if !metaLine.isEmpty {
                Text(metaLine)
                    .font(.lbCallout)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Text(song.durationText.isEmpty ? "--:--" : song.durationText)
                .font(.lbDigits13)
                .foregroundStyle(.secondary)
                .frame(width: LBSize.durationColumn, alignment: .trailing)
        }
        // 更多菜单浮在时长前，不预留槽位、无托底（播放入口在菜单里）
        .overlay(alignment: .trailing) {
            LBMoreMenu { songMenuContent(song) }
                .padding(.trailing, LBSize.durationColumn + LBSpacing.md)
                .opacity(hovering ? 1 : 0)
                // F1：操作区自身也是悬停源；opacity 0 时不吸命中
                .allowsHitTesting(hovering)
                .animation(.easeOut(duration: 0.15), value: hovering)
        }
        .padding(.horizontal, LBSpacing.lg)
        .frame(height: LBSize.rowHeight)
        .lbRowHover($hovering, edge: edge)
        // F1：格式段整段藏下时的最后退路——全量进 tooltip
        .modifier(LBOptionalHelp(text: metaTooltip))
        .onTapGesture(count: 2) { store.downloadAndPlay(song) }
        .contextMenu { songMenuContent(song) }
    }

    /// 右键菜单 = 更多菜单同内容（§5.2）：播放 ⏎ / 下载 ⌘D / 在音乐库中显示 / 复制歌名
    @ViewBuilder
    private func songMenuContent(_ song: Song) -> some View {
        Button {
            store.downloadAndPlay(song)
        } label: {
            Label("播放", systemImage: "play")
        }
        .keyboardShortcut(.return, modifiers: [])
        Button {
            store.download(song)
        } label: {
            Label("下载", systemImage: "arrow.down.circle")
        }
        .keyboardShortcut("d", modifiers: .command)
        Divider()
        if !song.localPath.isEmpty {
            Button {
                store.revealInLibrary(fileName: (song.localPath as NSString).lastPathComponent)
            } label: {
                Label("在音乐库中显示", systemImage: "music.note.list")
            }
        }
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(song.title, forType: .string)
        } label: {
            Label("复制歌名", systemImage: "doc.on.doc")
        }
        .keyboardShortcut("c", modifiers: .command)
    }
}

/// F1：可选行级 tooltip（格式段整段藏下时挂全量文本）
private struct LBOptionalHelp: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text { content.help(text) } else { content }
    }
}

extension String {
    /// 音源中文名
    var lbSourceLabel: String {
        switch self {
        case "kuwo": return "酷我"
        case "kugou": return "酷狗"
        case "netease": return "网易云"
        case "qq": return "QQ"
        case "yinyueku": return "音乐库"
        default: return self
        }
    }

    /// 音质标签（quality≠format 时用；后端小写/英文原值兜底）
    var lbQualityLabel: String {
        switch lowercased() {
        case "flac", "sq", "24bit": return "无损"
        case "hires": return "Hi-Res"
        case "hq": return "高品"
        case "sq_hires", "master": return "超损"
        default: return uppercased()
        }
    }
}