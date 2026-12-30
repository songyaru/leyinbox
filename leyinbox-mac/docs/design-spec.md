# 乐音盒（leyinbox-mac）界面重设计规范

> 交付物：现状盘点 + 设计规格。面向实现工程师，逐条可落地、可验收。
> 设计阶段：2026-12-27 ｜ 基线：`build/乐音盒.app`（pid 14000 起）、源码 916 行（`Sources/LeyinBoxMac/`）
> 截图证据：`docs/screenshots/`（31 张前任遗留 + 4 张本次补拍，引用见 §1.3）

---

## 1. 现状盘点

### 1.1 结构现状（源码级证据）

**窗口骨架**（`ContentView.swift` 24-40、`LeyinBoxMacApp.swift` 11-13）
- `NavigationSplitView` 三栏：侧栏 List（搜索/音乐库/下载队列，`columnWidth 150-165`）→ content 三面板 switch → detail 固定歌词面板；整体 `safeAreaInset(.bottom)` 挂 PlayerBar。
- 侧栏底部 `safeAreaInset` 健康条：8px 绿/红圆点 + 「v0.1.0 · 5 音源」或「服务离线」，caption 字号（43-61 行）。
- 窗口 minWidth 960×600、default 1120×700；无三栏比例调优（detail 与 content 均无固定宽度）。

**搜索面板**（`Panels.swift` 5-94）
- 工具条：TextField「歌名 / 歌手」（roundedBorder）+ Picker「全部/酷我/酷狗/网易云/QQ/音乐库」（宽 100）+「搜索」按钮（defaultAction 快捷键，searching 时禁用）。
- 错误：`store.lastError` 非 nil 时在工具条下插一条橙条（exclamationmark.triangle + 橙 caption，lineLimit 2）——**全局一个 lastError**，搜索失败/下载提交失败/取消失败/pendingPlay 失败全挤这一条（`Store.swift` 145、173、198、210、224 五处写入）。
- 搜索中：工具条下 ProgressView + 「搜索中…」（39-43 行）。
- 结果 `List(.inset)` 每行 SongRow：标题(medium) + 已下载绿胶囊（`Color.green.opacity(0.18)` 底）/「歌手 · 专辑」caption secondary / 右列时长 + 「大小 · 格式」caption2 tertiary / 尾随「播放」「下载」两个 small 按钮**常驻平铺**。
- 空态：overlay 一行 tertiary 灰字「输入歌名或歌手，回车搜索」——首搜前、搜索无结果、错误后空结果三种情形共用这一句。

**音乐库面板**（`Panels.swift` 98-132）
- 头行「共 N 首」+「刷新」small 按钮；`List(.inset)` 行 = 文件名（medium，无 artist 拆分，如「稻香 - 周杰伦」整串）+ 大小 +「播放」按钮常驻。
- 空态 overlay 一行「音乐库是空的」。无排序（仅 `localizedStandardCompare` 固定按名）、无库内搜索、无歌词有无标注。
- 行无点击处理（本次 AX 实测：点行正文无反应，仅小按钮可播）——播放入口只有一个 34×16 的小按钮。

**下载队列面板**（`Panels.swift` 136-195）
- `List(.inset)`，TaskRow = 标题 + 歌手（同一行 HStack）/ **英文 state 原文直显**胶囊（done/failed/cancelling/resolving/queued/downloading，`Panels.swift` 171 行 `Text(task.state)`）/ isActive 时「取消」按钮 / 进度条 + 「已下载/总量 · %」/ 失败红字 error。
- state 颜色映射已有（156-163 行）：done 绿、failed/cancelled 红、downloading/resolving 蓝、其余灰。
- 空态一行「没有下载任务」。无任务删除接口（后端约束）。
- 排序 `createdAt` 倒序（`Store.swift` 108）。

**播放条**（`Lyrics.swift` 5-60）
- HStack：曲名+歌手（固定 180pt 宽）/ 当前时间 / Slider（small，拖拽即 seek，get 端 clamp 到 duration）/ 总时长 / 播放暂停 26pt 圆钮 / 音量图标+Slider 80pt。`.background(.bar)`，横 12 纵 8 内边距。
- 无上一首/下一首（后端无接口）；无专辑封面（数据无字段）；时长未加载时总时长显示 0:00、Slider disabled。
- 「未播放」占位文案在曲名位置。

**歌词面板**（`Lyrics.swift` 64-128）
- 有歌词：ScrollView + LazyVStack（leading 对齐，行距 2，纵 5 padding），当前行 `.title3.weight(.medium)` + primary、其余 `.body` secondary——**高亮只有字号+颜色两档，无居中、无透明度梯度**；自动滚动 `scrollTo(id, anchor: .center)` 0.3s easeInOut（105-110 行）；点击行 seek；底部 120pt 垫片。
- 无歌词/未播放：居中图标 + 一行 tertiary 灰字（区分「播放后这里显示歌词」/「这首歌没有歌词」两种）。
- 多行歌词（原文+译文合并 `texts.joined`）无字号区分。

**Store / 轮询**（`Store.swift`）
- health/library/tasks 初始各拉一次；tasks + pendingPlay 2.5s 轮询（67-75 行）；轮询失败静默。
- 搜索「全部」= 回退链 kuwo→kugou→netease→qq→yinyueku 首中即停，单源限时 12s（yinyueku 20s）——**最坏 76s** 无任何中间反馈。
- 健康只在启动拉一次（`refreshHealth()` 仅 init 调用），之后不再刷新——「服务离线」红点是启动时刻的快照。
- 音量默认 0.8；AVPlayer 0.4s 时间观察器同步 playbackTime + lyricPosition。
- 歌词 ref：搜索结果播放走 song.ref；音乐库播放靠 `tasks.json` 反查（305-315 行，文件名对 file_url）。

### 1.2 痛点清单（leader 清单核实 + 本次新增）

leader 清单核实结果：**全部成立**（行级证据见 1.1 与下文编号）。本次新增 P13-P18：

