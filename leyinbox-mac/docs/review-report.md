# 乐音盒界面重实现——审查报告（规格与验收标准复核）

> 审查人：审查员（spark）。基准：`docs/design-spec.md`（549 行）+ `docs/implementation-plan.md`（311 行）+ `docs/S11-progress.md` 台账 + `docs/handoff-report.md`；research-apple-music.md 只扫 §10 结论表。
> 手段：全量读 13 文件源码（2144 行）对规格静态复核；构建卫生实跑；后端 curl 三探；AX 探针活体复核约 12 轮（axdump/focus/axtype/axact/btns/ghover/gclick/gdbl/rclick/axmenu），证据=a11y 树+构建输出+curl（视觉盲协议，不读 PNG）。
> 审查期后端实况：api/health ok（uptime 253s，21:38 前后又重启过一次，tasks_done=67）；library 目录 82 文件（27 flac）；tasks.json 81 条（done 67/failed 6/cancelled 4）。

---

## 一、结论

**通过（含 5 条 F 级小修回工程师，不重跑全量验收）。**

S1-S11 落地质量整体成立：十项金路径证据与源码逐项对得上、两处修复方向正确、令牌/文案/矩阵覆盖率高于预期、构建零警告、命名纪律干净。F 级五条全部是**局部小改**（三处一行级、一处约 15 行、一处一行加注释），不推翻任何已验行为，修后按各条自带复验点抽验即可，无需重跑金路径。

| 级 | 计数 |
|---|---|
| F 级（挡验收/行为回归/规格违反） | **5** |
| R 级（细节偏差酌情修） | **13** |

---

## 二、发现清单

### F 级

**F1 · 搜索/库行 hover 操作按钮不可达（hover 不粘滞 + opacity 0 仍吸命中），存疑#1 升级为真 bug**
- 位置：`SearchPanel.swift:227-254`（`.frame(width:120)` + `.opacity(hovering ? 1 : 0)` + `.animation`，行 `.onHover` 在 254）；同款 `LibraryPanel.swift:156-167`。
- 证据（本轮活体）：① 搜「稻香」→ ghover 800,300 → `btns` 列出 AXButton 播放@(832,309) 55x17、下载@(895,309) 46x17——**opacity 0 的子视图仍进 a11y 树且可被 AXPress**；② `axact 播放` 对行按钮三次（含 hover 后）全部卡死 AXUIElement RPC（rc=133 SIGKILL 超时），而同元素上的对照：播放条按钮 AXPress 活（第三棒实证）、队列行按钮活；③ 直接 `gclick 859,317`（**无 hover 预热**）→ 稻香 0:01 起播——说明 opacity=0 的按钮吸住了光标下的点击；④ 真人鼠标路径推演：onHover 挂在行上（254），行 hover → 按钮显现 → 移到按钮途中**经过行间隙**（操作区 HStack 与标题 VStack 之间无 hover 源、按钮子树无 onHover）→ hovering 落 false → opacity 0 + `allowsHitTesting` 默认跟随 opacity → 按钮不可点。
- 判定：第三棒存疑#1「CGEvent 探针伪影」不成立——探针反而暴露了两层问题（AXPress 卡死=命中层异常信号；gclick 无 hover 可中=opacity 0 仍吸命中）。真人路径两头堵：hover 时按钮会被移出路径闪灭、不 hover 时命中的是不可见按钮。**行功能有替代路径（双击/菜单/⏎）故不挡金路径，但「hover 显现播放/下载」是 §4.1/§4.3 核心交互，两面板同病。**
- 修法（一处改法两面板同修）：行 onHover 改为**行+操作区合并悬停区**——在操作区 HStack 上也挂 `.onHover { if $0 { hovering = true } }`（或整行外包一个合并 hover 检测的容器），并给操作区加 `.allowsHitTesting(hovering)` 杜绝不可见吸命中；0.15s fade 保留。修后复验：鼠标从标题移向按钮不闪灭、不 hover 点击落在行上（无反应或双击语义）、hover 后 AXPress 与 gclick 均触发。

