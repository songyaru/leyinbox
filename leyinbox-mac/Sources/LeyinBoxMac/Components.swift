import SwiftUI
import AppKit

// ============================================================
// 基础组件（visual-directives §2 D5.1-D5.9 + §7 S1）：
// LBArtwork / LBEmptyState v2 / LBIconButton / LBMoreMenu / LBMenuPill /
// LBSpectrumField / LBErrorCard / LBPlayingIndicator / LBArtworkBadge /
// LBRow 容器件 / AlbumAmbient / 封面 URL 解析 / 稳定 hash。
// ============================================================

// MARK: - 间距阶梯（8pt 网格，沿用）

enum LBSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 20
    static let xxxl: CGFloat = 24
    static let hero: CGFloat = 32
}

// MARK: - 稳定 hash（封面降级块二选一定色）

enum LBHash {
    /// FNV-1a；同一 seed 恒定 → 同歌同色
    static func bucket(_ s: String) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int(h % 2)
    }

    /// 歌名首字：中文取第一字，拉丁取首字母大写；取不到 nil（→ note 字形兜底）
    static func glyph(_ title: String) -> Character? {
        for ch in title {
            if !ch.isWhitespace { return Character(ch.uppercased()) }
        }
        return nil
    }
}

/// 封面 URL 解析：绝对 http(s) 直用；"/cover/…" 相对路径拼 apiBase
func lbCoverURL(_ cover: String?, base: URL) -> URL? {
    guard let cover, !cover.isEmpty else { return nil }
    if cover.hasPrefix("http://"), let u = URL(string: cover) { return u }
    if cover.hasPrefix("https://"), let u = URL(string: cover) { return u }
    if cover.hasPrefix("/") { return URL(string: base.absoluteString + cover) }
    return nil
}

// MARK: - F1/F2 行文字渐进隐藏（量宽 → 按序藏段）

/// 单行文本测宽（与行副行同族 system 字体，点值精确）
enum LBMeasure {
    static func width(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular) -> CGFloat {
        guard !s.isEmpty else { return 0 }
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        return ceil((s as NSString).size(withAttributes: attrs).width)
    }
}

/// 副行渐进隐藏：segments 按渲染序，dropOrder = 先藏的段索引（P2-3「超宽先截格式段」/
/// P3-2「超宽截断字节段」）。余下段「 · 」拼一行；最后剩下的段仍允许 Text
/// lineLimit(1) 尾截兜底（段自身超宽时）。禁止中段省略号 = 不允许段内被压缩。
enum LBSubline {
    static let sep = " · "

    static func line(_ segments: [String], kept: Set<Int>) -> String {
        segments.enumerated()
            .filter { kept.contains($0.offset) }
            .map(\.element)
            .joined(separator: sep)
    }

    static func width(of segments: [String], kept: Set<Int>) -> CGFloat {
        let parts = segments.enumerated()
            .filter { kept.contains($0.offset) }
            .map(\.element)
        guard !parts.isEmpty else { return 0 }
        let total = parts.reduce(CGFloat(0)) { $0 + LBMeasure.width($1, size: 13) }
        return total + LBMeasure.width(sep, size: 13) * CGFloat(parts.count - 1)
    }

    /// 全量起，按 dropOrder 逐段藏到达 avail 为止（dropOrder 空 = 只能整段取舍）
    static func pick(segments: [String], dropOrder: [Int], avail: CGFloat) -> Set<Int> {
        var kept = Set(segments.indices)
        if width(of: segments, kept: kept) <= avail { return kept }
        for idx in dropOrder where kept.contains(idx) {
            kept.remove(idx)
            if width(of: segments, kept: kept) <= avail { break }
        }
        return kept
    }
}

// MARK: - D5.1 封面块 LBArtwork

struct LBArtwork: View {
    enum Variant {
        case row          // 40×40 圆角 8
        case player       // 44×44 圆角 8
        case immersive    // 220×220 圆角 12 + artShadow + scrim
        case bare         // 无词态 120 圆角 12，无阴影
    }

