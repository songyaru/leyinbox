import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case search = "搜索"
    case library = "音乐库"
    case queue = "下载队列"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .library: return "music.note.list"
        case .queue: return "arrow.down.circle"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openSettings) private var openSettings

    private var activeTaskCount: Int {
        store.tasks.filter { $0.isActive }.count
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } content: {
            // G1（D12）：搜索工具条进标题栏 principal 居中——挂 content 列
            // （挂外层 NavigationSplitView 会被路由进侧栏列，principal 不显示）
            Group {
                switch store.section ?? .search {
                case .search: SearchPanel()
                case .library: LibraryPanel()
                case .queue: QueuePanel()
                }
            }
            .frame(minWidth: LBSize.contentColumnMin)
            .toolbar {
                if (store.section ?? .search) == .search {
                    ToolbarItem(placement: .principal) {
                        SearchToolbarView()
                    }
                }
            }
        } detail: {
            LyricsPanel()
                .navigationSplitViewColumnWidth(min: LBSize.detailMin, ideal: LBSize.detailIdeal, max: 400)
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear { store.detailColumnWidth = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in store.detailColumnWidth = w }
                })
        }
        .safeAreaInset(edge: .bottom) { PlayerBar() }
        .overlay(alignment: .bottomTrailing) { ToastStack() }
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { store.windowWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, w in
                    store.windowWidth = w
                    // 新开窗/缩放后粘滞溢出兜底：窗口创建或改宽瞬间 toolbar 用未稳定
                    // 的列宽做一次 principal 溢出判定（窄窗会误判进溢出菜单），之后约束
                    // 不变就不复评。宽度落定后轻推 toolbarGroupWidth 触发补偿垫片重算，
                    // 逼 AppKit 重新量。
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        store.toolbarGroupWidth += 0.01
                    }
                }
        })
        .onAppear {
            // ⌘1-3 与 ⌘R 刷新路由接线（§5.1）
            DebugShot.start()
            LBGlobals.storeRef = store
            LBGlobals.setSection = { store.section = $0 }
            LBGlobals.currentSection = { store.section }
            NotificationCenter.default.addObserver(
                forName: .lbRefreshRequest, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    switch store.section ?? .search {
                    case .search: store.search(store.lastQuery)
                    case .library: store.refreshLibrary()
                    case .queue: store.refreshTasks()
                    }
                }
            }
        }
    }

    // MARK: 侧栏（G3/D13：208-240 + 组标题 + 行高 32 + 健康胶囊）

    private var sidebar: some View {
        List(selection: sectionBinding) {
            // D5.11 组标题：11 secondary 常规，左缩进与行文字对齐
            SwiftUI.Section {
                ForEach(Section.allCases) { s in
                    HStack {
                        Label(s.rawValue, systemImage: s.icon)
                            .font(.system(size: 13))
                            .imageScale(.medium)
                            .frame(height: LBSize.sidebarRow - LBSpacing.lg)
                        if s == .queue, activeTaskCount > 0 {
                            Spacer()
                            LBBadge(count: activeTaskCount)
                        }
                    }
                    .tag(s)
                    .listRowInsets(EdgeInsets(top: LBSpacing.sm, leading: LBSpacing.md + 2,
                                              bottom: LBSpacing.sm, trailing: LBSpacing.md))
                }
            } header: {
                Text("音乐库")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .textCase(nil)
            }
        }
        .navigationSplitViewColumnWidth(min: LBSize.sidebarMin, ideal: LBSize.sidebarIdeal)
        .safeAreaInset(edge: .bottom) { healthFooter }
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { store.sidebarColumnWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, w in store.sidebarColumnWidth = w }
        })
    }

    /// section 绑定提升为普通 Binding 供 monitor 写入
    private var sectionBinding: Binding<Section?> {
        Binding(get: { store.section }, set: { store.section = $0 })
    }

    /// D5.11：底部健康条 → 账户按钮式胶囊（28 高，绿/红圆点 + 11 secondary，quaternary hover）
    @State private var healthHovering = false
    @State private var gearHovering = false

    private var healthFooter: some View {
        HStack(spacing: LBSpacing.sm) {
            Circle()
                .fill(store.health != nil ? Color.green : Color.red)
                .frame(width: 8, height: 8)
            if let h = store.health {
                Text("v\(h.version) · \(h.sources.count) 音源")
                    .font(.lbCaption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("服务离线")
                    .font(.lbCaption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            // 设置入口：从工具栏 primaryAction 挪到健康条最右（用户拍板）。
            // L15 教训：不用 Menu；showSettingsWindow: selector 实机不派发——
            // openSettings 环境动作（macOS 14+）与 Settings 场景同机制，不依赖 NSToolbar。
            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("设置")
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
            .onHover { gearHovering = $0 }
            .background(gearHovering ? Color.lbHoverFill : .clear, in: RoundedRectangle(cornerRadius: 4))
        }
        .padding(.horizontal, LBSpacing.md + 2)
        .frame(height: LBSize.searchField)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 播放条 safeAreaInset 不传导进侧栏列——手动抬 64 让健康胶囊坐在播放条上方
        .padding(.bottom, LBSize.playerBarHeight)
        .background(
            healthHovering ? Color.lbHoverFill : .clear
        )
        .overlay(alignment: .top) {
            Rectangle().fill(Color.lbSeparator).frame(height: 1)
        }
        .contentShape(Rectangle())
        .onHover { healthHovering = $0 }
    }
}