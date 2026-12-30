import SwiftUI
import AppKit

// ============================================================
// 音乐库面板（P3 指令）：
// 面板头 68（大标题 20 + 规模行 + 筛选胶囊 + 排序 Menu 文字钮 + 刷新图标钮）；
// 行 = 40 封面（C3 同名 .jpg）+ 双行（副行「歌手 · FLAC · MB · 有歌词」）+
// 时长 48 + 悬浮操作钮（当前行 hover 变 pause.fill）+ 更多（不占宽）。
// ============================================================

struct LibraryPanel: View {
    @EnvironmentObject var store: Store
    @State private var filter = ""
    @State private var sort: LibrarySort = .byName
    @State private var refreshing = false

    private var filtered: [LibFile] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.library }
        return store.library.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || $0.artist.localizedCaseInsensitiveContains(q)
                || $0.fileName.localizedCaseInsensitiveContains(q)
        }
    }

    /// 规模行时长：库文件时长缓存有则加「约 X 小时」
    private var scaleText: String {
        let total = store.library.reduce(0.0) { sum, f in
            sum + (LibFile.durationCache[f.id] ?? 0)
        }
        var parts = ["\(store.library.count) 首"]
        if let approx = LBFormat.approximateDuration(totalSec: total) { parts.append(approx) }
        return parts.joined(separator: " · ")
    }

    private var sortBinding: Binding<String> {
        Binding(
            get: { sort.rawValue },
            set: { raw in
                if let s = LibrarySort.allCases.first(where: { $0.rawValue == raw }) {
                    sort = s
                    store.librarySort = s
                    store.sortLibrary()
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            card
        }
        .background(Color.lbWindowBase)
        // R1/G2：播放条 64 收进 safeAreaInset——卡片下边距 12 完整落在 hairline 之上
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // allowsHitTesting：垫片不吸播放条上的按钮命中（修复轮回归修补）
            Color.clear.frame(height: LBSize.playerBarHeight)
                .allowsHitTesting(false)
        }
    }

    // MARK: 面板头（68，P3.1）

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: LBSpacing.md) {
            // LR1：标题不折行不压缩（窄窗下原被压成两行 + 规模行截断）
            Text("音乐库")
                .font(.lbEmptyTitle)
                .lineLimit(1)
                .fixedSize()
            // R3：规模行单行——窄窗先舍尾段（时长「约 X 小时」）
            Text(scaleText)
                .font(.lbCallout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: LBSpacing.md)
            LBSpectrumField(placeholder: "筛选歌曲", text: $filter, width: LBSize.filterFieldWidth)
                .frame(height: LBSize.searchField)
            LBMenuPill(title: sort.rawValue,
                       options: LibrarySort.allCases.map { $0.rawValue },
                       selection: sortBinding)
            dirMenu
            LBIconButton(system: "arrow.clockwise") { refresh() }
            .rotationEffect(.degrees(refreshing ? 360 : 0))
            .disabled(refreshing)
        }
        .padding(.horizontal, LBSize.toolbarInnerPad)
        .frame(height: LBSize.panelHeader)
        .onReceive(NotificationCenter.default.publisher(for: .lbRefreshRequest)) { _ in
            refresh()
        }
    }

    private func refresh() {
        refreshing = true
        store.refreshLibrary()
        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            refreshing = false
        }
    }

    // MARK: 目录菜单（S1：添加/移除登记目录；真相在服务端）

    /// 同款 pill 外观（LBMenuPill 是 selection 型，这里是动作菜单——自拼同规格 label）
    private var dirMenu: some View {
        Menu {
            Button("添加文件夹…") { addDirs() }
            Divider()
            ForEach(store.libraryDirs.filter { $0.key != "main" }) { d in
                Button {
                    store.removeDir(d.key)
                } label: {
                    Text(d.available
                         ? "移除 \(d.name) · \(d.count) 首"
                         : "移除 \(d.name) · 不可用")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("导入音乐库")
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, LBSpacing.md + 2)
            .frame(height: LBSize.searchField)
            .background(Capsule().fill(.quaternary))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func addDirs() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "添加"
        panel.message = "选一个或多个音乐目录，加入曲库"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            store.addDir(url.path)
        }
    }

    // MARK: 列表卡片

    private var card: some View {
        ZStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    let files = filtered
                    ForEach(Array(files.enumerated()), id: \.element.id) { idx, file in
                        LibraryRow(file: file,
                                   edge: .edgeFor(idx: idx, count: files.count))
                        if idx < files.count - 1 {
                            Divider().overlay(Color.lbSeparator).padding(.leading, 52)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            emptyOverlay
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

    @ViewBuilder
    private var emptyOverlay: some View {
        if store.library.isEmpty {
            LBEmptyState(kind: .guide, icon: "music.note.list",
                         title: "音乐库还是空的",
                         subtitle: "去搜索下载一首，或从「导入音乐库」添加文件夹",
                         cta: "去搜索") {
                store.section = .search
            }
        } else if filtered.isEmpty {
            LBEmptyState(kind: .feedback, icon: "magnifyingglass",
                         title: "没有匹配「\(filter)」的歌曲",
                         subtitle: "换个关键词试试")
        }
    }
}

// MARK: - 库行（56pt D5.2 母题）

struct LibraryRow: View {
    @EnvironmentObject var store: Store
    let file: LibFile
    /// 卡片边位：首/末行 hover 底跟卡片圆角
    var edge: LBRowEdge = .middle
    @State private var hovering = false

    private var isCurrent: Bool {
        store.currentLibraryFile == file.id
    }

    private var durationText: String {
        guard let d = LibFile.durationCache[file.id], d > 0 else { return "--:--" }
        return LBFormat.clock(d)
    }

    /// F2 副行拆段（P3-2）：歌手 · 扩展名 · 大小 · 有歌词——
    /// 截断序 = 先字节段、再格式段；「歌手」头段与「有歌词」尾缀保留。
    /// 操作钮悬浮不占宽，不进预算。
    private static let rowFixedWidth: CGFloat =
        LBSpacing.lg * 2 + LBSize.coverRow + LBSpacing.md * 4
        + LBSpacing.md + LBSize.durationColumn

    private func subtitleLine(width w: CGFloat) -> String {
        var segs: [String] = []
        var drop: [Int] = []
        if !file.artist.isEmpty { segs.append(file.artist) }
        segs.append(file.extLabel)                        // R6：真实扩展名大写
        drop.append(segs.count - 1)                        // 格式段第二藏
        segs.append(LBFormat.bytes(file.sizeBytes))
        drop.insert(segs.count - 1, at: 0)                  // 字节段先藏
        if file.hasLyrics { segs.append("有歌词") }
        // S1：目录歌行末段「目录」标识（main 行不加——默认态；截断序最末）
        if file.dirKey != "main" { segs.append("目录") }
        let kept = LBSubline.pick(segments: segs, dropOrder: drop,
                                  avail: w - Self.rowFixedWidth)
        return LBSubline.line(segs, kept: kept)
    }

    var body: some View {
        // F2：量行宽 → 副行渐进隐藏（frame 显式给高，防 GeometryReader 塌 10pt）
        GeometryReader { geo in
            row(width: geo.size.width)
        }
        .frame(height: LBSize.rowHeight)
    }

    private func row(width w: CGFloat) -> some View {
        HStack(spacing: LBSpacing.md) {
            LBArtwork(seed: file.id, title: file.title, coverURL: file.coverURL,
                      size: LBSize.coverRow, variant: .row, isCurrent: isCurrent)
                .help(file.fileName)

            VStack(alignment: .leading, spacing: LBSpacing.xxs) {
                Text(file.title)
                    .font(.lbRowTitle)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                Text(subtitleLine(width: w))
                    .font(.lbCallout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: LBSpacing.md)

            Text(durationText)
                .font(.lbDigits13)
                .foregroundStyle(.secondary)
                .frame(width: LBSize.durationColumn, alignment: .trailing)
        }
        // 更多菜单浮在时长前，不预留槽位、无托底（播放入口在菜单里）
        .overlay(alignment: .trailing) {
            LBMoreMenu {
                Button {
                    if isCurrent { store.togglePlay() } else { store.playLibrary(file) }
                } label: {
                    Label(isCurrent ? (store.isPlaying ? "暂停" : "续播") : "播放",
                          systemImage: "play")
                }
                .keyboardShortcut(.return, modifiers: [])
                Divider()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [URL(fileURLWithPath: file.path)])
                } label: {
                    Label("在 Finder 中显示", systemImage: "folder")
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(file.fileName, forType: .string)
                } label: {
                    Label("复制文件名", systemImage: "doc.on.doc")
                }
            }
            .padding(.trailing, LBSize.durationColumn + LBSpacing.md)
            .opacity(hovering ? 1 : 0)
            .allowsHitTesting(hovering)
            .animation(.easeOut(duration: 0.15), value: hovering)
        }
        .padding(.horizontal, LBSpacing.lg)
        .frame(height: LBSize.rowHeight)
        .modifier(LBRoundFill(hovering: hovering,
                              highlight: store.libraryHighlight == file.id,
                              edge: edge))
        .animation(.easeOut(duration: 0.4), value: store.libraryHighlight)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { store.playLibrary(file) }
        .contextMenu {
            Button {
                store.playLibrary(file)
            } label: {
                Label("播放", systemImage: "play")
            }
            .keyboardShortcut(.return, modifiers: [])
            Divider()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting(
                    [URL(fileURLWithPath: file.path)])
            } label: {
                Label("在 Finder 中显示", systemImage: "folder")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.fileName, forType: .string)
            } label: {
                Label("复制文件名", systemImage: "doc.on.doc")
            }
        }
    }
}

/// hover 填充；「在音乐库中显示」命中时蓝底 1.2s 淡出（§5.2 行为不动）
private struct LBRoundFill: ViewModifier {
    let hovering: Bool
    let highlight: Bool
    var edge: LBRowEdge = .middle

    func body(content: Content) -> some View {
        let fill: Color = highlight ? Color.accentColor.opacity(0.24)
                                    : (hovering ? Color.lbHoverFill : .clear)
        content.background(
            edge.fillShape().fill(fill)
        )
    }
}