# 乐音盒三新功能全量审查报告 —— 服务端 + 客户端 + 部署一致性

> 代码审查员 · 2026-12-28 · 权威 = docs/feature-plan.md v2（验收标准）+ 审查任务书（审查面）
> 输入：FEATURE-progress.md、四棒台账（S1/S2/C1C2/C4）、8 个服务端文件 + 5 个客户端文件全文、活服务 30 发只读探针、md5 独立重算
> 台账：docs/review-progress.md

## 0. 总裁定

# ✅ 通过（附修复轮建议）

三新功能（本地目录曲库 / 音效预设 / 歌词自动下载）实现质量高：契约表 9 端点全兑现、re-key 键位无漏网、部署 8 文件全等、smoke/金路径证据可信且探针独立复现。**无 F 级**（无错误行为实锤 / 数据丢失 / 安全洞 / 兼容性破坏）。**R 级 12 条**，其中 4 条建议进一个小修复轮（合计 <100 行改动），其余挂账或随下轮。

- 量级裁定依据（沿用九战/十一战惯例）：修复轮量级小（~60-90 行、4 处、全在已知文件内）⇒ **免审**，修复轮自验即可。
- leader 要拍板的事见 §5。

---

## 1. 服务端审查

### 1.1 library_dirs.leno（311 行，S1 新）

**结论：干净，设计意图与计划 §2.1/§2.2 逐条对得上。**

| 检查点 | 结果 |
|---|---|
| realpath_norm 先删 tmp 再跑（bug3 修复在码） | ✓ L69-79 |
| add_dir 写时复制重建（bug4 frozen 修复在码） | ✓ L284-289 |
| key 分配 take(0,1) 双端闭区间修复 + `v>=n`（bug1/bug2） | ✓ L274-278 |
| remove → json 落盘 → 重启持久 | ✓ 探针复认（remove d2 → kickstart 仍消失在 S1 台账）|
| scan 隐藏判定只看 root 之下相对段（登记目录本身叫 .music 不算隐藏） | ✓ L106-119 |
| sh_quote 单引号转义 | ✓ L55-63 |
| audioExts 7 种与客户端同值 | ✓ |
| 种子去重（json 缺失才用 config 种子；与主库 realpath 相同跳过） | ✓ L207-219 |

观察项（不阻塞）：
- **O(n) shell fork**：add_dir 去重循环对每个已登记目录跑一次 realpath_norm（每次 fork 一个 shell）。n≤几十、登记低频，单用户可接受。记 R11。
- **remove+重登记 key 漂移**：key 不复用是 add_dir 有意设计（防旧引用撞车，L269 注释）；本轮审查探针 remove d1→重登记后 key 变 d4 实证。客户端 libraryDirs 拉端点动态刷新，无静态引用，无碍。**行为文档化即可**（记 R11 附注）。
- g_dirs 模块 var 无锁 = g_cache 同款家庭单用户模式，计划 §6 坑位 5 明示 ✓。

### 1.2 fx_preset.leno（214 行，S2 新）

**结论：干净。** 7 预设表与 multidir-audio-research §2.4 参数逐项一致；bake_url 渲染失败回 /music 兜底（bridge 首播不吃 404）✓；tmp 带 pid 防 4 worker 互踩 ✓；`-f flac` 显式 muxer（bug6）✓；子目录 mkdir（bug7）✓；cache_key mtime+size 进键天然失效 ✓。

观察项：
- **h_fx 的 preset 越界映射成 502**：`fx.ensure` 回 `{error:"bad_preset"}`，h_fx 只特判 not_found，其余全走 render_failed 502（api.leno L752-755）。契约语义上 99 越界是客户端参数错（400）。探针实证：`preset=99 → 502 render_failed`。轻——客户端只会发 0-6。记 **R5**。
- cache_key ext 恒 flac（mp3 codec 扩展位未实装）——D6 默认 FLAC + 文档化 ✓。
- g_preset 单点写（POST 端点）不扩 RMW 热点 ✓。

### 1.3 lrclib_lyric.leno（101 行，S2 新）

**结论：协议层干净**（prepare 三件套 UA/30s/SSLVerify ✓、v2 裸数组容错 ✓、双键名 pick ✓）。

