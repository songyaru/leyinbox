# 乐音盒三新功能实施计划 v2 —— 本地目录曲库 + 音效设置 + 歌词自动下载

> 规划：实现规划师 · 2026-12-28 · **v2（拍板更正版）**
> 输入：FEATURE-progress.md、multidir-audio-research.md、lyric-sources-research.md、design-spec.md + visual-directives.md
> 规划台账：`docs/feature-plan-progress.md`（含修订轮记录）

## 修订记录（v1 → v2）

v1 按任务书 seq 5 的拍板（D1=乙客户端本地扫、D2=仅 Mac）写成；leader 更正 seq 7：**用户委托主会话代拍板，四项全按研究原始推荐** → D1=甲（服务端多目录）、D2=服务端链含音箱。D3/D6 不变。重开 v2 主轴翻甲；v1 的乙专属内容（file:// 播放分支、LibFile 本地扫描、覆盖矩阵张力裁定）退役，甲增量备忘升为主轴；歌词链路按「服务端走」重判（v1 是客户端编排）。

## 0. 拍板终态（最高优先）

| # | 决策点 | 结论 |
|---|---|---|
| D1 | 多目录路线 | **甲·服务端多目录**：config/运行时目录清单 + 列表端点 + 目录管理端点；客户端 NSOpenPanel 选完登记到服务端；音箱桥接同源可播 |
| D2 | 音效范围 | **服务端 ffmpeg 预渲染链，app + 音箱全覆盖**（bridge.sh 零改动） |
| D3 | 歌词源 | **五源先搜后查主源 + LRCLIB 兜底**（甲路线下取词编排落服务端） |
| D4 | 歌词落盘 | 本文 §2.4 推荐：**A · sidecar 写用户目录**（服务端写） |
| D5 | 歌词触发 | 本文 §2.5 推荐：**结合**——目录登记批量补词 + 播放按需拉取（都服务端） |
| D6 | 音效格式 | **FLAC 预渲染默认 + 预设表 codec 字段可切 mp3** |

覆盖矩阵退化为**全部歌 × 全部预设**（目录歌经服务端暴露，音效链通吃）；音箱跟随机制见 §2.6。

---

## 1. 事实底座（规划期代码核查，工程师可直接引用）

### 1.1 服务端（leyinbox-api，LenoLang）

- 路由 13 条（api.leno:505 build_routes）；`/music` 静态挂载 = server.leno buildApp 一处 `http.static(app, "/music", libdir_now())`。
- **路由机制（本轮新证）**：
  - `_match_pattern`（http_app.leno:506）**逐段匹配、段数必须相等、`:name` 段可多个** ⇒ `/media/:dir/:name` 可用（name=纯 basename 无 `/`）。
  - 请求 path 在 http_server:343 **先 url_decode 再进路由** ⇒ handler 拿到的参数是解码后中文/空格原值；客户端 percent-encode 即可。
  - **路由表优先于 statics**；statics 只收 GET/HEAD（其余 405）；`http.static()` 每次调用追加一项（多 prefix 零改 LenoHTTP）。
  - `_run_route` 塞 params 有纪律：`req.set("params", params as any)`（裸 Dict 首写定元素类型的坑已内建注释）。
  - **handler 抛异常有 500 兜底**（★2026-11-06 修复注释：旧版 throw 带走进程）。
- **静态服务内部（http_static + http_app:682+）**：`meta(root, rel)` 拒绝任何 `..` 段、ETag=size-mtime、304/206/分块内建；`serve(root, rel)` 是 **files.read 全文件读入**（Range 分块在 http_app 静态派发分支里，不在 serve 里）⇒ **动态 handler 自做文件服务时要仿 http_app:682-720 的静态分支**（Range/304/分块写法有现成参照），或 v1 先退 200 全量（见 §2.1 风险）。
- **system() ffi 已实证**（player_ctl/api.leno afplay 同通路 libSystem）⇒ ffmpeg 渲染走 system()。
- 下载任务：dl_core.dl_run 成功落盘后 `sendmsg(ctrl, ["state", id, "done", realpath])`，管理线程拼 file_url=`/music/<basename>`；歌词 sidecar 在 dl_run 内 `savelyric_safe(row, base.lrc, src)` 五源分发。**服务端任务路径无 lyriconly 旗标**（旗标只在 dl_engine CLI 分片路径）。
- h_download 依赖 g_cache（search 灌行，重启失效）；`/api/lyric?ref=` 五源分发，kugou 要 g_cache 命中。
- config.json：library_dir/data_dir 相对 app/，main join(script_dir) 绝对化。

### 1.2 客户端（leyinbox-mac，3540 行 15 文件）

