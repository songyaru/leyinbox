import SwiftUI

// ============================================================
// 设计令牌（visual-directives §1 D1 全表）—— 纯 Swift 等值实现：
// light/dark 双值走动态 NSColor，零资源依赖。页面只引用令牌，禁裸数值。
// ============================================================

// MARK: - D1.1 字阶

extension Font {
    static let lbTitleHero   = Font.system(size: 20, weight: .semibold)   // 歌词当前行
    static let lbEmptyTitle  = Font.system(size: 20, weight: .semibold)   // 空态标题/面板大标题（增）
    static let lbTitlePanel  = Font.system(size: 17, weight: .semibold)   // 次级标题/对话框标题（降级）
    static let lbHeadline    = Font.system(size: 15, weight: .semibold)
    static let lbRowTitle    = Font.system(size: 14, weight: .medium)     // 列表行标题（增）
    static let lbBodyRow     = Font.system(size: 15, weight: .medium)     // 播放条曲名
    static let lbBody        = Font.system(size: 15)                      // 歌词普通行、说明
    static let lyricNear     = Font.system(size: 17)                      // 歌词相邻行（增）
    static let lbCallout     = Font.system(size: 13)                      // 副行、次级、toast 正文
    static let lbCaption     = Font.system(size: 12)                      // 第三信息、error、时间标签
    static let lbCaption2    = Font.system(size: 11, weight: .medium)     // 胶囊文字、健康条

    /// 数字专用：时长、进度、计数
    static let lbDigits13: Font = .system(size: 13).monospacedDigit()
    static let lbDigits12: Font = .system(size: 12).monospacedDigit()
}

// MARK: - D1.2 色彩语义（系统色直用者省略：accent=systemBlue、label/secondary/tertiary、success/danger 主色）

