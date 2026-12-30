# leyinbox-api

用 LenoLang 写的音乐搜索 / 下载 / 播放 HTTP 服务：五源搜索（酷我 / 酷狗 / 网易云 / QQ音乐 / 本地曲库）、直链解析、断点续传下载、歌词三链落盘、音效预渲染、afplay 播放控制。单二进制自包含（45MB runtime，无外部依赖）。

协议层照搬开源项目 [LenoMusic](https://github.com/cheng8214/LenoMusic) 的 17 个协议文件，API 层是它们的无头编排。搜索与下载仅供个人研究使用，下载的歌曲请 24 小时内删除。

## 跑起来

```sh
runtime/leno app/server.leno
# → http://127.0.0.1:18080
# 配置：app/config.json（ENV 前缀 LEYINBOX_ 可覆盖任意键）
# 停止：SIGTERM 直接退，或 POST /api/admin/shutdown（延迟 0.3s 自杀，响应先回）
```

config.json 键位：

| 键 | 默认 | 说明 |
|---|---|---|
| host / port | 0.0.0.0 / 18080 | 监听 |
| workers | 4 | serveWorkers 线程池 worker 数 |
| max_download_tasks | 2 | 并发下载上限（超了排队） |
| library_dir / data_dir | ../library / ../data | 音乐库 / 任务快照+历史 |
| default_quality | flac | 搜索默认档位标注 |
| probe_budget_ms | 8000 | 第三方补链总预算 |
| sources | kuwo,kugou,netease,qq,yinyueku | 启用的音源 |
| token | "" | 预留（未启用鉴权） |

## 端点（21 路由 + 静态流）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | /api/health | 健康检查 |
| GET | /api/search?q=&limit=&source=&quality= | 多源搜索；`songs[].ref` 是后续所有端点的把手；`source=local` = 本地曲库源（扫登记目录按文件名匹配，音箱网络源全挂时的兜底） |
| GET | /api/song?ref= | 单首详情 + 直链试解析 |
| GET | /api/lyric?ref= | 歌词全文（酷狗要搜索缓存命中） |
| GET | /api/lyric/local?dir=&name=&duration= | 服务端本地歌词（目录歌 / 主库 miss 态用） |
| POST | /api/download | 提交下载（form: ref, lyric）；库里有 ⇒ 零传输 done |
| GET | /api/tasks?state=active\|all | 任务列表（读 data/tasks.json 快照） |
| GET | /api/tasks/:id | 单任务详情 |
| POST | /api/tasks/:id/cancel | 取消（done/failed 翻 bad_state） |
| GET | /api/library | 曲库合并列表（登记目录 + 歌曲） |
| POST | /api/library/dirs | 登记曲库目录 |
| POST | /api/library/dirs/remove | 移除登记目录 |
| GET | /api/fx?dir=&name=&preset= | 播放路径解析（音效版 URL，服务端预渲染） |
| GET/POST | /api/fx/preset | 全局音效预设（与音箱共享） |
| POST | /api/config/download-dir | 修改下载目录 |
| POST | /api/player/play | form: ref；库里没有 ⇒ 自动转下载并提示再播 |
| POST | /api/player/stop | 停 afplay |
| GET | /api/player/status | 播放中? pid、路径 |
| POST | /api/admin/shutdown | 延迟 SIGTERM 自杀 |

静态流（Range→206、ETag、分块内建）：

| 路径 | 说明 |
|---|---|
| GET /music/<文件名> | 下载库文件 |
| GET /media/:dir/:name | 登记目录曲库流播 |
| GET /fx/<n>/<文件名> | 音效预渲染产物 |

**文件名含中文 / 空格要 URL 编码**（`晴天 - 周杰伦.flac` → `%E6%99%B4…flac`）；file_url 字段给的是原样名字，客户端自己编。

错误包络：`{ok:false, error, message, hint}` + 同步 HTTP 码（bad_param 400 / not_found·task_not_found·no_lyric 404 / bad_state 409 / upstream·resolve_failed 502）。

## 测

```sh
./test/smoke.sh                      # 端到端冒烟（末检真杀服务，跑完重起）
runtime/leno test/test_xxx.leno      # 单件金标（21 件，16 件无头可跑，5 件绑 GUI/SDL3）
```

smoke 前置：服务已起 + library 里有 `晴天 - 周杰伦.flac`。

## 目录

```
runtime/     leno 二进制 + leno_module（34 模块；含 mac libcurl/iconv 补丁与 crypto 嫁接）
app/         server.leno（入口/线程池）+ api.leno（路由+handler）+ tasks.leno（任务管理器）
             + dl_core.leno（无头下载核心）+ player_ctl.leno（afplay 控制）
             + 17 协议文件 + 测试夹具
library/     音乐库（*.flac + 同名 .lrc/.lrcx；半截文件 @ 前缀，续传完去前缀）
data/        tasks.json（快照）/ history.json / player.pid|player.path / 日志
test/        21 金标 + smoke.sh
deploy/      mini.md（部署清单）
```

## 进程托管（乐音盒 app）

乐音盒 app 以子进程托管本服务（`leyinbox-mac/Sources/LeyinBoxMac/APISupervisor.swift`）：

- **adopt/spawn**：app 启动探活 `/api/health`（2s 超时）——通 → 收养外部实例；不通 → 拉起 `runtime/leno app/server.leno`（stdout/err 追加 `data/server.log`，起前超 64MB 截断一次）
- **养活**：子进程死 → 2s 后重启（连败 5 次 → error）；进程活但 health 连挂 3 次 → SIGTERM 交重启链；收养态 health 连挂 2 次 → 升级 owned 自己拉起
- **退出带走**：app willTerminate → SIGTERM → 最多等 4s → SIGKILL；app 被 kill -9 由下次启动的 adopt/promote 路径兜住
- **目录覆盖**：env `LEYINBOX_API_DIR`（默认 `~/leyinbox-api`）
- **日志**：`data/supervisor.log`（托管事件）/ `data/server.log`（服务输出）
- **总闸**：app 设置 →「自动拉起服务」（默认开）
- **代价**：app 关闭期间音箱语音点播随停——服务与 app 同生死

## 已知边界

- **g_cache 多 worker 形态**：ref→搜索行缓存是模块级 Dict（全线程共享槽、无锁）；家庭单用户流量下成立，多用户并发写有竞态风险
- QQ 搜索有时段性风控（好窗口全量、坏窗口空壳），已知抖动非 bug
- 播放器是**进程级**证明（afplay 起停）；音箱出声是音箱直接拉流播 URL
- 无鉴权（token 键预留未接线）——局域网服务