**缺口一条**：计划 §2.4 承诺「30s 超时 + 1 重试；429 读 Retry-After」，代码只有超时（prepare 灌 30s）——**1 重试与 Retry-After 均未实装**：`_get` 失败即回空串，调用方无重试逻辑。影响：LRCLIB 偶发 5xx/超时直接归 no_lyric（可重放：重登记/重播放再试），批量补词中途 429 则该首跳过（幂等重跑兜底）。记 **R6**（兜底源 + 幂等重跑兜底，轻）。

### 1.4 api.leno 新增段（9 路由 + handlers + 批量补词）

**结论：路由/handler 与契约表 §8 逐端点核对全对。** 重点面：

**h_media 路径安全**（任务书指定重点）：
- 双保险守卫：`..`/`.`/前导 `/`/内嵌 `/` 全挡（L656-664）+ 路由段数相等内建保证 ✓
- 探针实测：`/media/d1/..` → 404（段数不等落空）、`..%2F` 编码 → 404、`zzz` dir → 404 dir_not_found ✓
- **残余面 = symlink 逃逸**：登记时 realpath 归一只归一根目录；目录内若有指向外部的 symlink 音频文件（如 `/media/d1/link.flac → /etc/...`），name 段合法即可读出。**评估**：局域网单用户、目录是用户自己的地盘、文件须是用户自己放的 symlink——威胁模型与计划 §2.1「realpath 归一 + 文档化局域网单用户风险低」一致，**不构成 F**。文档化即可（记 R11 附注）。
- 文件服务 200/206/304 完整（etag=size-mtime 同 http_static 公式）；media_range 越界钳制（start>=size→416、end 钳 size-1、suffix range 支持）✓。

**frozen 写时复制覆盖**：add_dir（L284-289 重建）✓、remove_dir（L303-309 重建）✓、scan 行 Dict 字面量一次构造 ✓、list_dirs 行拷贝 ✓。所有 g_dirs 写路径都走 rebuild ✓。

**g_dirs/g_cache 并发面**：g_dirs 读多写极少单端点写（计划明示不加锁）✓；g_cache 暴露面见 §4 存疑裁定 2。

**批量补词 worker**：通道容量 8、500ms 间隔（**实测 sleep 单位=毫秒**，见 review-progress）、幂等 hasLrc 跳过、失败静默、完成日志 ✓。schedule_fill 的 g_fill_ch null 检查有 TOCTOU 窗口（两 worker 同时首登记可起两线程）——评估：登记是人工低频操作、双登记同毫秒概率极低、后果只是补词跑两遍（幂等无害）。记 R11 附注不修。

**ffmpeg 命令拼接注入面**：`shq()` 对 src/tmp/dst/af 全单引号转义 ✓；文件名含 `'` 的文件名（转义后 `'\\''`）安全 ✓；af 参数表是常量 ✓。注入面关闭。

**歌词链 fetch_local_lyric**（任务书指定重点）：
- 三件套（setTimeout+SSLVerify，bug9）✓；kugou 空候选 continue + 双向 contains（C4 修）在码 ✓；tried<=3 防拖 ✓；lrclib artist 双向 contains 容差 + duration ±2s ✓；sidecar 名 = base+.lrc（不重拼）✓；只读回退 saved:false 不崩 ✓。
- **发现一条真实歌词错配**（见 R2）：歌手非空时候选判定只有 `rn == title`，无 artist 判定。

### 1.5 tasks.leno 烘焙 + server.leno 接线

- done 分支 `task.set("file_url", fx.bake_url(extra))` 一行 ✓；bake 内部 mkdir+渲染+失败回 /music 三重兜底 ✓。
- **烘焙在管理线程同步渲染**（0.3-6s 阻塞 task_loop）：期间 progress 消息积压在通道（256 容量）——单用户低频下载可接受；计划 §2.6 明示「渲染在管理线程同步做」✓。与悬案 1（管理线程死亡）叠加时这个同步渲染是潜在死因候选之一（bake_url 的 system() 或 dirs.stat 抛异常会带走 loop——见存疑裁定 1 的量级建议）。
- server.leno：/fx 静态挂载（fx.cache_dir() 固定根）+ ldirs.start + fx.start 都在 serveWorkers 之前 ✓；接线序正确。
- kugou_lyric.leno/kugou_core.leno：C4 的两处修复实际落在 api.leno fetch_local_lyric（任务书列这两文件为 md5 对表对象，S2 期 setSSLVerify 修复面）——无新问题。