    let seed: String              // 稳定 hash 种子（ref / fileName / title|artist）
    let title: String             // 降级字母块字形来源
    var coverURL: URL? = nil
    let size: CGFloat
    let variant: Variant
    /// 当前播放行：封面左上角播放指示块
    var isCurrent: Bool = false
    /// 已下载：封面右下角绿勾角标
    var isDownloaded: Bool = false

    private var corner: CGFloat { variant == .row || variant == .player ? LBRadius.art : LBRadius.card }

    private var glyphSize: CGFloat {
        switch variant {
        case .row: return 15
        case .player: return 17
        case .immersive: return 72
        case .bare: return 40
        }
    }

    /// R4（复核 04-R1）：统一 A 档暖米——B 档浅蓝灰叠白字对比不足（04/05 同族收尾）。
    /// A/B 双档令牌保留（lbCoverFallbackB 未删，翻案只改这一处）。
    private var fallbackColor: Color {
        .lbCoverFallbackA
    }

    private var glyphColor: Color {
        .white.opacity(0.90)
    }

    var body: some View {
        ZStack {
            fallback
            if let url = coverURL {
                AsyncImage(url: url) { phase in
                    if case let .success(image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Color.clear
                    }
                }
                .frame(width: size, height: size)
                .allowsHitTesting(false)
            }
            if variant == .immersive {
                // 歌词沉浸页衬底：黑 18% 上下渐变
                LinearGradient(colors: [.black.opacity(0.18), .clear],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .overlay(
            RoundedRectangle(cornerRadius: corner)
                .strokeBorder(Color.lbArtHairline, lineWidth: 1)
        )
        .overlay(alignment: .topLeading) {
            if isCurrent { LBPlayingIndicator().padding(2) }
        }
        .overlay(alignment: .bottomTrailing) {
            if isDownloaded { LBArtworkDownloadBadge().padding(2) }
        }
        .modifier(LBArtShadowIfImmersive(variant: variant))
    }

    /// 降级形态：字母块（首选）→ note 字形块（字母取不到兜底）
    @ViewBuilder
    private var fallback: some View {
        ZStack {
            fallbackColor
            if let ch = LBHash.glyph(title) {
                Text(String(ch))
                    .font(.system(size: glyphSize, weight: .medium))
                    .foregroundStyle(glyphColor)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(glyphColor)
            }
        }
    }
}

private struct LBArtShadowIfImmersive: ViewModifier {
    let variant: LBArtwork.Variant
    func body(content: Content) -> some View {
        if variant == .immersive { content.modifier(LBShadow.ArtShadow()) } else { content }
    }
}

/// 当前播放行封面左上角 14×14 播放指示块（accent 底白字三条横杠）
struct LBPlayingIndicator: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.accentColor)
            VStack(spacing: 1.5) {
                ForEach(0..<3) { _ in
                    Capsule()
                        .fill(.white)
                        .frame(width: 7, height: 1.5)
                }
            }
        }
        .frame(width: LBSize.playingBadge, height: LBSize.playingBadge)
        .overlay(
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(Color.lbArtHairline, lineWidth: 1)
        )
    }
}

/// 已下载绿勾角标：16pt green 底白勾，1.5px 卡片底色描边
struct LBArtworkDownloadBadge: View {
    var body: some View {
        ZStack {
            Circle().fill(Color.green)
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: LBSize.downloadedBadge, height: LBSize.downloadedBadge)
        .overlay(
            Circle().strokeBorder(Color.lbListCard, lineWidth: 1.5)
        )
    }
}

// MARK: - D5.7 空态 v2（引导型 / 反馈型 / 辅助型）

struct LBEmptyState: View {
    enum Kind {
        case guide        // glyph 64 + 标题 + 说明 + 可选 CTA
        case feedback     // glyph 56 + 标题 + 说明，无按钮
        case auxiliary    // 单行 15 secondary 居中
    }

    let kind: Kind
    var icon: String = ""
    let title: String
    var subtitle: String? = nil
    var cta: String? = nil
    var ctaAction: (() -> Void)? = nil

