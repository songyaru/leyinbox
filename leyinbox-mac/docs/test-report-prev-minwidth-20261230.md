# 测试报告 — 窗口最小宽度钳制修复（侧栏挤压）

**目标**：/Users/syr/jobs/searchMusic/leyinbox-mac（build/乐音盒.app，Info.plist 0.2.0，本次全量 clean 重建产物）
**改动**：Sources/LeyinBoxMac/LeyinBoxMacApp.swift 第 15–18 行，minWidth = LBSize.sidebarMin + LBSize.contentColumnMin + LBSize.detailMin + 10
**裁决**：**passed**（A1–A4 全部通过）

## 观察结果

- **A1 代码核对 — passed**
  LeyinBoxMacApp.swift L17 表达式为 `LBSize.sidebarMin + LBSize.contentColumnMin + LBSize.detailMin + 10`；DesignTokens.swift L205/209/210 = 300/482/208 → 合计 1000。`rm -rf .build` 后 `swift build -c release` + `./build.sh` 全量构建 exit 0，0 error，0 warning（日志 /tmp/leyinbox-clean-build.log）。

- **A2 最小宽度钳制 — passed**
  AppleScript（System Events, process "LeyinBoxMac", window 1）`set size to {960, 620}` → 回读 **{1000, 658}**（宽度钳制在 1000 生效；height 658 = minHeight 620 + 标题栏 chrome）。旧版会接受 960。

- **A3 侧栏不挤压 — passed**
  窗口置 {100,100}、frontmost 后区域截图 `docs/test-evidence/A3-minwidth-1000.png`（2x Retina 2000×1316）。像素测量（Swift/CGContext）：侧栏→内容分隔边 y=200/300/600 三行均止于 **x=418px = 209pt ≥ 208pt**；选中高亮框右缘止于 **x≈395px**，不越 418 分隔条。组标题「音乐库」及 搜索/音乐库/下载队列 三行齐全；底部健康胶囊「v0.1.0 · 5 音源」完整；播放条（封面/未播放/进度/时间/播放钮/音量）完整。

- **A4 无行为回归 — passed**
  经 AXOutline（window→group→splitter group→scroll area→outline）`set selected` 依序切换 音乐库（row 3）→ 下载队列（row 4）→ 搜索（row 2）。截图 `docs/test-evidence/A4c-2-library.png` / `A4d-3-queue.png` / `A4e-4-back-search.png`：三页内容列均正常渲染、无溢出（库页头控件簇 + 列表行；队列页「下载队列 共123项」+ 状态胶囊；搜索页空态与初始一致）。全程进程 pid 34807 存活、窗口尺寸恒 1000×658。

## 备注 / 非阻塞

- 早期一轮用坐标 `click at` 点击时抖音窗口抢了前台，点击落到抖音导航（纯浏览性点击，无副作用）——该轮截图（A4-2/A4-3）作废，非被测缺陷；改用 AXSelected 路径重做，干净通过。后续实机项应优先 AX 动作而非坐标点击。
- 通道：AppleScript/osascript + screencapture -R + Read 读图（符合任务书约定）。

## 证据

- docs/test-evidence/A3-minwidth-1000.png（最小宽度全景）
- docs/test-evidence/A4c-2-library.png / A4d-3-queue.png / A4e-4-back-search.png（section 切换）
- /tmp/leyinbox-clean-build.log（clean 全量构建，0 error/0 warning）

---

## 验收轮：设置窗 API 地址显示局域网 IP（2026-12-30 09:30）

**目标**：build/乐音盒.app 二进制 mtime 09:27:52（SettingsView.swift 09:27:42 之后），运行进程 PID 44478 启动 09:27:53 —— 实机跑新构建。非 git 仓库，文件核对按目测+grep。

**裁决：passed**

