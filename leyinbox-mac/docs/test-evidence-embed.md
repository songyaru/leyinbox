# 验收证据 — 服务端内嵌轮（EMBED，12-30 独立复走）

- 验收人：测试工程师（独立于实现/主会话自测）
- 目标：`build/乐音盒.app`（含内嵌 server）+ 本机 :18080 + 音箱 xiaoai
- 验收时刻：12-30 15:59–16:01（验收在换场终态上做；A6 生命周期会把 app 重启一轮，验收后 app 留运行态）
- 台账对照：`docs/EMBED-progress.md`

## A1 bundle 内嵌完整 — PASS

```
$ ls 乐音盒.app/Contents/Resources/server/
app  runtime
$ file Contents/Resources/server/runtime/leno
Mach-O 64-bit executable arm64  (-rwxr-xr-x, 1673160B)
$ ls Contents/Resources/server/app/server.leno
-rw-r--r-- 4756B (Dec 30 15:57)
$ plutil -extract CFBundleShortVersionString raw Contents/Info.plist
0.3.0
$ du -sh 乐音盒.app
56M   # 台账口径 ~54M 量级，符合
```

附带项：`runtime/leno_module/` 37 项随包。

## A2 launchd 退役 — PASS

```
$ launchctl print gui/$(id -u)/com.leyinbox.api
Bad request.
Could not find service "com.leyinbox.api" in domain for user gui: 501
```

系统内 leno 进程链（验收当时仅一发）：

```
$ ps -ax -o pid,ppid,command | grep -E "runtime/leno|LeyinBoxMac"
31754     1  .../乐音盒.app/Contents/MacOS/LeyinBoxMac
32226 31754  .../Contents/Resources/server/runtime/leno app/server.leno
```

leno 唯一父进程 = LeyinBoxMac（其父为 launchd 属正常 app 托管）；launchd 服务域查无该 label，无复活源。plist 文件仍在 `~/Library/LaunchAgents`（台账已记，未删不影响退役判定）。

## A3 数据家就位 — PASS

```
$ ls ~/Library/Application Support/LeyinBox/
data  library
$ ls ~/Library/Application Support/LeyinBox/data/
.heartbeat  .realpath.tmp  fx_cache/  fx_prefs.json  history.json
library_dirs.json  server.log  supervisor.log  tasks.json
$ find library -type f \( -iname '*.flac' -o -iname '*.mp3' -o -iname '*.m4a' -o -iname '*.ogg' \) | wc -l
34   # 明细：30 flac + 1 mp3 + 1 m4a + 2 ogg = 34（与台账 34 首相符）
$ cat library_dirs.json
[]
$ cat fx_prefs.json
{"preset": 1}
```

标准六件（tasks.json / fx_prefs.json / library_dirs.json=[] / fx_cache/ / server.log / supervisor.log）齐备。

## A4 server.leno 三份同源 — PASS

```
$ md5 -q <bundle>/app/server.leno ~/jobs/searchMusic/leyinbox-api/app/server.leno ~/leyinbox-api/app/server.leno
c777ac4c738a324f213253f294195e93   # bundle
c777ac4c738a324f213253f294195e93   # 开发区
c777ac4c738a324f213253f294195e93   # deploy 副本 ~/leyinbox-api
```

与台账记录值一致。补丁内容两处俱在：

```
$ grep -n "starts_with" ~/leyinbox-api/app/server.leno
82:    if not strings.starts_with(libdir, "/") {
85:    if not strings.starts_with(datadir, "/") {
```

## A5 服务端健康全链（curl :18080）— PASS 六/六

| 项 | 命令 | 关键输出 |
|---|---|---|
| health | `curl -s /api/health` | `"ok":true`, `library_dir=/Users/syr/Library/Application Support/LeyinBox/library`, `stale:false` |
| range | `curl -H 'Range: bytes=0-1023' '/music/%E7%A8%BB%E9%A6%99%20-%20%E5%91%A8%E6%9D%B0%E4%BC%A6.flac'` | `206 bytes=1024 content-range: bytes 0-1023/26012257` |
| search | `curl '/api/search?q=晴天&limit=2&source=kuwo'` | `"count":2`，头名 晴天 - 周杰伦 |
| library | `curl /api/library` | `"count":34`，dir=AppSupport library |
| fx preset | `curl /api/fx/preset` | `{"preset":1,"name":"重低音"}` |
| lyric | `curl '/api/lyric?ref=kuwo%3A440613'` | `chars:1057` 稻香歌词非空 |