| # | 痛点 | 证据 |
|---|---|---|
| P1 | 队列英文 state 直显 | `Panels.swift:171` `Text(task.state)`；AX 实测队列行、源码 switch 156-163 |
| P2 | 错误全局共用一个 lastError 橙条，五处写入挤一条 | `Store.swift:145/173/198/210/224`；`Panels.swift:30-38` |
| P3 | 空态各面板一行灰字、无图形无引导 | `Panels.swift:50/127/148`、`Lyrics.swift:74` |
| P4 | 结果行两按钮常驻平铺，无 hover 显现/右键菜单 | `Panels.swift:85-90` |
| P5 | 无键盘快捷键（仅回车搜索）、无 context menu、无 hover 反馈 | 全源码无 `.contextMenu`/`onHover`；AX 树无相关元素 |
| P6 | 无上一首/下一首 | PlayerBar 仅 togglePlay；后端无接口 |
| P7 | 音乐库无排序/无搜索/无歌词标注 | `Panels.swift:98-132`；仅文件名+大小两列 |
| P8 | 歌词高亮仅字号+颜色，无居中无动效层次 | `Lyrics.swift:120-128`（title3 vs body 两档） |
| P9 | 健康指示仅 8px 绿点，且启动后不再刷新 | `ContentView.swift:43-61`、`Store.swift:80`（仅 init 调用） |
| P10 | 「已下载」绿胶囊与队列/库信息重复 | `Panels.swift:67-73` |
| P11 | SongRow 右侧信息密度低，quality/source/index 全没用上 | `Panels.swift:80-84`；`Song` 14 字段仅用 8 |
| P12 | 三栏比例无调优痕迹，960 最小宽下 detail 挤压 | `LeyinBoxMacApp.swift:11`、`ContentView.swift:28`（detail 无宽度约束） |
| P13 **(新)** 音乐库行正文不可点，播放入口仅 34×16 小按钮 | AX 实测两次：`click at {620,295}`（行正文）无状态变化，`{733,296}`（按钮）才播（19:33 与 19:38 各一次，结论一致）；源码侧 `Panels.swift:112-127` 行内无 onTapGesture 佐证 |
| P14 **(新)** 「全部」搜索最坏 76s 无中间反馈 | `Store.swift:128-135` 回退链 12s×4+20s；仅一根 ProgressView；实测复现「搜索失败：The request timed out.」 |
| P15 **(新)** 音乐库歌词反查依赖已被搬空的旧目录 | `Store.swift:33-34` 读 `~/leyinbox-api/data/tasks.json`，但**运行中服务实例数据目录是 `~/lenomusic-api/`**（无 data/tasks.json），反查恒 miss → 实测七里香（库内有 lrc）播放后歌词面板显示「这首歌没有歌词」，而 `api/lyric?ref=kuwo:94237` 直连 903 字符正常 |
| P16 **(新)** 文件名整串当歌名 | `LibFile.name` 只删扩展名（`API.swift:9`），「稻香 - 周杰伦」不分歌手/歌名，artist 恒空串（`Store.swift:232-236`） |
| P17 **(新)** 服务端 search/lyric 响应触发坏 gzip（zlib_native.so 缺失），App URLSession 带 Accept-Encoding 必「network connection lost」，curl 无 gzip 头正常 | `server.log` LenoZlib 栈；实测 `curl -H 'Accept-Encoding: gzip'` → 000/0.2s，无头 → 200/0.13s。**过渡期基础设施问题，记档不修**（修复归属后端，见 §6-D4） |
| P18 **(新)** 库内 11 首混有无歌词文件（稻香无 lrc、七里香有），UI 无从可知 | `ls ~/leyinbox-api/library` flac/lrc/lrcx 三件套不齐 |

### 1.3 截图证据索引

本次补拍 4 张（拍盘不看，leader 盘点替代目视）：

| 文件 | 内容 | 备注 |
|---|---|---|
| `docs/screenshots/02-queue-panel.png` | 下载队列面板（空态，31 任务全在磁盘但 API 返 0 的过渡期状态） | 19:38 拍，窗口 1120×700 |
| `docs/screenshots/03-library-panel.png` | 音乐库面板，11 首周杰伦（稻香/发如雪/告白气球/晴天/七里香…），行=名称+大小+播放小按钮 | 19:38 拍 |
| `docs/screenshots/04-player-playing.png` | 播放条播放态：曲名「稻香 - 周杰伦」+ 暂停钮 + 音量 | 19:39 拍 |
| `docs/screenshots/01-search-initial.png` 等 4 张正式 | 前任遗留：搜索初始/侧栏健康/工具栏缩放/侧栏底部 | 沿用 |
| `_tmp-*` 27 张 | 前任遗留：error-state、library-panel、searching、after-search、typing-test、zzz-*、ykk-3s 等 | 不删，按需引用 |

未拍到的角度（如实记录）：
- **歌词面板有歌词态**：音乐库路径被 P15 挡住（反查恒 miss），搜索路径被 P17 挡住（search 端点 gzip 断连）——两条路都进不了「播放→歌词加载」。歌词渲染逻辑源码已盘清（`Lyrics.swift:83-128`），实现走查时再补。
- **队列有活跃任务态**：任务提交走 `api/download`（POST form，不 gzip，理论可通），但触发它的唯一入口（结果行播放/下载按钮）被 P17 挡住；库文件播放不产生任务。

### 1.4 过渡期备注（不是设计问题，别修）

- 全量改名 leno→leyinbox 进行中：目录/Sources/二进制/Bundle ID 已新名；后端部署 `~/leyinbox-api/`（library 32 首 flac+lrc，本次 AX 实测库内 11 首可见）。
- **在跑的服务实例仍挂旧 launchd 标签**：health 显示 `library_dir=/Users/syr/lenomusic-api/app/../library`、数据目录 `~/lenomusic-api/`。后果：① 音乐库点播放可能 404（列表有、/music/ 指旧目录）——两次播放尝试（稻香/七里香）播放条按钮均切到暂停态、但时间轴恒 0:00 未推进，与 404 判断一致（未逐帧确证，切标签后自愈时应复核）；② tasks API 返空（实例无 data/tasks.json，磁盘 `~/leyinbox-api/data/tasks.json` 31 条任务 API 看不见）；③ 歌词反查恒 miss（P15）。用户手动切 launchd 标签后自愈。
- 纪律：不碰 launchd、不重启服务、不因它改码。
---

