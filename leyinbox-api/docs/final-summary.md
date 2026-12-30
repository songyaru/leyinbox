# 乐音盒三新功能轮 · 最终总结

**任务**：本地目录曲库（多目录）+ 音效设置 + 歌词自动下载
**周期**：12-28 凌晨受理 → 当日全收官（研究 → 规划 → 四棒实现 → 审查 → 修复轮）
**裁定**：审查 ✅ 通过 0 F / 12 R → 修复轮 R1-R5+LR1 销案（量级小免审）

---

## 一、三需求实现摘要

### 1. 本地目录曲库（路线甲·服务端多目录）

- 服务端新模块 `library_dirs.leno`（311 行）：g_dirs 注册表 + `data/library_dirs.json` 持久化（运行时登记零重启）；新端点 `GET /api/library`、`POST /api/library/dirs`、`POST /api/library/dirs/remove`；目录歌走动态路由 `GET /media/:dir/:name`（Range/206/304 自做文件服务，防穿越三连探针全 404）。主库 `/music` 静态原样不动——桥接零迁移。
- 客户端：库面板头「目录」菜单（NSOpenPanel 多选登记/移除）、行副行「目录」标识、refreshLibrary 从扫盘改拉端点、LibFile re-key（dirKey+name）。
- 音箱收益：目录歌经服务端暴露后桥接同源可播，单一曲库真相。
- 终态：39 首 4 目录（main + 测试目录 d2/d3/d4），测试素材含合辑 90MB / 子目录 / 隐藏文件 / 下载链新拿的歌。

### 2. 音效设置（服务端 ffmpeg 预渲染链，app+音箱全覆盖）

- 新模块 `fx_preset.leno`（214 行）：**7 预设**（原音/重低音/夜间/人声清晰/温暖/现场感/动态平衡，参数全 0-clip 验证）；全曲渲染实测 0.3-0.9s；缓存键含 mtime+size 源变更天然失效；FLAC 默认 + codec 字段可切 mp3。
- **音箱跟随关键设计**：全局预设落 `data/fx_prefs.json`（app 与音箱共享），下载 done 时 **file_url 按当前预设烘焙**（≠0 → /fx/ URL）——**bridge.sh 零改动**，音箱 miplayer 拿到的就是音效版。
- 客户端：播放条音效菜单（7 预设）、切换 POST 全局 + 当前曲目重解析保持进度、未渲染首放等渲染失败兜底原生。

### 3. 歌词自动下载

- 主源=现有五源**先搜后查**（/api/search 拿 ref → /api/lyric，零新协议）；兜底=**LRCLIB**（新协议 `lrclib_lyric.leno` 101 行，免费无鉴权，UA 升档 ~90 req/min、duration ±2s、429 Retry-After）。
- 新端点 `GET /api/lyric/local?dir=&name=&duration=` 服务端编排；落盘=A sidecar 写用户目录（只读回退静默）；触发=**结合**——目录登记批量补词（500ms 间隔幂等）+ 播放按需兜底。
- 三链全证实：sidecar 命中 / kugou 先搜后查（1401B）/ LRCLIB 兜底（Teardrop Live 894B 金证据）。

## 二、关键决策记录

| 决策 | 结论 | 备注 |
|---|---|---|
| D1 多目录 | 甲·服务端多目录 | 用户拍板（初答乙，睡前更正回推荐） |
| D2 音效范围 | 服务端链·含音箱 | 同上；bridge.sh 零改动 |
| D3 歌词源 | 五源先搜后查 + LRCLIB 兜底 | 实测四路对比后照推荐 |
| D4 落盘 | sidecar 写用户目录 | 规划裁定，用户可否决 |
| D5 触发 | 批量补词 + 播放按需结合 | 规划裁定，用户可否决 |
| D6 格式 | FLAC 默认 + codec 可切 mp3 | 照推荐；mp3 音箱实测待醒 |
| UI | 不派设计师 | leader 裁定：现成组件+DesignTokens 拼装，leader 读图走查 |
| 分棒 | 单工程师串行四棒 | S1→S2→C1C2(+C3 裁量并入)→C4，每棒台账先行 |

## 三、验收证据

- **smoke 14/14**、**金路径 6/6**（C4 报告逐项）；修复轮后 leader 复验：md5 8/8 dev=deploy、preset 越界 400、/api/lyric/local 重拉命中、心跳 stale=false。
- **审查**（feature-review.md 214 行八节）：服务端 8 文件全文 + 客户端 6 文件 + 部署独立重算 + ~30 发探针复现，0 F 级。
- **客户端** build.sh 全量 0 error 0 warning。
- **视觉走查**（leader 读图 8 张）：目录/音效菜单内容完整、设计语言无破坏、修复后标题一行收住、Creep Radiohead 真词上屏——F 级 0。
- 音箱回归：/music 206 + 烘焙 file_url 在盘，bridge 零改动。

## 四、遗留清单（v1.1 挂账）

1. **g_cache 并发锁**（撕裂读两形态：null 与 object，现为 is Array 护栏非根治）——证据 ×2 轮。
2. 子目录歌单段 name 不可达（多段名路由议题）；批量补词对其报 file_not_found。
3. kugou h_song 免费行 rowurl 空仍 502（R4 只救 CDN 行 4/10，彻底化 v1.1）。
4. mp3 codec 字段扩展位未实装 + **mp3+miplayer 音箱实测**（需用户醒，一条 ssh 可验）。
5. byAdded 排序 created 全 nil 沉底（服务端列表缺创建时间）。
6. 修复轮三怪象（404 突发×5、uptime 异常、一次空响应，疑 worker 模块态重初始化，10/10 自愈未复现）。
7. fx_cache 1/3 残留 ~172M 可手删（2/4 被烘焙引用必须留）。
8. 歌词 .lrc 头部 hash/id 元数据行被当歌词渲染（视觉走查新见，小）。
9. 死信探针造不出（消息源封闭），管理线程加固走查交账。

## 五、文档指针

`leyinbox-api/docs/`：FEATURE-progress.md（总台账）· feature-plan.md（计划 v2 382 行）· lyric-sources-research.md · multidir-audio-research.md · S1/S2/C1C2/C4/FX-progress.md · feature-review.md（审查 214 行）· 截图 8 张 `leyinbox-mac/docs/screenshots/feature-round/`。