- **A1 代码核对 passed**：SettingsView.swift:74-78 lanHost 双 guard 回退 127.0.0.1；:92 trim 先于 :93 hasPrefix；getifaddrs 遍历取 AF_INET + getnameinfo 数字格式化（:98-114）。局域网 IP 逻辑仅存在于 SettingsView.swift（grep 全 Sources 仅命中该文件）；Store.swift:109 apiBase 与 APISupervisor.swift:19 healthURL 仍为 127.0.0.1 环回。
- **A2 实机显示 passed**（通道：AppleScript System Events 开设置窗 + screencapture -x -R 区域截图 + Read 读图，按任务书约定）：截图像素级显示 `192.168.0.113:18080 · 音箱共用`。交叉验证：`route -n get default` → interface en1；`ifconfig en1` → inet 192.168.0.113，与截图一致。证据：docs/test-evidence/lanip-01230/settings-window.png（截区 760,299,400,450）。
- **A3 无回归 passed**：同一截图内「运行中 · 外部实例」+绿点、自动拉起开关（开态）、音效 7 行（原音/重低音[选中]/夜间/人声清晰/温暖/现场感/动态平衡）渲染完整；主窗截图渲染正常（docs/test-evidence/lanip-01230/main-window.png）；验收动作后 pgrep 确认 PID 44478 存活。

---

## 验收轮：音源筛选下拉点选失效修复（LBSourcePicker 原生 Picker）——2026-12-30 15:40–16:10

**目标**：/Users/syr/jobs/searchMusic/leyinbox-mac build/乐音盒.app（Info.plist 0.2.0）；后端 com.leyinbox.api :18080 /api/health ok（curl 实抄）
**改动**：SearchToolbarView 音源筛选（LBMenuPill 自拼 Menu）→ LBSourcePicker（原生 Picker.menu，键值对，selection 存 key），Components.swift + SearchPanel.swift 调用点；音乐库排序/队列筛选 LBMenuPill 保持不动
**通道**：本机 CU runtime（~/sh/cu.sh launch/apps/run/shot；~/.cache/cu.log 实抄 16:00–16:10 本地行段与下述时间戳对应）；node_repl MCP 通道本轮不可用（「Turn is no longer active」×3 含 reset 仍死），改道 cu.sh 属既定兜底
**总裁决：passed**（A2–A7 全过；A1 按任务书指定命令 sh build.sh 口径 0 error 0 warning 通过——既有告警另记台账 L1 非阻断）

### 逐项

- **A1 构建新鲜度 — passed（含台账 L1）**
  `sh build.sh` exit 0、0 error 0 warning（缓存命中 0.18s 完成）；独立 scratch 冷构建 exit 0/0 error 但 2 条既有 warning（SettingsView.swift:111 `'init(cString:)'` deprecated，日志 /tmp/lb-coldbuild.log，与音源修复无关）。
  同源：运行进程 txt 映射 = bundle 内产物路径（lsof 实抄）；pid 23893（15:53:05 启动）加载的是 .build/release 15:53:03 链接产物 md5 `8c44c75c…`（= 我 15:53:54 重建字节级相同）；pid 34792（16:00:17 启动）= 磁盘产物 md5 `8c2bcb72…`（15:56:50 重建，含同份 LBSourcePicker——strings 实抄符号在位，toolbar 源文件 15:52:50/51 后未再改）。行为证据跨这两个二进制都成立（见逐项）。
  注：验证过程本身也执行过一次 `sh build.sh`（rm -rf+cp 换 inode）；运行中的进程随后被环境所有者重启数次（见 L2），终态 pid 34792 与磁盘产物 inode 一致。

- **A2 音源菜单点选生效 — passed**（pid 23893 构建，15:54–15:55）
  点击 toolbar 控件实抄 `76 pop up button Description: 音源, Value: 全部`（修复后端 AX 形态即原生 Picker）；弹出菜单实抄 6 项 `全部/酷我/酷狗/网易云/QQ/音乐库`（docs/test-evidence/lb-ax-menu.txt）；点「酷我」后 runtime 实抄 `PICKER=pop up button Description: 音源, Value: 酷我`——标签即时刷新、action 派发成功（原 bug 核心症状消解）。截图 docs/test-evidence/A2A3-kuwo-picked-search.png（1000×658 真实窗口）。

- **A3 单源过滤真生效 — passed**（docs/test-evidence/lb-ax-kuwo-search.txt）
  setValue「晴天」+Return 后 runtime 实抄头 `结果 20 首 · 音源：酷我`；副行无源标签（同首轮对照：单源 mode `周杰伦` / `刘瑞琦 · 再次寻找周杰伦` 无 `· 酷X` 后缀；且出现 `FLAC · 52.83 MB` 尺寸位而非源标签——单源特征符）。

