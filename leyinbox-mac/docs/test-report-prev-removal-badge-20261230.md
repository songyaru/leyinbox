# 乐音盒「音乐库多目录 + 下载目录指针」独立验收报告

- 日期：2026-12-30（验收执行窗口 18:58–）
- 验收对象：bundle `/Users/syr/jobs/searchMusic/leyinbox-mac/build/乐音盒.app`（app pid 31675），API http://127.0.0.1:18080，数据家 `~/Library/Application Support/LeyinBox`
- 验收人：独立测试（与实现者无关）
- 方法：代码审读（A6/A7/A8）+ curl API 实链（A1–A5）+ CU 实机走查（A9）

## 结论

**PASS** — A1–A9 九项全过，逐项见下。两条非失分备注（A4 主库 404 属设计语义；A9 音效预设被通道杂散发改 1→0 已当场复原为 1）。

## A1 health 含 download_dir/download_key 且与指针 json 一致 — PASS

- 19:01:47 `GET /api/health` → 含 `download_dir`/`download_key` 两字段（keys contain: True/True）。
- 空指针基线：`data/download_dir.json` = `{"path":"","key":"main"}`，health 回报 `download_dir == library_dir`、`download_key == main` → 一致规则判定 PASS（一致性脚本输出 `A1 consistency: PASS`）。
- 证据：`docs/test-evidence/A1_health.json`、`docs/test-evidence/A1_pointer.json`

## A2 切到 /tmp/lb-acc-verify → 200 且 dirs 出现该行 — PASS

- 19:01:51 `POST /api/config/download-dir path=/tmp/lb-acc-verify` → **HTTP=200** `{"ok":true,"key":"d1","path":"/private/tmp/lb-acc-verify"}`（realpath 归一为 /private/tmp，属设计行为）。
- health 随之变：`download_dir=/private/tmp/lb-acc-verify`、`download_key=d1`。
- 指针落盘：`{"path":"/private/tmp/lb-acc-verify","key":"d1"}`。
- `GET /api/library` dirs 出现 d1 行：`{'key':'d1','name':'lb-acc-verify','path':'/private/tmp/lb-acc-verify','available':True,'count':0}`（main 行 35 首不变）。
- 证据：`docs/test-evidence/A2_switch.json` `A2_health.json` `A2_pointer.json` `A2_library.json`

## A3 当前下载目录键拒删 → 409 — PASS

- 19:01:57 `POST /api/library/dirs/remove key=d1` → **HTTP=409** `{"ok":false,"error":"download_dir","message":"「d1」是当前下载目录，先换到别的目录再删","hint":"设置 → 下载目录"}`（message 含「当前下载目录」）。
- 证据：`docs/test-evidence/A3_remove.json`

## A4 回落主库 200/key=main + 指针解锁后删目录 200 — PASS

- 19:02:06 `POST /api/config/download-dir path=<主库>` → **HTTP=200** `{"ok":true,"key":"main","path":"…/LeyinBox/library"}`；health 回落 `main`；指针 json 回落 `{"path":"","key":"main"}`（回落 = 清空 path 而非写死主库，与「空指针=主库」语义一致）。
- 指针离开后 `dirs/remove key=d1` → **HTTP=200** `{"ok":true,"key":"d1"}`（A3 的 409 解锁，逃生舱可用）。
- 备注（非失败项）：字面再删 `key=main` → 404 `dir_not_found`——主库按设计不入 g_dirs 注册表（`library_dirs.leno` 头注「主库不算 d 目录，key=main 由 handler 侧直接给」），UI 对 main 行也不出删除钮，故 main 无「从库里移除」一说；验收清单该句按「解锁后删测试目录→200」口径判定。
- 证据：`docs/test-evidence/A4_switch_main.json` `A4_health.json` `A4_pointer.json` `A4_remove_d1.json` `A4_remove_main.json`

## A5 指针落盘持久化（杀 server 重拉）— PASS