**F2 · 搜索错误后空态分支被 `text` 非空前提挡死，§8「搜索没成功」空态不可达**
- 位置：`SearchPanel.swift:136`（`private var lastQuery: String { text }`）、`:141`（错误空分支条件 `!text.trimmingCharacters(...).isEmpty, store.searchError != nil`）。
- 依据：§4.1 空态三态（错误后空=「搜索没成功」+重试）、§8 文案表；S11 台账项9「搜索 空 ✓『搜索没成功…』」是**在错误条在场的组合态下拍到的**，纯「错误后空」分支要求 text 非空——但错误态下用户清空/改输入后 searchError 不清（只在 `search()` 开跑时清，Store.swift:278），组合态消失。
- 连带：**⌘R 重搜语义半坏**——`ContentView.swift:62` `store.search(store.lastQuery)` 能正确重提旧查询，但面板显示用 `text`：`lastQuery`（SearchPanel 私有，从未消费）成了死代码，错误 banner「重试」按钮（:92）同样用 `text`。后果：错误后用户清空输入框 → banner 仍在 + 空态回「搜一首歌」引导，点重试重搜的是**空串**（`search` 内 guard 静默返回，什么都不发生）。
- 修法：加一个 `@State private var submittedQuery = ""`，`onSubmit`/搜索按钮/重试三处提交时 `submittedQuery = text`；空态三分支、加载文案（:115「正在搜索：\(lastQuery)」）、重试动作全部改读 `submittedQuery`（⌘R 路径可改读 `store.lastQuery` 同步进 submittedQuery）。

**F3 · 队列「按添加顺序」实为文件名字典序**
- 位置：`Store.swift:199-201`（`case .byAdded: library.sort { $0.fileName < $1.fileName }`）；`refreshLibrary`（:161）取了 `.creationDateKey` 却从未使用。
- 依据：§4.3 排序菜单三档「按名称/按大小/按添加顺序」——byName 已用 title，byAdded 语义只能是创建时间；当前实现与 byName 仅大小写/扩展名处理不同，肉眼几乎不可辨（S6 验收「三种排序切换生效（肉眼可辨）」实质只有两档成立）。
- 修法：LibFile 增加 `created: Date?`（contentsOfDirectory 已请求 creationDateKey，扫描时填入），byAdded 按其排序（nil 沉底）。

**F4 · 搜索行「播放」按钮走的是已下载直连分支，未下载曲的按钮无队列提示/无 pendingPlay——与右键菜单同词不同义**
- 位置：`SearchPanel.swift:228`（行按钮 action=`store.downloadAndPlay(song)`）对 `Store.swift:333-358` 分支结构；菜单播放同函数。
- 依据链：S11 项2 实弹「行菜单播放**未下载** row04 七里香 → toast『已加入队列…』+ pendingPlay 自动播 ✓」——证明 `downloadAndPlay` 对未下载曲会入队。而菜单播放与行按钮调同一函数，则行按钮理应同样出 toast；**但 F1 复验中该函数被触发三次（无 hover gclick ×2 + hover 后 AXPress ×1），三次零 toast 零新任务**（curl api/tasks active=0 核对）。唯一分支解释：SongRow 的 `song.localPath` 非空（该行带「已下载」胶囊，API 以**客户端库目录** `~/leyinbox-api/library` 算出 localPath——文件在盘、胶囊在），`downloadAndPlay` 走 `fileExists` 直连分支（:335-339）——该分支 `playStream` 后**既无 toast 也不置 pendingPlay，且无任何反馈**；若 /music/ 流因目录不一致 404，按钮=无声失败（`playStream` 只换 item 不报错）。
- 影响定性：功能上「已下载行播放」语义本身没错（直接播是合理行为），问题在于 ① **同词「播放」两个入口可观测行为不一致**（菜单走 downloadAndPlay 全链、按钮走直连分支——严格说菜单也是同函数，差异来自 song 对象的 localPath 判定，但用户视角同一行两处点「播放」表现应一致，而目前**直连分支零反馈、失败零反馈**是实锤缺口）；② §4.1 操作区按钮语义 = 菜单「播放」项语义。
- 修法（最小）：`downloadAndPlay` 直连分支失败可观测——`playStream` 返回是否成功/播放条加错误 toast；并核 `song.localPath` 与库目录一致性（localPath 由后端拼，后端 library_dir=客户端 libraryDir 同源，理论一致——修时打一条 localPath 日志确认直连分支实际命中与否，若 localPath 为空串则本条降级为 R，改查 F1 的 hit-testing 根因）。
- 备注：若修 F1 后按钮触发、发现 toast 其实会出，则本条并入 F1 复验即结案——两条一起修一轮即可分辨。