- **A4 切回「全部」重搜 — passed**（31754 与 34792 两构建各验一次）
  重开 Picker → 选「全部」→ 实抄 `V1=pop up button Description: 音源, Value: 全部`；⌘R 重搜：头 `结果 20 首 · 音源：全部` 保持/重现，` · 酷狗|酷我|网易云|QQ` 计数 17；副行源标签实抄 `25 text FLAC · 52.83 MB · 酷我`（docs/test-evidence/lb-ax-all2.txt、lb-ax-final2.txt）。⌘R 按压另做非破坏对照：头不变、pid 不变（31754 实抄）。截图 docs/test-evidence/A4-all-source-with-tags.png（1000×658）。

- **A5 菜单勾选态 — passed**（docs/test-evidence/lb-ax-a5final.txt）
  菜单 (selected) 标记跟随当前值：value=酷我 时重开实抄 `menu item (selected) 酷我`；恢复 value=全部 后重开实抄 `menu item (selected) 全部`（OPEN2_ITEMS 全 6 项行实抄）。另见台账 L3 对 LBMenuPill 勾选态的差异说明。

- **A6 无回归（LBMenuPill 保持工作）— passed，两处已恢复**
  ① 音乐库：实抄页头 `24 menu button 按名称, ID: chevron.down` → 打开菜单 3 项 `按名称/按大小/按添加顺序` → 点「按大小」→ 实抄 `PILL_AFTER=["menu button 按大小"]`（lb-ax-lib-size.txt，截图 A6a-lib-sorted-by-size.png 1000×658）→ 恢复按名称：实抄 `RESTORED=["menu button 按名称"]`。
  ② 队列：实抄头 `下载队列 共 126 项` + `menu button 全部` → 切「进行中」→ 实抄 `PILL_AFTER_IG=["menu button 进行中"]` → 切「已完成」→ 实抄 `PILL_DONE=["menu button 已完成"]`（lb-ax-queue-done2.txt，截图 A6b-queue-filtered-done.png 1000×658）→ 恢复「全部」：实抄 `PILL_RESTORED=["menu button 全部"]` + 头 `共 126 项`（lb-ax-queue-restored.txt）。终态音源 Picker 保持「全部」（实抄 FINAL_PICKER）。

- **A7 探针残留清扫 — passed**
  grep 六关键词 × Sources/LeyinBoxMac/*.swift 零命中（exit 1）；/tmp/lbprobe.log 不存在（ls 实抄）。

### 问题台账（非阻断）

| # | 级别 | 描述 | 证据 |
|---|------|------|------|
| L1 | 既有/低 | 冷构建暴露 2 条 warning：SettingsView.swift:111 `'init(cString:)'` deprecated（与修复无关，属既有代码告警）。任务书指定命令 `sh build.sh` 口径下 0 warning 成立（缓存命中不重编）；若要求「任何冷路径 0 warning」则不成立——待 Leader 定口径。 | /tmp/lb-coldbuild.log |
| L2 | 环境级 | 验收窗口内 app 被**外部会话**改源码并迭代：Store.swift/APISupervisor.swift 编辑（~15:55–56，与音源修复无关）、重建 15:56:50（md5 8c2bcb72）、pid 链 23893→29578→31754→34792 重启（15:58:02/16:00:17，无崩溃报告=体面重启）。A2/A3 证据取自 15:53 修复构建；A4–A6 证据取自 15:56 构建，两版含同一份 toolbar 修复（文件未再改）。请 Leader 与该会话确认归属（疑为修复棒的收尾迭代）。 | ps/lsof/md5/stat 实抄；本文「目标」节 |
| L3 | 观察/低 | 队列 LBMenuPill 重开时菜单曾出现 (selected) 落在「已完成」而标签为「全部」——该 pill 菜单勾选态是**上次高亮记忆**而非当前值（LBMenuPill 组件既有行为，非本次改动、派发链路实抄无恙）；原生 Picker 勾选态则如实跟随当前值（A5 实抄）。人工走查时勿把前者误读为失配。 | lb-ax-qmenu.txt 对照 lb-ax-a5final.txt |

### 通道对账

~/.cache/cu.log 实抄 16:00–16:10 本地（UTC 08:00–08:10）run/shot 行段，与上述时间戳一致；截图 4 张均 1000×658 真实窗口像素（sips 实抄），非 64×64 空白特例。node_repl MCP 通道本轮不可用（三次含 reset 均「Turn is no longer active」），实机项全部经 cu.sh 本机通道完成。