## 2. 设计方向

> **一句话：把乐音盒从「三个面板 + 一条播放栏」升级为一台 Apple 质感的本机音乐机器——macOS 原生三栏（Finder/Music/邮件式），系统灰阶 + 单一蓝色强调，内容优先、装饰退让，浮层用毛玻璃。**

依据（Apple HIG 三原则落位）：
- **清晰**：信息架构不变（搜索/音乐库/下载队列三主题 + 歌词 detail + 播放条），全部语义中文化（state 胶囊、错误、空态、单位），字阶收进 HIG 动态字体比例（§5.1）。
- **避让**：界面元素只做三件事——列表、工具条、播放条；装饰只剩 hairline 分割线与 `.bar`/`.regularMaterial` 材质；强调色只出现在可交互元素与选中态。
- **层次**：窗口背景 < 侧栏（sidebar 材质）< 内容列表 < 播放条（.bar 材质）< 浮层（context menu / toast / popover，毛玻璃）。行 hover、选中、当前播放三态靠 tint/填充分层表达，不靠边框。

产品定位一句话（写进空态与引导文案）：**「本机音乐盒：搜全网、下 FLAC、听歌词。」**

---

## 3. 信息架构

### 3.1 决定

**保留三栏**（侧栏导航 + 内容面板 + 歌词 detail + 底部播放条）。理由：
- 三主题 + 常驻歌词 + 常驻播放，与 NavigationSplitView 天然一一对应，916 行代码的结构不动，工程师按规格替换视图层即可；
- 音乐 App 用户心智（Music.app / Finder）就是侧栏导航；
- 推翻重定（如侧栏并入 toolbar、或歌词改浮层）收益不抵结构重写成本，记入 §6-D1 供拍板但**推荐保留**。

### 3.2 布局规格

```
┌────────────────────────────────────────────────────────────┐
│ 标题栏（窗口自带，transparent titlebar，标题「乐音盒」）      │
├──────────┬──────────────────────────────┬──────────────────┤
│ 侧栏      │ 内容面板                      │ 歌词 detail       │
│ 150-165  │ min 420                      │ min 300 / 默认 380 │
│          │                              │                  │
│ 搜索      │  工具条（随面板变化）           │  歌词流（居中列）   │
│ 音乐库    │  ─────────                   │                  │
│ 下载队列 ●│  列表（52pt 行）              │                  │
│          │                              │                  │
│ ⚪ 健康   │                              │                  │
├──────────┴──────────────────────────────┴──────────────────┤
│ 播放条 64pt：曲目信息 ｜ 控制 ｜ 进度滑条 ｜ 时间 ｜ 音量        │
└────────────────────────────────────────────────────────────┘
```

- 侧栏 `columnWidth(min: 150, ideal: 165)` 不变；**detail 增加 `min 300, ideal 380`**；侧栏可折叠（系统按钮保留）。
- 窗口 `minWidth 960, minHeight 620`，default 1120×700 不变。
- 侧栏行高 28（系统默认），队列激活行右侧挂**活跃任务计数徽标**（圆角胶囊，蓝底白字，如「3」；无活跃任务不显示）——解决「切到队列才知道在下载」的盲区。
- 侧栏底部健康条保留（§4.4 规格化）：绿点 8px + 「v0.1.0 · 5 音源」，离线红点 + 「服务离线」；**每 30s 重拉 health**（P9 修复）。
- 播放条用 `safeAreaInset(.bottom)` 挂整个 SplitView（现状不变），高度 64，背景 `.bar` 材质，上沿 hairline 分割。

### 3.3 导航与状态流

- 三个面板 = 三个导航项；当前播放曲目不受面板切换影响（播放条全局常驻）。
- 搜索 → 结果行「播放」→ 未下载则提交任务 → pendingPlay 轮询完成自动播（业务语义保留）；下载完成后行内胶囊变「已下载」。
- 队列任务 done 后：行内出现「播放」次级按钮（fileUrl 直接可播，`/music/` 流）——弥补无删除接口时「done 任务堆着没用」的空转感。

---

## 4. 逐面板页面规格

> 通用约定：列表一律 `.inset` 样式、无斑马纹、行分割线用系统默认 hairline；行 hover 填充 `hoverFill`（§5.4）、选中填充 `selectedFill`；列表左右内边距 12；行最小高 52（搜索结果行/队列行）或 44（音乐库行，内容单行时可 44，双行时 52）。

### 4.1 搜索面板

**工具条**（高 52，水平内边距 12，底 hairline）
- 搜索框：`TextField`，占位「歌名 / 歌手」，宽 flex 最小 200，高 28；右侧内嵌清除按钮（有输入时出现，`xmark.circle.fill` tertiary，点击清空并退出搜索态）。
- 音源 Picker：segmented 太宽（6 项），**保留弹出菜单形态**（`Picker.menu`），宽 96，标签显示当前源名。
- 「搜索」按钮：filled 主按钮（蓝底白字），高 28，宽随文字；searching 时变 disabled 态（**不变转圈**——转圈在列表区）。
- 键盘：⌘F 聚焦搜索框；回车 = 搜索（现有 defaultAction 保留）；Esc 清空。

**结果区**（SongRow 重排，52pt 行）