    var body: some View {
        Group {
            if kind == .auxiliary {
                Text(title)
                    .font(.lbBody)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: LBSpacing.sm) {
                    VStack(spacing: LBSpacing.sm) {
                        Image(systemName: icon)
                            .font(.system(size: kind == .guide ? LBSize.emptyGlyphGuide : LBSize.emptyGlyphFeedback,
                                          weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text(title)
                            .font(.lbEmptyTitle)
                        if let subtitle {
                            Text(subtitle)
                                .font(.lbBody)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 320)
                        }
                    }
                    if let cta, let action = ctaAction {
                        Button(action: action) {
                            Text(cta)
                                .font(.system(size: 13, weight: .medium))
                                .padding(.horizontal, LBSpacing.lg + 2)
                                .frame(height: LBSize.searchField)
                                .background(
                                    Capsule().fill(.quaternary)
                                        .overlay(Capsule().strokeBorder(Color.lbSeparator, lineWidth: 1))
                                )
                        }
                        .buttonStyle(.plain)
                        .padding(.top, LBSpacing.xl - LBSpacing.sm)   // 说明-CTA 间距 16
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - D5.3 行操作按钮（28×28 圆角 8 quaternary → hover tertiary，图标 12）

struct LBIconButton: View {
    let system: String
    let action: () -> Void
    var size: CGFloat = LBSize.rowAction
    var iconSize: CGFloat = 12
    var tint: Color = .primary
    var disabled: Bool = false

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: LBRadius.control)
                        .fill(hovering && !disabled ? AnyShapeStyle(Color.lbHoverFill) : AnyShapeStyle(.quaternary))
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .onHover { hovering = $0 }
    }
}

/// 行「更多」入口：ellipsis.circle 16 tertiary，24 宽，内容 = 行 context menu 同款
struct LBMoreMenu<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        Menu { content } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 16))
                .foregroundStyle(hovering ? .secondary : .tertiary)
                .frame(width: 24, height: LBSize.rowAction)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
    }
}

// MARK: - D5.4 文字胶囊菜单钮（音源/排序/筛选「全部 ▾」13 medium 28 高 pill quaternary）

struct LBMenuPill: View {
    let title: String
    let options: [String]
    @Binding var selection: String
    var onChange: ((String) -> Void)? = nil

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { opt in
                Button(opt) {
                    selection = opt
                    onChange?(opt)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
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
        .menuStyle(.borderlessButton)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - D5.4 音源选择器（工具栏 principal 专用）
// 必须用原生 Picker.menu：自拼 SwiftUI Menu 在 NSToolbar principal 位
// 有系统级怪病——菜单项 action 不派发（AXPick 也不派发），标签快照不刷新。
// 12-30 实测：库/队列面板头的自拼 Menu 正常，唯独工具栏 principal 位坏。

struct LBSourcePicker: View {
    /// (key, label) 对；selection 存 key，菜单显示 label
    let options: [(String, String)]
    @Binding var selection: String

    var body: some View {
        Picker("音源", selection: $selection) {
            ForEach(options, id: \.0) { key, label in
                Text(label).tag(key)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }
}

/// 纯文字胶囊钮（「清空列表」13 secondary 28 高 pill quaternary）
struct LBTextPill: View {
    let title: String
    var tint: Color = .secondary
    var height: CGFloat = LBSize.searchField
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint)
                .padding(.horizontal, LBSpacing.md + 2)
                .frame(height: height)
                .background(
                    Capsule().fill(hovering ? AnyShapeStyle(Color.lbHoverFill) : AnyShapeStyle(.quaternary))
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - D5.4 搜索/筛选胶囊（28 高 pill quaternary，无描边）

struct LBSpectrumField: View {
    let placeholder: String
    @Binding var text: String
    var focus: FocusState<Bool>.Binding? = nil
    var width: CGFloat? = nil
    var minWidth: CGFloat = LBSize.spectrumMinWidth
    /// 右侧尾件：清空钮 / 搜索中 spinner 由调用方经 onClear 与 searching 标志驱动
    var searching: Bool = false
    var onClear: (() -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var onExit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: LBSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.lbCallout)
                .onSubmit { onSubmit?() }
                .onExitCommand {
                    if let onExit { onExit() }
                }
            if searching {
                ProgressView()
                    .controlSize(.mini)
            } else if !text.isEmpty, let onClear {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, LBSpacing.md)
        .frame(height: LBSize.searchField)
        // 显式 width 优先于默认 minWidth——filterFieldWidth 150 < 180 时
        // 双 frame 叠加使内容撑到 180、胶囊只画 150，图标半边溢出胶囊左缘
        .frame(minWidth: width != nil ? 0 : minWidth)
        .frame(width: width)
        .background(Capsule().fill(.quaternary))
        .modifier(LBFocusModifier(binding: focus))
    }
}

private struct LBFocusModifier: ViewModifier {
    let binding: FocusState<Bool>.Binding?
    func body(content: Content) -> some View {
        if let binding { content.focused(binding) } else { content }
    }
}

// MARK: - D5.9 错误卡（flex 高约 52 圆角 12 warning 底 + 重试）

struct LBErrorCard: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: LBSpacing.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.orange)
            Text(message)
                .font(.lbCallout)
                .foregroundStyle(.orange)
                .lineLimit(2)
            Spacer(minLength: LBSpacing.md)
            Button("重试", action: onRetry)
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.accentColor)
        }
        .padding(.vertical, LBSpacing.md + 2)
        .padding(.horizontal, LBSpacing.lg)
        .frame(minHeight: 52)
        .background(
            RoundedRectangle(cornerRadius: LBRadius.card)
                .fill(Color.lbWarningTint)
        )
    }
}

