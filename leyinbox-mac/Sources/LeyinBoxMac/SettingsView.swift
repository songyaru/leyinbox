import SwiftUI
import AppKit
import Darwin

/// 设置窗（⌘,）：API 服务托管 + 全局音效预设。
/// 音效入口从 PlayerBar 挪来（C3 服务端态，app 与音箱共享）；
/// 自动拉起开关 = APISupervisor 的 spawn/升级总闸（关 = 只用已在运行的服务）。
struct SettingsView: View {
    @EnvironmentObject var store: Store

    /// 与服务端 fx_preset.leno 预设表同序同名（0 原音短路不渲染）
    private static let fxNames = ["原音", "重低音", "夜间", "人声清晰", "温暖", "现场感", "动态平衡"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            apiSection
            Rectangle()
                .fill(Color.lbSeparator)
                .frame(height: 1)
            downloadSection
            Rectangle()
                .fill(Color.lbSeparator)
                .frame(height: 1)
            librarySection
            Rectangle()
                .fill(Color.lbSeparator)
                .frame(height: 1)
            fxSection
        }
        .frame(width: 400)
    }

    // MARK: 下载目录

    /// 下载目录指针（⌘, 设置 → 选择… → NSOpenPanel → POST /api/config/download-dir）；
    /// 零文件搬运——已提交任务按快照写完原目录，新歌落新目录即见即播。
    private var downloadSection: some View {
        VStack(alignment: .leading, spacing: LBSpacing.lg) {
            HStack(alignment: .firstTextBaseline, spacing: LBSpacing.md) {
                Text("下载目录")
                    .font(.lbHeadline)
                Spacer()
                Button("选择…") { pickDownloadDir() }
            }
            Text(store.currentDownloadDirURL.path)
                .font(.lbCaption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, LBSpacing.xl)
        .padding(.vertical, LBSpacing.xl)
    }

    private func pickDownloadDir() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "设为下载目录"
        panel.directoryURL = store.currentDownloadDirURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.setDownloadDir(url) }
    }

    // MARK: 音乐库目录

    /// 目录清单（GET /api/library 的 dirs：main + 登记目录）：添加经 NSOpenPanel 登记；
    /// 删除只退列表不删文件；行操作与下载队列行同交互——悬停显行尾更多菜单。
    private var librarySection: some View {
        VStack(alignment: .leading, spacing: LBSpacing.lg) {
            HStack(alignment: .firstTextBaseline, spacing: LBSpacing.md) {
                Text("音乐库目录")
                    .font(.lbHeadline)
                Spacer()
                Button("添加目录…") { pickAddDir() }
            }
            if store.libraryDirs.isEmpty {
                Text("还没有目录，点「添加目录…」选一个")
                    .font(.lbCaption)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.libraryDirs.enumerated()), id: \.offset) { idx, d in
                        LBLibDirRow(dir: d, divider: idx > 0,
                                    edge: .edgeFor(idx: idx, count: store.libraryDirs.count))
                    }
                }
                .background(Color.lbListCard, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.lbSeparator, lineWidth: 1))
            }
        }
        .padding(.horizontal, LBSpacing.xl)
        .padding(.vertical, LBSpacing.xl)
    }

    private func pickAddDir() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.addDir(url.path)
    }

    // MARK: API 服务

    private var apiSection: some View {
        VStack(alignment: .leading, spacing: LBSpacing.lg) {
            HStack(alignment: .firstTextBaseline, spacing: LBSpacing.md) {
                Text("API 服务")
                    .font(.lbHeadline)
                Spacer()
                Text("自动拉起")
                    .font(.lbRowTitle)
                Toggle(isOn: Binding(get: { store.autoStartAPI },
                                     set: { store.setAutoStart($0) })) {
                    EmptyView()
                }
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack(spacing: LBSpacing.md) {
                Circle()
                    .fill(store.health != nil ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.lbRowTitle)
                Spacer()
                Text("\(Self.lanHost):18080")
                    .font(.lbCaption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, LBSpacing.xl)
        .padding(.vertical, LBSpacing.xl)
    }

    private var statusText: String {
        guard store.health != nil else { return "未运行" }
        return store.apiSupervisor.owned ? "运行中 · app 托管" : "运行中 · 外部实例"
    }

    /// 音箱经局域网访问本机的地址 = 默认路由接口的 IPv4；拿不到回退环回。
    /// 本机 Wi-Fi 在 en1，接口名不能写死，故走 route 查默认路由。
    private static var lanHost: String {
        guard let iface = defaultRouteInterface(),
              let ip = ipv4(ofInterface: iface) else { return "127.0.0.1" }
        return ip
    }

    private static func defaultRouteInterface() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/sbin/route")
        p.arguments = ["-n", "get", "default"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let out = String(data: data, encoding: .utf8),
              let line = out.split(separator: "\n")
                  .map({ $0.trimmingCharacters(in: .whitespaces) })
                  .first(where: { $0.hasPrefix("interface:") }) else { return nil }
        let name = line.dropFirst("interface:".count).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private static func ipv4(ofInterface name: String) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return nil }
        defer { freeifaddrs(ifaddr) }
        var cur = ifaddr
        while let ptr = cur {
            defer { cur = ptr.pointee.ifa_next }
            guard String(cString: ptr.pointee.ifa_name) == name,
                  let addr = ptr.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                              &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
            return String(cString: host)
        }
        return nil
    }

    // MARK: 音效预设

    private var fxSection: some View {
        VStack(alignment: .leading, spacing: LBSpacing.lg) {
            Text("音效预设")
                .font(.lbHeadline)

            VStack(spacing: 0) {
                ForEach(Array(Self.fxNames.enumerated()), id: \.offset) { idx, name in
                    LBFxRow(name: name,
                            selected: idx == store.fxPreset,
                            divider: idx > 0,
                            edge: .edgeFor(idx: idx, count: Self.fxNames.count)) {
                        store.setFxPreset(idx)
                    }
                }
            }
            .background(Color.lbListCard, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.lbSeparator, lineWidth: 1))
        }
        .padding(.horizontal, LBSpacing.xl)
        .padding(.vertical, LBSpacing.xl)
    }
}

