#!/bin/zsh
# test/smoke.sh — leyinbox-api 端到端冒烟（12 端点 + 错误路径，共 16 检）
#
# 用法：  ./test/smoke.sh [base_url]        默认 http://127.0.0.1:18080
# 前置：  服务已起（cd leyinbox-api && runtime/leno app/server.leno &）
#         库里有 晴天 - 周杰伦.flac（find_local 零传输路径）
# 说明：
#   · JSON 断言用 python3（不依赖 jq）；
#   · 播放器检查是**进程级证明**（afplay 真起真停；无声卡/音箱也成立）；
#   · 第 16 检 /api/admin/shutdown 会真杀服务 ⇒ 冒烟完要重起：
#       runtime/leno app/server.leno > /tmp/lenosrv.log 2>&1 &
#   · cancel 检用 done 任务走 bad_state 错误路径（API 预检 409，done 记录不被翻掉）。

set -u
BASE="${1:-http://127.0.0.1:18080}"
cd "$(dirname "$0")/.." || exit 1
TMP=$(mktemp -d /tmp/smoke.XXXXXX)
PASS=0
FAIL=0

say() { print -r -- "$1"; }
chk() {  # chk <名字> <期望条件已判: 1|0> [实际值]
  if [ "$2" = "1" ]; then PASS=$((PASS+1)); say "  ✓ $1"
  else FAIL=$((FAIL+1)); say "  ✗ $1   [实际: ${3:-?}]"; fi
}
jp() {   # jp <json文件> <python 表达式>（d 已载入；异常⇒ERR）
  python3 -c 'import json,sys
try:
    d = json.load(open(sys.argv[1]))
    print(eval(sys.argv[2]))
except Exception:
    print("ERR")' "$1" "$2"
}

say "smoke → $BASE"

# ---------- ① health ----------
curl -s "$BASE/api/health" -o "$TMP/h.json"
chk "GET  /api/health" \
    $([ "$(jp "$TMP/h.json" "d['ok']")" = "True" ] && echo 1 || echo 0) \
    "$(head -c 80 "$TMP/h.json")"

# ---------- ② search（并留 ref 给后面所有用例） ----------
curl -s "$BASE/api/search?q=晴天&limit=2&source=kuwo" -o "$TMP/s.json"
REF=$(jp "$TMP/s.json" "d['songs'][0]['ref']")
chk "GET  /api/search?q=晴天&source=kuwo  (ref=$REF)" \
    $([ "$(jp "$TMP/s.json" "d['count']>=1")" = "True" ] && echo 1 || echo 0) \
    "$(jp "$TMP/s.json" "d.get('error','?')")"

# ---------- ③ song（direct_url 或 502 resolve_failed 都算端点通） ----------
curl -s -o "$TMP/song.json" -w '%{http_code}' "$BASE/api/song?ref=$REF" > "$TMP/song.code"
SONG_OK=$(jp "$TMP/song.json" "d.get('ok') and str(d['song'].get('direct_url','')).startswith('http')")
chk "GET  /api/song?ref=…  (code=$(cat "$TMP/song.code"))" \
    $([ "$SONG_OK" = "True" ] && echo 1 || echo 0) \
    "$(jp "$TMP/song.json" "d.get('error','?')")"

# ---------- ④ lyric ----------
curl -s -o "$TMP/ly.json" -w '%{http_code}' "$BASE/api/lyric?ref=$REF" > "$TMP/ly.code"
chk "GET  /api/lyric?ref=…  (code=$(cat "$TMP/ly.code"))" \
    $([ "$(jp "$TMP/ly.json" "d.get('chars',0)")" -gt 100 ] 2>/dev/null && echo 1 || echo 0) \
    "chars=$(jp "$TMP/ly.json" "d.get('chars','?')")"

