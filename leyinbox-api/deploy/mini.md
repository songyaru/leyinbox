# deploy/mini.md — mini 部署清单（PLAN.md §7 展开）

> 背景：mini（192.168.1.113，M4）上跑着推理服务（:1234 等）、whisper（:8790）、sparkDash。
> **纪律：只加不改**——本项目进程/端口/目录全私有，别人的一概不动。
> launchd 注册**先列步骤征得用户同意才动**；注册前必须手动前台跑通。
> 本文件当前只是清单（M3/M4 交付时 mini 未动过，M5 才执行）。

## ① 端口核对

```sh
# 在 mini 上：确认 18080 空闲（撞了就改 app/config.json 的 port）
lsof -iTCP -sTCP:LISTEN -P -n | grep -E '18080'
# 无输出 = 空闲。顺带记一眼已占用面（:1234 推理、:8790 whisper、sparkDash 的端口）
```

## ② 目录与传输

```sh
# 本机（Mac）→ mini，整目录自包含拷走：
rsync -a --info=progress2 /Users/syr/jobs/searchMusic/leyinbox-api/ songyaru@192.168.1.113:leyinbox-api/
# 内容 = runtime(45MB) + app + library + data + test + deploy
# library 已有歌曲一并带过去；不带也行（部署后用 /api/download 重下，find_local 会自动去重）
```

## ③ 探针重放（六步 FFI 探针）

同 macOS arm64 结论理应等价，但**共享机器必须实证**（尤其 8 处 FFI 修复路径 + 酷我真搜）。

```sh
# 本机：把探针集拷进项目（探针 import 同目录的协议文件，整套带走）
rsync -a /Users/syr/jobs/searchMusic/spike/ songyaru@192.168.1.113:leyinbox-api/probe/
# 排除大文件的话：只带 step*.leno + 同目录 .leno（crypto_math/kuwo_core/kuwo_des/netease_crypto 等）

# mini 上（工作目录 = 项目根）：
cd ~/leyinbox-api
runtime/leno probe/step2_os.leno      # _os() 指纹
runtime/leno probe/step3_ffi.leno     # ffi + libcurl 加载（8 处修复全在这条路径上）
runtime/leno probe/step4_kuwo.leno    # 酷我真搜（真网络）
# 其余 step* 同理逐个跑；判绿标准与 spike/REPORT.md 一致
```

## ④ 金标重放

```sh
# mini 上（金标 import 已指 ../app/，从项目根跑）：
cd ~/leyinbox-api
for f in test/test_*.leno; do
  runtime/leno "$f" >/dev/null 2>&1 && echo "✓ $f" || echo "✗ $f"
done
# 预期 16 绿；5 件绑 GUI/SDL3 的（search_keys/dl_window_open/table_source_row/
# titlebar_actions/player_state）在本机就是红/跳过——mini 同判，不算新账
```

## ⑤ 手动前台跑

```sh
# mini 上：
cd ~/leyinbox-api && runtime/leno app/server.leno
# 另开一个 ssh：
curl -s http://127.0.0.1:18080/api/health
curl -s 'http://127.0.0.1:18080/api/search?q=晴天&limit=1&source=kuwo'
# 两发都回 ok:true 才算过；然后 Ctrl-C 停掉（launchd 注册前不留后台）
```

## ⑥ launchd 注册（需用户点头才动）

```xml
<!-- ~/Library/LaunchAgents/com.leyinbox.api.plist -->
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.leyinbox.api</string>
  <key>ProgramArguments</key>
  <array>
    <string>leyinbox-api 绝对路径/runtime/leno</string>
    <string>app/server.leno</string>
  </array>
  <key>WorkingDirectory</key><string>leyinbox-api 绝对路径</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>…/leyinbox-api/data/server.log</string>
  <key>StandardErrorPath</key><string>…/leyinbox-api/data/server.log</string>
</dict>
</plist>
```

```sh
# 注意 server.leno 的参数默认 "app/config.json" 相对路径 ⇒ WorkingDirectory 必须给对
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.leyinbox.api.plist
launchctl print gui/$(id -u)/com.leyinbox.api   # 确认 state
curl -s http://127.0.0.1:18080/api/health
```

**已知坑（本机记忆，别现踩）**：launchd 派生的进程出 LAN 会撞 **Errno 65 本地网络权限**
（同二进制在 shell 里跑正常）。首启后到 系统设置 → 隐私与安全性 → **本地网络** 里放行
leno 二进制；或者接受「仅局域网入站、不主动出 LAN」实测——本服务的出网全是 HTTPS 拉
音源，**属于出站连接**，所以这个坑大概率会撞，放行是正解。

## ⑦ 音箱侧连通

```sh
# 从音箱（或任意局域网机器）打 mini：
ssh root@<音箱IP> 'curl -s http://192.168.1.113:18080/api/health'
# 音箱拉流路径也验一发（小爱/音箱直接播放 /music/<urlencoded 文件> 的 URL）：
curl -s -o /dev/null -w '%{http_code}\n' 'http://192.168.1.113:18080/music/<urlencoded>.flac'
```

## ⑧ 不碰清单

- 推理服务（:1234 族）、sparkDash、whisper（:8790）的**进程/端口/配置一概不动**；
- 不改 mini 的 ssh/launchd 全局配置（只加自己这一份 plist）；
- `library/`、`data/` 是本项目私有，随便写；
- 端口只在 18080 被占时才改本项目 config.json（不改别人的）。

