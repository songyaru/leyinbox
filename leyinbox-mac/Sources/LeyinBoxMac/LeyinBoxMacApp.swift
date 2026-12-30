import SwiftUI

@main
struct LeyinBoxMacApp: App {
    @StateObject private var store = Store()

    init() {
        LBGlobals.install()
    }

    var body: some Scene {
        WindowGroup("乐音盒") {
            ContentView()
                .environmentObject(store)
                // 1000 ≥ 侧栏 208 + 内容 482 + 歌词 300，窗口最小宽度须容纳三列 min，
                // 否则 NSSplitView 强挤侧栏（导航列表被压穿）
                .frame(minWidth: LBSize.sidebarMin + LBSize.contentColumnMin + LBSize.detailMin + 10,
                       minHeight: LBSize.windowMinHeight)
        }
        .defaultSize(width: 1120, height: 700)
        // D1.7：transparent titlebar——内容滚动的毛玻璃由 .windowBackground 系统给
        .windowStyle(.hiddenTitleBar)

        Settings {
            SettingsView()
                .environmentObject(store)
        }
        .windowResizability(.contentSize)
    }
}