**F5 · ⌘F 聚焦焦点落 AXOutline（侧栏）非 TextField——focusSearchToken 接线根因坐实**
- 位置：`GlobalShortcuts.swift:53-56`（handler 同步 `setSection?(.search)` 后立刻 `focusSearchToken += 1`）+ `SearchPanel.swift:73-77`（onAppear/onChange 消费 token 置 `fieldFocused`）。
- 证据：本轮活体复现（⌘2 切库 → ⌘F → `focus` 探针）：`focused: AXOutline val=''`，面板确实切到搜索。根因读码坐实：token 在**切面板的同一个事件循环 tick** 内递增，SearchPanel 尚未插入层级（onAppear 未跑、onAppear:73 会再消费一次当前 token），`focused` 置位时搜索框不在 responder 链上 → 焦点留在侧栏 Outline。第三棒归因「消费时序小瑕疵」正确，本轮定位到确切机制并稳定复现。
- 影响：存疑#3。功能可用（再按一次 ⌘F 时面板已在、token 变化被 onChange 吃到、聚焦成功——**未活体验证第二次按键**，修时一并验）。S9 验收「⌘F 任意面板→切搜索+光标聚焦」只完成一半。
- 修法（约 15 行）：⌘F 改为「先切面板、下一拍再发 token」——handler 内 `setSection?(.search)` 后 `Task { @MainActor in focusSearchToken += 1 }`（或 0.1s 延迟）；同时 SearchPanel `onAppear` 去掉对当前 token 的立即消费（避免重复消费），onChange 保留。修后复验：⌘2→⌘F 一次到位 `focus` 探针应报 AXTextField。

### R 级

**R1 · 歌词三档高亮无 0.25s 过渡动画**。`Lyrics.swift:129-134` 行字体/颜色是纯计算值，无显式 animation；当前行切换靠 SwiftUI 对 `.font`/`.foregroundStyle` 的隐式动画，无 `.animation(..., value:)` 锚定。§4.6/§5.6「当前行切换动画 0.25s」无保证。修向：LyricsList 行外裹 `.animation(.easeInOut(duration: 0.25), value: current)`。

**R2 · 队列 done 行菜单「播放中」项被 disabled**。`QueuePanel.swift:215-217`：`.disabled(isCurrent)` 挂错——行内按钮版没 disable（语义合理：重播），菜单版把「当前在播」做成不可点。§5.2 只要求 done 行有播放项。删 `.disabled` 或改文案对齐。

**R3 · 队列菜单「取消下载」在 cancelling 态 disabled**。`QueuePanel.swift:202`：行内取消按钮 cancelling 时是 disabled 按钮（§4.4 明文「cancelling 时按钮变 disabled『取消中…』」），菜单项跟着 disable 属过度对齐（菜单里灰掉无规格依据）。轻。

**R4 · 搜索行「已下载」胶囊条件与菜单条件不一致**。胶囊用 `!song.localPath.isEmpty`（SearchPanel:200），菜单「在音乐库中显示」同条件（:275）——一致 ✓；但 §5.2 写「已下载时」，若后端对已下载曲返回空 localPath 则胶囊与菜单同时消失（本轮 API 样本 localPath 均有值，未暴露）。记档，修 F4 时顺手核。

**R5 · `lbQualityLabel` 的 "sq_hires"/"master" → 「超损」**。`SearchPanel.swift:318`。疑似「超品/母带」笔误（"超损"非通行词）。规格未覆盖此映射，酌情。

**R6 · 库副行硬编码「FLAC」**。`LibraryPanel.swift:210` `parts.append("FLAC")`，而 audioExts 含 mp3/m4a/ogg 等（Store:120）。当前库 27 文件全 flac 未暴露；换源下载 mp3 即错标。修向：LibFile 加 ext 字段大写展示。

