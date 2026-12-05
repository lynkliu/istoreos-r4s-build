#!/bin/sh
# 从简化 UCI /etc/config/l2tpvpn 生成原生 L2TP/IPsec（IKEv1，PSK + PPP 账密）配置，
# 应用防火墙规则。幂等；常驻进程由 procd 实例负责，不在这里手动拉起。

CFG=l2tpvpn

get_cfg() {
	uci -q get "$CFG.vpn.$1" 2>/dev/null
}

# 路由器侧探测公网 IPv4（优先 WAN 接口地址，回退 HTTP 探测）
detect_public_ip() {
	local ip
	ip=$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null)
	[ -n "$ip" ] && { echo "$ip"; return; }
	for ifc in pppoe-wan wan wan0 eth1 eth0.2; do
		ip=$(ip -4 addr show "$ifc" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -1)
		[ -n "$ip" ] && { echo "$ip"; return; }
	done
	ip=$(curl -s --max-time 5 https://myip.ipip.net 2>/dev/null | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -1)
	[ -n "$ip" ] && { echo "$ip"; return; }
	ip=$(curl -s --max-time 5 http://cip.cc 2>/dev/null | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -1)
	echo "$ip"
}

enabled=$(get_cfg enabled); [ -z "$enabled" ] && enabled=1
username=$(get_cfg username); [ -z "$username" ] && username=vpnuser
password=$(get_cfg password)
psk=$(get_cfg psk)
public_ip=$(get_cfg public_ip)
dns1=$(get_cfg dns1); [ -z "$dns1" ] && dns1=192.168.42.1
dns2=$(get_cfg dns2)
subnet=$(get_cfg subnet); [ -z "$subnet" ] && subnet=192.168.2.0/24
pool=$(get_cfg pool); [ -z "$pool" ] && pool=192.168.42.10-192.168.42.250
pool_subnet=$(get_cfg pool_subnet); [ -z "$pool_subnet" ] && pool_subnet=192.168.42.0/24
pool_local=$(get_cfg pool_local); [ -z "$pool_local" ] && pool_local=192.168.42.1

[ -z "$public_ip" ] && public_ip=$(detect_public_ip)

# 确保防火墙放行 / 转发 / SNAT / 代理兼容规则
/usr/sbin/l2tpvpn-firewall.sh apply

# 互斥：停用旧 IKEv2 swanctl、旧 IKEv2 包钩子、旧 Docker 保活脚本，以及系统自带
# xl2tpd / 官方 ipsec 服务，避免双实例抢占 UDP 500/4500/1701
for svc in swanctl ikev2vpn ipsec-vpn xl2tpd ipsec; do
	/etc/init.d/$svc stop 2>/dev/null || true
	/etc/init.d/$svc disable 2>/dev/null || true
done

# 旧 Docker 版 IPsec 容器改为不自动重启，避免开机抢占 UDP 500/4500
if command -v docker >/dev/null 2>&1; then
	docker update --restart=no ipsec-vpn-server 2>/dev/null || true
	docker stop ipsec-vpn-server 2>/dev/null || true
fi

# 停用：停止本服务，防火墙规则保留
if [ "$enabled" != "1" ]; then
	/etc/init.d/l2tpvpn stop 2>/dev/null || true
	echo "L2TP VPN 已停用。"
	exit 0
fi

if [ -z "$psk" ]; then echo "[错误] 预共享密钥未配置"; exit 1; fi
if [ -z "$password" ]; then echo "[错误] VPN 账号密码未配置"; exit 1; fi

mkdir -p /etc/xl2tpd /etc/ppp /var/run/xl2tpd
rm -f /var/run/xl2tpd.pid
umask 022

# 1) strongSwan stroke 连接配置（IKEv1 transport 模式保护 L2TP/1701）
cat > /etc/ipsec.conf <<EOF
version 2.0

config setup
    uniqueids=no

conn L2TP-PSK
    auto=add
    keyexchange=ikev1
    type=transport
    left=%defaultroute
    leftprotoport=17/1701
    right=%any
    rightprotoport=17/%any
    authby=secret
    rekey=no
    keyingtries=3
    ikelifetime=8h
    ike=aes256-sha256-modp2048,aes128-sha256-modp2048,aes256-sha1-modp2048,aes128-sha1-modp2048
    esp=aes256-sha1,aes128-sha1,aes256-sha256,aes128-sha256
    dpddelay=30
    dpdtimeout=120
    dpdaction=clear
EOF
chmod 644 /etc/ipsec.conf

# 2) xl2tpd LNS 配置
cat > /etc/xl2tpd/xl2tpd.conf <<EOF
[global]
port = 1701

[lns default]
ip range = $pool
local ip = $pool_local
require chap = yes
refuse pap = yes
require authentication = yes
name = l2tpd
pppoptfile = /etc/ppp/options.xl2tpd
length bit = yes
EOF
chmod 644 /etc/xl2tpd/xl2tpd.conf

# 3) PPP 选项（禁用 IPv6，下发 DNS）
{
	echo "+mschap-v2"
	echo "ipcp-accept-local"
	echo "ipcp-accept-remote"
	echo "noccp"
	echo "auth"
	echo "mtu 1280"
	echo "mru 1280"
	echo "proxyarp"
	echo "lcp-echo-failure 4"
	echo "lcp-echo-interval 30"
	echo "connect-delay 5000"
	echo "noipv6"
	echo "ms-dns $dns1"
	[ -n "$dns2" ] && echo "ms-dns $dns2"
} > /etc/ppp/options.xl2tpd
chmod 644 /etc/ppp/options.xl2tpd

# 4) PSK 密钥（仅 root 可读）
umask 077
cat > /etc/ipsec.secrets <<EOF
: PSK "$psk"
EOF
chmod 600 /etc/ipsec.secrets

# 5) PPP CHAP 账密（仅 root 可读）
cat > /etc/ppp/chap-secrets <<EOF
"$username" l2tpd "$password" *
EOF
chmod 600 /etc/ppp/chap-secrets
umask 022

# 常驻进程由 procd 实例拉起；配置变更后的重载由 init restart 触发，这里不手动重启。
echo "L2TP VPN 已部署。拨入地址: ${public_ip:-<自动探测>}  池: $pool  账号: $username  内网: $subnet"