// MARK: - D1.3 专辑色氛围层（沉浸页/无词态背景；nil → 纯 windowBase）

struct AlbumAmbient: View {
    let color: AlbumColor?

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let color {
            let base = Color(hue: color.hue, saturation: color.saturation, brightness: color.brightness)
            let topOpacity = scheme == .dark ? 0.30 : 0.22
            LinearGradient(
                stops: [
                    .init(color: base.opacity(topOpacity), location: 0),
                    .init(color: base.opacity(0.10), location: 0.5),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - D5.2 行容器件（统一 56pt 行骨架的公共修饰）

/// 行在卡片里的边位：首行/末行的 hover 底跟卡片取同半径圆角，中间行直角；单行卡四角全圆
enum LBRowEdge {
    case first, middle, last, solo

    /// 按行号+总数算边位（列表会因筛选/增删变 1 条，故含 solo）
    static func edgeFor(idx: Int, count: Int) -> LBRowEdge {
        if count == 1 { return .solo }
        if idx == 0 { return .first }
        if idx == count - 1 { return .last }
        return .middle
    }

    func fillShape(radius: CGFloat = LBRadius.card) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: self == .first || self == .solo ? radius : 0,
            bottomLeadingRadius: self == .last || self == .solo ? radius : 0,
            bottomTrailingRadius: self == .last || self == .solo ? radius : 0,
            topTrailingRadius: self == .first || self == .solo ? radius : 0)
    }
}

struct LBRowHover: ViewModifier {
    @Binding var hovering: Bool
    var fill: Color?
    var edge: LBRowEdge = .middle
    var radius: CGFloat = LBRadius.card

    func body(content: Content) -> some View {
        content
            .background(
                edge.fillShape(radius: radius)
                    .fill(fill ?? (hovering ? Color.lbHoverFill : .clear))
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

extension View {
    func lbRowHover(_ hovering: Binding<Bool>, fill: Color? = nil,
                    edge: LBRowEdge = .middle, radius: CGFloat = LBRadius.card) -> some View {
        modifier(LBRowHover(hovering: hovering, fill: fill, edge: edge, radius: radius))
    }
}

// MARK: - P2 搜索加载 skeleton 行（32 高：封面方块 + 双条灰闪）

struct LBSkeletonRow: View {
    var body: some View {
        HStack(spacing: LBSpacing.md) {
            RoundedRectangle(cornerRadius: LBRadius.control)
                .fill(Color.lbNeutralChip)
                .frame(width: LBSize.coverRow - 16, height: LBSize.coverRow - 16)
            VStack(alignment: .leading, spacing: LBSpacing.xs) {
                LBSkeletonBar(width: 160, height: 11)
                LBSkeletonBar(width: 100, height: 10)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 32)
        .redacted(reason: .placeholder)
    }
}