**R7 · 三态细节偏差打包**（均低危，酌情）：① 队列「已完成」筛选含 cancelled 任务（`QueuePanel.swift:29` 只按 state=="done"——反向问题：cancelled 只出现在「全部」，规格未明说归哪档）；② 搜索 errorBanner「重试」重搜 `text` 而非 lastQuery（已并入 F2 修法）；③ toast 4s 计时 hover 暂停按 0.5s 轮询实现（Store:242），误差最多 0.5s，规格未规定精度；④ PlayerBar 未播放占位用 lbBodyRow（15 medium）而非规格「未播放 tertiary」的字重明示——现用 tertiary 色弥补，观感偏差极小；⑤ `ToastCard.paused` 参数与 `ToastStack.hoverPaused` 双份状态（Toast.swift:12/34），paused 传入后未消费（死参数），暂停实际由 Store 侧 toastPaused 生效——功能对、留一份即可。

**R8 · ⌘⌘ 数字键的字符兜底可误伤 ⌘1 等系统组合**。`GlobalShortcuts.swift:57-62` `(_, "1")` 兜底会拦 ⌘1-3 的**非数字键盘布局**变体，属刻意宽化；风险是浏览器式 ⌘1=首标签之类跨 app 场景——local monitor 只收本 app 事件，实际无伤。记录不必修。

**R9 · TaskRow 无选中/hover 选中态消费、无键盘行选中模型**。§5.1「⏎（列表行选中）播放该行」与「↑↓ 列表行移动（列表聚焦）」在两面板 List 均无 selection 绑定（grep 全源码无 listRowBackground/onKeyPress/focusable）。⏎ 实际由菜单 keyboardShortcut 承接（菜单开时）+ 双击承接。**S11 台账把 ⏎ 记为 live（经菜单），严格说「列表聚焦 ↑↓+⏎」独立路径未实现**。规格自身标了「可选」的是 ⌘A，↑↓/⏎ 未标可选——记 R 不记 F 的理由：行选中播放的用户价值由双击+右键+菜单完全覆盖，且 S9 验收以菜单路径通过。若工程师愿意补齐：List 加 selection + onKeyPress(.return)。

**R10 · 健康条 30s 轮询的 catch 分支 `health = nil`**（Store:153-155）：单次网络抖动即翻「服务离线」红点，无宽限（连续 N 次失败才红）。规格只说每 30s 重拉，未定容错——记档。

**R11 · 歌词手动滚动检测只挂行上**（Lyrics.swift:155-158 DragGesture 在 LyricsRow），行间隙/顶部垫片区的滚轮不重置 3s 静默；且 trackpad 惯性滚动经行时每次 onChanged 都刷新时间戳，长惯性期间跟随被持续压制。规格「滚动手势检测打时间戳」未细化，行为偏差可接受。

**R12 · `LBChip` 用 Capsule 而规格写圆角 9**（DesignTokens:198）——高 18 时 Capsule≡radius 9，等值。记录不必修。

**R13 · shadow 令牌 blur 换算**（DesignTokens:103/108）：规格 y2 blur8 / y4 blur20（CSS 语义），SwiftUI radius=blur/2 实现为 4/10，等值。记录不必修。

---

## 三、八项审查重点逐项结论

**1. 行为等价（Store 331→552）**
- 2.5s tasks+pendingPlay 同循环（Store:128-135）✓；30s health 独立 Task（:136-143）✓；观察器 0.4s 不摘、闭包内判 isSeeking（:468-489）✓，与计划风险 2 完全一致。
- 回退链 kuwo→kugou→netease→qq→yinyueku 首中即停、yinyueku 20s/其余 12s（:281-301）✓；错误保留最后错误、空结果静默——语义合理。
- pendingPlay：lyricRef 携带（:52-58,350-351,391）✓；`t.ref` 兜底（:391）✓；done/failed/cancelled 三态处理 ✓；任务瞬丢时 pendingPlay 保留等回归（第三棒「深情版迟到补播」实证）✓。
- D4 双候选（:74-79）✓ 注释豁免标注 ✓；D5 一行（API.swift:92-94）✓ 本轮 curl 带 `Accept-Encoding: gzip` 头打后端 200/0.355s（后端 zlib 疑似已修，客户端保险留置无害）。
- AVURLAsset 时长懒加载+缓存（:177-189）✓，本轮库行时长 4:06/4:55/3:43/42:34 全部真实值、无 --:-- 假值。
- **缺口=队列 byAdded（F3）与 downloadAndPlay 直连分支反馈（F4）**。

