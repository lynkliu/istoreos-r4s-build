#!/bin/sh
# obv6-dns-check — cron 每分钟执行一次：发现 open-box DNS 策略被改回非 prefer_ipv4 就纠正
# 为什么不用 procd 常驻：实测 open-box 内核重启会挂起 procd 守护（进程假活、循环停摆），
# 独立进程 + cron 触发不受影响，是唯一稳定的方案。
# 冷却：修复后 10 分钟内不再重复（/tmp/obv6-dns.lastfix），避免反复重启内核。

CFG="/opt/open-box/etc/config.json"
LOG="/var/log/obv6-dns.log"
STAMP="/tmp/obv6-dns.lastfix"
COOLDOWN=600

log() {
	echo "$(date '+%Y-%m-%d %H:%M:%S') [cron] $*" >> "$LOG"
}

[ -f "$CFG" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

cur=$(jq -r '.dns.strategy // "none"' "$CFG" 2>/dev/null)
[ "$cur" = "prefer_ipv4" ] && exit 0
[ "$cur" = "none" ] && exit 0

now=$(date +%s)
last=$(cat "$STAMP" 2>/dev/null || echo 0)
case "$last" in
	''|*[!0-9]*) last=0 ;;
esac
if [ $((now - last)) -lt "$COOLDOWN" ]; then
	log "检测到 $cur，冷却中（剩 $((COOLDOWN - now + last))s）"
	exit 0
fi

log "检测到 $cur，开始纠正"
echo "$now" > "$STAMP"
/usr/sbin/obv6-dns-fix.sh >> "$LOG" 2>&1
log "纠正结束，当前=$(jq -r '.dns.strategy // "none"' "$CFG" 2>/dev/null)"