```
┌────┬──────────────────────────────────────────┬─────────┬─────────┐
│ #  │ 标题  [已下载]                            │ 时长     │ 操作区   │
│ 01 │ 歌手 · 专辑                              │ 3:42    │ (hover)  │
│ 灰 │ 副行：FLAC · 34.19 MB · 酷我   (caption2) │ caption │ 播放 下载 │
└────┴──────────────────────────────────────────┴─────────┴─────────┘
```
- 左：序号 `index`（monospacedDigit，caption，tertiary，宽 24 右对齐）——把闲置字段用起来，帮用户定位结果。
- 中主行：标题 15pt medium + 「已下载」胶囊（tinted 绿：`fill(.green.opacity(0.15))` + `.green` 文字，高 18 圆角 9，caption2）。
- 中副行：`歌手 · 专辑`（13pt secondary，lineLimit 1）。
- 第三信息：**副行后追加「 · FLAC · 34.19 MB · 酷我」**——格式/大小/来源合并进副行（13pt tertiary 或 secondary 60%），quality 若与 format 不同则拼作 `FLAC · 无损`。一行说完一首歌的全部决策信息（P11 修复）。
- 右：时长（13pt secondary monospacedDigit，宽 44 右对齐）。
- 操作区：**默认收纳，hover 显现**——「播放」「下载」两个 tinted 小按钮（高 24，圆角 6），hover 行时 0.15s fade in；不 hover 时该区域留空（不塌宽度，固定 120）。**行双击 = 播放**；右键菜单见 §5.2。当前正在播的歌：标题前出现 3px 蓝色竖条指示（或标题变蓝，二选一，**推荐标题变蓝**）。

**三态**
- 加载态：工具条下不再插条——列表区顶部整块 skeleton？不。**保留一根行内 ProgressView**（现形态）但移到列表顶部、左对齐、配文案「正在搜索：七里香 …（全部音源）」；「全部」模式额外在文案下加小字「依次尝试 酷我 → 酷狗 → 网易云 → QQ → 音乐库」（P14：把 76s 黑箱说清楚）。
- 空态（首搜前）：居中列：`magnifyingglass` 图标 34pt tertiary + 标题 17pt semibold「搜一首歌」+ 说明 13pt secondary「输入歌名或歌手，回车开始；音源可在右上角切换」+ 提示「提示：⌘F 快速聚焦」。
- 空态（有结果但 0 条 / 错误后空）：同布局换文案——无结果：「没有找到「七里香」」+「换个关键词，或切换音源再试」；错误：见 4.2 错误条 + 空态「搜索没成功」+「重试」tinted 按钮。
- 错误态：**搜索错误条改为面板内联卡**——搜索框下 8pt 间距插一条 `errorBanner`（圆角 8，`orange.opacity(0.12)` 底 + orange 图标 + 13pt 文字，行内边距 8×10，右侧「重试」plain 按钮）。搜索错误只此一处；下载/取消错误改 toast（§4.2.3、§4.4.3）。

### 4.2 错误体系（P2 重构）

一个全局 `lastError` 拆成三个通道：

1. **搜索错误** → 搜索面板内联 errorBanner（上），仅搜索写入。
2. **下载/取消/pendingPlay 错误** → **右下角 toast**：宽 ≤360，`regularMaterial` 底 + 阴影 shadow2，圆角 12，内边距 12×14；图标（orange 三角）+ 标题 13pt semibold（如「下载失败」）+ 正文 13pt secondary（错误原文，lineLimit 2）+ 右侧关闭 x；4s 自动消失（hover 暂停计时）；同屏最多堆 3 条，垂直间距 8。
3. **服务离线** → 侧栏健康条红点 +「服务离线」（P9 已含）。

错误文案规范：toast 标题中文（下载失败/取消失败/搜索失败），正文保留 API 原文错误（可含英文技术细节，用户能看懂多少看多少）。

### 4.3 音乐库面板

**工具条**（高 44）
- 左：标题「音乐库」17pt semibold + 计数「11 首」13pt secondary（同一行，间距 8）。
- 右：库内搜索框（高 26，宽 180，占位「筛选歌曲」，实时过滤，无结果时列表空态「没有匹配「xx」的歌曲」）+ 排序菜单（`Picker.menu`：按名称/按歌手/按大小/按添加顺序，默认按名称）+ 刷新图标按钮（`arrow.clockwise`，bordered 小按钮，刷新中旋转）。

**库行**（44pt 单行；有副行信息时 52）

```
┌────────────────────────────────────────────┬─────────┬──────────┐
│ 歌名主行 15pt medium（从文件名拆「歌名 - 歌手」）│  3:42    │ (hover) 播放 │
│ 副行 13pt secondary：歌手 · FLAC · 26 MB · 有歌词 │  monospace │          │
└────────────────────────────────────────────┴─────────┴──────────┘
```
- 文件名拆分：`「稻香 - 周杰伦」`→ 歌名「稻香」+ 歌手「周杰伦」（P16；拆不出「-」则整串当歌名、歌手空）。**拆法在客户端做**（LibFile 只有 fileName）。
- 时长：本地文件无 duration 字段——**用 AVURLAsset 懒加载读取**（本地文件 + /music/ 流均可），读不到显示「--:--」。
- 大小：现有 ByteCountFormatter 保留。「有歌词」标注：`text.quote` 小图标 11pt tertiary（有 lrc 时）；无则不显示（P18：从不可知变可见）。歌词有无判定：同目录同名 `.lrc` 存在（本地文件系统判断，零后端依赖）。
- 操作区：hover 显现「播放」按钮（同搜索结果行规则）；**行双击 = 播放**；当前播放行标题变蓝 + 前置蓝竖条。
- 右键菜单见 §5.2。

**三态**
- 加载态：刷新按钮旋转 + 列表 skeleton 3 行（灰条闪烁，可选做；最低要求：刷新中禁用刷新按钮）。
- 空态：`music.note.list` 图标 34pt tertiary +「音乐库还是空的」+ 说明「去搜索下载一首，或把文件放进 library 文件夹」+「去搜索」tinted 按钮（切导航到搜索）。
- 错误态：库目录不可读/为空目录异常 → 空态文案变体「读不到音乐库文件夹」+ 小字路径 `~/leyinbox-api/library`。

### 4.4 下载队列面板

**工具条**（高 44）
- 左：「下载队列」17pt semibold +「共 N 项」13pt secondary；活跃时追加「· 正在下载 2」。
- 右：筛选 `Picker.menu`：全部/进行中/已完成（默认全部；计数徽标同步）。

