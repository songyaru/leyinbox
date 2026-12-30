import SwiftUI

// ============================================================
// 播放条（D5.5/D5.6 重排）：64pt、.bar 底、上沿 hairline 贴底（D14-A）。
// 曲目块 260（44 封面 + 双行，点击→歌词滚到当前行）｜
// 控制簇：裸 glyph 36 播放/暂停（无 prev/next，D2 保留）｜
// 进度：时间 12 + regular Slider + 时长｜音量右置内联。
// 拖拽：onEditingChanged begin 冻结观察器回写，end 才 seek（行为保留）。
// ============================================================

struct PlayerBar: View {
    @EnvironmentObject var store: Store
    /// 拖拽中的乐观位置（拖动中时间标签跟随）
    @State private var dragValue: Double? = nil

    private var displayTime: Double {
        min(dragValue ?? store.playbackTime, max(store.duration, 0.01))
    }

    var body: some View {
        HStack(spacing: LBSpacing.lg) {
            trackBlock

            // 中：进度行（时间 12 mono + Slider regular + 总时长）
            Text(LBFormat.clock(displayTime))
                .font(.lbDigits12)
                .foregroundStyle(.secondary)

            Slider(
                value: Binding(
                    get: { dragValue ?? min(store.playbackTime, max(store.duration, 0.01)) },
                    set: { dragValue = $0 }
                ),
                in: 0...max(store.duration, 0.01),
                onEditingChanged: { editing in
                    if editing {
                        store.isSeeking = true   // 冻结观察器回写
                    } else {
                        store.isSeeking = false
                        if let v = dragValue { store.seek(to: v) }
                        dragValue = nil
                    }
                }
            )
            .disabled(store.duration <= 0)

            Text(LBFormat.clock(store.duration))
                .font(.lbDigits12)
                .foregroundStyle(.secondary)

            // 控制簇：裸 glyph（无 circle 底、无 prev/next）；无曲目 disabled 40%
            // FIX-1（BUG-03）：缓冲/停滞中播按钮位出小转圈（Apple Music 基准）
            Button {
                store.togglePlay()
            } label: {
                ZStack {
                    if store.isBuffering {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .regular))
                    }
                }
                .frame(width: LBSize.playMain, height: LBSize.playMain)
            }
            .buttonStyle(.plain)
            .foregroundStyle(store.current == nil ? Color.primary.opacity(0.4) : Color.primary)
            .disabled(store.current == nil)

            // 右：静音 + 音量（C3 音效入口挪 ⌘, 设置）
            HStack(spacing: LBSpacing.sm) {
                Button {
                    store.toggleMute()
                } label: {
                    Image(systemName: store.isMuted ? "speaker.slash" : "speaker.wave.2.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: LBSize.volumeHotspot, height: LBSize.volumeHotspot)
                }
                .buttonStyle(.plain)

                // R2：音量段中性化（红线 3 收尾——accent 白名单外那抹蓝；进度滑条不动）
                Slider(value: $store.volume, in: 0...1)
                    .tint(.secondary)
                    .frame(width: LBSize.volumeSlider)
            }
        }
        .padding(.horizontal, LBSize.toolbarInnerPad + LBSpacing.xxs)
        .frame(height: LBSize.playerBarHeight)
        .background(.bar)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.lbSeparator)
                .frame(height: 1)
        }
    }

    // MARK: D5.5 曲目块（260：44 封面 + 双行；点击 = 歌词滚到当前行）

    @State private var trackHovering = false

    private var trackBlock: some View {
        Group {
            if let cur = store.current {
                let seed = "\(cur.title)|\(cur.artist)"
                HStack(spacing: LBSpacing.md) {
                    LBArtwork(seed: seed, title: cur.title,
                              coverURL: lbCoverURL(cur.cover, base: store.apiBase),
                              size: LBSize.coverPlayer, variant: .player)
                    VStack(alignment: .leading, spacing: LBSpacing.xxs) {
                        Text(cur.title)
                            .font(.lbRowTitle)
                            .lineLimit(1)
                        Text(cur.artist)
                            .font(.lbCallout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                HStack(spacing: LBSpacing.md) {
                    LBArtwork(seed: "none", title: "",
                              size: LBSize.coverPlayer, variant: .player)
                    Text("未播放")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(width: LBSize.playerInfoWidth)
        .padding(.horizontal, LBSpacing.sm)
        .padding(.vertical, LBSpacing.xs)
        .background(
            RoundedRectangle(cornerRadius: LBRadius.control)
                .fill(trackHovering ? Color.lbHoverFill : .clear)
        )
        .contentShape(Rectangle())
        .onHover { trackHovering = $0 }
        .onTapGesture {
            NotificationCenter.default.post(name: .lbLyricScrollRequest, object: nil)
        }
    }
}