注：验收时 `tasks_done=114/115`（台账快照 113 + 换场/我本轮播放各补一条 done 任务），验收标准「≈113」符合。

## A6 生命周期 — PASS

```
$ osascript -e 'tell application "乐音盒" to quit'
leno gone after 0s        # 标准 ≤3s，实测 0s；随后 app 进程完全退出
$ open build/乐音盒.app
health ok after 0s        # 标准 ≤10s；新 leno 拉起即通
$ ps ...
34792  LeyinBoxMac (父=launchd 属正常)
34803 34792 runtime/leno app/server.leno
$ tail -3 supervisor.log
12-30 15:58:21 spawned pid=32226
12-30 16:00:17 autoStart=true
12-30 16:00:17 spawned pid=34803   # 对应 spawned 事件已落
```

验收后 app 留运行态（pid 34792/34803 + health ok）。

## A7 音箱端到端（ssh xiaoai）— PASS

banner 噪音按约定 `grep -v` 滤除（ASCII art 首两行偶漏，不影响判定）。

```
$ ssh xiaoai "curl -s http://192.168.0.113:18080/api/health"
{"ok":true, ... "library_dir":"/Users/syr/Library/Application Support/LeyinBox/library", "stale":false}
$ ssh xiaoai "curl -s '.../api/search?q=晴天&limit=2&source=kuwo'"
"count":2
$ ssh xiaoai "sh /data/local-llm/bridge.sh musicplay 晴天"
2026-12-30 16:00:35 music_selected src=kuwo ref=kuwo:228908 title=晴天
2026-12-30 16:00:36 music_playback_started url=http://192.168.0.113:18080/fx/1/%E6%99%B4%E5%A4%A9%20-%20...flac
$ ssh xiaoai "cat /tmp/local-llm.music.pid; ps | grep miplayer"
3547
3547 root 35992 S /usr/bin/miplayer -f http://192.168.0.113:18080/fx/1/...
$ ssh xiaoai "sh /data/local-llm/bridge.sh musicstop"
2026-12-30 16:00:40 music_stopped pid=3547 → music stopped
$ ssh xiaoai "ps | grep miplayer; cat /tmp/local-llm.music.pid"   # 复核
miplayer 无进程；pidfile 已清除 —— 音箱无声收尾
```

URL 前缀为 `/fx/1/`（符合标准：fx/1 或 music）。

## A8 构建干净 — PASS

```
$ cd ~/jobs/searchMusic/leyinbox-mac && swift build -c release
Building for production...
Build complete! (0.19秒)
```

零 error、零 warning 输出（增量缓存构建）。

## 发现的问题清单（记账，不判死）

1. **[低/卫生] bundle 内陈旧 Users/ 产物**：`Contents/Resources/server/app/Users/syr/Library/Application Support/LeyinBox/data/{tasks.json,.heartbeat,fx_cache/}` —— 系 12-30 15:57:00 换场窗内 spawn pid=29617（补丁前那一发）盲拼绝对路径所写，随后被 15:57 build 打进包。复测证据：6 秒间隔 mtime 纹丝不动（15:57:01 冻结），现役进程 lsof 只写 AppSupport 的 server.log —— **现役无泄漏写入**。建议 build.sh 排除该目录（打包前清理或 rsync --exclude Users），否则每个新包都带陈旧壳。
2. **[低/卫生] bundle 内 app/.lenocache 380 项**（开发区源 254 项）：leno 编译缓存被 rsync 打进包并因在 bundle 内跑过 server 而膨胀，徒增体积与陈旧缓存。建议 build.sh rsync 排除 `.lenocache`。
3. **[备忘] 版本口径**：health JSON `version:0.1.0`（服务端自述）与 app Info.plist 0.3.0 不同轨 —— 非验收标准项，仅记账避免混淆。
4. **[备忘] 换场窗 supervisor 抖动**：15:57:36 exit code=15 / 15:58:19 exit code=13 连续 restart 属主会话换场动作序列，非本轮缺陷；16:00 干净周期已验证。

## 总裁决

**passed** — A1–A8 全部通过，无阻塞项；上述 1/2 为打包卫生记账项，交 Leader 决定是否随手处理。