**队列行**（52pt；活跃行含进度条时 64）

```
活跃行：
┌──────────────────────────────────────────────┬───────────────┐
│ 七里香 - 周杰伦                    [下载中] 62% │ 21.2 / 34.2 MB │
│ ▓▓▓▓▓▓▓▓▓▓░░░░░░░（4pt 圆角进度条）    [取消]  │               │
└──────────────────────────────────────────────┴───────────────┘
完成行：
┌──────────────────────────────────────────────┬───────────────┐
│ 晴天 - 周杰伦                          [已完成] │ 34.2 MB  [播放] │
└──────────────────────────────────────────────┴───────────────┘
失败行：
┌──────────────────────────────────────────────┬───────────────┐
│ 告白气球 - 周杰伦                     [已失败] │               │
│ 副行 12pt red：任务超时（源无响应）  [重试]      │               │
└──────────────────────────────────────────────┴───────────────┘
```

- **state 中文映射**（P1 修复，胶囊样式统一：高 18 圆角 9 caption2）：

| state | 文案 | 色 |
|---|---|---|
| queued | 排队中 | secondary 灰 |
| resolving | 解析中 | blue |
| downloading | 下载中 | blue |
| cancelling | 取消中 | orange |
| done | 已完成 | green |
| failed | 已失败 | red |
| cancelled | 已取消 | secondary 灰 |

- 进度条：高 4，圆角 2，轨道 `quaternary`，填充 accent；行内百分比 13pt secondary monospacedDigit；字节数「21.2 / 34.2 MB」13pt tertiary。
- 取消按钮：仅 queued/resolving/downloading 显示，bordered 小按钮「取消」；cancelling 时按钮变 disabled「取消中…」。
- 失败行：error 原文 12pt red（lineLimit 1，hover tooltip 显示全文）+「重试」plain 按钮（重新 POST download，**客户端记忆 ref**——task 里有 ref 字段，够用）。
- done 行：「播放」tinted 小按钮（fileUrl）；当前在播则变蓝「播放中」。
- 排序：活跃任务置顶（按 createdAt 倒序），其下历史任务 createdAt 倒序。
- 空态：`arrow.down.circle` 图标 34pt +「队列是空的」+「搜索结果里点下载，任务会出现在这里」。

### 4.5 播放条（64pt）

```
┌───────────────┬────────────────────────────────────────────┬──────────────┐
│ 稻香           │   ⏮(灰)    ▶/⏸(32)      ⏭(灰)              │ 1:23 ▓▓▓░ 4:02 │ 🔊▓▓▓░ │
│ 周杰伦         │                                            │              │
└───────────────┴────────────────────────────────────────────┴──────────────┘
```
- 左（宽 200）：曲名 15pt medium（lineLimit 1）+ 歌手 13pt secondary；未播放时「未播放」tertiary。无封面字段——**不放占位图**（装饰退让），靠文字。
- 中（控制簇）：播放/暂停 32pt（`play.circle.fill`/`pause.circle.fill`，tint label；无曲目 disabled）；**上一首/下一首 22pt plain 按钮，disabled 态常显**（后端无队列接口——按钮保留但 disabled + tooltip「即将推出」？不：**直接不渲染**，等后端有接口再进。记 §6-D2 拍板，**推荐先不渲染**）。
- 中下（进度）：当前时间 12pt monospacedDigit secondary（左）+ Slider（flex，高 4 视觉由系统 small 控制）+ 总时长（右）。**拖拽行为**：开始拖 → 暂停 seek 回写（本地 optimistic 显示拖动位置，松手才 seek）；拖动中时间标签跟随。
- 右（音量）：`speaker.wave.2.fill` 图标按钮（点击静音/恢复，muted 态换 `speaker.slash`）+ Slider 80pt。
- 键盘（全局，§5.2）：空格 播放/暂停；⌘←/⌘→ 快退/快进 5s（无 prev/next 接口下的替代）。

### 4.6 歌词面板（detail）

**布局**：居中列（列宽 ≤ 480，水平居中），内容垂直流，当前行锚定在面板高度 40% 处（anchor .center 改 0.4 或保持 .center——**保持 .center，简单**）。

**有歌词态**
- 行字阶三档：当前行 20pt semibold label；相邻（前/后一行）17pt regular，secondary 80%；其余 15pt regular secondary 50%（透明度梯度替代现状两档，P8 修复）。行高统一 28（padding 纵 6），多行合并行（texts 多元素）第二行 13pt tertiary。
- 自动滚动：当前行变化时 `scrollTo(anchor: .center)`，动画 0.35s easeInOut（现有保留）；**用户手动滚动后 3s 内暂停自动跟随**（touch/scroll 事件判定），3s 后恢复。
- 点击行 seek 保留；hover 行 cursor 默认 + 轻微 tint（`hoverFill` 圆角 6）。
- 顶部垫片 40% 视高（让第一行也能滚到锚点）；底部垫片 120pt 保留。

**无歌词/未播放态**
- 未播放：`text.quote` 34pt tertiary +「播放后这里显示歌词」15pt secondary +「支持 .lrc 歌词，自动匹配当前曲目」13pt tertiary。
- 播放中无歌词：同布局 +「这首歌没有歌词」+「纯音乐，安心听」。
- 歌词加载中（loadLyrics 请求中）：3 行 skeleton 灰条（宽 60%/80%/45% 居中，闪烁）。

**三态汇总**：有歌词（上）/ 无歌词（区分未播、在播）/ 加载中 skeleton。歌词接口失败静默归入「没有歌词」（现有策略保留，不打扰）。

---

## 5. 交互规格

### 5.1 全局键盘快捷键