- **非沙盒**（build.sh 无 entitlements/无 codesign）——本轮甲路线下客户端甚至不需要文件系统权限（服务端扫盘），书签议题彻底退役。
- LibFile 以 fileName 为 id（durationCache/currentLibraryFile/revealInLibrary/Finder 定位全按 fileName）——多目录后 **id 改 `dirKey + name`**，键位连带改。
- libraryDir 硬编码 `~/leyinbox-api/library`；refreshLibrary 纯 FileManager 扫盘——甲路线改**拉 `/api/library`**。
- 播放：playLibrary → playStream("/music/<name>") → musicURL() percent-encode（pathAllowed 白名单）→ AVPlayerItem——目录歌换 URL 前缀即可，**AVPlayer 层零新分支**（甲路线红利：无 file:// 分支）。
- 歌词：搜索播放 = ref → /api/lyric；库播放 = tasks.json 反查——目录歌行改用新端点 /api/lyric/local（§2.4）。
- 组件库现成（Components/DesignTokens）：LBMenuPill/LBIconButton/LBChip/LBEmptyState/LBSubline/LBArtwork/LBRoundFill/toast——三个新 UI 落点全部现成组件拼装。
- API.request 通用（任意 URL/method/form/timeout，已去 Accept-Encoding P17 保险）。
- audioExts 白名单 7 种：flac/mp3/m4a/wav/ogg/opus/aac——**扫描白名单以服务端为准，同值**。

### 1.3 研究结论直接可用

- ffmpeg：全曲 FLAC 预渲染 0.31s（735×实时）、mp3 ~6s；bass 配方 `volume=-4dB,bass=g=8:f=110,alimiter=limit=0.98`（0-clip 验证）；6 预设参数表 multidir §2.4；FLAC pipe header 坑（选预渲染即避开）。
- 歌词：五源 /api/lyric 全绿（kugou 0.27s、原唱命中最稳→先搜后查 kugou 优先）；LRCLIB v2 search 1.7s、get/{id} 3-27s（30s 超时+1 重试）、UA `LeyinBox 0.2 (leyinbox)` ~90 req/min、duration ±2s、429 Retry-After、批量 200-500ms。
- 历战坑：times.ms() float、g_cache 重启失效、serveWorkers 入口纪律、Dict 首写冻结、模块级 var RMW 竞态（g_seq/g_cache 未修——**g_dirs 沿用同一「家庭单用户兜着」模式，不新增第二个可变标量热点**）、server.log 膨胀。

---

## 2. 设计点裁定

### 2.1 裁定 1：多目录的 URL 方案与运行时登记（甲案核心机制）

**定案：主库保留 `/music` 静态不动 + 目录歌走新动态路由 `GET /media/:dir/:name`。**

- 目录清单 = `data/library_dirs.json`（运行时管理文件，与 tasks.json 快照同模式）：`[{key:"d1", path:"/Users/…", addedAt, count}]`；key 按登记顺序 d1、d2…；config.json 的 `library_dirs`（初始 `["../library"]`）作首启兜底，library_dir 单值向后兼容。
- 服务端新模块 `app/library_dirs.leno`：加载/保存/增删/校验（存在、是目录、realpath 去重）+ **扫描函数**（递归、跳过任一段以 `.` 开头的隐藏路径、audioExts 白名单、合辑大文件=普通行）+ 模块级 `g_dirs` 注册表（module var 全线程一份——g_cache 同款「家庭单用户兜着」模式，读多写极少）。
- **为什么不用「每目录一个静态 prefix（/music/1、/music/2）」**：statics 挂在各 worker 自己的 app 上、buildApp 只在启动跑——运行时新增目录要重启（kickstart 或 admin/shutdown+KeepAlive 赌注）才挂得上，且 g_cache 陪葬。动态路由 **运行时登记即时生效、零重启、主库 URL 零迁移**，代价是 handler 自做文件服务（§2.1 风险条）。
- h_media handler（api.leno 或新 media_serve.leno）：
  1. params.dir 查 g_dirs（`main` 不走此路由）；未知 key → 404；
  2. params.name 是单段（路由段数相等已保证无 `/`）；再挡一次含 `/`/`..` 防御（双保险）；
  3. 文件服务：仿 http_app 静态分支——`st.meta(root, name)` → 304（If-None-Match）→ 206（Range 解析+分块）→ 200 全量。**v1 允许降级**：Range 若首版实现不顺，先回 200 全量（局域网 26MB 级 LAN 可接受，AVPlayer/miplayer 都能播），206 作快速跟进——但验收清单里 206 是必达项。
- **路径安全**：`..` 拒绝（路由段+handler 双保险）；symlink 逃逸=登记时 `realpath` 归一（shell `cd <path> && pwd -P` 经 system() 或 dirs 能力，实施时定）+ 文档化「局域网单用户风险低」；重名=dirKey 天然隔离。
- 客户端登记：NSOpenPanel（canChooseDirectories + allowsMultipleSelection）选完逐个 `POST /api/library/dirs`（form path=…）→ 返回 `{key, count}`——**登记即扫即列，零重启**。
- 移除：`POST /api/library/dirs/remove`（form key=…）→ 清单删 + json 落盘（已登记文件不动磁盘，只退出列表）。

**风险点**：h_media 自做 Range 是本轮最大新代码面（~80-120 行 LenoLang，有 http_app:682 参照）；h_media 每请求走路由（比静态派发多一层，无碍）；realpath 归一的 LenoLang 通路待实施时验证。