## ⑨ 回滚

```sh
# 两步即净（自包含设计，无系统级残留）：
launchctl bootout gui/$(id -u)/com.leyinbox.api
rm ~/Library/LaunchAgents/com.leyinbox.api.plist
rm -rf ~/leyinbox-api      # 可选：目录本身也是垃圾时
```

---

## M5 执行记录（2026-12-25，实际做了什么）

### 先说一个身份反转

任务书写「mini = 192.168.**1**.113、ssh 用户 songyaru」——两处都对不上：

- 网段实为 **192.168.0.x**（ssh config 全 0 段）；1.113 ping 不通。
- **192.168.0.113 = 本机**（跑 Qoder 这台）：`sysctl hw.model` = Mac16,10 / Apple M4 / 16GB /
  Model Name "Mac mini"；:1234 是**本机**的 cluster-router；:18080 的 uptime 与本机服务
  逐秒对账（513=513）；22 端口拒连因为 mini 没开远程登录。
- `songyaru` 是 DGX Spark 的 ssh 用户名（任务书抄混）。

⇒ **部署 = 本机自拷**：`rsync -a`（本地）代替 ssh 传输；探针/金标/前台跑全在本机
（同二进制同机器，spike 判据天然同口径，照样重放留证）。

### 九项逐项

| # | 项 | 结果 |
|---|---|---|
| ① | 端口核对 | 18080 占用者 = **本项目自己的旧服务**（pid 51395）⇒ 无撞车；⑤ 前台跑前先停它腾端口 |
| ② | 传输 | `rsync -a …/leyinbox-api/ /Users/syr/leyinbox-api/`（388MB）；对账 app 28/28、test 22/22、library 29/29（9 首 flac 330M）、data 2/2 |
| ③ | 探针重放 | 11 件探针全绿，对齐 spike/REPORT 六步判据：step2 `macos`／step3 ffi 双加载 + libcurl 8.14.1 SecureTransport／step4_kuwo **3 首同结果**（晴天/发如雪/青花瓷 同尺寸）+真直链／step4e baidu 200／step5_crypto params+encSecKey **逐字节一致**／step_cb qsort 排序成功；step4a-4d 探索性探针形态同 spike |
| ④ | 金标重放 | **16 绿 / 5 红**——红的正是豁免五件（dl_window_open/player_state/search_keys/table_source_row/titlebar_actions），同本机口径 |
| ⑤ | 手动跑 | 停旧服务 → 手动起（pid 55671）→ health ok（库路径已指 `/Users/syr/leyinbox-api`）+ search ok → 停 |
| ⑥ | launchd | plist 写好 `plutil -lint OK` → bootstrap → state running（pid 55739）→ **KeepAlive 实测**：kill 55739 → 3s 后自动拉起 55860 → health ok。**Errno 65 没撞**：launchd 进程直接跑通真搜索（出站 HTTPS）——本地网络权限无需手点 |
| ⑦ | 音箱侧 | `ssh xiaoai`（192.168.0.103，免密）→ curl mini health **200 ok** + 拉流 Range **206/65536B** |
| ⑧ | 不碰自查 | 本项目 plist 仅一份；launchd 仅一条目；leno 进程仅一份（无旧服务双实例）；cluster-router 仍活；源目录只读未动 |
| ⑨ | 回滚 | 上面三条命令（bootout + 删 plist + 删目录），未演练（留着是净退路） |

### 验收 6 条

1. **launchd 常驻**：KeepAlive 杀→拉起**实测** ✓；开机自拉起 = RunAtLoad 已注册、
   `launchctl print` state running——**已验证配置 / 未实测重启**（真重启成本高，诚实标注）。
2. **探针+金标**：11 探针全绿 + 金标 16/5（豁免口径）✓
3. **本机 curl** `http://192.168.0.113:18080/api/health` → ok ✓
4. **音箱侧**：health 200 + 拉流 206 ✓（xiaoai ssh 免密，无需用户配合）
5. **回滚**：`launchctl bootout gui/$(id -u)/com.leyinbox.api` → `rm ~/Library/LaunchAgents/com.leyinbox.api.plist` →（可选）`rm -rf ~/leyinbox-api`
6. **运维速查**：
   - 部署路径：`/Users/syr/leyinbox-api/`（源开发目录 `/Users/syr/jobs/searchMusic/leyinbox-api/` 保留）
   - launchd：`com.leyinbox.api`（gui/$(id -u)）
   - 日志：`/Users/syr/leyinbox-api/data/server.log`
   - 手动停：`launchctl bootout gui/$(id -u)/com.leyinbox.api`（KeepAlive 会立刻拉起，
     真停要先 bootout）；手动起：`launchctl kickstart gui/$(id -u)/com.leyinbox.api`
   - 改代码同步：源目录改完 `rsync -a 源/ ~/leyinbox-api/` + `launchctl kickstart -k gui/$(id -u)/com.leyinbox.api`

### 收尾

- 旧服务（源目录那份 pid 51395）已在 ⑤ 前 pkill；现在只有 launchd 一份实例 ✓
- 快照/历史随 rsync 带过来（tasks_done=15 恢复）✓