- 19:02:22 切回 d1（`/tmp/lb-acc-verify`，重新自动登记 d1），盘上指针 `{"path":"/private/tmp/lb-acc-verify","key":"d1"}`；`kill 42430`（仅 server 子进程，app 未动）。
- 19:02:24 supervisor 自动重拉（`supervisor.log`：`19:02:22 restart #1 after exit code=15` + `19:02:24 spawned pid=6700`）。
- 重启后 health：`download_dir=/private/tmp/lb-acc-verify`、`download_key=d1`、`uptime_sec=1` → 指针跨重启存活；`init_download` 启动归一使 d1 仍在登记册（GET /api/library dirs 含 d1 行）。
- 19:02:xx 验毕已切回 main：`{"ok":true,"key":"main",…}` HTTP=200，health `download_key=main`。
- 证据：`docs/test-evidence/A5_switch_test.json` `A5_kill_at.txt` `A5_pointer_before.json` `A5_health_after.json` `A5_pointer_after.json` `A5_supervisor_log.txt` `A5_server_log.txt` `A5_revert.json`

## A6 零迁移语义代码审读 — PASS

- 快照固化：`tasks.leno:119` submit 时 `job = {id, ref, src, base, libdir: g_lib, lyric, row}` —— libdir 按提交时刻 g_lib 烘进 job。
- 落盘只用 job 快照：`dl_core.leno:229` `libdir = _str(job.get("libdir",""))`；`find_local/finalpath/outpath/lrcout` 全部拼该 job libdir（dl_core 237-301），绝不读全局。
- 管理线程更指针只改落盘处：`tasks.leno:404-409` `cmd=="set_download_dir"` 分支仅 `if p != "" { g_lib = p }` + print——无 move/copy/删除任何文件。
- 端点零搬运：`api.leno h_download_dir_set`（810-828）只做 `use_as_download`（校验+登记+落盘指针）+ 通道通知；`library_dirs.leno use_as_download`（393-424）只写 `download_dir.json`。全链无文件搬运代码。
- 启动归一不搬运：`library_dirs.leno init_download`（361-389）目录缺失/登记失败 ⇒ 静默回落主库。
- 证据：上述行号（可复核 `app/tasks.leno`、`app/dl_core.leno`、`app/api.leno`、`app/library_dirs.leno`）

## A7 防误删双端防护 — PASS

- 服务端：`api.leno:795-800` `h_library_dirs_remove` 前置拒删 `if key != "main" and ldirs.effective_key() == key → fail("download_dir", 409, "…是当前下载目录，先换到别的目录再删")`（实链 A3 已证生效）。
- 客户端：`SettingsView.swift:103-107` 目录行 `d.key == store.downloadKey` 时显示「当前下载」徽章；`:108-113` 删除钮仅 `d.key != "main" && d.key != store.downloadKey` 时出现——当前下载目录在 UI 上无删除入口，服务端 409 兜底。
- 删除弹框文案：`SettingsView.swift:141-150` informativeText=「歌不会被删，只是不再显示在库里。」（按钮 去掉/取消），符合「只说歌不会被删」规格。

## A8 旧符号清除 — PASS

- `grep -rE "libraryDirOverride|promotesSuspended|detachForLibrarySwitch|relaunchAfterLibrarySwitch|LibMigration|switchLibraryDir" leyinbox-api/app/` → exit=1（无匹配）。
- 同 grep 在 `leyinbox-mac/Sources/LeyinBoxMac/` → exit=1（无匹配）。

## A9 UI 实机走查（CU 通道，屏幕已解锁）— PASS（含一条通道杂散发记录）

通道声明：实机项全部走 cu.sh 本机 CU runtime（`~/sh/cu.sh` 调用落 `~/.cache/cu.log` 各行；runtime 版本 2.3.5；窗口按 12-30 实证用 `window-<n>.instance-<uuid>` 钉住，App=乐音盒 pid 31675 全程未动）。System Events 通道用于 CU AX 不可达时的对话框读取/点击。