### 2.2 裁定 2：目录选择与持久化（交互在客户端、真相在服务端）

- **选择交互**：音乐库面板头「目录」LBMenuPill——菜单项「添加目录…」+ 每目录一行（目录名 · N 首 · 移除）。NSOpenPanel 可多选，选完循环 POST 登记。
- **持久化**：服务端 `data/library_dirs.json`（唯一真相；服务重启自动加载重挂 g_dirs）；客户端零持久化（列表拉端点）。
- **识别范围**：服务端扫描白名单 = audioExts 同值 7 种（flac/mp3/m4a/wav/ogg/opus/aac）。
- **扫描规则**：递归；跳过隐藏（路径任一段 `.` 开头）；symlink 不追（登记时归一一次即可）；合辑大文件=普通单行；目录数无硬上限。
- **可用性**：登记目录事后被移走 → 列表端点标 `available:false`（行显示但置灰/提示），移除可恢复。

### 2.3 裁定 3：客户端模型与播放（甲路线下很薄）

- `LibFile` 加 `dirKey`（main/d1/…）与 `path`（磁盘路径，Finder 定位用）；**id = `dirKey + "/" + name`**；durationCache/currentLibraryFile/revealInLibrary 全部改按新 id。
- `refreshLibrary()` 改拉 `GET /api/library`（响应模型进 API.swift）；时长仍客户端 AVURLAsset 懒加载（URL = 媒体 URL，网络 URL 同样可用——现状库行已是这么干的变体）。
- `playLibrary`：main → `/music/<name>`（现状）；目录 → `/media/<key>/<name>`——都走现有 `musicURL()` 编码，**无 file:// 分支**。
- 「在 Finder 中显示」：行带 dirKey → 查 dirs 表的 path 拼（列表响应带 dirs 数组即够，零额外请求）。
- tasks.json 歌词反查（lyricRefForLibraryFile）只服务 main 行（现状不动）；目录行歌词走 /api/lyric/local。

### 2.4 裁定 4：歌词新链路（服务端编排）+ D4 推荐

**链路（服务端，客户端只发一个 GET）**：

```
客户端（目录行无词播放时）→ GET /api/lyric/local?dir=d1&name=<basename>&duration=<秒>
服务端 h_lyric_local：
  1. dir+name 定位文件（g_dirs 查根；不存在 404）；name 有同名 .lrc 且非空 ⇒ 直接返回（缓存命中路径）
  2. 文件名解析「歌名 - 歌手」（第一个「 - 」拆；拆不出整串当歌名）
  3. 主源：内部先搜后查（复用五源 core 的搜索函数拿 SongRow/ref——服务端内部调用不是 HTTP 自绕）
     kugou 优先（研究实测原唱最稳）→ 命中 → savelyric_safe(row, 同名.lrc, src)
  4. 兜底：新协议文件 app/lrclib_lyric.leno（两个 GET，最简协议）
     v2/search?q=歌名 → 候选过滤（artist contains 容差 + duration ±2s）→ get/{id} → syncedLyrics（空则 plain）
     UA `LeyinBox 0.2 (leyinbox)`；30s 超时 + 1 重试；429 读 Retry-After
  5. 落盘（D4）：sidecar 写 <音频同目录>同名 .lrc —— D4 推荐理由：
     ① 现有库形态就是 sidecar，列表端点 hasLrc 探测零改动直接吃；
     ② 用户在 Finder 里看得见歌词文件（甲路线目录是用户自己的地盘，观感合理）；
     ③ B（data/lyrics/ 键缓存）要新键设计+读取链改造+清理策略，收益只在只读目录——
        v1 回退：写失败（只读目录）静默跳过，本次响应仍带 text（内存态照显示），下次再试；B 记 v1.1。
  6. 返回 {ok, text, source, saved:bool}
```

- **解析失败/多段名**（合辑「A+B+C - 周杰伦」）：首拆 miss → LRCLIB duration 匹配兜底（客户端/服务端都拿得到本地时长——列表端点可带 duration 字段供客户端 AVURLAsset 读后回传，或服务端 ffprobe——**v1 用客户端回传 duration 参数**，零服务端探测）。仍 miss → 静默归无词。多段拆分规则不发明（v1.1）。
- sidecar 名 = **音频文件 base + .lrc**（不是重拼「歌名 - 歌手」——目录文件名任意命名，重拼对不上）。
- LRCLIB 落服务端（甲路线下取词函数在服务端，客户端保持纯 UI；未来任何客户端白拿）——v1 客户端编排方案作废留档。
- g_cache 重启窗口：h_lyric_local 内部「先搜」当次灌行，天然规避；批量任务中途重启 → 下轮批量重跑（best-effort 语义自愈）。

### 2.5 裁定 5：D5 触发时机（推荐）

**结合，两个触发点都在服务端**：