**2. 两处已修 bug 复核**
- SearchPanel:179 `song.quality.lbQualityLabel`：修得对。本轮活体：搜索稻香 11 行，format=flac 且 quality=flac 显示「FLAC · 24.81 MB · 酷我」（不重复）、format=mp3 quality=flac 显示「**MP3 · 无损** · 8.39 MB · 酷我」——正是修复意图。连带面仅「超损」译名（R5）。
- GlobalShortcuts:53 `case (3, _), (_, "f")`：ANSI F=3 正确，⌘F 切面板活体 ✓；但 `(_, "f")` 字符兜底 + token 同 tick 递增导致焦点落 AXOutline（F5）——修复方向对、只完成一半。
- 连带面检查：(15,"r") 的 ⌘R 无字符兜底（与 123/124/18-20 不一致）——布局无关，轻。

**3. 规格覆盖度**
- §9 矩阵 23 格：第三棒口径 17 live+6 代码核属实。本轮独立抽查 4 格：搜索默认空态（三行文案逐字对 §8）✓、搜索边界（序号/长标题截断/源链徽标）✓、歌词出词+两空态（传奇出词活体；稻香无词态活体）✓、库拆名失败整串+歌词小图标+时长真实值 ✓。**新发现一格半开**：搜索「错误后空」独立分支代码不可达（F2，S11 拍到的错误空是组合态）；队列失败行重试代码核成立（retry 走 task.ref ✓，后端现存 6 条 failed 可作活体）。
- §7 令牌对表：字阶 8 档全对；lbHoverFill 黑6/白10、lbSelectedFill 12/18、warning/success tint 12/18/15/22、LBRadius 5 档、LBSize 全表、徽标 16/16/11——逐值对表通过；shadow 为 blur/2 等值实现（R13）。**lbSelectedFill 定义后全源码零引用**（选中填充靠 List 系统默认，§5.3 未强制）——记录。
- §8 文案表 17 行：搜一首歌/输入歌名…/⌘F 提示/依次尝试链/正在搜索格式/七态中文/队列空态两行/库空态/筛选空/歌词四行/已下载/播放中/健康条/排序三档/筛选三档——全数在码且逐字对；**英文态泄漏扫描**：`Text(task.state)` 类直显仅存 DesignTokens 映射的 switch case 键（正确用法），无 done/failed/cancelling 原文外露。

**4. 交互规格**
- §5.1 快捷键：⌘F（半，F5）/⏎（经菜单+双击，R9）/⌘A（TextField 系统原生）/Esc 两段（onExitCommand:47-50 ✓）/↑↓（无，R9）/空格（TextField 放行 ✓ 活体第三棒）/⌘←→±5s ✓（skip 带 clamp，Store:451-457）/⌘1-3 ✓ 活体 /⌘R ✓ 接线（search 半坏=F2）。
- §5.2 菜单：搜索行 播放⏎/下载⌘D/分隔/在音乐库中显示(条件)/复制歌名⌘C——代码全对；库行 播放/分隔/Finder/复制文件名——**活体**（rclick 晴天行：三菜单项在、复制文件名 pbpaste 字节级=晴天 - 周杰伦.flac、在 Finder 中显示后 Finder 前窗=~/leyinbox-api/library/）；队列行 取消(活跃)/重试(失败)/播放(done)/分隔/复制歌名——代码全对+第三棒活体；歌词行无菜单 ✓。

**5. 命名纪律**：`grep -rni leno Sources/` 全源码恰 2 命中=Store.swift:77 注释+78 豁免字符串 ✓。附带（非违规）：AX 菜单「打开最近使用」列有 LenoMusic.app 等系统级条目，属 macOS 域，不在纪律范围。

**6. 存疑 4 项判定**（详见第四节）。

**7. 构建卫生**：`.build/out` 清空全量重编（103 步 11.48s）——**0 warning 0 error**；重编二进制与 21:29 构建 **sha 逐字节一致**（63f32e78…）：源码=二进制、S11 复验确在最终构建上、13 文件 mtime 全部早于构建时间。构建卫生满分。