1. 齿轮→设置窗入口：主窗 AX 元素 68 `button 齿轮形状 Help:设置`；点开后的设置窗截图四段版式完整（API 服务 / 下载目录（选择…+路径+「新歌下到这里；进行中的任务 continu…原文」说明行) / 音乐库目录（添加目录…+目录行） / 音效预设 7 行）。且先经关闭钮（元素 17）关掉再齿轮重开，入口闭环。证据：`A9_settings.png` `A9_settings_reopened.png` `A9_mainwindow_full_ax.txt`
2. 下载目录选择…→NSOpenPanel：钉住 Open 窗（window-32321）AX 树实证 `484 button 设为下载目录, ID: OKButton` + `483 button Cancel` + 面板初始目录=当前下载目录（where popup Value: library）。点 Cancel 后窗口清单只剩 Settings+主窗，health/指针零变化（`download_key=main`、指针 `{"path":"","key":"main"}`），取消不伤现场。证据：`A9_openpanel_win_ax.txt` `A9_after_cancel_wins.txt` `A9_settings_full_ax.txt`
3. 目录行徽章/删除钮规则（19:05 全量树+截图，d1 在册时）：main 行显示「当前下载」徽章+35 首、无删除钮（整窗唯一 `button 删除` 落在 d1 行）；d1 行（非当前下载）有删除钮、无徽章——与「非main非当前显示删除钮/当前下载徽章」逐条吻合。证据：`A9_settings.png` `A9_settings_full_ax.txt`
4. 删除弹框金色路径：d1 行点「删除」→ System Events 实读 `DIALOG: alert | 从音乐库去掉这个目录？ | 歌不会被删，只是不再显示在库里。 BUTTONS: 取消去掉`——文案与规格逐字一致；点「去掉」→ 服务端 `GET /api/library` 只剩 main（dirs/remove 200），设置窗截图 d1 行消失、main 徽章保留。证据：`A9_settings_final.png` + 上文输出快照。
5. 通道杂散发记账（非被测缺陷）：CU 的「后台点击→焦点恢复」尽力而为机制在本会话出现过误投递痕迹——19:09 弹框出现后未经点击被通道侧事件关闭（服务端 d1 未删，证明走的是取消路径），且 fx_prefs.json mtime=19:10 记录到预设被杂散发击从中途状态 1→0（当时唯一 fx 点击源为通道）。已恢复为 1（重低音，HTTP 200 `{"ok":true,"preset":1,"name":"重低音"}`），与本轮开始前 server.log 启动回显一致。列入已知通道坑（focus_restore_failed/menu_order_window_retargeted 同族）。

## 总裁决：PASS

A1–A9 全部通过。无阻塞项。两条非失分项备注：
- A4 备注：`dirs/remove key=main` 返回 404（主库按设计不入注册表，UI 亦无删钮），409 逃生舱语义（解锁后删测试目录 200）已实证。
- A9 备注：CU 通道杂散发改动了全局音效预设（1→0），已当场恢复 1；属已知通道机制坑，非 app 缺陷。

运行态终态（对账）：health `download_key=main`、`library_dirs.count=0`（与验收开始时一致）；指针 json `{"path":"","key":"main"}`；`/tmp/lb-acc-verify` 已删（空目录，trash-put 不可用走 rm -rf 授权内）；主库 93 条目未动；d1 登记已由金色路径 UI 删除清除（唯一一次 dirs/remove 200 即该操作）；fx 预设=1 重低音；设置窗保持打开（与验收开始时同态）。

## 痕迹清单（本轮自建→清理状态）

| 痕迹 | 处置 |
|---|---|
| /tmp/lb-acc-verify（空测试目录） | 已删（rm -rf，19:16:12） |
| /tmp/lb-sample.txt（sample 采样件） | 已删（19:16:12） |
| 服务端 d1 登记条目 | 已由 UI 删除路径清除（19:14:49，dirs 只剩 main） |
| 指针切换往返（main→d1→main→d1→main） | 回落 main，与验收开始前等值 |
| fx 预设 1→0（通道杂散发） | 已恢复 1（19:16:12，HTTP 200） |
| docs/test-evidence/A9_*、A1–A5 证据文件 | 留存作报告证据，不删 |

## 验证方式对账

- A1–A5：curl 实链，form 走 `--data-urlencode`，JSON 判读 `python3 -c`；输出快照全文字化到 `docs/test-evidence/A{1..5}_*.json/txt`。
- A6/A7/A8：代码审读（`sed/grep` 行号引用，两份源码树），grep 双树 exit=1 无匹配。
- A9：cu.sh 本机通道（launch→apps→run×N 均落 `~/.cache/cu.log`；截图落 `docs/test-evidence/A9_settings.png / A9_settings_reopened.png / A9_settings_final.png / A9_openpanel_win_ax.txt / A9_alert_win_ax.txt` 等），弹框读取/点击一次走 System Events（CU AX 对 app-modal 窗不可达时兜底，12-30 已记该坑）。