1. **目录登记批量补词（主触发）**：`POST /api/library/dirs` 登记成功 → 管理线程后台串行扫新目录：无 .lrc 的逐个走 h_lyric_local 同款取词函数，**请求间隔 500ms**（LRCLIB 官方建议；五源侧无严格限速也走同节流），失败静默，完成写日志（v1 不做进度端点/不弹客户端 toast——列表端点 hasLrc 逐个变真即用户可见的进度）。**失败可重跑**：管理线程起一次「补漏扫」或用户重新登记同目录（幂等：有词跳过）。
2. **播放按需（兜底）**：目录行播放且行数据 hasLrc=false → 客户端调 /api/lyric/local → 有词当场显示 + sidecar 落盘。

理由：用户主诉「自动下载」要批量一次付清；只按需则每首首播吃 0.3-27s。共用件 = 取词函数，两触发点只是调用时机。

### 2.6 裁定 6：音效实现（全局预设 + fx 链 + 音箱跟随）

**服务端渲染链**：

- 新文件 `app/fx_preset.leno`：预设表 7 项（id/名称/-af/codec）——0 原音（短路不渲染）、1 重低音、2 夜间、3 人声清晰、4 温暖、5 现场感、6 动态平衡（参数照抄研究 §2.4，0-clip 已验证）。
- **全局预设状态**：`data/fx_prefs.json`（`{"preset": 0}`）——预设是**服务端全局设置**，app 与音箱共享同一个（这是音箱零改动的关键）：
  - `GET /api/fx/preset` → 当前；`POST /api/fx/preset`（form preset=N）→ 设置（校验 0-6，落盘）。
  - 下载任务 done 时：全局预设 ≠0 → **file_url 烘焙为 `/fx/<preset>/<key>`**；=0 → `/music/<name>` 现状。**bridge.sh 零改动**：file_url 原样喂 miplayer ⇒ 音箱自动播音效版（新下载生效；已烘焙的旧任务保持旧 URL——文档化，重下载即刷新）。
- `GET /api/fx?dir=<key>&name=<basename>&preset=<可选>`：
  - dir 查 g_dirs（main=library）；name 单段防穿越；preset 缺省用全局；0 → 返回原文件 URL（/music 或 /media）不渲染；
  - 缓存键 `<preset>/<base>__<mtime>__<size>.<ext>` 落 `data/fx_cache/`（mtime+size 进键 ⇒ 源变更天然失效，**免淘汰逻辑**；残留可整体手删，文档化）；
  - 未命中 → system() 渲染：`'/opt/homebrew/bin/ffmpeg' -y -hide_banner -loglevel error -i '<src>' -af '<filter>' -c:a flac -compression_level 8 '<tmp>' && mv '<tmp>' '<dst>'`（tmp+mv 原子抗 4 worker 并发；codec=mp3 分支 `-c:a libmp3lame -b:a 320k`）；
  - 返回 `{ok, url, codec, cached}`。
- `server.leno` buildApp 加 `http.static(app, "/fx", fxdir)`——fx_cache 根目录固定（启动 mkdir），子目录后建无碍（静态按路径查，**/fx 无 /media 的运行时挂载问题**）。
- **覆盖矩阵**：全部歌（main+目录）× 全部预设。音箱=新下载烘焙链。mp3 codec + 音箱组合未实证（研究存疑 1）——D6 默认 FLAC 时音箱侧零风险，切 mp3 前想测音箱就 ssh 一测。
- **首放延迟/预热**：按需渲染 0.3-6s（AVPlayer 起播前等 URL）；**v1 不做预热**（切预设后首放等一次，缓存后永久命中）；预热（切预设后台批量渲染库内歌）记 v1.1。

**客户端消费**：

- PlayerBar 音量区左侧音效入口（`slider.horizontal.3` + 弹出菜单，当前预设名可选）：选择 → `POST /api/fx/preset`（全局生效，音箱同步）+ 当前播放解析走 `GET /api/fx`（dir+name+preset）→ 播返回 URL。启动时 GET /api/fx/preset 同步显示。
- 目录行/库行播放同一条解析链（甲红利：**无「目录歌不覆盖」特例**）。

**UI 落点（全现成组件，不派 UI 设计师）**：

| 落点 | 形态 | 组件 |
|---|---|---|
| 目录管理 | 库面板头「目录」LBMenuPill：添加目录… + 目录行（名称 · N 首 · 移除；不可用标提示） | LBMenuPill |
| 目录歌标识 | 库行副行末段追加「目录」（LBSubline 截断序最末）；main 行不加（默认态） | LBSubline |
| 音效选择 | 播放条音量区左图标钮 + 弹出菜单 | LBIconButton + menu |
| 库空态 | 文案补「或添加本地目录」 | LBEmptyState |

不派设计师理由：无新视觉概念/新令牌/新布局范式，纯组件拼装。**派 UI 设计师的门槛**：若 leader 想要独立音效设置页或目录管理弹窗级形态，再升级。

### 2.7 裁定 7：测试素材