**8. 已知背景勿误报**：21:14-21:29 tasks 管理线程死亡=服务端事件（本轮 uptime 253s 证明 21:38 后又有新一次 launchd 拉起，属同一挂账）；P17 坏 gzip 本轮 curl 带头已 200（后端疑似已修，D5 保险无害）；库计数 11→23→27→29 首、后端 32 首口径差异=库目录持续被并行语音验收填曲，非客户端问题——均未误报。

---

## 四、存疑 4 项判定

| # | 存疑 | 判定 | 依据 |
|---|---|---|---|
| 1 | 搜索行内按钮 action 不触发 | **真 bug，升级 F1**（hit-testing/opacity 层+hover 不粘滞），非纯探针伪影 | 本轮：opacity 0 按钮进 a11y 树可被寻址；无 hover 预热 gclick 即中（吸命中）；真人 hover 路径经行间隙必闪灭（onHover 仅挂行）；AXPress 三次卡死 RPC 为命中层异常佐证。修法与复验见 F1 |
| 2 | 右键菜单点击五成中 | **探针/合成器伪影**（维持第三棒判断） | 本轮 rclick+axmenu 全中（复制歌名/复制文件名/Finder 三项 action 全活）；失败样本均为 CGEvent 合成点击 vs NSMenu tracking 竞态；第三棒 ⏎/AXPress 稳定路径互证。真人鼠标未必复现，不修；修复轮如顺手可给菜单项动作加 AX 级回归一条 |
| 3 | ⌘F 聚焦落 AXRow 非 TextField | **真 bug，根因坐实，升 F5** | 本轮复现落点 AXOutline（侧栏，比第三棒记录的 AXRow 更外层）；机制=finding F5 读码（token 同 tick 递增、面板未入层级、onAppear 二次消费） |
| 4 | 后端三只读区老坑（重启首 add 偶丢/g_cache 重启失效/tasks active 过滤假警报）+管理线程死 | **环境态/后端账，非客户端** | 客户端侧本轮零新增疑似：三处行为均可由后端状态解释；tasks.json 81 条与 API 一致（done67/failed6/cancelled4）；uptime 253s=新一次拉起。归 leader 后端挂账，不占客户端修复轮 |

---

## 五、修复轮建议（回工程师，按量级）

一轮修完，预计 1-2 小时：F5（⌘F token 延迟一拍）→ F2（submittedQuery）→ F3（byAdded 用 creationDate）→ F1（hover 粘滞+allowsHitTesting）→ F4（downloadAndPlay 直连分支反馈+localPath 核实）；R 级挑 R1（歌词动画）、R2/R3（队列菜单两行删）、R6（FLAC 硬编码）顺手带上。修后复验五点：⌘F 一次到位（focus 探针）、错误后空态分支、三种排序肉眼可辨、hover 移向按钮不闪灭+点击触发、传奇/晴天歌词出词不回归。

## 附：本轮探针动作日志（时间序）

构建：全量重编 0 警告、sha 一致。后端：health/search(gzip 头 200)/tasks(77 条→状态分布)。活体：⌘2→⌘F focus=AXOutline；搜稻香 11 行（quality 修复/序号/副行/时长列）；hover+btns+axact×3 卡死+gclick 无 hover 起播稻香；重启→库 29 首（拆名/歌词图标/时长/徽标无活跃不显示）；rclick 稻香行菜单三项+axmenu 播放→播+「这首歌没有歌词」；gdbl 贝加尔湖畔/传奇 两次→详情面板空白（后证为 detail 列未展开的 AX 导出盲区）；rclick+axmenu 复制文件名→pbpaste 字节对；rclick 晴天+在 Finder 中显示→Finder 前窗=library 目录；gdbl 传奇（重启后）→gmove 详情列→歌词全文出（「传奇 - 李健」头行 @(993,485)、词：左右 @(993,521)、正文行 480 宽）——中途两次「详情空白」后证为 detail 列 AX 导出盲区（gmove 或窗口焦点态相关），**非 loadLyrics 缺陷**；第三棒 2023嘉「detail 空白」悬案同因概率大，可按此结案。