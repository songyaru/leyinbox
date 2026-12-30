import SwiftUI
@preconcurrency import AppKit

// ============================================================
// 全局快捷键（§5.1）：⌘F / 空格 / ⌘←→ / ⌘1-3 / ⌘R。
// 实现注：SwiftUI Commands 只到窗口级且与列表滚动/按钮焦点冲突，
// 走 NSEvent.addLocalMonitorForEvents 本地监听——app 激活即生效，
// 不抢其他 app；TextField/TextView 聚焦时空格放行原事件。
// Esc 清空/失焦在 SearchPanel.onExitCommand（视图侧既有实现）。
// Swift 6 说明：handler 是 @Sendable 闭包而 NSEvent 非 Sendable——
// 回调恒在主线程同步调用，故走 LBMEventRouter 转接。
// ============================================================

/// 事件转接桥：非隔离 @unchecked Sendable 类。addLocalMonitorForEvents
/// 的 handler 是 @Sendable 闭包而 NSEvent 无 Sendable conformance，
/// 回调恒在主线程同步调用，经本桥转手不进闭包捕获链。
private final class LBMEventRouter: @unchecked Sendable {
    static let shared = LBMEventRouter()
    @MainActor
    func route(_ event: NSEvent?) -> NSEvent? {
        LBGlobals.handle(event: event)
    }
}

@MainActor
final class LBGlobals {
    /// 切面板闭包：⌘1/⌘2/⌘3 写入（ContentView 出现时注入）
    static var setSection: ((Section) -> Void)?
    /// 当前面板（⌘F/⌘R 判定读）
    static var currentSection: (() -> Section?)?
    /// Store 弱引用：ContentView 首次出现时注入
    static weak var storeRef: Store?
    /// 监听器句柄（去注册用）
    nonisolated(unsafe) static var monitor: Any?

    static func install() {
        // Swift 6 豁免：回调恒在主线程同步调用，经 LBMEventRouter 转接。
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            LBMEventRouter.shared.route(event)
        }
    }

    fileprivate static func handle(event: NSEvent?) -> NSEvent? {
        guard let ev = event else { return nil }
        let cmd = ev.modifierFlags.contains(.command)
        let chars = ev.charactersIgnoringModifiers ?? ""
        let keyCode = ev.keyCode

        if cmd {
            switch (keyCode, chars.lowercased()) {
            case (3, _), (_, "f"):  // ⌘F：切搜索面板（若不在）+ 聚焦（S11 修复：F 的 ANSI 键码是 3 不是 33）
                if currentSection?() != .search { setSection?(.search) }
                // F5：延迟 120ms 发聚焦广播——SearchPanel 需先插入层级并挂上 onReceive。
                // 同 tick / 裸 Task 都不行：① 同 tick 时面板 onChange 未注册、增量被丢；
                // ② token 是普通 static var，SwiftUI 不会因此重算 body，onChange 永不触发
                //（活体复测坐实焦点仍落 AXOutline）。改走 NotificationCenter 广播。
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    NotificationCenter.default.post(name: .lbFocusSearchRequest, object: nil)
                }
                return nil
            case (18, _), (_, "1"):  // ⌘1
                setSection?(.search); return nil
            case (19, _), (_, "2"):  // ⌘2
                setSection?(.library); return nil
            case (20, _), (_, "3"):  // ⌘3
                setSection?(.queue); return nil
            case (15, "r"): // ⌘R：刷新当前面板
                NotificationCenter.default.post(name: .lbRefreshRequest, object: nil)
                return nil
            case (123, _): // ⌘←
                storeRef?.skip(delta: -5)
                return nil
            case (124, _): // ⌘→
                storeRef?.skip(delta: 5)
                return nil
            default:
                return ev
            }
        }
        if keyCode == 49 { // 空格：TextField 聚焦时是字符输入，放行
            if let first = NSApp.keyWindow?.firstResponder,
               first is NSTextView || first is NSTextField {
                return ev
            }
            if let store = storeRef, store.current != nil {
                store.togglePlay()
                return nil
            }
            return ev
        }
        return ev
    }
}

extension Notification.Name {
    static let lbRefreshRequest = Notification.Name("lbRefreshRequest")
    /// F5：⌘F 搜索框聚焦广播（SearchPanel onReceive 消费）
    static let lbFocusSearchRequest = Notification.Name("lbFocusSearchRequest")
}