---

## 2. 客户端审查

### 2.1 API.swift（+7 模型）

与契约表 §8 逐字段对照全对（LibDir/LibSong/LibraryResponse/DirAdded/DirAddResponse/FxPresetResponse/FxResolveResponse/LocalLyricResponse）✓。无冗余字段、键名映射（snake_case）正确。

### 2.2 Store.swift（819 行，re-key 主轴）

**四处键位全查干净**：
| 键位 | 现状 |
|---|---|
| durationCache | id = dirKey+"/"+fileName；loadDuration 传 `s.dir+"/"+s.name`；loadLyrics local 态查 `dir+"/"+name` ✓ |
| currentLibraryFile | playLibrary 置 `file.id`；LibraryRow isCurrent 比 `file.id` ✓ |
| libraryHighlight | revealInLibrary 置行 id（回退 "main/"+fileName）；LibraryRow 比 `file.id` ✓ |
| Finder/reveal | LibraryRow contextMenu 用 `file.path`（服务端响应 path）✓ |

- **lyricRef 死字段退役确认**：NowPlaying 只剩 lyricSource（LyricSource 两态）；PendingPlay.lyricRef 是下载自动播的另一结构体合法字段（§5.5 语义保留）——无残留消费者 ✓。
- playLibrary 分流：main → /music、目录 → /media；歌词 main 走 ref 反查兜 local 态（双保险好设计）✓。
- resolveStream 三分支（fxPreset==0 短路 / api/fx 解析 / 失败兜底原生不阻断播放）✓；超时 30s 覆盖首渲染 6s ✓。
- setFxPreset：POST 全局 → 当前曲目重解析 → seek 保持进度（Store.seek 规避 Task 内 async 重载坑）✓；连点竞态「最后一次为准」注释明示 v1 接受 ✓。
- playTask：fileUrl /music/ 前缀 + fx≠0 → 现解析；已烘焙 /fx/ 或外链原样 ✓。
- refreshLibrary 拉端点 + coverURL 本地探测 + sortLibrary 三态 ✓。

观察项：
- **lyricRefForLibraryFile 反查误匹配**（低概率）：按 `file_url.lastPathComponent == fileName` 匹配——目录歌若与主库某任务 file_url 尾段同名（例如 d4 里放了一份从主库拷来的「七里香 - 周杰伦.flac」），目录行播放会拿到 main 任务的 ref 走 /api/lyric——**多数情况拿到的还是同一首的词，且 d1 七里香场景实测有 sidecar 先行命中**，实际伤害≈零。记 R10 观察。
- **byAdded 沉底**：created 恒 nil → 组内按 fileName——计划已知面（服务端列表无创建时间）✓ 挂账。

### 2.3 LibraryPanel.swift

目录菜单（添加目录… / Divider / 每目录行 available 分支「移除 X · N 首|不可用」）✓；NSOpenPanel 多选 + 循环 addDir ✓；副行「目录」末段（截断序最末）✓；空态文案补「或从目录添加」✓；scaleText 时长缓存聚合 ✓。无新造令牌（LBSpacing/LBSize 全令牌）✓。

### 2.4 PlayerBar.swift

fxMenu：7 预设同名表与服务端 fx_name **逐字一致** ✓；当前预设 checkmark + 图标着色（preset≠0 accent）✓；音量区左落点符合计划 §2.6 UI 表 ✓。

### 2.5 DebugShot.swift（低优先级）

命令协议增广正确（section 中文 rawValue 双匹配修复、play=dirKey|fileName 真链、fx=、dumpwins、弹层合成留档恒 extras=0）——诊断工具，无生产影响 ✓。

### 2.6 构建

删 `.build/out` + `.build/release` 后**全量重编 0 warning 0 error**（审查员独立三轮确认，末轮 grep 双零）✓——C4 报告第 13 项复验通过。

---

## 3. 部署一致性

- **md5 独立重算 8/8 全等**（审查员自跑，非抄报告）：api / library_dirs / fx_preset / lrclib_lyric / tasks / server / kugou_lyric / kugou_core——与 C4 报告表逐行吻合 ✓。
- 客户端无 rsync（开发目录即运行源）✓。
- 活服务 = 部署副本 18080（PID 存活，探针全打它）✓。
- tasks.json 烘焙引用完整性：2 枚 /fx/ file_url 指向的文件**全部在盘**（fx_cache/2、/4 各就位）✓——音箱桥接拉流不破。