| 键 | 动作 | 作用域 |
|---|---|---|
| ⌘F | 聚焦搜索框（面板不在搜索时先切到搜索面板） | 全局 |
| ↩ 回车 | 提交搜索 | 搜索框 |
| ⌘A | 全选（TextField 内）/ 列表全选中（列表聚焦时，可选） | 焦点所在 |
| Esc | 清空搜索框输入；无输入时取消焦点 | 搜索框 |
| ↑ / ↓ | 列表行移动（选中行），配合下方动作 | 列表聚焦 |
| ⏎（列表行选中）| 播放该行 | 结果/库/队列行 |
| 空格 | 播放 / 暂停 | 全局（TextField 聚焦时除外） |
| ⌘← / ⌘→ | 快退 / 快进 5s | 全局 |
| ⌘1 / ⌘2 / ⌘3 | 切侧栏：搜索 / 音乐库 / 下载队列 | 全局 |
| ⌘R | 刷新当前面板（搜索重搜 / 库刷新 / 队列刷新） | 全局 |

实现注：SwiftUI `.keyboardShortcut` + 列表 `.focusable()`；空格与按钮焦点冲突时，播放条按钮 `.buttonStyle(.plain)` 已规避（现状同款）。

### 5.2 右键菜单（context menu）

**搜索结果行**：
- 播放（⏎）
- 下载（⌘D）
- 分隔线
- 在音乐库中显示（已下载时；切库面板 + 高亮该歌名——高亮 1.2s 蓝色底色淡出）
- 复制歌名（⌘C）

**音乐库行**：
- 播放（⏎）
- 分隔线
- 在 Finder 中显示（localPath/文件名定位 library 目录）
- 复制文件名

**队列行**：
- 取消下载（活跃行）
- 重试（失败行）
- 播放（done 行，fileUrl）
- 分隔线
- 复制歌名

**歌词行**：无菜单（点击即 seek，保持轻）。

### 5.3 hover 反馈

- 列表行：hover 填充 `hoverFill`（quaternary 灰 8%），0.12s ease-out；选中行 `selectedFill`（accent 12%）+ 标题 accent；选中+hover 叠加取 selectedFill。
- 行内操作按钮：常驻透明占位、hover 行时 fade in（0.15s）；按钮自身 hover 加深（`.quaternary` 填充 → `tertiary`）。
- 播放/暂停钮：hover 无填充变化（circle.fill 自带体量），仅 cursor 箭头。
- 歌词行：hover `hoverFill` 圆角 6，cursor 仍是箭头（不伪装 pointer，点击区即整行）。
- 侧栏行/工具条按钮：系统默认。

### 5.4 进度拖拽

- 播放进度 Slider：`onEditingChanged` begin → 记录 dragStart、冻结时间观察器回写（本地 var 接管显示）；end → `store.seek(to:)` + 恢复观察器。拖动中当前时间标签 = 拖动值。
- 音量 Slider：直接双向绑定（现状保留）。
- 歌词点击 seek：即时生效，无拖拽态。

### 5.5 播放器控制形态（后端约束下的决定）

- **无上一首/下一首接口** → 不渲染 prev/next 按钮（§6-D2）；⌘←/⌘→ 做 ±5s 微调替代。
- 播放控制只有：播放/暂停（toggle）、seek（进度条+歌词点击）、音量、静音。
- 播放结束：`isPlaying=false`（现有观察器），进度条停末尾，再按播放从头（AVPlayer 默认行为，接受）。
- pendingPlay 语义保留：结果行点播放→未下载→提交→toast「已加入队列，完成后自动播放」→ 队列徽标 +1 → done 自动播。

### 5.6 歌词呈现

- 高亮：三档字阶+透明度（§4.6），当前行切换动画 0.25s（字阶+颜色过渡，无位移弹跳）。
- 自动滚动：0.35s easeInOut 居中；手动滚动 3s 静默期。
- 点击定位：整行可点（contentShape Rectangle 保留），seek 到 entry.time。
- 多行（原文+译文）：译文 13pt tertiary 缩进与原文同列。

---

## 6. 材料性决策（需用户拍板）

| # | 决策 | 选项 | 推荐 | 理由 |
|---|---|---|---|---|
| D1 | 信息架构 | A. 保留三栏（现结构视图层重做）B. 侧栏并入工具栏（两栏+toolbar 分段控件）C. 歌词改右侧可收起浮层 | **A** | 结构不动、风险最低；三主题+常驻歌词+常驻播放与三栏天然对应；B 损失队列徽标常驻位；C 收益仅在小窗场景 |
| D2 | 播放条 prev/next | A. 不渲染，等后端接口 B. 渲染 disabled+「即将推出」tooltip C. 客户端自建播放历史队列做 prev | **A** | 后端无接口是硬约束；C 的「上一首」语义（历史 vs 列表）易造歧义；B 占位噪音。后续后端加接口再进规格 |
| D3 | 歌词 detail 列宽策略 | A. 固定 min300/ideal380 B. 可折叠（工具栏按钮隐藏 detail，列表吃满宽） | **A**（B 记为 v0.2 候选） | 折叠态引入三栏比例第三态，先不做；A 已覆盖 960 最小宽 |
| D4 | 音乐库歌词反查修复（P15）归属 | A. 客户端修：tasks.json 路径跟随实例（或遍历两个候选目录）B. 后端修：lyric 接口支持按文件名查 C. 不动，随 launchd 切标签自愈 | **A**（客户端读 `~/leyinbox-api/data/tasks.json` 与 `~/lenomusic-api/data/tasks.json` 依次尝试） | 用户纪律「不碰 launchd」，A 不碰后端；B 要后端排期；C 依赖手动操作。**注意这是唯一越出纯 UI 的修复，需工程师确认** |
| D5 | 服务端坏 gzip（P17） | A. 后端补 zlib_native.so B. 客户端 URLSession 去掉 Accept-Encoding（设 `setValue("", forHTTPHeaderField:)`）C. 都不动 | **A 为正解（后端），B 是客户端保险** | 不修则 app 内搜索/歌词全瘫（本次实测必现）；**建议 B 先落（一行代码解锁验收），A 由后端跟进** |

小决策（自行拍定，不拍板）：错误三通道拆分（§4.2）、state 中文映射表（§4.4）、队列徽标（§3.2）、序号列与副行信息合并（§4.1）、空态图形化（§4.x）、歌名/歌手文件名拆分在客户端做（§4.3）、时长 AVURLAsset 懒加载（§4.3）。