/// 音乐库目录行：与下载队列行同交互——悬停提亮 + 行尾「⋯」更多菜单（右键同内容）。
/// 打开仅目录在时给；删除只退列表不删文件，当前下载目录不给删（服务端 409 兜底）。
private struct LBLibDirRow: View {
    let dir: LibDir
    let divider: Bool
    let edge: LBRowEdge
    @EnvironmentObject var store: Store
    @State private var hovering = false

    private var deletable: Bool {
        dir.key != "main" && dir.key != store.downloadKey
    }

    var body: some View {
        VStack(spacing: 0) {
            if divider {
                Rectangle().fill(Color.lbSeparator).frame(height: 1)
            }
            HStack(spacing: LBSpacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dir.path)
                        .font(.lbCaption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(dir.count) 首")
                        .font(.lbCaption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: LBSpacing.md)
                if dir.available || deletable {
                    LBMoreMenu { menuContent }
                        .opacity(hovering ? 1 : 0)
                        .allowsHitTesting(hovering)
                        .animation(.easeOut(duration: 0.15), value: hovering)
                }
            }
            .padding(.horizontal, LBSpacing.lg)
            .frame(minHeight: 40)
            .lbRowHover($hovering, edge: edge, radius: 8)
            .contextMenu { menuContent }
        }
    }

    @ViewBuilder
    private var menuContent: some View {
        if dir.available {
            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: dir.path))
            } label: {
                Label("打开", systemImage: "folder")
            }
        }
        if deletable {
            Button(role: .destructive) {
                confirmRemove()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    /// 删目录确认：只退列表不删文件——弹框只留推不出的后果
    private func confirmRemove() {
        let alert = NSAlert()
        alert.messageText = "从音乐库去掉这个目录？"
        alert.informativeText = "歌不会被删，只是不再显示在库里。"
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            store.removeDir(dir.key)
        }
    }
}

private struct LBFxRow: View {
    let name: String
    let selected: Bool
    let divider: Bool
    let edge: LBRowEdge
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            if divider {
                Rectangle().fill(Color.lbSeparator).frame(height: 1)
            }
            Button(action: action) {
                HStack {
                    Text(name)
                        .font(.lbRowTitle)
                        .foregroundStyle(selected ? Color.accentColor : .primary)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.horizontal, LBSpacing.lg)
                .frame(height: 32)
                .frame(maxWidth: .infinity)
                .lbRowHover($hovering, edge: edge, radius: 8)
            }
            .buttonStyle(.plain)
        }
    }
}