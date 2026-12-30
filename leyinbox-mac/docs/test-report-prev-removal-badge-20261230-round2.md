# 乐音盒「目录行去掉当前下载徽章」独立验收报告

- 日期：2026-12-30
- 验收对象：`/Users/syr/jobs/searchMusic/leyinbox-mac/build/乐音盒.app`（build.sh 生产构建；本轮拉起实例 pid 43897 → 重启后 52014），API http://127.0.0.1:18080，数据家 `~/Library/Application Support/LeyinBox`
- 改动范围：`Sources/LeyinBoxMac/SettingsView.swift` librarySection 目录行删掉 `if d.key == store.downloadKey { Text("当前下载") … }` 徽章；删除钮判定 `d.key != "main" && d.key != store.downloadKey` 保留
- 验收人：独立测试（与实现者无关）
- 上一轮报告归档：`docs/test-report-prev-removal-badge-20261230.md`

## 结论

**PASS** — A1–A5 五项全过，逐项见下。一条非失分备注（实机截图首次被前台 Qoder 窗遮挡，置前后重截成功；该 app 窗对非捕获客户端会正常入镜，无需走 DebugShot 通道）。

## A1 设置窗可达 — PASS

- 现场有旧实例（pid 33395/34149）→ `osascript quit`（bundle id `com.leyinbox.mac`）干净退出 → `open build/乐音盒.app` 重拉，`/api/health` 200（uptime_sec=0，version 0.1.0）。
- Cmd+, 打开设置窗：System Events 返回 `name of every window` = `乐音盒 Settings, 乐音盒`。窗口 bounds pos=760,248 size=400,719（AX 实测）。
- 音乐库目录区非空态渲染：AX 树含「音乐库目录」标题 + 三行目录（main / lb-badge-dl / lb-badge-plain）+「添加目录…」「选择…」钮。截图同证。
- 证据：`docs/test-evidence/badge-axdump2.txt`（全树 36 元素）、`docs/test-evidence/badge-settings-window2.png`（全窗截图）

## A2 「当前下载」徽章消失 — PASS

- 场景：本轮特意构造 **非 main 的当前下载目录**（`POST /api/config/download-dir path=/private/tmp/lb-badge-dl` → `{"ok":true,"key":"d1"}`；health 回显 `download_key=d1`），使徽章判定 `d.key == store.downloadKey` 命中的那一行真实存在——若徽章代码还在，该行必出现「当前下载」文字。
- 设置窗全树 grep：`grep -c 当前下载 docs/test-evidence/badge-axdump2.txt` → **0**（badge-axdump.txt 首次 dump 同为 0）。
- 该下载目录行（/private/tmp/lb-badge-dl · 2 首）在截图中只有路径+首数+打开钮，无徽章。
- 加强证据：编译产物零残留 `strings …/MacOS/LeyinBoxMac | grep -c 当前下载` → **0**（旧文案连常量都进不去）。
- 证据：`docs/test-evidence/badge-axdump2.txt`、`docs/test-evidence/badge-settings-window2.png`、`docs/test-evidence/badge-axdump.txt`（首次 dump，仅 main 行时也已 0 命中）

## A3 目录行其余元素完好 — PASS

- 每行路径 + 首数（AX static text val）：
  - main：`/Users/syr/Library/Application Support/LeyinBox/library` + `35 首`（axdump2 行 13/15）
  - 当前下载目录 d1：`/private/tmp/lb-badge-dl` + `2 首`（行 16–18；行 16 的 pos 与下载区文本复用系 AX 取值怪癖，路径文本真实渲染见截图）
  - 登记目录 d2：`/private/tmp/lb-badge-plain` + `0 首`（行 19/22）
- 可用目录「打开」钮：AX 钮计数逐行核对——main 行右缘 1 钮（pos=1108,547）、d1 行 1 钮（pos=1108,588）、d2 行 2 钮（pos=1076,629 + 1108,629）。截图清晰标出三行均见「打开」字样。
- 证据：`docs/test-evidence/badge-axdump2.txt` 行 13–22、`docs/test-evidence/badge-settings-window2.png`

## A4 删除钮规则不变 — PASS

真值表三格全覆盖（本轮构造的 d1/d2 使非-main、非-下载行存在）：
- main 行：无「删除」（AX 钮仅 1 个，截图同证）——`d.key == "main"` 挡下。
- 当前下载目录行（d1，非 main）：无「删除」（钮仅 1 个）——`d.key == store.downloadKey` 挡下。改徽章钮没误伤该判定。
- 普通登记行 d2：有「删除」钮（AX 钮 2 个：打开+删除）。
- 实机点击链：AXPress d2 行「删除」钮（按坐标 1108,629 定位）→ **NSAlert 出现**（窗 subrole=AXDialog，按钮 `取消/去掉`，文案「从音乐库去掉这个目录？/歌不会被删，只是不再显示在库里。」）→ 点「取消」→ 弹框消失、`GET /api/library` 仍含 d2（dirs=[main,d1,d2,d3]）——**未真删**。
- 证据：`docs/test-evidence/badge-axdump2.txt` 行 14/17/20/21；弹框内容经 System Events 枚举实录（本文引用+下方验证输出，落盘于本会话执行记录，弹框窗 AX 属性：`subrole=AXDialog | desc=alert`）

## A5 Sources 全文件无残留 — PASS

- `grep -rn 当前下载 …/Sources/` → 仅 2 条命中，均为 `///` 注释，无 UI 文案：
  - `Sources/LeyinBoxMac/SettingsView.swift:69` — `/// 删除只退列表不删文件；当前下载目录不给删（服务端也拒兜底）。`
  - `Sources/LeyinBoxMac/Store.swift:285` — `/// 当前下载目录真相：health 回显优先，离线回落本地默认值`
- 两条为描述性注释（描述行为本身），按任务书「注释不算」判 PASS，原文照录如上。
- 编译产物 `strings` 0 命中（见 A2）。

## 验证方式声明（逐实机项）

- A1 拉起/退出：`pgrep` + `osascript quit` + `open build/乐音盒.app` + `curl /api/health`（本机 shell 通道）。
- A2/A3/A4 设置窗走查：约定通道 **osascript System Events**（任务书约定，非 cu.sh）——窗枚举、entire contents 全树 dump 落盘、按坐标 AXPress 删除钮、NSAlert 钮枚举与点击。截图通道 `screencapture -R<窗口bounds>`。本轮未走 cu.sh/~/sh/cu.sh，无对应 cu.log 行；CU 痕迹对账以本会话 System Events 调用实录 + 落盘 dump/截图时间戳为准。
- A5：本机 grep + strings。

## 现场清理

- 本轮登记的 d1/d2 已 `POST /api/library/dirs/remove` 撤掉；下载指针切回 main（`download_key=main` 复验）。预存的 d3 `/private/tmp/leyin-u4-test` 非本轮登记，未动。
- 空临时目录 /tmp/lb-badge-* 已 rmdir。

## 未验证清单

- 无未验证项。备注：首次窗口截图拍到前台遮挡窗内容（非 app 渲染缺陷），置前后重截干净（`badge-settings-window2.png`）；`badge-settings-window.png` 留档系遮挡版，不作证据引用。