---

## 7. 视觉规格（设计令牌）

> 全部 light/dark 双值；dark 不用纯黑。命名给 CSS 变量式，SwiftUI 侧 `Color("token")`（Assets.xcassets 各建 Any/Dark 双值）或等值 `Color(nsColor:)`。accent 单色贯穿：**系统蓝**。

### 7.1 字阶（SF Pro，动态字体比例 ≈1.2）

| Token | 尺寸/字重 | 用途 | SwiftUI |
|---|---|---|---|
| `title/hero` | 20 semibold | 歌词当前行 | `.system(size: 20, weight: .semibold)` |
| `title/panel` | 17 semibold | 面板标题、歌词相邻行 | `.system(size: 17, weight: .semibold)` |
| `headline` | 15 semibold | 空态标题 | `.system(size: 15, weight: .semibold)` |
| `body/row` | 15 medium | 列表行主标题、歌词其余行 | `.system(size: 15, weight: .medium)` |
| `body` | 15 regular | 歌词普通行、说明 | `.system(size: 15)` |
| `callout` | 13 regular | 副行、次级信息、toast 正文、时长/字节 | `.system(size: 13)` |
| `caption` | 12 regular | 第三信息行、失败 error、时间标签 | `.system(size: 12)` |
| `caption2` | 11 medium | 胶囊内文字、健康条 | `.system(size: 11, weight: .medium)` |
| 数字专用 | 13 monospacedDigit | 时长、进度、序号、计数 | `.system(size: 13).monospacedDigit()` |

行高：正文/副行 1.45；胶囊/按钮内文字无行高概念按控件高居中。

### 7.2 色彩语义

| Token | Light | Dark | 用途 |
|---|---|---|---|
| `accent` | systemBlue `#007AFF` | `#0A84FF` | 可交互、选中、当前播放、进度填充 |
| `label` | `#000000`（label 系统色） | `#FFFFFF` | 主文字、当前歌词 |
| `secondaryLabel` | 系统 60% | 系统 60% | 副行、次级文字 |
| `tertiaryLabel` | 系统 30% | 系统 30% | 第三信息、空态图标、远端歌词行 50% 再乘 |
| `separator` | `#000` 8% | `#FFF` 8% | 行分割、工具条底 hairline |
| `hoverFill` | `#000` 6% | `#FFF` 10% | 行 hover |
| `selectedFill` | accent 12% | accent 18% | 行选中 |
| `windowBG` | `#FFFFFF` / windowBackgroundColor | `#1E1E1E` | 内容面板底 |
| `sidebarBG` | sidebar 材质 | sidebar 材质 | 侧栏 |
| `playerBarBG` | `.bar` 材质 | `.bar` 材质 | 播放条、工具条浮层底 |
| `success` | systemGreen `#34C759` | `#30D158` | 已完成、已下载 |
| `success.tint` | green 15% 底 | green 22% 底 | 胶囊底 |
| `warning` | systemOrange `#FF9500` | `#FF9F0A` | 取消中、errorBanner |
| `warning.tint` | orange 12% 底 | orange 18% 底 | 错误条底 |
| `danger` | systemRed `#FF3B30` | `#FF453A` | 失败、离线红点、失败 error |
| `info` | systemBlue（同 accent） | 同 | 解析/下载中胶囊、队列徽标 |
| `neutral.chip` | `#000` 6% 底 + secondary 字 | `#FFF` 10% + 同字 | 排队/已取消胶囊 |

状态色只表状态不做装饰；除 accent 外禁止彩色大面积使用。

### 7.3 间距阶梯（8pt 网格）

`2 / 4 / 6 / 8 / 12 / 16 / 20 / 24 / 32`

关键落位：工具条内边距 12（纵 8-10）；列表行纵 padding 6（52pt 行含内容）；行内元素间距 8-10；面板间 hairline 1px；空态图标-标题间距 12、标题-说明 6；toast 内边距 12×14、堆叠间距 8；歌词列水平内边距 24、行纵 padding 6。

### 7.4 圆角

| Token | 值 | 用途 |
|---|---|---|
| `radius/chip` | 9（全圆角，高 18） | 状态胶囊、已下载胶囊、队列徽标 |
| `radius/control` | 6 | 小按钮（播放/下载/重试/取消）、歌词行 hover |
| `radius/card` | 8 | errorBanner、skeleton 条 |
| `radius/overlay` | 12 | toast |
| `radius/progress` | 2 | 下载进度条（高 4） |

同层级同圆角；按钮/输入框系统默认 6-8 不强行覆写。

### 7.5 阴影与材质

| Token | 值 | 用途 |
|---|---|---|
| `shadow/1` | y2 blur 8 black 8% | bordered 小按钮 hover（可选）、skeleton |
| `shadow/2` | y4 blur 20 black 12% | toast、popover |
| 材质 | `.bar` | 播放条、工具条 |
| 材质 | `.regularMaterial` | toast 底（备选，与 shadow/2 二选一：先做纯底色+阴影，材质留 v0.2） |
| 材质 | sidebar | 侧栏（系统自带） |

### 7.6 控件尺寸表

| 控件 | 尺寸 |
|---|---|
| 搜索框 / Picker | 高 28 |
| filled 主按钮（搜索） | 高 28，圆角 6 |
| tinted 小按钮（播放/下载/取消/重试/刷新） | 高 24，圆角 6，图标 12 + 文字 12 medium |
| 播放/暂停主钮 | 32（图标 24） |
| 音量图标钮 | 22 热区 |
| Slider（进度） | 系统 small，flex 宽 |
| Slider（音量） | 80 宽 |
| 列表行 | 52（双行）/ 44（单行）/ 64（队列活跃行） |
| 侧栏行 | 28（系统默认） |
| 徽标 | 高 16 圆角 8，min 宽 16，数字 11 medium |
| 播放条 | 高 64，横内边距 16 |
| 工具条（搜索/队列/库） | 高 44-52，横内边距 12 |
| 歌词锚点 | 面板高 40-50%（取 .center） |
| 最小可点热区 | 24×24（列表行内），44×44 仅播放主钮场景放宽 |

