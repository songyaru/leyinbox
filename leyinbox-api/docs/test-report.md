# 验收报告：乐音盒本地源 source=local（音箱本地曲库兜底）

- 目标：/Users/syr/jobs/searchMusic/leyinbox-api（服务端已部署两处 + app bundle 副本）、音箱 /data/local-llm bridge.sh
- 验证时间：2026-12-30 16:18–16:2x (+08:00)
- 载体：本机 :18080（乐音盒.app APISupervisor 载具）、库目录 /Users/syr/Library/Application Support/LeyinBox/library
- 约定：只验不改；全局 fx 预设=1 ⇒ file_url 走 /fx/1/ 形态属预期
- 验证通道：A1–A7/A10/A12 = 本机 curl/zsh/md5 直调；A8/A9/A11 = ssh xiaoai 实机会话（本机侧记录时间戳与音箱行秒级吻合，无独立 cu.log 通道——本任务无 GUI 实机项）

## 逐项结果

### A1 local 搜索基本盘 — passed
`curl -G /api/search q=七里香 source=local limit=3` → HTTP 200
```
ok: True count: 3
七里香 | 周杰伦 | local | local:main%2F%E4%B8%83%E9%87%8C%E9%A6%99%20-%20%E5%91%A8%E6%9D%B0%E4%BC%A6.flac
```
证据: docs/test-evidence/A1.json

### A2 歌手电台模式 — passed
`q=周杰伦 的歌 source=local limit=3` → ok:true count:3，三首 artist 均含周杰伦：
七里香 / 以父之名 / 晴天 (Live)（均「周杰伦」）。证据: docs/test-evidence/A2.json

### A3 精确匹配排顶 — passed
`q=晴天 source=local limit=4` → songs[0].title 恰为「晴天」(周杰伦)，变体排后：
晴天 (深情版) / 晴天 (R&B版) / 晴天 (Live)。证据: docs/test-evidence/A3.json

### A4 无匹配不炸 — passed
`q=不存在的歌xyz source=local` → HTTP 200，ok:true count:0（非 502/报错）。证据: docs/test-evidence/A4.json

### A5 网络源回归 — passed
`q=晴天 source=kuwo limit=1` → HTTP 200，ok:true count:1，top=晴天|周杰伦|kuwo。证据: docs/test-evidence/A5.json

### A6 下载就地完成 — passed
submit ref=A1 首条 → HTTP 200 task.id=t12301618371（state=queued 为提交瞬间形态）；
3s 后 `GET /api/tasks/t12301618371` → state: done, percent: 100, source: local,
file_url=`/fx/1/七里香 - 周杰伦__1798183141__35845646.flac`（非空，fx 烘焙形态符合预设=1 预期）。
证据: docs/test-evidence/A6-submit.json / A6-task.json

### A7 流播双 URL — passed
- fx URL（file_url 整体 URL 编码）Range 0-99 → HTTP 206, 100 字节（docs/test-evidence/A7-fx.bin，size 100）
- 直测 `/media/main/%E4%B8%83%E9%87%8C%E9%A6%99%20-%20%E5%91%A8%E6%9D%B0%E4%BC%A6.flac` Range 0-99 → HTTP 206, 100 字节（A7-media.bin，size 100）

### A8 音箱强制本地源 — passed
通道：ssh xiaoai（输出落盘 docs/test-evidence/A8-evidence.txt，时间戳 16:19–16:20 本机侧记录）
`MUSIC_SOURCES=local sh bridge.sh music "七里香 周杰伦"` → stdout 末行
`/fx/1/七里香 - 周杰伦__1798183141__35845646.flac`（含 /fx/ 满足）；同跑 stderr 打印
`music_selected src=local ref=local:main%2F... title=七里香 artist=周杰伦`。
以父之名复核同样命中：`music_selected src=local` + `/fx/1/以父之名 - 周杰伦__1798185531__33950377.flac`（A8-evidence.txt）。
注：`tail -5 /tmp/local-llm.log` 只见 `watcher_ready 16:16:36`——该文件是常驻 watch 守护进程 stderr 的落盘，手动 bridge 子命令跑在独立 SSH 会话，其 log() 行走我捕获的 stderr（上方引用即其原文），不进守护进程日志。行为证据已闭环，见观察项 O1。