---

## 4. 已知存疑项裁定表（任务书 7 项逐项）

| # | 存疑项 | 裁定 | 依据 |
|---|---|---|---|
| 1 | **tasks 管理线程静默死亡第二次**（submit queued 但 g_tasks 无、快照冻结、stdout 吞死因） | **本轮修**（加固三件进修复轮） | 两次同签名抓现行（十战取消链 + 本轮 05:22/06:28 两度），死因不可考是因为**没有日志可看**——stdout 块缓冲把死前痕迹全吞。这不是「再挂一次账」的问题：第三次发生时用户侧表现是**所有下载静默失效**（queued 永远不跑、无报错）。加固三件全是小改：① loop 体包 try/catch（每轮消息独立捕获+打印栈）② `_job` 传值核查（submit fire-and-forget 已有——补管理线程收到 add 后回发 ack 或至少 print id）③ 看门狗（health 端点加管理线程心跳时间戳，>60s 未更新标 stale——h_health 已读快照，加一行心跳文件读写即可）。另建议 **stdout 加行缓冲**（setvbuf 或每 print 后 flush——server.log 吞死因的直接原因）。量级 ~40 行，全在 tasks.leno + server.leno，免审。 |
| 2 | g_cache row-null 500（songrow 判空缺失） | **随修复轮修**（一处判空 ×4 读侧） | server.log 5 处完整栈（4×h_download + 1×h_song）实锤：`crow is null` 过了但 `crow as Array` 为 null → parsing.at 炸。写侧唯一 set 在 h_search（行不会 null）⇒ 最可能 = 4 worker 无锁 Dict 并发 get/set 读到 null 槽（g_cache/g_seq 同款 RMW 已知面新暴露点）。重搜索自愈 ⇒ 非 F。修 = h_download/h_song/h_lyric/h_player_play 四处 `row is null` 判空归 404（~8 行）。长期锁/copy-on-write 挂 v1.1。 |
| 3 | kugou h_song 502 旧账（h_song 不读 rowurl） | **挂账**（修法留档已充分） | S2 复核结论成立：任务路径靠 rowurl 所以绿、h_song 从不读 → CDN 对这些 id 回空。本轮探针复认 502 但 lyric?ref= 同 ref 200（1455 字）——**下载链与歌词链都不伤**，只伤 /api/song 详情端点的直链预览。修法一行（h_song 先查 g_cache rowurl 非空直接回）。量级极小，可搭修复轮顺风车（修不修 leader 定，倾向修——一行换端点复活）。 |
| 4 | 子目录歌单段 name 不可达（02/sub/夜的路 经 /media 与 /api/lyric/local 不可达） | **挂账 v1.1**（计划级设计已裁定） | 单段路由是 §2.1 定案（`_match_pattern` 段数相等），sub/ 的歌出现在列表（hasLrc 可探）但播放 404——**列表与播放不一致**是真实体验瑕疵，但多段名方案（路由改 :name* 或 query 传 path）是计划级议题，v1.1 已立。建议修复轮顺手在 feature-plan v1.1 议题清单补一行「列表行对含 / 的 path 做可达性标注或过滤」（防用户双击 404 困惑）——不修代码也行。 |
| 5 | fx_cache 1/3 残留 ~172M 可手删 | **维持留档**（C4 裁定正确） | 2/4 被 tasks.json 烘焙 file_url 引用必须留（探针核实在盘）✓；1/ 两份七里香（mtime 1798183141 是 library 源 + 1798395605 是 d1 副本源）与 3/ 一份——缓存键含 mtime+size 天然失效，残留只是磁盘占用。用户手删即可（数据区破坏操作留人）。**注意**：fx/1 的两份不是重复渲染 bug——是两个不同源文件（library 与 test-local/01 副本 mtime 不同）各自命中键。 |
| 6 | 终态 tasks_done=106 vs 报告 117 | **结案**（波动解释成立） | 117 = tasks.json 总枚数（106 done + 7 failed + 4 cancelled）；106 = health tokens.tasks_done 只数 done。**两个口径**，非数据丢失。审查员独立读 tasks.json 复算：total 117、done 106 ✓ 完全对平。 |
| 7 | LRCLIB v2 字段容错单曲验证 / byAdded 沉底 / 4 处 dbg 保留 | **均轻，挂账** | v2 容错已做（裸数组+双键名）且 Teardrop 金证据走通 get/{id}；byAdded 计划已知面；dbg 打印是本轮排障主力（编码悬案破案靠它）——文档化保留定性正确，线程加固时一并加 flush。 |

