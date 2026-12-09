#!/usr/bin/env bash
# 触发 R4S iStoreOS 云编译，轮询到结束，下载并校验产物。
# 用法:
#   trigger_build.sh --hw 1 --lan 192.168.2.1            # 触发硬解版
#   trigger_build.sh --hw 0                              # 触发基线版
#   trigger_build.sh --hw 1 --dry-run                    # 只打印将执行的请求
#   trigger_build.sh --watch <run_id> --out ./out        # 只轮询+下载已有 run
#
# 依赖: curl; 令牌文件默认 ~/.gh_token_local（ghp_ 开头）
set -euo pipefail

REPO="lynkliu/istoreos-r4s-build"
WORKFLOW="build-r4s.yml"
TOKEN_FILE="${GH_TOKEN_FILE:-$HOME/.gh_token_local}"
HW=0
LAN="192.168.2.1"
OUT="./firmware"
DRY=0
WATCH=""
INTERVAL=120

usage() { sed -n '2,12p' "$0"; exit 0; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --hw) HW="$2"; shift 2 ;;
    --lan) LAN="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --watch) WATCH="$2"; shift 2 ;;
    --interval) INTERVAL="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

TOKEN=""
if [[ -r "$TOKEN_FILE" ]]; then TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE")"; fi

api() {  # api <method> <path> [data]
  local m="$1" p="$2" d="${3:-}"
  if [[ $DRY -eq 1 ]]; then
    echo "curl -sS -X $m -H 'Authorization: Bearer ***' -H 'Accept: application/vnd.github+json' https://api.github.com$p ${d:+-d '$d'}" >&2
    return 0
  fi
  if [[ -n "$d" ]]; then
    curl -sS -X "$m" -H "Authorization: Bearer $TOKEN" -H 'Accept: application/vnd.github+json' \
      "https://api.github.com$p" -d "$d"
  else
    curl -sS -X "$m" -H "Authorization: Bearer $TOKEN" -H 'Accept: application/vnd.github+json' \
      "https://api.github.com$p"
  fi
}

json_get() { python3 -c "import sys,json;d=json.load(sys.stdin);print($1)" 2>/dev/null || true; }

if [[ -z "$WATCH" ]]; then
  echo "触发 $REPO $WORKFLOW  hw_decode=$HW  lan_ip=$LAN" >&2
  BODY=$(printf '{"ref":"main","inputs":{"hw_decode":"%s","lan_ip":"%s"}}' "$HW" "$LAN")
  RESP=$(api POST "/repos/$REPO/actions/workflows/$WORKFLOW/dispatches" "$BODY")
  [[ $DRY -eq 1 ]] && { echo "dry-run 结束" ; exit 0; }
  # dispatch 返回 204 无 body，等几秒查最新 run
  sleep 10
  WATCH=$(api GET "/repos/$REPO/actions/workflows/$WORKFLOW/runs?per_page=1" | json_get "d['workflow_runs'][0]['id']")
  [[ -z "$WATCH" ]] && { echo "拿不到 run id，手动查：https://github.com/$REPO/actions" >&2; exit 1; }
fi

echo "跟踪 run $WATCH  https://github.com/$REPO/actions/runs/$WATCH" >&2
while :; do
  R=$(api GET "/repos/$REPO/actions/runs/$WATCH")
  STATUS=$(echo "$R" | json_get "d['status']")
  CONCL=$(echo "$R" | json_get "d['conclusion'] or ''")
  echo "[$(date +%H:%M:%S)] status=$STATUS conclusion=${CONCL:-none}" >&2
  [[ "$STATUS" == "completed" ]] && break
  sleep "$INTERVAL"
done

if [[ "$CONCL" != "success" ]]; then
  echo "构建未成功（$CONCL）。取日志：" >&2
  echo "  curl -sS -H 'Authorization: Bearer \$TOKEN' https://api.github.com/repos/$REPO/actions/runs/$WATCH/jobs" >&2
  exit 1
fi

TAG=$(echo "$R" | json_get "d['head_branch']")
TARGET_TAG=$([[ "$HW" == "1" ]] && echo "r4s-24.10-hw" || echo "r4s-24.10")
echo "下载 release $TARGET_TAG 的 assets 到 $OUT" >&2
mkdir -p "$OUT"
api GET "/repos/$REPO/releases/tags/$TARGET_TAG" > "$OUT/release.json"
python3 - "$OUT" <<'PY'
import json,sys,subprocess,os
out=sys.argv[1]
rel=json.load(open(os.path.join(out,'release.json')))
urls=[(a['name'],a['browser_download_url']) for a in rel['assets']]
for n,u in urls:
    p=os.path.join(out,n)
    if not os.path.exists(p) or os.path.getsize(p)==0:
        subprocess.run(['curl','-L','-#','-C','-','-o',p,u],check=True)
    print(n, os.path.getsize(p))
PY
cd "$OUT" && grep img.gz sha256sums > sums.tmp 2>/dev/null || true
[[ -s sums.tmp ]] && sha256sum -c sums.tmp
rm -f sums.tmp release.json
echo "完成：$OUT" >&2