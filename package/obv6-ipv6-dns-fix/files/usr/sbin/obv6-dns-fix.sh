#!/bin/sh
# obv6-dns-fix — 重置 open-box DNS 策略为 prefer_ipv4（保留 AAAA/IPv6 解析）并按需重启内核
# 适用：open-box 升级后 DNS 退回 ipv4_only，导致 v6 网站解析不到 AAAA 记录
# 用法：
#   /usr/sbin/obv6-dns-fix.sh        修复（仅在策略被改动时重启内核）
#   /usr/sbin/obv6-dns-fix.sh dry    只查看当前策略，不修改、不重启

CFG="/opt/open-box/etc/config.json"
SINGBOX="/opt/open-box/bin/sing-box"

[ -f "$CFG" ] || { echo "[错误] 未找到配置 $CFG"; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "[错误] 缺少 jq"; exit 1; }

# JSON 合法性预检
if ! jq empty "$CFG" 2>/dev/null; then
	echo "[错误] 现有配置不是合法 JSON，已中止：$CFG"
	exit 1
fi

cur=$(jq -r '.dns.strategy // "none"' "$CFG")
echo "当前 dns.strategy = $cur"

if [ "$1" = "dry" ]; then
	exit 0
fi

changed=0
if [ "$cur" = "prefer_ipv4" ]; then
	echo "已是 prefer_ipv4，无需修改。"
else
	ts=$(date +%Y%m%d-%H%M%S)
	cp "$CFG" "$CFG.bak-$ts"
	# 1.1.0：备份只留最近 5 个，防止守护长期运行堆积
	ls -1t "$CFG".bak-* 2>/dev/null | tail -n +6 | while IFS= read -r f; do rm -f "$f"; done
	if ! jq '.dns.strategy="prefer_ipv4"' "$CFG" > "$CFG.tmp" 2>/dev/null; then
		echo "[错误] jq 写入失败"
		exit 1
	fi
	mv "$CFG.tmp" "$CFG"

	# 硬校验：JSON 合法；sing-box check 仅作提示，失败不阻断
	if ! jq empty "$CFG" 2>/dev/null; then
		echo "[错误] 新配置 JSON 非法，回滚备份 $CFG.bak-$ts"
		cp "$CFG.bak-$ts" "$CFG"
		exit 1
	fi
	"$SINGBOX" check -c "$CFG" 2>/dev/null || echo "[提示] sing-box check 未通过，请登录面板确认"
	echo "已改为 prefer_ipv4，备份：$CFG.bak-$ts"
	changed=1
fi

# 策略没变动就不重启内核，避免开机/手动调用时多一次 open-box 重启
if [ "$changed" != "1" ]; then
	echo "策略未变动，不重启 open-box 内核。"
	exit 0
fi

echo "重启 open-box 内核使策略生效..."
/etc/init.d/openbox restart >/dev/null 2>&1

# 轮询等待内核注册运行，最多 20 秒
ok=0
i=0
while [ "$i" -lt 20 ]; do
	sleep 1
	i=$((i+1))
	if [ "$(ubus call service list 2>/dev/null | jq -r '.openbox.instances.openbox.running // false' 2>/dev/null)" = "true" ]; then
		ok=1
		break
	fi
done

now=$(jq -r '.dns.strategy // "none"' "$CFG")
echo "复核 dns.strategy = $now"
if [ "$ok" = "1" ]; then
	echo "open-box 内核：运行中"
else
	echo "[警告] 内核状态异常，请登录面板查看"
	exit 1
fi
echo "完成。"