`~/jobs/searchMusic/leyinbox-api/test-local/`（rsync 排除，不进部署副本）：
- `01/`：主库复制 3 首（1 带 .lrc、1 带 .lrcx、1 合辑大文件形态）——目录歌呈现/sidecar 探测/合辑行。
- `02/`：**一首库里没有的歌**（实现阶段下载，如 Creep - Radiohead）无 .lrc——歌词新链路闭环（先搜后查或 LRCLIB 兜底）；再放 1 隐藏文件 + 1 子目录歌——扫描规则验证。
- 音效素材：用主库现有歌（只读，渲染落 data/fx_cache 不污染）。
- 验证方式：客户端 NSOpenPanel 指 test-local → 服务端登记 → /media/1/ 播放。

---

## 3. 步骤拆解

### 分轨总览与依赖

```
S 轨（服务端）                C 轨（客户端）
─────────────────            ─────────────────
S1 多目录基建                 C1 列表拉取 + 目录管理 UI + LibFile re-key
   library_dirs.leno            （响应契约 §4 先定 ⇒ C1 可与 S1 并行开发，
   /api/library、dirs 端点        联调等 S1）
   /media/:dir/:name handler
   h_health 回显、扫描           C2 歌词链消费（/api/lyric/local 接线）
S2 fx 链 + 歌词协议            C3 音效 UI + 播放解析链
   fx_preset.leno + /api/fx
   /api/fx/preset + /fx 挂载    C4 全量验证收口
   file_url 烘焙
   /api/lyric/local + lrclib_lyric.leno
   登记批量补词

依赖：S1 ∥ C1（契约先行）；S2 依赖 S1（g_dirs/h_media 复用）；C2 依赖 S1+S2 的 lyric/local；C3 依赖 S2 的 /api/fx；C4 全部。
```

### S1 · 服务端多目录基建

- **改什么**：新增 `app/library_dirs.leno`（json 加载/保存/增删/校验/realpath 归一 + g_dirs + 扫描函数）；`app/api.leno`（路由 `/api/library`、`POST /api/library/dirs`、`POST /api/library/dirs/remove`、`GET /media/:dir/:name` + h_media 文件服务【仿 http_app:682 静态分支：304/206/分块，v1 允许先 200 全量】）；`app/server.leno`（无需新挂载——/media 是路由）；`h_health` 回显 dirs 摘要；config.json 加 `library_dirs` 初始值（library_dir 兼容保留）。
- **验收标准**：
  1. `POST /api/library/dirs`（form path=<test-local/01>）→ 200 `{ok, dir:{key:"d1", count:N}}`；`data/library_dirs.json` 落盘；
  2. `GET /api/library` → dirs 数组 + songs 含目录歌（name/size/hasLrc/path）；
  3. `curl 'http://127.0.0.1:18080/media/d1/<中文名>.flac'` → 200 全量；`-r 0-1023` → **206 + Content-Range**；If-None-Match → 304；
  4. 重复登记同目录（不同写法路径）→ realpath 去重拒绝；不存在/非目录/文件 → 4xx；
  5. remove → 列表消失、json 落盘、**重启服务后仍消失**（持久化证明）；
  6. 隐藏文件不出现、子目录歌出现、非白名单扩展名不出现；
  7. 回归：/music/ 静态、/api/search、/api/health、下载任务 file_url 不变。
- **风险点**：h_media Range 自做（最大新代码面，参照段现成）；g_dirs 模块 var 跨线程读（只读多、写在管理端点单点——登记低频可接受，**不引入锁**）；realpath 归一通路；中文参数（已 url_decode 实证）。

### S2 · 服务端 fx 链 + 歌词新链路

- **改什么**：
  - `app/fx_preset.leno`（预设表 + 渲染函数 + fx_prefs.json 读写）；
  - `app/api.leno`：`GET /api/fx`、`GET /api/fx/preset`、`POST /api/fx/preset`、`GET /api/lyric/local` 四路由 + handlers；
  - `app/lrclib_lyric.leno`（新协议：v2 search + get/{id}，UA/超时/429 按 §2.4）；
  - `app/server.leno`：`http.static(app, "/fx", fxdir)` 一行 + fxdir 启动 mkdir；
  - `app/tasks.leno`/dl_core 消费点：done 时 file_url 按全局预设烘焙（≠0 → /fx/<preset>/<key>）；
  - 登记批量补词：dirs 端点登记成功 → 后台串行补词循环（500ms 间隔、失败静默、幂等）。
