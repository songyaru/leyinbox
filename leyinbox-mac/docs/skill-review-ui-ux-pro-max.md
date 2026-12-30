# 乐音盒界面设计评审（ui-ux-pro-max skill 实测）

> 测试目的：验证新装的 ui-ux-pro-max skill（~/.qoder/skills/ui-ux-pro-max）对乐音盒现有界面的设计判断力。
> 素材：docs/screenshots/ 四态图（01 搜索空态 / 02 下载队列空态 / 03 音乐库列表 / 04 播放中）+ DesignTokens.swift（第十战 D1 令牌表）。
> 检索出处：`--domain product`（music streaming）、`--domain style`（apple-native-experience 命中第一位）、`--domain ux`、`--stack swiftui`（首轮 0 命中，换 "list navigation" 重试命中）。

## 设计库匹配结论

- **产品型**：Music Streaming → 库推荐 Dark OLED + Vibrant、专辑封面取色做身份。乐音盒是本地曲库工具，不整盘搬深色 vibrancy，但**「封面即身份」**这条适用（见 F2）。
- **风格型**：apple-native-experience 命中第一，与第十战「苹果风格重做」方向互证——skill 独立走到同一结论，说明方向没跑偏。
- **栈匹配**：SwiftUI，`List`/`navigationDestination` 等栈规则在库内（severity 低-中，乐音盒已合规）。

## 发现（按 skill 优先级 1→10 排）

### P1-P2 可访问性与交互反馈

- **F1 图标按钮无标签**：搜索过滤条右侧的蓝色实心「…」按钮只有图标。skill 规则：icon-only 控件必须有 label（无障碍标签 + tooltip）。且它是整条工具栏视觉最重的元素（实心蓝），抢了真控件（「全部」popup）的注意力。
- **F2 专辑封面缺位**：四态图里没有任何封面。产品库对 music 类的核心建议就是封面驱动身份。建议：列表行 40px 缩略图、播放条 32-40px、歌词 pane 头部可放大；无封面时退化为渐变占位（取曲名/音源色）。
- **F3 播放条_transport 不全**：只有播放/暂停圆钮，没有上一首/下一首。后端与固件桥接都已有 prev/next 能力，播放条应补 SF Symbols 的 backward/end 按钮，否则「播放条」只是暂停键。

### P4 风格选择

- **F4 侧边栏选中态过重**：实心蓝圆角胶囊 + 白字，比 macOS 侧边栏惯例（accent 浅底胶囊或灰底）重一档。令牌表里现成的 `lbSelectedFill`（accent 12%/18%）就是为这种场景造的——侧边栏选中应复用它，实心蓝留给「当前主操作」。
- **F5 过滤条三种控件风格打架**：「歌:」标签胶囊（灰、像禁用）+「全部」popup + 蓝色实心「…」并排，三种高度/风格。统一为一组 toolbar 控件：同高度、同圆角，「歌:」做成 popup 的前置 label 而非独立胶囊。

### P5 布局

- **F6 列表列太窄，标题折行**：340px 列里「稻香 (3D 环绕版) - 周杰伦」折两行，行高不齐。音乐列表的标准信息架构：第一行曲名（medium，单行截断）、第二行歌手/音源（secondary caption）、右侧 size 用 digits 令牌。折行交给截断而不是换行。

### P6 字体与色彩（合规项）

- 令牌纪律好：语义色彩、monospacedDigit、hairline 分隔、hover/selected fill 全在 DesignTokens.swift——命中 skill「semantic color tokens / no raw hex」检查项。
- 空态三处（搜索/队列/歌词）都有图标+提示文案，合规。
- 双值 light/dark 令牌齐备。

### 其他小项

- **F7 窗口标题恒为「乐音盒」**：切面板时 toolbar 标题不跟随（搜索/音乐库/下载队列），弱上下文感。
- **F8 播放按钮尺寸**：库行内「播放」outline chip 约 28px 高，桌面端可点但偏小；hover 时填充 accent 会更明确（`lbSelectedFill` 同族）。

## 结论

skill 的增量价值集中在三块：**封面身份**（F2）、**播放条 transport**（F3）、**选中态/工具栏的控件权重统一**（F1/F4/F5）；令牌系统、空态、数字字体这些它判「合规」，与第十战交付一致。swiftui 栈规则偏实现细节（severity 低），对设计评审帮助有限——这个 skill 的强项在 style/product/ux 三个域，栈库是副产品。

检索质量备注：style/product/ux 域命中准；swiftui 栈库对「sidebar list selection toolbar」0 命中、换词后 3 命中，按 skill 自己的契约重试了一次才落地。