### 7.7 CSS 变量对照（给工程师的翻译表）

```css
:root {
  --lb-accent: #007AFF;            /* dark: #0A84FF */
  --lb-label: label;               /* 系统色 */
  --lb-secondary: secondaryLabel;
  --lb-tertiary: tertiaryLabel;
  --lb-separator: rgba(0,0,0,.08); /* dark: rgba(255,255,255,.08) */
  --lb-hover: rgba(0,0,0,.06);     /* dark: rgba(255,255,255,.10) */
  --lb-selected: rgba(0,122,255,.12); /* dark: rgba(10,132,255,.18) */
  --lb-success: #34C759; --lb-success-tint: rgba(52,199,89,.15);
  --lb-warning: #FF9500; --lb-warning-tint: rgba(255,149,0,.12);
  --lb-danger:  #FF3B30;
  --lb-radius-chip: 9px; --lb-radius-control: 6px;
  --lb-radius-card: 8px;  --lb-radius-overlay: 12px;
  --lb-shadow-2: 0 4px 20px rgba(0,0,0,.12);
  --lb-player-h: 64px; --lb-toolbar-h: 48px;
  --lb-row-h: 52px; --lb-row-h-compact: 44px;
}
```

---

## 8. 文案表（全中文，人话）

| 场景 | 文案 |
|---|---|
| 搜索空态标题/说明 | 搜一首歌 / 输入歌名或歌手，回车开始；音源可在右上角切换 |
| 搜索无结果 | 没有找到「七里香」/ 换个关键词，或切换音源再试 |
| 搜索进行中 | 正在搜索：七里香 … / 依次尝试 酷我 → 酷狗 → 网易云 → QQ → 音乐库 |
| 队列 state | 排队中 / 解析中 / 下载中 / 取消中 / 已完成 / 已失败 / 已取消 |
| 队列空态 | 队列是空的 / 搜索结果里点下载，任务会出现在这里 |
| 队列失败行 | 重试按钮 + error 原文（1 行，tooltip 全文） |
| 库空态 | 音乐库还是空的 / 去搜索下载一首，或把文件放进 library 文件夹 |
| 库筛选空 | 没有匹配「xx」的歌曲 |
| toast 标题 | 下载失败 / 取消失败 / 已加入队列，完成后自动播放 / 搜索没成功 |
| 歌词未播放 | 播放后这里显示歌词 / 支持 .lrc 歌词，自动匹配当前曲目 |
| 歌词在播无词 | 这首歌没有歌词 / 纯音乐，安心听 |
| 已下载胶囊 | 已下载 |
| 播放中指示 | 播放中（队列 done 行按钮）/ 标题变蓝（结果行、库行） |
| 侧栏健康 | v0.1.0 · 5 音源 / 服务离线 |
| 排序菜单 | 按名称 / 按歌手 / 按大小 / 按添加顺序 |
| 筛选菜单（队列） | 全部 / 进行中 / 已完成 |

---

## 9. 状态覆盖矩阵（验收清单）

| 面板 | 默认 | 加载 | 空 | 错误 | 边界 |
|---|---|---|---|---|---|
| 搜索 | 空态引导 | ProgressView+源链说明 | 无结果专属文案 | errorBanner+重试 | 结果 20 条滚动；长标题截断；76s 最坏路径有反馈 |
| 音乐库 | 11 首列表 | 刷新旋转 | 空态+去搜索 | 目录不可读变体 | 拆名失败整串显示；时长读不到 --:--；筛选空 |
| 队列 | 历史列表 | —（轮询静默） | 空态+引导 | 失败行红字+重试 | 并发任务堆叠；cancelling 过渡；done 堆积排序 |
| 播放条 | 未播放占位 | 时长未加载 0:00+Slider disabled | current==nil 按钮 disabled | 离线红点（侧栏） | 拖拽乐观更新；静音切换；播完停末尾 |
| 歌词 | 三档高亮+居中滚动 | skeleton 3 行 | 未播/在播无词两态 | 接口失败静默归无词 | 手动滚动 3s 静默；多行译文；首行锚定 |

---

## 10. 落地备注（给工程师）

1. 全部规格只动 `Sources/LeyinBoxMac/` 视图层 + Store 的 lastError 拆分/health 轮询/歌词反查路径；`LRC.swift`、`API.swift` 解码层、后端不动。
2. 令牌先建 `DesignTokens.swift`（或 Assets.xcassets 色板 + 常量枚举），页面规格全部引用令牌，禁止裸数值。
3. D5 的 Accept-Encoding 保险一行：`req.setValue("", forHTTPHeaderField: "Accept-Encoding")`（API.request 内）——**先落，否则验收时搜索全瘫**。
4. 截图走查基线：`docs/screenshots/01-search-initial.png`（搜索初始）、`02-queue-panel.png`（队列空态）、`03-library-panel.png`（库 11 首）、`04-player-playing.png`（播放态）、`_tmp-error-state.png`（错误橙条旧态）、`_tmp-after-search.png`（结果行旧态）。实现后逐张对照拍新图走查。
5. 走查工具已备（`/tmp/leyinbox-shot/`，可重建）：`winlist2`（列窗口 id）、`axdump`（AX 树+坐标）、`selrow`（侧栏行选择）、`axtype`（TextField 设值+确认）、`axact`（按描述按按钮）；截图 `screencapture -x -l <windowid> out.png`。**铁律：拍盘不看**（vision 端点故障期）。

## 附：截图文件清单

正式 8 张：`01-search-initial` `01b-sidebar-health` `01c-toolbar-zoom` `01d-sidebar-bottom` `02-queue-panel`（新）`03-library-panel`（新）`04-player-playing`（新）+ 遗留 `_tmp-*` 27 张（error-state / library-panel / searching / after-search / typing-test / zzz-* / ykk-3s / lib-coords / toolbar / bottomstrip / sidebar-* / press* / probe2-window / fresh-search-* / nonsense-* / tabsearch / ykk / sidebar-after-click* 等，不删）。