- **验收标准**：
  1. `GET /api/fx?dir=main&name=夜曲 - 周杰伦.flac&preset=1` → 200 `{url:"/fx/1/…", codec:"flac", cached:false}`；二次 `cached:true`；ffprobe 时长≈源、0 clip；
  2. `curl -r 0-1023 /fx/1/<file>` → 206；preset=0 → 返回原文件 URL；preset=99/缺 file → 400/404；
  3. `POST /api/fx/preset`（form preset=2）→ 落盘；**kickstart 后仍为 2**；此后提交一个下载任务（测试 ref）→ done 的 file_url 以 `/fx/2/` 开头；preset 回 0 → 新任务 file_url 回 `/music/`；
  4. `GET /api/lyric/local?dir=d1&name=<02 目录无词歌>&duration=<秒>` → 200 `{text 非空, source, saved:true}` + 音频旁 .lrc 出现；二次调用走 sidecar 命中（快）；
  5. LRCLIB 兜底：构造 kugou miss（合辑怪名或 source 全 miss）→ source=lrclib 命中；
  6. 批量补词：登记 test-local/02 → 2-3 分钟内 .lrc 陆续落盘（列表 hasLrc 逐个变真）、间隔 ≥200ms；
  7. 只读目录（chmod 555 的副本目录）→ saved=false 但 text 有、不崩、恢复可写后再试成功；
  8. 回归：/music/、下载链、/api/lyric?ref= 不受影响。
- **风险点**：system() 同步阻塞 worker（0.3-6s 可接受）；shell 引号（含 `'` 的文件名转义或 400 拒绝）；ffmpeg 绝对路径（launchd PATH 窄）；tmp+mv 并发；**handler 抛异常有 500 兜底但别依赖**（lrclib 网络失败要自己 catch 归 no_lyric）；lrclib v2 beta 变动（兜底切 v1 search）；`-compression_level 8` 耗时增量记录。

### C1 · 客户端：列表拉取 + 目录管理 + 模型 re-key

- **改什么**：`API.swift`（新响应模型 LibraryResponse：dirs+songs）；`Store.swift`（LibFile 加 dirKey/path、id 重键、refreshLibrary 改拉端点、目录清单来自响应、playLibrary URL 分流 main/目录、durationCache 键位、currentLibraryFile/revealInLibrary/Finder 定位连带）；`LibraryPanel.swift`（面板头「目录」LBMenuPill：添加目录…（NSOpenPanel 多选 → 循环 POST /api/library/dirs → 刷新）+ 目录行/移除；副行「目录」段；空态文案）。
- **验收标准**：
  1. 添加 test-local/01、02 → 目录歌出现在库（副行「目录」标识），main 行无标识；
  2. 双击目录歌 → 播放（/media/ URL，NSLog 可证）→ 进度/seek/静音全绿；
  3. 两目录同名文件 → 两行都在各自可播；
  4. 重启 app → 目录与歌自动回来（服务端持久化）；移除目录 → 行消失 main 不动；
  5. 目录被移走 → 行置灰/提示不崩；
  6. 「在 Finder 中显示」目录歌定位到自己的目录；
  7. 回归：搜索播放、队列 done 播放、库排序/筛选/时长。
- **风险点**：id 键位改造波及面全查（durationCache 残留旧键无害）；NSOpenPanel.runModal AppKit 直用；服务端离线时库面板空列表 + 健康条红点（既有机制）。

### C2 · 客户端：歌词链消费

- **改什么**：`Store.swift` loadLyrics 拆三态（ref 态现状 / **local 态**：dirKey+name（+duration 从 durationCache）→ /api/lyric/local → LRC.parse）；playLibrary 目录行传 local 态参数；无词判定=行数据 hasLrc=false 时才发请求。
- **验收标准**：
  1. test-local/02 无词歌播放 → 歌词出现（服务端拉取）+ 旁落 .lrc + 刷新行 hasLrc 变真（重开 app 有词）；
  2. 有词目录歌（01 里带 .lrc 那首）→ 播放即显（sidecar 命中路径）；
  3. 无词且查不到 → 静默归无词（现有失败策略）；
  4. main 行歌词回归（tasks.json 反查 + /api/lyric 不变）。
- **风险点**：首播延迟（无词首播 = 服务端拉词 0.3-27s——progress 态 lyricLoading 已有 UI，够用）。

### C3 · 客户端：音效 UI + 播放解析

- **改什么**：`PlayerBar.swift`（音效图标钮 + 预设菜单，当前名常显）；`Store.swift`（fxPreset 状态、启动 GET /api/fx/preset 同步、切换 POST + 当前播放重解析、playLibrary/playTask 播放前走 /api/fx 解析【preset≠0 时】、preset=0 短路）。
- **验收标准**：
  1. 切「重低音」→ 播 main 歌 → 实际 URL /fx/1/…（NSLog 证）；切回原音 → /music/…；
  2. 目录歌同样走 fx（全矩阵无特例）；
  3. 首放未渲染歌允许 0.3-6s 等待不锁 UI；二放即走；
  4. 重启 app → 预设显示同步（服务端全局态）；
  5. 音箱侧抽验（可选，需用户醒）：preset≠0 下新下载任务 file_url /fx/ 开头。
- **风险点**：/fx 解析 await 期间连点（最后一次为准）；菜单里 preset 0 名称「原音」。

### C4 · 全量验证收口

见 §4。

---

## 4. 验证阶段

### smoke 回归清单（部署副本 kickstart 后逐项）