---

## 5. F/R 分级清单

### F 级（必须修）——无

### R 级（酌情修）

| # | 位置 | 现象/影响 | 建议修法 | 量级 |
|---|---|---|---|---|
| **R1** | tasks.leno task_loop + server.leno | **管理线程死亡第二次抓现行**（存疑 1）：死因不可考因 stdout 块缓冲吞痕；第三次发生时全部下载静默失效 | 加固三件：loop 体 try/catch + 消息级日志（id/cmd）+ health 心跳（管理线程每轮更新 data/.heartbeat，h_health 回显 age）；**stdout 行缓冲**（print 即 flush） | ~40 行，免审 |
| **R2** | api.leno fetch_local_lyric L840 候选判定 | **歌词错配实锤**：歌手非空时只判 `rn == title`——server.log 抓到 Creep (Abbey Road Live) 拿了 Jonas Blue《By Your Side》的词（text=1522 落盘 sidecar）。修了 artist=="" 分支的 contains，artist 非空分支反而裸奔 | 候选判定补 artist 沾边：`ra == artist or (ra.has(artist) or artist.has(ra))`（与 C4 修的空分支对称）；已错配的 sidecar（Creep.lrc 现是 By Your Side 词）删除重拉 | ~6 行 + 1 文件清理 |
| **R3** | api.leno h_download/h_song/h_lyric/h_player_play | **g_cache row-null 500**（存疑 2）：5 处栈实锤，crow 非 null 但 as Array 为 null → parsing.at 炸 500 | 四处补 `row is null` 判空归 not_found 404（重搜索自愈不变） | ~8 行 |
| **R4** | api.leno h_song | **kugou 502 旧账**（存疑 3）：详情端点直链预览死，下载/歌词链不伤 | h_song 先查 g_cache 行 rowurl 非空直接回（修法留档已有）；一行换端点复活，建议搭 R1-R3 顺风车 | ~3 行 |
| **R5** | api.leno h_fx L752-755 | preset 越界（99）映射 502 render_failed，语义应为 400 bad_param | err == "bad_preset" 分支映射 bad_param | ~2 行 |
| **R6** | lrclib_lyric.leno _get | 计划承诺「30s+1 重试、429 读 Retry-After」未实装——失败即空串 | _get 加一次重试；429 时读 Retry-After 头睡后重试一次（批量补词遇 429 整目录跳过是真实场景） | ~15 行 |
| R7 | library_dirs.leno add_dir | 去重循环 O(n) 次 fork shell（realpath_norm per 目录） | 登记时只对新路径归一、已登记路径存归一后的值直接比对（json 里存双字段或比对时惰性归一缓存） | ~10 行，可挂 v1.1 |
| R8 | Store.swift lyricRefForLibraryFile | 目录歌与主库任务 file_url 尾段同名时误取 main 的 ref（实际伤害≈零：同曲同词/sidecar 先行） | main 行反查前加 `dirKey=="main"` 前置（现在目录行已走 local 态分支——真正暴露面是 main 行 tasks 反查，已隔离；仅剩理论面） | 观察即可 |
| R9 | api.leno schedule_fill | g_fill_ch null 检查 TOCTOU（双 worker 同毫秒首登记起两补词线程；幂等无害） | 登记加锁或预建通道（启动即建） | ~3 行，可挂 |
| R10 | tasks.leno done 分支 | bake_url 在管理线程同步渲染 0.3-6s，期间 progress 积压（256 容量）——与 R1 叠加时是潜在死因候选 | R1 的 try/catch 落地后此风险被兜住；长期可把 bake 移下载线程 done 前做 | 随 R1 |
| R11 | library_dirs/api 文档面 | 三件文档化：symlink 逃逸残余（目录内 symlink 文件可读外部）/ remove+重登记 key 漂移 / h_media 无 Last-Modified 头（etag 单通道） | 台账/计划 v1.1 补文档节，不改码 | 0 行 |
| R12 | 子目录歌单段 name | 存疑 4：列表有行、/media 404 | v1.1 多段名议题；建议列表行对含 / 的 path 标注/过滤防双击 404 | v1.1 |