extension Color {
    /// 动态色助手：按外观给 light/dark 双值
    private static func dyn(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    /// 行 hover：light 黑 6% / dark 白 10%
    static let lbHoverFill: Color = .dyn(
        light: NSColor.black.withAlphaComponent(0.06),
        dark: NSColor.white.withAlphaComponent(0.10))

    /// 行选中：accent 12% / accent 18%
    static let lbSelectedFill: Color = .dyn(
        light: NSColor.systemBlue.withAlphaComponent(0.12),
        dark: NSColor.systemBlue.withAlphaComponent(0.18))

    /// hairline：黑 8% / 白 8%（面板间、toast 描边、播放条上沿）
    static let lbSeparator: Color = .dyn(
        light: NSColor.black.withAlphaComponent(0.08),
        dark: NSColor.white.withAlphaComponent(0.08))

    /// 状态胶囊底（neutral.chip）：排队中/已取消
    static let lbNeutralChip: Color = .dyn(
        light: NSColor.black.withAlphaComponent(0.06),
        dark: NSColor.white.withAlphaComponent(0.10))

    /// success.tint：已完成/已下载胶囊底 green 15% / 22%
    static let lbSuccessTint: Color = .dyn(
        light: NSColor.systemGreen.withAlphaComponent(0.15),
        dark: NSColor.systemGreen.withAlphaComponent(0.22))

    /// warning.tint：错误卡底 orange 12% / 18%；cancelling 胶囊同用
    static let lbWarningTint: Color = .dyn(
        light: NSColor.systemOrange.withAlphaComponent(0.12),
        dark: NSColor.systemOrange.withAlphaComponent(0.18))

    /// 歌词相邻行：secondary 80%
    static let lbLyricNearby: Color = .secondary.opacity(0.8)
    /// 歌词远行：secondary 50%
    static let lbLyricDistant: Color = .secondary.opacity(0.5)

    /// windowBase：内容区/歌词面板底（米灰；inset 卡片浮其上）（增）
    static let lbWindowBase: Color = .dyn(
        light: NSColor(red: 0xF2/255, green: 0xF1/255, blue: 0xEE/255, alpha: 1),
        dark: NSColor(red: 0x16/255, green: 0x16/255, blue: 0x17/255, alpha: 1))

    /// lbListCard：inset 列表卡片底 白 / dark #1E1E20（增）
    static let lbListCard: Color = .dyn(
        light: .white,
        dark: NSColor(red: 0x1E/255, green: 0x1E/255, blue: 0x20/255, alpha: 1))

    /// coverFallbackA：封面降级块底色 A（增，#E8E4DE / #2C2C2E）
    static let lbCoverFallbackA: Color = .dyn(
        light: NSColor(red: 0xE8/255, green: 0xE4/255, blue: 0xDE/255, alpha: 1),
        dark: NSColor(red: 0x2C/255, green: 0x2C/255, blue: 0x2E/255, alpha: 1))

    /// coverFallbackB：封面降级块底色 B（增，#DDE1E8 / #26282B）
    static let lbCoverFallbackB: Color = .dyn(
        light: NSColor(red: 0xDD/255, green: 0xE1/255, blue: 0xE8/255, alpha: 1),
        dark: NSColor(red: 0x26/255, green: 0x28/255, blue: 0x2B/255, alpha: 1))

    /// 封面块内描边：white 12% / dark 20%（增，artHairline）
    static let lbArtHairline: Color = .dyn(
        light: NSColor.white.withAlphaComponent(0.12),
        dark: NSColor.white.withAlphaComponent(0.20))
}

// MARK: - D1.3 专辑色机制（accent 跟随内容；数据缺省 nil → 沉浸页回落 windowBase）

struct AlbumColor {
    let hue: Double
    let saturation: Double
    let brightness: Double
}

// MARK: - D1.4 圆角

enum LBRadius {
    static let pill: CGFloat = 999     // 搜索胶囊/筛选胶囊/曲目块/toast
    static let art: CGFloat = 8        // 40pt 行封面 / 44pt 播放条封面
    static let control: CGFloat = 8    // 小按钮、歌词行 hover（6→8）
    static let card: CGFloat = 12      // 错误卡、inset 列表卡片、skeleton 条（8→12）
    static let overlay: CGFloat = 14   // toast（12→14）
    static let progress: CGFloat = 2   // 下载进度条（高 4；Capsule 化）
}

// MARK: - D1.5 阴影（低透明大半径弥散）

enum LBShadow {
    struct ViewModifier1: ViewModifier {
        func body(content: Content) -> some View {
            content.shadow(color: .black.opacity(0.05), radius: 6, x: 0, y: 1)
        }
    }
    struct ViewModifier2: ViewModifier {
        @Environment(\.colorScheme) private var scheme
        func body(content: Content) -> some View {
            content.shadow(color: .black.opacity(scheme == .dark ? 0.25 : 0.14),
                           radius: 16, x: 0, y: 8)
        }
    }
    struct ArtShadow: ViewModifier {
        @Environment(\.colorScheme) private var scheme
        func body(content: Content) -> some View {
            content.shadow(color: .black.opacity(scheme == .dark ? 0.40 : 0.28),
                           radius: 20, x: 0, y: 12)
        }
    }
}

extension View {
    func lbShadow1() -> some View { modifier(LBShadow.ViewModifier1()) }
    func lbShadow2() -> some View { modifier(LBShadow.ViewModifier2()) }
    func lbArtShadow() -> some View { modifier(LBShadow.ArtShadow()) }
}

// MARK: - D1.6 尺寸

enum LBSize {
    // 面板头
    static let panelHeader: CGFloat = 68      // 库/队列「大标题+规模行」区高
    static let toolbarPanel: CGFloat = 48     // 面板头部统一 48（搜索结果行头）
    static let toolbarInnerPad: CGFloat = 12
    /// principal 居中补偿垫片夹取余量：标题栏可用区实测留 ~100pt 余量，取 120 防溢出
    static let toolbarOverflowPad: CGFloat = 120
    /// principal 项撑高：项高 28 时标题栏带被压缩到 35（带=项高+7 实测）；
    /// 撑 45（45+7=52）胶囊组回标准标题栏位 12..40
    static let principalItemHeight: CGFloat = 60
    /// 窄窗胶囊收窄预留：pill+spacing ≈86 + 溢出余量 120——
    /// 可用区减歌词列减此值不够 300 时收窄胶囊（min 180），给补偿垫片让宽
    static let toolbarNarrowReserve: CGFloat = 206
    // 胶囊与输入（D5.4）
    static let searchField: CGFloat = 28      // 搜索胶囊高
    static let spectrumMinWidth: CGFloat = 180
    // LR1：库面板头部筛选框 180→150——给标题+规模行让宽（唯一使用点=LibraryPanel 头）
    static let filterFieldWidth: CGFloat = 150
    static let smallButton: CGFloat = 24
    static let rowAction: CGFloat = 28        // 行操作方钮 28×28
    static let playMain: CGFloat = 36         // 主播放钮（裸 glyph 36）
    static let volumeHotspot: CGFloat = 22
    static let volumeSlider: CGFloat = 80
    // 封面（D5.1）
    static let coverRow: CGFloat = 40
    static let coverPlayer: CGFloat = 44
    static let coverImmersive: CGFloat = 220
    static let coverNoLyrics: CGFloat = 120   // 无词态自证卡封面
    static let playingBadge: CGFloat = 14     // 当前播放行封面左上指示块
    static let downloadedBadge: CGFloat = 16  // 已下载绿勾角标
    // 列表行
    static let rowHeight: CGFloat = 56        // 52/44 并一档
    static let rowFailed: CGFloat = 60        // 队列失败行（含 error 副行）
    static let rowQueueActive: CGFloat = 68   // 56 + 进度区 12
    // 胶囊与徽标
    static let chipHeight: CGFloat = 20
    static let badgeHeight: CGFloat = 16
    static let badgeMinWidth: CGFloat = 16
    // 播放条
    static let playerBarHeight: CGFloat = 64
    static let playerInfoWidth: CGFloat = 260
    static let progressHeight: CGFloat = 4
    static let durationColumn: CGFloat = 48
    // 歌词
    static let lyricColumnMax: CGFloat = 480
    static let lyricRowPaddingY: CGFloat = 8
    static let lyricBottomPad: CGFloat = 120
    static let lyricContentPad: CGFloat = 36   // R5：歌词流底部 contentPadding（一行高）
    static let lyricSidePad: CGFloat = 24
    // 空态（D5.7）
    static let emptyGlyphGuide: CGFloat = 64
    static let emptyGlyphFeedback: CGFloat = 56
    // 窗口与列
    static let windowMinHeight: CGFloat = 620
    static let detailMin: CGFloat = 300
    static let detailIdeal: CGFloat = 380
    // 内容列统一 min：音乐库头部控件簇（筛选+排序+目录菜单+刷新）是三页最宽的，
    // 不钉住的话切页时内容列宽随页跳变、连带侧栏被挤，toolbar 溢出判定跟着抖
    static let contentColumnMin: CGFloat = 482
    static let sidebarMin: CGFloat = 208      // D13
    static let sidebarIdeal: CGFloat = 240
    static let sidebarRow: CGFloat = 32
    // toast
    static let toastMaxWidth: CGFloat = 360
}

// MARK: - 队列 state 中文映射（沿用 §7.7 表）

struct TaskStateChip {
    let text: String
    let color: Color
}

extension String {
    var lbTaskState: TaskStateChip {
        switch self {
        case "queued": return TaskStateChip(text: "排队中", color: .secondary)
        case "resolving": return TaskStateChip(text: "解析中", color: .accentColor)
        case "downloading": return TaskStateChip(text: "下载中", color: .accentColor)
        case "cancelling": return TaskStateChip(text: "取消中", color: .orange)
        case "done": return TaskStateChip(text: "已完成", color: .green)
        case "failed": return TaskStateChip(text: "已失败", color: .red)
        default: return TaskStateChip(text: "已取消", color: .secondary)
        }
    }
}

// MARK: - 通用组件

/// 状态胶囊（D5.10）：Capsule 全圆角，高 20，横内 8，11 medium
struct LBChip: View {
    let text: String
    var fill: Color
    var tint: Color