| # | 项 | 判定 |
|---|---|---|
| 1 | GET /api/health | 200 + library_dir + dirs 摘要 |
| 2 | GET /api/search?q=七里香&source=kugou | 200 + songs 非空 |
| 3 | GET /api/song?ref=… | 200 |
| 4 | GET /api/lyric?ref=… | 200 + text 非空 |
| 5 | POST /api/download（form ref）+ tasks 轮询 | queued→done，file_url 正确 |
| 6 | GET /api/tasks?state=all / :id / cancel 形态 | 200/4xx 正确 |
| 7 | GET /music/<文件> + Range | 200/206 |
| 8 | **新** GET /api/library + dirs add/remove | §S1 验收 1/4/5 |
| 9 | **新** GET /media/d1/<中文> + Range + 304 | 200/206/304 |
| 10 | **新** GET /api/fx + /fx 静态 + Range | §S2 验收 1/2 |
| 11 | **新** GET/POST /api/fx/preset + 重启持久 | §S2 验收 3 |
| 12 | **新** GET /api/lyric/local（命中/兜底/只读回退） | §S2 验收 4/5/7 |
| 13 | 客户端 build.sh | **全量编译 0 warning** |
| 14 | 重启后 g_cache 失效复认 | 旧 ref 404 → 重新 search 恢复（已知坑非回归） |

### 金路径（截图走查用 DebugShot 链）

1. **目录曲库金路径**：客户端添加 test-local 两目录 → 歌出现在库（「目录」标识）→ 双击播放 → 进度推进 → 无词歌**自动补词出词 + 旁落 .lrc**。
2. **音效金路径**：切「重低音」→ 播库内歌（/fx URL）→ 播目录歌（同链）→ 切回原音回 /music/；重启 app 预设保留。
3. **歌词新链路金路径**：02 目录库里没有的歌 → 登记 → 批量补词（列表 hasLrc 变真）→ 播放带词；记一条 source=lrclib 的兜底证据（合辑怪名构造）。
4. **部署复验**：S 轨改动 rsync + kickstart 后金路径 1-3 复跑。
5. **音箱链路零回归**：/music/ 静态原样 + 下载 file_url 行为不变（preset=0 时）——bridge 不动的实证。
6. 视觉走查：库面板（目录菜单/标识）、播放条（音效入口）对照 design-spec 令牌无裸数值。

---

## 5. 约束回写

- **可写**：leyinbox-api/（app/、docs/、test-local/、config）、leyinbox-mac/（Sources/、docs/）、部署副本 ~/leyinbox-api/（仅 rsync + 配置）、测试素材目录。
- **禁**：git push；删 library/ 与 data/ 现有文件；**rsync 必排除 library/ data/（建议连 test-local/）**；**不动 bridge.sh**（D2 音箱跟随= file_url 烘焙，桥接零改动）；新依赖先说明（零新依赖：ffmpeg 已有、LRCLIB 是 HTTP）。
- **高风险先问用户**：launchd bootout/bootstrap（**kickstart 可自做**）；动 data/tasks.json；音箱实盘。
- **双副本纪律**：改开发区 → rsync → `launchctl kickstart -k gui/$(id -u)/com.leyinbox.api` → /api/health 验证；.lenocache 是 hash 名。
- **新增 data 文件**（不算破坏性）：data/library_dirs.json、data/fx_prefs.json、data/fx_cache/——rsync 排除 data/ 后**部署副本首次运行自动重建**，开发区测试数据不迁移（预期行为，写进台账）。

## 6. LenoLang 任务书级提醒（S 轨必读）

1. `times.ms()` 返回 float——int 赋值 `_int()`。
2. g_cache 重启失效——旧 ref 404 要重新 search；歌词链路内部先搜天然规避。
3. serveWorkers 入口纪律——worker 入口 = arity2 具名模块函数 + 阻塞 accept；新 handler 只进路由表。
4. **Dict 首写冻结**——fx 预设表/目录注册表用函数字面量返回或一次构造；`req.set("params", params as any)` 纪律照抄 _run_route 注释。
5. **模块级 var RMW 竞态**——g_seq/g_cache 已知未修；**g_dirs 新增但「读多写极少 + 单端点写」模式**（登记低频），不加锁不扩热点，写路径只走 dirs 端点单点。
6. **handler 抛异常有 500 兜底**（http_app 修复注释）——但 lrclib/ffmpeg 失败要自己 catch 归业务错误码，别靠兜底。
7. **路由 params 已 url_decode、逐段匹配段数相等**——/media/:dir/:name 的 name 单段无 `/`；handler 再挡 `..` 双保险。
8. **system() 引号**——中文/空格单引号包裹；含 `'` 名字转义或 400 拒绝；ffmpeg 绝对路径 `/opt/homebrew/bin/ffmpeg`（launchd PATH 窄）。
9. **同步渲染阻塞 worker**——0.3-6s 可接受；tmp+mv 原子防 4 worker 并发写同缓存。
10. statics 只收 GET/HEAD；路由表优先于 statics——/media 用路由不与 /music 静态打架。
11. server.log 膨胀——测试期留意 truncate。

## 7. 工量预估与分棒