# ---------- ⑤ download（晴天在库 ⇒ find_local 零传输直接 done） ----------
curl -s -X POST "$BASE/api/download" -d "ref=$REF&lyric=false" -o "$TMP/dl.json"
TID=$(jp "$TMP/dl.json" "d['task']['id']")
chk "POST /api/download  (task=$TID)" \
    $([ "$(jp "$TMP/dl.json" "d['ok']")" = "True" ] && echo 1 || echo 0) \
    "$(jp "$TMP/dl.json" "d.get('error','?')")"

# ---------- ⑥ tasks 列表 ----------
curl -s -o "$TMP/tl.json" -w '%{http_code}' "$BASE/api/tasks?state=all" > "$TMP/tl.code"
chk "GET  /api/tasks?state=all  (code=$(cat "$TMP/tl.code"))" \
    $([ "$(jp "$TMP/tl.json" "d['ok'] and isinstance(d['tasks'],list)")" = "True" ] && echo 1 || echo 0) \
    "$(head -c 80 "$TMP/tl.json")"

# ---------- ⑦ task 详情轮询到终态（find_local 命中 ⇒ 秒 done） ----------
ST=""
for i in 1 2 3 4 5 6 7 8 9 10; do
  curl -s -o "$TMP/td.json" "$BASE/api/tasks/$TID"
  ST=$(jp "$TMP/td.json" "d.get('task',{}).get('state','?')")
  [ "$ST" = "done" ] && break
  [ "$ST" = "failed" ] && break
  sleep 1
done
chk "GET  /api/tasks/:id → done  (state=$ST)" \
    $([ "$ST" = "done" ] && echo 1 || echo 0) \
    "$(jp "$TMP/td.json" "str(d.get('task',{}).get('error',''))[:60]")"

# ---------- ⑧ cancel 错误路径（done 任务 ⇒ 409 bad_state，记录不被污染） ----------
CODE=$(curl -s -X POST "$BASE/api/tasks/$TID/cancel" -o "$TMP/cx.json" -w '%{http_code}')
CXE=$(jp "$TMP/cx.json" "d.get('error','')")
curl -s -o "$TMP/td2.json" "$BASE/api/tasks/$TID"
ST2=$(jp "$TMP/td2.json" "d.get('task',{}).get('state','?')")
chk "POST /api/tasks/:id/cancel（done）→ 409 bad_state 且仍 done  (code=$CODE)" \
    $([ "$CODE" = "409" ] && [ "$CXE" = "bad_state" ] && [ "$ST2" = "done" ] && echo 1 || echo 0) \
    "code=$CODE err=$CXE state=$ST2"

# ---------- ⑨ task 详情 404 ----------
CODE=$(curl -s -o "$TMP/t4.json" -w '%{http_code}' "$BASE/api/tasks/tNoSuchTask")
chk "GET  /api/tasks/tNoSuchTask → 404 task_not_found  (code=$CODE)" \
    $([ "$CODE" = "404" ] && [ "$(jp "$TMP/t4.json" "d['error']")" = "task_not_found" ] && echo 1 || echo 0) \
    "$(jp "$TMP/t4.json" "d.get('error','?')")"

# ---------- ⑩ player/play（晴天在库 ⇒ 真播） ----------
curl -s -X POST "$BASE/api/player/play" -d "ref=$REF" -o "$TMP/pp.json"
PID=$(jp "$TMP/pp.json" "d.get('pid',0)")
chk "POST /api/player/play → playing+pid  (pid=$PID)" \
    $([ "$(jp "$TMP/pp.json" "d.get('playing')")" = "True" ] && [ "$PID" != "0" ] && echo 1 || echo 0) \
    "$(jp "$TMP/pp.json" "str(d.get('hint',d.get('error','?')))[:60]")"

# ---------- ⑪ player/status + 进程真在 ----------
curl -s -o "$TMP/ps1.json" "$BASE/api/player/status"
SP=$(jp "$TMP/ps1.json" "d['pid']")
ALIVE=$([ -n "$(ps -p "$SP" -o pid= 2>/dev/null)" ] && echo 1 || echo 0)
chk "GET  /api/player/status → playing + afplay 进程在  (pid=$SP)" \
    $([ "$(jp "$TMP/ps1.json" "d['playing']")" = "True" ] && [ "$ALIVE" = "1" ] && echo 1 || echo 0) \
    "alive=$ALIVE"

