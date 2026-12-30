# 测试报告：设置窗「打开」钮 + 下载目录段瘦身（test-report-2）

- 日期：2026-12-30 19:20–19:40（本地）
- 目标：`Sources/LeyinBoxMac/SettingsView.swift`（mtime 19:20:37）；构建产物 `build/乐音盒.app` 二进制 mtime 19:20:50，验证期内未再重建（19:33 复核）
- 运行态：被测 app 实际为 pid 43897（19:25:40 起，U2/U3 在其上）与 pid 52014（19:31:43 起，U4/U5 在其上），二者同二进制；server pid 52020 @ 127.0.0.1:18080。任务书所指 pid 33395 于 19:25:40 被第三方替换（非我所为，cu.log 全程仅观察/点击类操作，无 kill）
- 范围：本轮两处增量（目录行「打开」钮；下载目录段删提示行）+ 指定回归项

## 通道声明
- U1：代码审读 + grep。
- U2/U3/U4-UI/U5-UI：Computer Use 本机通道 `~/sh/cu.sh`（apps/run/shot；对账行见 `~/.cache/cu.log`，11:25:25Z–11:3x:xxZ 段，即本地 19:25–19:3x；每次 run 均有 `QUIET: clean/restored` 对账行）。
- API/终态：curl + python3。

## 裁决：FAIL —— 1 项回归（「当前下载」徽章消失），其余逐项通过

## 逐项结果

### U1 代码审读 — PASS（附回归标注）
- 打开钮渲染条件 `if d.available`（SettingsView.swift:100-105）✓；`NSWorkspace.shared.open(URL(fileURLWithPath: dir.path))`（:139-141）✓。
- 旧提示行「新歌下到这里…」全仓 grep 命中 0 ✓。
- 删除钮条件 `d.key != "main" && d.key != store.downloadKey`（:106-111）未变 ✓。
- ⚠️ 「除上述两处外无其它行为改动」不成立：上一轮代码（`docs/test-report.md:58` 引 `SettingsView.swift:103-107`）在 `d.key == store.downloadKey` 行渲染「当前下载」徽章，现文件中该徽章视图已消失、无替代物；实机截图同证（见 U2）。

### U2 设置窗 main 行 + 打开钮实点 — 打开钮部分 PASS / 徽章部分 FAIL
- AX 全量树（`test-evidence2/leyin-settings-full.txt`，pid 43897，19:30）：main 行 `8 button 打开`、无「删除」钮 ✓。
- 实点「打开」(id 8) → 访达出 `Window: "library"`，文件 URL 逐条指向 `…/LeyinBox/library/…`（`test-evidence2/leyin-finder1.txt` 行 4/45/54/63）✓；⌘W 已关（复查仅剩 Desktop 窗）✓。
- ⌘W 后复查访达窗清单只剩 Desktop ✓。
- ❌ 「当前下载」徽章未在 main 行出现（AX 树 + 截图 `test-evidence2/U2_settings_no_badge.png` 均无该字样）——与「徽章仍在」验收不符，属本增量引入/伴生的回归。

### U3 下载目录段瘦身 + 选择… 面板无损 — PASS
- 段内仅标题+「选择…」+一行路径：AX 树无「新歌下到这里」字样（`grep -c` 于全量 dump = 0）；截图目视确认一行式版式 ✓。
- 实点「选择…」→ NSOpenPanel 含 `设为下载目录`（prompt）与 Cancel（`test-evidence2/leyin-openpanel.txt`，判定 `PROMPT设下载:true CANCEL:true`）；点 Cancel 后 `AFTER_CANCEL_PANEL_GONE:true / SETTINGS_ALIVE:true`，现场无损（指针此后保持 main，见 U6）✓。

### U4 非-main 目录行按钮形态回归 — PASS（一处交互注记）
- `POST /api/library/dirs path=/tmp/leyin-u4-test` → 200 `{"ok":true,"dir":{"key":"d3",…,"count":0}}`。
- 刷新后 AX 树 + 截图（`test-evidence2/leyin-settings-5.txt` 行 15-17；截图 d3 行）：d3 行同时有 `打开`+`删除`、无徽章 ✓；对照 d1 行（当前下载时）无删除钮、main 行始终无删除钮，与代码条件一致。
- 实点 d3 行「打开」→ 访达 `Window: "leyin-u4-test"`（`test-evidence2/leyin-finder2.txt`）✓；⌘W 已关（复查仅剩 Desktop）✓。
- 清理：`POST /api/library/dirs/remove key=d3` → `{"ok":true,"key":"d3"}`；`rmdir /tmp/leyin-u4-test` 成功 ✓。
- 注记（非本增量问题）：设置窗不随外部 API 登记自动刷新，需经曲库面板/刷新钮触发（既有行为，本轮代码未触及刷新链）。

### U5 音效预设回归 — PASS
- UI 实点「原音」→ `GET /api/fx/preset` = `preset:0 原音`；UI 实点「重低音」→ `preset:1 重低音`（点击即达服务端，链路活）。
- 直接 `POST /api/fx/preset preset=1` → HTTP 200 ✓；终态 fx=1 重低音 ✓。

### U6 现场对账 — PASS（附干扰披露）
- 结束时：指针=main、服务端 dirs 仅 main(35 首)、fx=1 重低音（三条 curl 实证，19:36 后）✓；我开的两个访达窗均已 ⌘W 关（复查仅 Desktop）✓；`/tmp/leyin-u4-test` 已删 ✓。
- 披露：验证期间有并发会话改动本实例——19:28-19:32 间第三方登记 `lb-badge-dl`(键 d1)/`lb-badge-plain`(d2) 并把下载指针切到 d1、app 两次重启（33395→43897@19:25:40→52014@19:31:43）。其后续自行撤销登记并复位指针=main（终态系其清理结果，非我所为）。其 `/tmp/lb-badge-dl`（2 个 flac）与 `/tmp/lb-badge-plain` 残目录仍在盘上，非我创建，未动。

## 证据清单（docs/test-evidence2/）
- `U2_settings_no_badge.png` — 设置窗实机截图（main 行 打开·无徽章·无删除；d3 行 打开+删除；下载目录段一行式）
- `leyin-settings-full.txt` / `leyin-settings-5.txt` — 设置窗 AX 全量树（前后两态）
- `leyin-finder1.txt` / `leyin-finder2.txt` — 访达实开窗口内容（库目录 / u4 测试目录）
- `leyin-openpanel.txt` — NSOpenPanel AX 快照（prompt/Cancel）
- 通道对账：`~/.cache/cu.log` 11:25:25Z–11:36Z 段

## 未验证 / 阻塞
- 无（全部清单项均已实跑；U1 徽章项与 U2 徽章子项为「已跑实、判不通过」）。

## 结论
两处增量本身（打开钮渲染+实开 Finder；提示行删除+面板无损）与其指定回归（U4/U5/U6）全绿；唯一不通过项为「当前下载」徽章消失——违反「其余一切保持不变」承诺，需实现侧定夺：恢复徽章（上轮 :103-107 逻辑）或明示该删除为有意设计并改规格。