| 步骤 | 量级 | 说明 |
|---|---|---|
| S1 多目录基建 | ~300 行 LenoLang | 最大新代码面=h_media 文件服务（参照段现成） |
| S2 fx+歌词 | ~380 行 | fx 链 ~200 + lrclib 协议 ~100 + 批量补词 ~80 |
| C1 列表+目录 UI | ~220 行 Swift | re-key 波及面大但都是机械改 |
| C2 歌词消费 | ~70 行 | 薄 |
| C3 音效 UI | ~120 行 | 薄 |
| C4 验证 | — | smoke 14 项 + 金路径 6 条 |

**分棒（300 轮老坑：台账先行，每棒独立交卷）**：

- **棒 1（S1）**：多目录基建 + 部署复验 + S1 验收全绿。
- **棒 2（S2）**：fx 链 + 歌词协议 + 批量补词 + 部署复验。依赖棒 1。
- **棒 3（C1+C2）**：客户端列表/目录/歌词消费。C1 可在 S1 施工期**并行开发**（契约 §4/步骤表已定响应形态），联调等 S1 完。
- **棒 4（C3+C4）**：音效 UI + 全量验证收口 + 金路径截图。
- 双工程师并行时：棒 1 ∥ 棒 3（前半）→ 棒 2 → 棒 3 联调 + 棒 4。
- 每棒开工第一件事：续写 `docs/feature-plan-progress.md` 或自建 `<棒名>-progress.md`，步骤→状态→证据指针，死线续跑靠台账。
- 审查（RV）：服务端两模块 + 客户端 diff + **开发/部署副本一致性**（rsync 漏同步历战高发）。修复轮量级小免审。

## 8. API 契约表（客户端并行开发依据）

| 端点 | 请求 | 响应 |
|---|---|---|
| GET /api/library | — | `{ok, dirs:[{key, name, path, count, available}], songs:[{dir, name, size, hasLrc}]}`（dir="main"/"d1"…） |
| POST /api/library/dirs | form `path=` | `{ok, dir:{key, path, count}}` / 4xx（重复/不存在/非文件） |
| POST /api/library/dirs/remove | form `key=` | `{ok}` |
| GET /media/:dir/:name | —（URL percent-encoded，服务端已解码） | 文件流（200/206/304） |
| GET /api/fx | query `dir=&name=&preset=`（preset 可缺省=全局） | `{ok, url, codec, cached}` |
| GET /api/fx/preset | — | `{ok, preset, name}` |
| POST /api/fx/preset | form `preset=` | `{ok, preset, name}` |
| GET /api/lyric/local | query `dir=&name=&duration=`（duration 可缺省） | `{ok, text, source, saved}` / 404 / no_lyric |
| GET /api/health | — | 增 dirs 摘要字段 |

既有端点（search/song/lyric/download/tasks/player）响应形态**全部不变**。

## 9. 交卷三段式（v2）

### 完成清单
- 更正消化：拍板表四项全推荐落定；v1 乙专属内容退役留痕（文首修订记录 + 台账修订轮节）。
- 修订轮新证三条：_match_pattern 逐段+多参、path 先 decode 再路由、http_static.serve 全量读/Range 在派发层——支撑 /media 动态路由定案。
- 七个设计点 v2 重裁（URL 方案与运行时登记/目录持久化/客户端薄模型/歌词服务端编排+D4=A/D5 结合/音效全局预设+音箱 file_url 烘焙/UI 不派设计师）+ 测试素材。
- S1/S2/C1-C4 步骤含文件、客观验收、风险；smoke 14 项 + 金路径 6 条；约束回写（新增 data 文件说明）；LenoLang 十一条；API 契约表 9 端点；四棒分棒。

### 修正清单（v1 → v2）
- D1 乙→甲：file:// 播放分支退役、客户端扫盘改拉端点、目录真相在服务端、NSOpenPanel 保留但登记走服务端。
- D2 仅 Mac→含音箱：覆盖矩阵特例（目录歌仅原音+提示 toast）作废；新增全局预设 + file_url 烘焙机制（音箱零改动的关键设计）。
- 歌词链路：客户端编排（/api/search+/api/lyric+LRCLIB 直连）→ **服务端编排**（/api/lyric/local + lrclib_lyric.leno 协议文件 + 服务端批量）。
- D4 落盘方从客户端写改服务端写（推荐结论 A 不变，理由更新）。
- 书签议题彻底退役（服务端扫盘，客户端零文件系统权限）。

### 存疑项
1. h_media 的 Range/206 在 handler 层的实现顺滑度（有参照段；不顺则 200 全量先行、206 快速跟进——验收里 206 必达但允许拆两小步）。
2. realpath 归一的 LenoLang 通路（system() `pwd -P` 兜底）。
3. `-compression_level 8` 耗时增量（S2 实测记录）。
4. LRCLIB v2 beta 兼容性（兜底切 v1 search）。
5. mp3 codec + miplayer 音箱组合未实证（D6 默认 FLAC 零风险；音箱实测需用户醒）。
6. 合辑多段名搜索命中率（批量补词跑 test-local 时观测）。