    var body: some View {
        Text(text)
            .font(.lbCaption2)
            .foregroundStyle(tint)
            .padding(.horizontal, LBSpacing.md)
            .frame(height: LBSize.chipHeight)
            .background(Capsule().fill(fill))
    }
}

/// 队列 state 胶囊：tinted 底 = 状态色 15%，neutral.chip 用于灰态
struct LBStateChip: View {
    let state: String

    private var chip: TaskStateChip { state.lbTaskState }

    var body: some View {
        switch state {
        case "queued", "cancelled":
            LBChip(text: chip.text, fill: .lbNeutralChip, tint: chip.color)
        default:
            LBChip(text: chip.text, fill: chip.color.opacity(0.15), tint: chip.color)
        }
    }
}

/// 侧栏队列行活跃任务计数徽标（高 16 蓝底白字）
struct LBBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white)
            .frame(minWidth: LBSize.badgeHeight)
            .frame(height: LBSize.badgeHeight)
            .background(Capsule().fill(Color.accentColor))
    }
}

/// skeleton 条（灰条闪烁，圆角 card）
struct LBSkeletonBar: View {
    var width: CGFloat
    var height: CGFloat = 13

    var body: some View {
        RoundedRectangle(cornerRadius: LBRadius.control)
            .fill(Color.lbNeutralChip)
            .frame(width: width, height: height)
    }
}

// MARK: - 时长/字节格式化

enum LBFormat {
    static func clock(_ t: Double) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let total = Int(t.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func bytes(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }

    /// 库规模行「约 1 小时 / 约 42 分钟」（无时长数据 nil → 只报首数）
    static func approximateDuration(totalSec: Double) -> String? {
        guard totalSec > 0 else { return nil }
        if totalSec >= 3600 { return "约 \(Int((totalSec / 3600).rounded())) 小时" }
        return "约 \(Int((totalSec / 60).rounded())) 分钟"
    }
}