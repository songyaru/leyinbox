# 乐音盒 LeYinBox

本地化的音乐搜索、下载、播放系统：五源搜索（酷我 / 酷狗 / 网易云 / QQ音乐 / 本地曲库）、直链解析、断点续传、歌词三链兜底、七档音效预设。全部在服务端编排——单二进制 HTTP API，客户端只管显示与播放。

三个消费面：

- **Mac 桌面 app**（SwiftUI，内嵌服务端）
- **Windows 客户端**（Avalonia，纯 LAN 远程）
- **小爱音箱**（语音点歌，♪MUSIC: 标记协议 → 流播）

![搜索](leyinbox-mac/docs/screenshots/01-search-initial.png)

![播放](leyinbox-mac/docs/screenshots/04-player-playing.png)

## 架构

```
小爱音箱语音点歌 ──┐
Mac 桌面 app     ──┼──▶  leyinbox-api  :18080  ──▶  酷我/酷狗/网易云/QQ/本地曲库
Windows 客户端   ──┘         (LenoLang 单二进制)
```

- **服务端与客户端解耦**：搜索 / 下载 / 歌词 / 曲库 / 音效全部服务端编排；同一个服务端同时喂桌面 app 和音箱语音桥接。
- **服务端**（leyinbox-api）：LenoLang 编写，单二进制自包含无外部依赖；17 个音源协议文件从 LenoMusic 协议层原样复用。Mac app 把它内嵌进 bundle（`Contents/Resources/server/`），由 APISupervisor 作子进程拉起看护。
- **Mac 客户端**（leyinbox-mac）：SwiftUI 三列窗（搜索 / 音乐库 / 下载队列 + 播放条 + 歌词沉浸态），Apple HIG 方向；macOS 14+，Apple Silicon。
- **Windows 客户端**（leyinbox-win，开发中）：Avalonia 12 / .NET 10，纯客户端经 LAN 直连 Mac 上的 API（地址端口设置可改）；播放引擎 LibVLCSharp（吃下 ogg/opus）。
- **音箱桥接**：在 xiaoai-local-llm 仓库——本地大模型识别自然语言点歌 → bridge 轮询 `♪MUSIC:` 标记 → 逐首下载入栈 → 音箱 miplayer 流播 `file_url`；上一首 / 下一首 / 退出全语音可断。

## 功能

- **多源搜索**：五源一起搜，可按源筛选；客户端按源回退链兜底
- **下载**：Range 分片 + 断点续传 + 多任务并行；库里已有 ⇒ 零传输直接 done
- **歌词**：源歌词 → 服务端本地 → LRCLIB 三链兜底；逐字 / 译文 / 纯文本都能放
- **音效**：7 档预设（EQ 风格），服务端 ffmpeg 预渲染 0.31s/曲，音效 URL 走音箱链零改动
- **本地曲库**：多目录登记，`source=local` 是网络源全挂时的兜底源
- **语音点歌**：客厅对小爱音箱说「播放 XXX」直接出声

## 目录

| 目录 | 内容 |
|---|---|
| `leyinbox-api/` | 服务端：LenoLang HTTP API，21 路由（详见其 [README](leyinbox-api/README.md)） |
| `leyinbox-mac/` | Mac 客户端：SwiftUI + 内嵌服务端 |
| `leyinbox-win/` | Windows 客户端：Avalonia / .NET 10（开发中） |

## 跑起来

### 服务端

```sh
cd leyinbox-api
runtime/leno app/server.leno    # → http://127.0.0.1:18080
```

### Mac 客户端

```sh
cd leyinbox-mac
./build.sh                      # 产物 build/乐音盒.app（内嵌服务端）
```

或直接下载打包好的 [乐音盒 v0.3.0（macOS）](https://github.com/songyaru/leyinbox/releases/tag/v0.3.0)，解压拖入「应用程序」。

服务端内嵌在 app 里，**app 启动即自动拉起服务，不用手动启动**：

- app 启动探活 `127.0.0.1:18080/api/health`——通 → 收养已在跑的实例；不通 → 拉起内嵌服务
- 之后看护子进程：崩了 2s 重启，挂死重拉；app 退出时带走
- 曲库与下载数据家：`~/Library/Application Support/LeyinBox`
- 总闸：app 设置 ⌘, →「自动拉起服务」（默认开）
- 音箱桥接 / Windows 客户端经局域网指向 `http://<这台 Mac 的 IP>:18080` 即可

### Windows 客户端

```sh
cd leyinbox-win/src/LeYinBoxWin
dotnet publish -c Release -r win-x64 --self-contained
```

可在 Mac 上交叉构建；跨构建 exe 需打补丁（PE subsystem 改 GUI + 嵌图标，否则弹控制台窗）。

## API 一览

21 条路由 + `/music` 静态流：

| 组 | 路由 |
|---|---|
| 搜索 | `/api/search` `/api/song` |
| 歌词 | `/api/lyric` `/api/lyric/local` |
| 下载与任务 | `/api/download` `/api/tasks` `/api/tasks/:id` `/api/tasks/:id/cancel` |
| 曲库 | `/api/library` `/api/library/dirs` `/api/library/dirs/remove` |
| 音效 | `/api/fx` `/api/fx/preset` |
| 播放（afplay） | `/api/player/play` `/api/player/stop` `/api/player/status` |
| 流播 | `/media/:dir/:name` `/music/<文件>` `/fx/<n>/<文件>` |
| 运维 | `/api/health` `/api/config/download-dir` `/api/admin/shutdown` |

- `songs[].ref` 是后续所有端点的把手
- 错误包络 `{ok, error, message, hint}` + 同步 HTTP 状态码
- 中文 / 空格文件名须客户端 URL 编码

完整端点表、配置键位、测试方法见 [leyinbox-api/README.md](leyinbox-api/README.md)。

## 说明与许可

- **协议来源**：五源协议层照搬开源项目 [LenoMusic](https://github.com/cheng8214/LenoMusic)（Apache-2.0），17 个协议文件原样复用，API 层是它们的无头编排；派生部分的版权声明继续保留。
- **使用范围**：搜索与下载仅供个人研究使用，下载的歌曲请在 24 小时内删除；不提供内容分发，下载内容的版权归各平台与权利人所有。
- **本项目优势**：本地曲库登记为音源，小爱音箱语音点歌直接读本地库流播——同一套服务喂桌面、Windows 和音箱三个门面。

许可：[MIT](LICENSE)。