import SwiftUI

// ============================================================
// Toast（§4.2.2）：右下角堆叠，宽 ≤360，圆角 12，内边距 12×14；
// 图标 + 标题 13 semibold + 正文 13 secondary（lineLimit 2）+ 关闭 x；
// 4s 自动消失（模型层计时）、hover 暂停、同屏 3 条上限、垂直间距 8。
// ============================================================

struct ToastStack: View {
    @EnvironmentObject var store: Store
    /// hover 暂停：置位期间 4s 计时不触发（模型层 4s 后移除——见下方说明）
    @State private var hoverPaused: [UUID: Bool] = [:]

    var body: some View {
        VStack(spacing: LBSpacing.md) {
            ForEach(store.toasts) { toast in
                ToastCard(toast: toast, paused: hoverPaused[toast.id] == true)
                    .onHover { inside in
                        hoverPaused[toast.id] = inside
                        if inside { store.toastHoverBegin(toast) }
                        else { store.toastHoverEnd(toast) }
                    }
            }
        }
        .frame(maxWidth: LBSize.toastMaxWidth, alignment: .trailing)
        .padding(.trailing, LBSpacing.xl)
        .padding(.bottom, LBSpacing.xl)
    }
}

struct ToastCard: View {
    @EnvironmentObject var store: Store
    let toast: Toast
    let paused: Bool

    var body: some View {
        HStack(spacing: LBSpacing.md) {
            // D5.8：语义分色——信息类灰勾 / 错误类橙三角
            Image(systemName: toast.style == .error ? "exclamationmark.triangle.fill"
                                                    : "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(toast.style == .error ? .orange : .secondary)
            VStack(alignment: .leading, spacing: LBSpacing.xxs) {
                Text(toast.title)
                    .font(.lbCallout.weight(.semibold))
                if let body = toast.body, !body.isEmpty {
                    Text(body)
                        .font(.lbCallout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Button {
                store.dismissToast(toast)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, LBSpacing.lg * 1.2)
        .padding(.horizontal, LBSpacing.lg + 2)
        .frame(maxWidth: LBSize.toastMaxWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LBRadius.overlay)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: LBRadius.overlay)
                .strokeBorder(Color.lbSeparator, lineWidth: 1)
        )
        .lbShadow2()
    }
}