### A9 音箱轮询回归 — passed
通道：ssh xiaoai，输出引用（时间戳 16:19:48）
`sh bridge.sh music "晴天 周杰伦"`（默认 MUSIC_SOURCES）→ `music_selected src=kuwo ref=kuwo:228908`，
非 local ⇒ 默认轮询网络优先次序未变；末行 URL `/fx/1/晴天 - 周杰伦__1798183103__55397039.flac`。

### A10 smoke 回归 — passed
通道：本机 zsh test/smoke.sh，日志 docs/test-evidence/A10-smoke.log
`冒烟结果：PASS=16 FAIL=0（共 16 检）`，rc=0；第⑯检后等 ~3s health 恢复
`ok:true`（health-post-smoke.json，uptime 2s ⇒ supervisor 拉回属实）。

### A11 音箱实播 — passed
通道：ssh xiaoai（musicplay/musicstop 直调）
`MUSIC_SOURCES=local bridge.sh musicplay "以父之名 周杰伦"` →
`music_playback_started url=http://192.168.0.113:18080/fx/1/... loop=0 detach=1`、
`music_history_push idx=6`；sleep 3 后 miplayer cmdline（/proc pid）：
`/usr/bin/miplayer -f http://192.168.0.113:18080/fx/1/%E4%BB%A5...__1798185531__33950377.flac`（含 192.168.0.113:18080）；
`musicstop` → `music_stopped pid=3964` + `music stopped`。音箱真实出声属预期（未做声学测量）。

### A12 三副本一致 — passed
md5 逐文件（同一行 = 开发区/部署副本/app bundle 三处）：
api.leno `e1c3daf8ed0eb893094976654a80c3d5` ×3 · tasks.leno `eb646e422df590d6b5aba02857e94efd` ×3 · fx_preset.leno `21ff39b249937d8a1148fd39ed3060d2` ×3。
音箱 `/data/local-llm/bridge.sh` md5 = `b09b0e1b868b92e93b757c9eca26200e`（与任务书基准一致）；
其 L22 `MUSIC_SOURCES=${MUSIC_SOURCES:-kuwo kugou netease qq yinyueku local}` 实文在位。
备份 `backups/bridge.sh.bak.20261230-local-source`（16:16 落盘）确认存在。

## 总裁决：passed（A1–A12 全过，无失败项）

## 观察项（不挡裁决）

- **O1 音箱日志落点**：`/tmp/local-llm.log` 只载常驻 watch 守护进程的输出；手动 `bridge.sh music/musicplay` 的 `music_selected/music_stopped` 走其自身 stderr/我捕获的终端，不入该文件（该文件自 12-27 后无音乐选取行，守护进程今日仅 `watcher_ready`）。任务书 A8 的 tail 取证方式在此路径下拿不到对应行，行为本体已由 stderr 原文闭环。语音触发的选取预计仍会进文件——本次未做（不在验收范围）。
- **O2 health.sources 不含 local**：`/api/health` 的 sources 数组仍为 `kuwo/kugou/netease/qq/yinyueku`（health-post-smoke.json）。搜索端点 `source=local` 实际生效，仅 health 回显口径未纳入 local 源。建议 leader 确认是有意（网络源探活）还是漏改。
- **O3 一次性「缓存行损坏（并发读竞态）」**：验收初期一次 kuwo ref 的 /api/download 返回 `ok:false, not_found` + 提示「重调 /api/search 刷新缓存」；重调 search 后恢复，随后 8 连发 search→download 循环 0 复现。疑与当时在途任务/本地扫描并发有关，非 local 分支必现缺陷，留观。
- **O4 g_cache 陈旧 ref**：跨会话复用旧 A5 缓存行 download 报「缓存行损坏」——与旧账「g_cache 重启失效」同一族，hint 指引正确，重试即可。

## 证据清单

docs/test-evidence/：A1–A6 JSON、A6-submit.json、A6-task.json、A7-fx.bin / A7-media.bin（各 100B）、
A8-evidence.txt（音箱 stderr 原文）、A9 于本文引用、A10-smoke.log、health-post-smoke.json。
音箱侧证据以 ssh stdout 摘录形式留档（时间戳 2026-12-30 16:16–16:21 +08:00 两侧对时吻合：本机 16:18–16:21 命令与音箱行同分）。
