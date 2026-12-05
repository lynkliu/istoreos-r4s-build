#!/bin/sh
# Open-Box 首次自动安装（刷机后联网自动执行）
#  - 每次开机都会检查：已装过（有标记）就直接退出
#  - 等待外网就绪（每 30 秒探测一次，最多等 60 分钟）；本次等不到就退出，下次开机会再试
#  - 安装完成后自动把随固件携带的配置包恢复到 /opt/open-box（保留你原来的节点与订阅）
# 日志：/root/openbox-install.log

LOG=/root/openbox-install.log
MARK=/root/.openbox-installed
CONF=/root/openbox-config.tar.gz
INSTALLER=/tmp/openbox-install.sh
URL_INSTALL="https://github.com/liandu2024/Open-Box/releases/latest/download/install.sh"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

exec >>"$LOG" 2>&1

if [ -f "$MARK" ]; then
    log "已安装过 Open-Box（$MARK 存在），跳过"
    exit 0
fi

log "==== 开始 Open-Box 自动安装 ===="
log "等待外网就绪…"

i=0
while [ "$i" -lt 120 ]; do
    if curl -fsS -m 10 -o /dev/null https://api.github.com/ 2>/dev/null; then
        log "外网已就绪（第 $((i + 1)) 次探测）"
        break
    fi
    i=$((i + 1))
    sleep 30
done

if [ "$i" -ge 120 ]; then
    log "等待外网超时（约 60 分钟），本次放弃；下次开机会再次尝试"
    exit 1
fi

log "下载官方安装脚本：$URL_INSTALL"
if ! curl -fsSL --connect-timeout 20 -m 180 "$URL_INSTALL" -o "$INSTALLER"; then
    log "安装脚本下载失败；下次开机会再次尝试"
    rm -f "$INSTALLER"
    exit 1
fi

log "执行安装（--port 3036）…"
if ! sh "$INSTALLER" --port 3036; then
    log "安装脚本返回失败；下次开机会再次尝试（可手动执行：sh /root/openbox-autoinstall.sh）"
    rm -f "$INSTALLER"
    exit 1
fi

if [ ! -d /opt/open-box ]; then
    log "安装后仍找不到 /opt/open-box，视为安装未完成"
    exit 1
fi

log "安装完成，开始恢复配置…"
if [ -f "$CONF" ]; then
    if tar -xzf "$CONF" -C /; then
        log "配置已恢复到 /opt/open-box（etc + data）"
    else
        log "配置恢复失败，Open-Box 为全新安装状态（可用原备份包手动恢复）"
    fi
else
    log "未找到配置包 $CONF，跳过恢复"
fi

log "重启面板服务…"
/etc/init.d/openbox-panel restart >/dev/null 2>&1 || log "openbox-panel 重启失败"

if [ -x /etc/init.d/openbox ]; then
    /etc/init.d/openbox enable >/dev/null 2>&1 || true
    /etc/init.d/openbox start >/dev/null 2>&1 || log "内核服务启动失败（可在面板里手动启动）"
fi

rm -f "$INSTALLER"
date '+%Y-%m-%d %H:%M:%S' > "$MARK"
log "==== Open-Box 自动安装结束 ===="
log "面板地址：http://$(uci get network.lan.ipaddr 2>/dev/null || echo 192.168.2.1):3036 （首次访问需设置密码）"
