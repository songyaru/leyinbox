import AppKit

/// 视觉实验台钩子：/tmp/leyin-shot-trigger 出现 → 渲染主窗口视图树存 /tmp/leyin-shot.png → 删 trigger。
/// 绕开 screencapture 截图链（WindowServer 对捕获客户端不输出窗口层），app 自己渲染自己的视图树。
///
/// C1C2 增补——trigger 文件**内容 = 命令清单**（每行一条，截图前依序执行；空内容 = 只截图）：
///   section=library|search|queue   切面板
///   play=<dirKey>|<fileName>       库行播放（走 store.playLibrary 真链——URL/歌词全真）
///   fx=<0-6>                       切音效预设（全局 POST + 当前曲目重解析）
/// 状态驱动截图 = 确定性（不靠 System Events 按键盲打）。
@MainActor enum DebugShot {
    nonisolated(unsafe) private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { fire() }
        }
    }

    private static func fire() {
        let fm = FileManager.default
        let trigger = "/tmp/leyin-shot-trigger"
        let pending = "/tmp/leyin-shot-pending"
        let hasTrigger = fm.fileExists(atPath: trigger)
        let hasPending = fm.fileExists(atPath: pending)
        guard hasTrigger || hasPending else { return }
        if hasTrigger {
            let content = (try? String(contentsOfFile: trigger, encoding: .utf8)) ?? ""
            try? fm.removeItem(atPath: trigger)
            if !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // 有命令：本拍执行；pending 标记 → 下一拍（0.5s 后 SwiftUI 已重渲染）再截图
                runCommands(content)
                try? "shot".write(toFile: pending, atomically: true, encoding: .utf8)
                return
            }
            // 空内容 = 只截图（协议 §2）。老实现落到 pending 分支——无 pending 时不重拍，
            // 空 trigger 采样会拿到上一张旧图（BUG-03 探索轮 t5-t10 同图即此坑）。
            try? fm.removeItem(atPath: pending)
            shoot()
            return
        }
        if hasPending {
            try? fm.removeItem(atPath: pending)
            shoot()
        }
    }

    /// 命令解释（store 经 LBGlobals 注入引用；未知行跳过）。
    /// 执行结果落 /tmp/leyin-shot.log（NSLog 在 release 不进统一日志——文件台账盲验用）。
    private static func log(_ s: String) {
        let line = s + "\n"
        if let h = FileHandle(forWritingAtPath: "/tmp/leyin-shot.log") {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(toFile: "/tmp/leyin-shot.log", atomically: true, encoding: .utf8)
        }
    }

    private static func runCommands(_ content: String) {
        guard let store = LBGlobals.storeRef else { log("storeRef nil"); return }
        log("cmd: \(content.trimmingCharacters(in: .whitespacesAndNewlines)) | lib=\(store.library.count) dirs=\(store.libraryDirs.count) fx=\(store.fxPreset)")
        for raw in content.split(separator: "\n") {
            let cmd = raw.trimmingCharacters(in: .whitespaces)
            if cmd.isEmpty { continue }
            if cmd.hasPrefix("section=") {
                // ⚠ Section.rawValue 是中文（「音乐库」）——命令用英文键，双匹配
                let v = String(cmd.dropFirst("section=".count)).lowercased()
                if let s = Section.allCases.first(where: {
                    String(describing: $0).lowercased() == v || $0.rawValue == v
                }) { store.section = s }
            } else if cmd.hasPrefix("play=") {
                let spec = String(cmd.dropFirst("play=".count))
                let parts = spec.split(separator: "|", maxSplits: 1).map(String.init)
                if parts.count == 2,
                   let f = store.library.first(where: { $0.dirKey == parts[0] && $0.fileName == parts[1] }) {
                    store.playLibrary(f)
                    log("play hit \(f.id) → \(f.mediaPath)")
                } else {
                    log("play MISS \(spec)")
                }
            } else if cmd.hasPrefix("fx=") {
                if let p = Int(cmd.dropFirst("fx=".count)) { store.setFxPreset(p) }
            } else if cmd == "winstate" {
                for w in NSApp.windows where w.frame.width > 500 {
                    log("win \(type(of: w)) mini=\(w.isMiniaturized) vis=\(w.isVisible) screen=\(w.screen?.localizedName ?? "?") occl=\(w.occlusionState.contains(.visible)) coll=\(w.collectionBehavior.rawValue) frame=\(Int(w.frame.width))x\(Int(w.frame.height))")
                }
            } else if cmd == "dumpwins" {
                for w in NSApp.windows {
                    log("win \(type(of: w)) lvl=\(w.level.rawValue) vis=\(w.isVisible) frame=\(Int(w.frame.width))x\(Int(w.frame.height))@\(Int(w.frame.origin.x)),\(Int(w.frame.origin.y)) id=\(w.identifier?.rawValue ?? "nil") restorable=\(w.isRestorable) restClass=\(w.restorationClass.map { String(describing: $0) } ?? "nil") titleVis=\(w.titleVisibility.rawValue)")
                }
            }
        }
    }

    private static func shoot() {
        guard let window = NSApp.windows.first(where: { $0.frame.width > 500 && $0.frame.height > 400 }),
              let cv = window.contentView else { return }
        // hiddenTitleBar 下 principal 工具件画在 titlebar 视图层（contentView 之外）——
        // 抓 contentView 的父视图（窗口 frame view）才能带出标题栏工具条。
        let target = cv.superview ?? cv
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()

        // 弹层清单（C1C2）：菜单弹开时是独立 NSMenu 窗口——主窗口 cacheDisplay 抓不到。
        // popup 级以上的可见浮窗按 frame 偏移叠画进同一张图（目录/音效菜单展开态截图用）。
        let extras = NSApp.windows.filter {
            $0 !== window && $0.isVisible
                && $0.level.rawValue >= NSWindow.Level.popUpMenu.rawValue
                && $0.frame.width > 40 && $0.frame.height > 40
        }

        guard let base = target.bitmapImageRepForCachingDisplay(in: target.bounds) else { return }
        target.cacheDisplay(in: target.bounds, to: base)

        let size = window.frame.size
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        guard let ctx = NSGraphicsContext(bitmapImageRep: out) else {
            NSGraphicsContext.restoreGraphicsState(); return
        }
        NSGraphicsContext.current = ctx
        base.draw(in: NSRect(origin: .zero, size: size))
        let origin = window.frame.origin
        for w in extras {
            guard let wcv = w.contentView,
                  let wr = wcv.bitmapImageRepForCachingDisplay(in: wcv.bounds) else { continue }
            w.displayIfNeeded()
            wcv.cacheDisplay(in: wcv.bounds, to: wr)
            // 菜单弹层无边框 ⇒ contentView 铺满 frame；偏移 = 弹层原点 − 主窗原点
            let off = NSPoint(x: w.frame.origin.x - origin.x, y: w.frame.origin.y - origin.y)
            wr.draw(in: NSRect(origin: off, size: w.frame.size))
        }
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        if let data = out.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: "/tmp/leyin-shot.png"))
            log("shot saved extras=\(extras.count)")
        }
    }
}
