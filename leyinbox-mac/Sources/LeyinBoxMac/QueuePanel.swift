import SwiftUI
import AppKit

// ============================================================
// 下载队列面板（P5 指令）：
// 面板头 68（「下载队列」20 + 规模行 + 筛选 Menu + 清空列表文字钮）；
// 行 = 40 封面 + 双行 + state 胶囊/进度两行右移行尾 + 悬浮操作钮（不占宽）；
// 活跃行底通栏 4pt 进度线；失败行 60 含 error 副行。
// ============================================================

enum QueueFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case active = "进行中"
    case done = "已完成"
    var id: String { rawValue }
}

struct QueuePanel: View {
    @EnvironmentObject var store: Store
    @State private var filter: QueueFilter = .all

    private var activeCount: Int {
        store.tasks.filter { $0.isActive }.count
    }

    private var shown: [SongTask] {
        switch filter {
        case .all: return store.tasks
        case .active: return store.tasks.filter { $0.isActive }
        case .done: return store.tasks.filter { $0.state == "done" }
        }
    }

    private var filterBinding: Binding<String> {
        Binding(
            get: { filter.rawValue },
            set: { raw in
                if let f = QueueFilter.allCases.first(where: { $0.rawValue == raw }) { filter = f }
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

    // MARK: 面板头（68，P5.1）

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: LBSpacing.md) {
            Text("下载队列")
                .font(.lbEmptyTitle)
            // R3：规模行单行（「正在下载 N」段已有实现；窄窗尾截）
            Text(activeCount > 0 ? "共 \(store.tasks.count) 项 · 正在下载 \(activeCount)"
                                 : "共 \(store.tasks.count) 项")
                .font(.lbCallout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: LBSpacing.md)
            LBMenuPill(title: filter.rawValue,
                       options: QueueFilter.allCases.map { $0.rawValue },
                       selection: filterBinding)
            if store.clearableTaskCount > 0 {
                LBTextPill(title: "清空列表") { store.clearFinishedTasks() }
            }
        }
        .padding(.horizontal, LBSize.toolbarInnerPad)
        .frame(height: LBSize.panelHeader)
    }

    // MARK: 列表卡片

    private var card: some View {
        ZStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    let tasks = shown
                    ForEach(Array(tasks.enumerated()), id: \.element.id) { idx, task in
                        TaskRow(task: task,
                                edge: .edgeFor(idx: idx, count: tasks.count))
                        if idx < tasks.count - 1 {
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
        if store.tasks.isEmpty {
            // 规格 §8 引导：首次空态给出下一步（不带 CTA——高频态不堆按钮）
            LBEmptyState(kind: .guide, icon: "arrow.down.circle",
                         title: "队列是空的",
                         subtitle: "搜索结果里点下载，任务会出现在这里")
        } else if shown.isEmpty {
            LBEmptyState(kind: .auxiliary,
                         title: filter == .active ? "没有进行中的任务" : "没有已完成的任务")
        }
    }
}

// MARK: - 队列行（56 / 失败 60 / 活跃 68）

struct TaskRow: View {
    @EnvironmentObject var store: Store
    let task: SongTask
    /// 卡片边位：首/末行 hover 底跟卡片圆角
    var edge: LBRowEdge = .middle
    @State private var hovering = false
    /// 行尾块（百分比两行/状态胶囊）实测宽——悬浮钮定位到它前面
    @State private var trailingW: CGFloat = 0

    private var isCurrent: Bool {
        guard task.state == "done", let fu = nonEmpty(task.fileUrl) else { return false }
        // streamURL 是 percent 编码串、task.fileUrl 是解码态——两边解码后比尾段
        let streamName = store.current?.streamURL.lastPathComponent ?? ""
        let decodedStream = streamName.removingPercentEncoding ?? streamName
        let fileSeg = (fu as NSString).lastPathComponent
        return decodedStream == fileSeg
    }

    private var coverURL: URL? { lbCoverURL(task.cover, base: store.apiBase) }

    private var rowHeight: CGFloat {
        if task.isActive { return LBSize.rowQueueActive }
        if task.state == "failed", !task.error.isEmpty { return LBSize.rowFailed }
        return LBSize.rowHeight
    }

    /// F2 副行拆段：done/失败「歌手 · 大小」——超宽先藏字节段，歌手保留。
    /// 操作钮悬浮不占宽，不进预算。
    private static let rowFixedWidth: CGFloat =
        LBSpacing.lg * 2 + LBSize.coverRow + LBSpacing.md * 4
        + LBSpacing.md + LBSize.durationColumn

    private func subtitleLine(width w: CGFloat) -> String {
        var segs: [String] = []
        if !task.artist.isEmpty { segs.append(task.artist) }
        if task.state == "done" { segs.append(LBFormat.bytes(task.bytesTotal)) }
        let drop = segs.count > 1 ? [segs.count - 1] : []
        let kept = LBSubline.pick(segments: segs, dropOrder: drop,
                                  avail: w - Self.rowFixedWidth)
        return LBSubline.line(segs, kept: kept)
    }

    var body: some View {
        // F2：量行宽 → 副行渐进隐藏
        GeometryReader { geo in
            row(width: geo.size.width)
        }
        .frame(height: rowHeight)
        .lbRowHover($hovering, edge: edge)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { taskMenuContent }
    }

    private func row(width w: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: LBSpacing.md) {
                LBArtwork(seed: task.ref.isEmpty ? task.id : task.ref, title: task.title,
                          coverURL: coverURL, size: LBSize.coverRow, variant: .row,
                          isCurrent: isCurrent)

                VStack(alignment: .leading, spacing: LBSpacing.xxs) {
                    Text(task.title)
                        .font(.lbRowTitle)
                        .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                        .lineLimit(1)
                    if task.state == "failed", !task.error.isEmpty {
                        Text(subtitleLine(width: w))
                            .font(.lbCallout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(task.error)
                            .font(.lbCaption)
                            .foregroundStyle(.red)
                            .lineLimit(1)
                            .help(task.error)
                    } else {
                        Text(subtitleLine(width: w))
                            .font(.lbCallout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: LBSpacing.md)

                // 行尾信息位：活跃两行数字 / 其余 state 胶囊
                if task.isActive {
                    VStack(alignment: .trailing, spacing: LBSpacing.xxs) {
                        Text("\(task.percent)%")
                            .font(.lbDigits13)
                            .foregroundStyle(.secondary)
                        Text("\(LBFormat.bytes(task.bytesDone)) / \(LBFormat.bytes(task.bytesTotal))")
                            .font(.lbCaption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(minWidth: 80, alignment: .trailing)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                        trailingW = $0
                    }
                } else {
                    LBStateChip(state: task.state)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                            trailingW = $0
                        }
                }
            }
            // 悬浮钮浮在行尾块前面，不预留槽位、无托底（播放/重试/取消入口都在菜单里）
            .overlay(alignment: .trailing) {
                HStack(spacing: LBSpacing.sm) {
                    if task.isActive {
                        // 唯一保留文字钮的行内操作（破坏性操作需语意）
                        LBTextPill(title: task.state == "cancelling" ? "取消中…" : "取消",
                                   tint: task.state == "cancelling" ? Color.lbLyricDistant : .primary,
                                   height: LBSize.smallButton) {
                            store.cancel(task)
                        }
                        .opacity(task.state == "cancelling" ? 0.5 : 1)
                        .allowsHitTesting(task.state != "cancelling")
                    }
                    LBMoreMenu { taskMenuContent }
                }
                .padding(.trailing, trailingW + LBSpacing.sm)
                .opacity(hovering ? 1 : 0)
                .allowsHitTesting(hovering || task.isActive)
                .animation(.easeOut(duration: 0.15), value: hovering)
            }
            .padding(.horizontal, LBSpacing.lg)
            .frame(height: rowHeight - (task.isActive ? LBSize.progressHeight + LBSpacing.md : 0))

            if task.isActive {
                // 活跃行底部通栏 4pt 进度线（卡片圆角内缩 12）
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.quaternary)
                            .frame(height: LBSize.progressHeight)
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: geo.size.width * CGFloat(task.percent) / 100,
                                   height: LBSize.progressHeight)
                    }
                }
                .frame(height: LBSize.progressHeight)
                .padding(.horizontal, LBSpacing.lg)
                .padding(.bottom, LBSpacing.md)
            }
        }
    }

    /// 右键菜单 = 更多菜单同内容
    @ViewBuilder
    private var taskMenuContent: some View {
        if task.isActive {
            Button {
                store.cancel(task)
            } label: {
                Label("取消下载", systemImage: "xmark.circle")
            }
            // R3：菜单版不跟 cancelling 态 disable
        }
        if task.state == "failed" {
            Button {
                store.retry(task)
            } label: {
                Label("重试", systemImage: "arrow.clockwise")
            }
        }
        if task.state == "done" {
            Button {
                store.playTask(task)
            } label: {
                Label(isCurrent ? "播放中" : "播放", systemImage: "play")
            }
            // R2：done 行菜单「播放中」可点（重播语义）
        }
        Divider()
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(task.title, forType: .string)
        } label: {
            Label("复制歌名", systemImage: "doc.on.doc")
        }
        // 终态行才可移除（活跃行用「取消下载」）
        if !task.isActive {
            Button(role: .destructive) {
                store.removeTask(task)
            } label: {
                Label("移除", systemImage: "trash")
            }
        }
    }

    private nonisolated func nonEmpty(_ s: String) -> String? { s.isEmpty ? nil : s }
}