**修复轮建议范围**：R1 + R2 + R3 + R4（+R5 顺手 2 行）——合计 ~60 行，全在 tasks.leno/api.leno 两个已知文件，R2 需删错配 sidecar（Creep.lrc）重拉验证。**量级小免审**（九战/十一战惯例），修复轮自验 + leader 抽探针即可。R6-R12 挂账 v1.1 或下轮。

---

## 6. 探针证据索引（审查员独立复现）

- md5 8/8 独立重算全等（非抄报告）。
- /media 200/206/304 + 穿越三连（`..` 段→404、`..%2F`→404、unknown dir→404）。
- /api/fx cached 命中、静态 206、preset=0 短路、bad preset→502（R5 证据）、缺文件→404。
- /api/lyric/local 四形态：sidecar 1261B / kugou text=0→continue→lrclib→no_lyric 干净收敛 / dir 404 / 缺参 400。
- **批量补词全链实测**：remove d1 → 重登记 → 合辑怪名 4s 走完（kugou rows=10 → lrclib cands=0 → no_lyric）⇒ sleep(500)=毫秒实锤。
- 回归：search 200(1s) / song 502 旧账复认 / lyric ref 1455 字 / tasks 117 / music 206。
- tasks.json 独立复算：117 total = 106 done + 7 failed + 4 cancelled（存疑 6 结案）。
- 烘焙引用完整性：2 枚 /fx/ file_url 文件在盘。
- 客户端全量重编 0 warning 0 error（删缓存三轮）。
- R2 歌词错配铁证：server.log L251-252（Creep (Abbey Road Live) → By Your Side/Jonas Blue text=1522）。
- R3 栈铁证：server.log 5 处完整栈（api.leno:378/391 两版行号）。

## 7. 探针副作用登记（审查员对活服务做的唯一写操作）

- d1 remove → 重登记（sleep 单位验证）→ key 漂移为 d4 → remove d4 → 再登记 → **终态 dirs = d2/d3/d4**（test-local/01 现挂 d4，/media/d4 206 可播已验）。
- fx_cache 无新增（全部走 cached 命中路径）；g_cache 被我探针灌了晴天 kugou 行（无害，重启自然失效）。
- 建议终态：d4 保持（key 漂移无害）或用户手 remove 重登回 d1——都可用。

## 8. 交卷三段式

### 完成清单
- 服务端 8 文件全文审读（library_dirs/fx_preset/lrclib_lyric/api 新增段/tasks 烘焙/server 接线 + kugou 两文件核对）+ 客户端 5 文件（API/Store/LibraryPanel/PlayerBar/DebugShot + SearchPanel 调用点）+ 部署 md5 独立重算 + 活服务 30 发只读探针 + 存疑 7 项逐项裁定 + 客户端全量重编复验。
- 产出：本报告 + review-progress.md 台账。
- 总裁定：**通过**；修复轮建议 R1-R4（+R5 顺手），量级小免审。

### 修正清单（对既有报告/台账的勘误）
- C4 报告「tasks_done=106 vs 117」非波动——是 done 计数 vs 总枚数两口径（结案，无需留意）。
- C4 存疑 2「songrow 判空缺失」机理精确化：不是 row 内容空，是 `crow as Array` 转 null（并发 Dict 读竞态面），栈 5 处。
- C4 修复清单项「kugou 歌词链 tried<=3 + 空候选 continue」落在 **api.leno fetch_local_lyric**（非 kugou_lyric.leno/kugou_core.leno——那两文件是 S2 的 SSLVerify 修复面）。

### 存疑项（交 leader）
1. 修复轮范围拍板：R1-R4（+R5）推荐 vs 只 R1+R2（最小集）。
2. R2 修完删 Creep.lrc 重拉——重拉会再走 kugou（可能又拿到错的？不会：修后候选判定带 artist 判定，By Your Side 被拦）——验证点。
3. d1→d4 key 漂移终态是否接受（推荐接受，文档化）。
4. R4（kugou h_song 502）一行顺风车修不修（推荐修）。