# ---------- ⑫ player/stop + 进程真退 ----------
curl -s -X POST "$BASE/api/player/stop" -o "$TMP/pstop.json"
sleep 0.6
GONE=$([ -z "$(ps -p "$SP" -o pid= 2>/dev/null)" ] && echo 1 || echo 0)
chk "POST /api/player/stop → stopped+进程退  (gone=$GONE)" \
    $([ "$(jp "$TMP/pstop.json" "d['stopped']")" = "True" ] && [ "$GONE" = "1" ] && echo 1 || echo 0) \
    "gone=$GONE"

# ---------- ⑬ /music 静态 Range → 206 + 64KB + 魔数 ----------
MURL=$(python3 -c "import urllib.parse;print(urllib.parse.quote('晴天 - 周杰伦.flac'))")
CODE=$(curl -s -r 0-65535 -o "$TMP/r.bin" -w '%{http_code}' "$BASE/music/$MURL")
SZ=$(stat -f%z "$TMP/r.bin" 2>/dev/null || stat -c%s "$TMP/r.bin")
MAGIC=$(xxd -l 4 -p "$TMP/r.bin")
chk "GET  /music/晴天 - 周杰伦.flac (Range) → 206+64KB+fLaC  (code=$CODE sz=$SZ)" \
    $([ "$CODE" = "206" ] && [ "$SZ" = "65536" ] && [ "$MAGIC" = "664c6143" ] && echo 1 || echo 0) \
    "magic=$MAGIC"

# ---------- ⑭ 错误路径：search 缺 q → 400 ----------
CODE=$(curl -s -o "$TMP/e1.json" -w '%{http_code}' "$BASE/api/search")
chk "ERR  /api/search 缺 q → 400 bad_param  (code=$CODE)" \
    $([ "$CODE" = "400" ] && [ "$(jp "$TMP/e1.json" "d['error']")" = "bad_param" ] && echo 1 || echo 0) \
    "$(jp "$TMP/e1.json" "d.get('error','?')")"

# ---------- ⑮ 错误路径：play 未知 ref → 404 not_found ----------
CODE=$(curl -s -X POST "$BASE/api/player/play" -d "ref=bogus%3Axyz" -o "$TMP/e2.json" -w '%{http_code}')
chk "ERR  /api/player/play 缓存无 ref → 404  (code=$CODE)" \
    $([ "$CODE" = "404" ] && [ "$(jp "$TMP/e2.json" "d['error']")" = "not_found" ] && echo 1 || echo 0) \
    "$(jp "$TMP/e2.json" "d.get('error','?')")"

# ---------- ⑯ admin/shutdown（真杀服务；冒烟的收官） ----------
curl -s -X POST "$BASE/api/admin/shutdown" -o "$TMP/sd.json"
sleep 1.3
DOWN=$([ -z "$(pgrep -f "runtime/leno app/server.leno")" ] && echo 1 || echo 0)
chk "POST /api/admin/shutdown → 服务退出  (gone=$DOWN)" \
    $([ "$(jp "$TMP/sd.json" "d['ok']")" = "True" ] && [ "$DOWN" = "1" ] && echo 1 || echo 0) \
    "$(jp "$TMP/sd.json" "?")"

say ""
say "———— 冒烟结果：PASS=$PASS FAIL=$FAIL（共 16 检）————"
if [ "$FAIL" -gt 0 ]; then say "  现场留在 $TMP"; exit 1; fi
rm -rf "$TMP"
say "  服务已被第 ⑯ 检停掉 ⇒ 重起：runtime/leno app/server.leno > /tmp/lenosrv.log 2>&1 &"
exit 0