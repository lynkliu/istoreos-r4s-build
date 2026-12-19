# iStoreOS R4S 自动构建（NanoPi R4S）

为 **FriendlyElec NanoPi R4S**（RK3399，`rockchip/armv8`，`friendlyarm,nanopi-r4s`）自动编译 iStoreOS 24.10 固件，
软件范围对齐用户在用的那台机器（iStoreOS 24.10.8），并额外做了两件事：

1. **把 RK3399 的 VPU 硬解编进内核**（`rkvdec` 解 H.264/H.265，`hantro` 编码），刷机后 `/dev/video*` 会出现，Docker 里的 Jellyfin 可以走硬解；
2. **Open-Box 首次联网后自动安装**，并把原机器的 Open-Box 配置（节点/订阅）随固件一起恢复。

## 触发方式

| 方式 | 说明 |
|---|---|
| 定时 | 每月 1 日 10:00（北京时间）自动跑一次 |
| 手动 | Actions → `Build iStoreOS R4S` → Run workflow |

构建完自动上传 artifact，并把固件发布到 Release：`hw_decode=0` 出 `r4s-24.10`，`hw_decode=1` 出 `r4s-24.10-hw`（同一个 tag 会被覆盖更新，硬解版不会动基线 release）。

## 目录结构

```
.github/workflows/build-r4s.yml   # 唯一工作流
rk33xx-24.10/.config              # 只启用 R4S 一个设备的配置
rk33xx-24.10/feeds.conf           # 含 store / third_party / nas 等第三方源
scripts/diy-part1.sh              # 内核 VPU 符号写入 + 拷入本地软件包
scripts/diy-part2.sh              # 关闭不用的包 + 拷入 files 覆盖层
package/luci-app-l2tp-vpn/        # 本地软件包：L2TP/IPsec VPN 服务
package/obv6-ipv6-dns-fix/        # 本地软件包：IPv6 放行 + DNS 策略修复
files/etc/rc.local                # 开机触发 Open-Box 自动安装
files/root/openbox-autoinstall.sh # 等待联网 → 安装 Open-Box → 恢复配置
files/root/openbox-config.tar.gz  # 原机器的 /opt/open-box 配置（etc + data）
docs/skill/r4s-istoreos-build/    # 项目技能：构建/硬解/排查的口径与脚本
```

`docs/skill/r4s-istoreos-build` 是给 AI 助手用的项目技能（`SKILL.md` + `references/` + `scripts/`），
记录锁定的源码版本、`hw_decode` 开关、HEVC 补丁来源与冲突点、踩过的坑，以及
`trigger_build.sh`（触发/轮询/下载/校验）和 `verify_firmware.sh`（固件内核核验）。换机器接手时直接把这个目录放进
`workspace/.user_skills/` 即可生效。

## 固件内软件（面向用户的）

快速向导、防火墙、软件包管理、iStore 商店、OTA 升级、Argon 主题、Web 终端、文件传输、
文件助手、一键关机、网络唤醒、网络调试（socat）、DDNS、UPnP、网络限速、L2TP/IPsec VPN 服务、
WireGuard 工具、磁盘管理、Samba、NFS、CIFS 挂载、磁盘合并、USB 共享、
Docker（含 compose）、风扇控制、CPU 频率调节、上网行为管理（oaf）。

**没打进去**（体积或场景不需要）：ddnsto 远程访问、LinkEase 异地组网、OLED 小屏、bootstrap 主题。
## 自建包（`package/` 目录，全部编进固件）

| 包 | 作用 |
|---|---|
| `package/obv6-ipv6-dns-fix/` | 放行 LAN 终端经软路由直连 IPv6（清 Open-Box 在 fw4 / sing-box 里注入的 v6 封锁），并守护 DNS 策略为 prefer_ipv4 且保留 AAAA。`obv6-fix` 常驻守护放行规则；`obv6-dns` 自 1.1.2 起改为 cron 每分钟检查（procd 守护会被 open-box 内核重启挂起，实测失败），修复后冷却 10 分钟。幂等。 |
| `package/luci-app-l2tp-vpn/` | L2TP/IPsec VPN 服务端，LuCI 界面在“服务 → L2TP/IPsec VPN 服务”。 |

两个包都随固件编译，装好即用：`obv6` 安装钩子会自动 `enable` 并立刻跑一遍（写镜像时不执行）；
编进固件时靠 `etc/rc.d/S98obv6-fix`、`S99obv6-dns` 链接开机自启。
不再提供 `.ipk` 离线包 —— 25.12 起系统包管理器换成 apk，`.ipk` 装不上。

### obv6 1.1.2 行为说明

Open-Box 升级/重启内核会把 `dns.strategy` 重置成 `ipv4_only`，导致所有 AAAA 查询空应答、
IPv6 完全解析不出来。1.1.2 的守护链路：

```
cron（每分钟）→ /usr/sbin/obv6-dns-check.sh
                 ├─ 读 /opt/open-box/etc/config.json 的 dns.strategy
                 ├─ 已是 prefer_ipv4 → 退出
                 ├─ 10 分钟冷却内 → 只记日志
                 └─ 否则调 obv6-dns-fix.sh 改回 prefer_ipv4 并重启 open-box
```

刷机后自查：

```sh
jq -r .dns.strategy /opt/open-box/etc/config.json   # prefer_ipv4
nslookup -type=AAAA www.taobao.com 127.0.0.1        # 2408: 开头的地址
crontab -l | grep obv6                              # 每分钟检查条目
tail -5 /var/log/obv6-dns.log
```

## 硬解验证（刷机后）

```sh
ls -l /dev/video*                       # 应出现 /dev/video0 等
dmesg | grep -i -E "rkvdec|hantro"      # 应看到 rkvdec / hantro 初始化
cat /sys/class/video4linux/video0/name  # 类似 rkvdec / hantro
```

Jellyfin 容器需要把 `/dev/video0` 映射进去（`--device /dev/video0:/dev/video0`），
并在后台开启“硬件加速 = Rockchip/rkvdec（V4L2）”。

## Open-Box 自动安装

刷机后开机、WAN 拿到地址后，`/etc/rc.local` 会后台调 `/root/openbox-autoinstall.sh`：

- 每 30 秒探测外网，最多等 60 分钟；本次等不到就退出，**下次开机会再试**，装成功前每次开机都会尝试；
- 成功后写 `/root/.openbox-installed`，以后开机会跳过；
- 安装用官方 `install.sh`（默认端口 3036），完成后把 `openbox-config.tar.gz` 恢复到 `/opt/open-box`；
- 日志：`/root/openbox-install.log`；手动重跑：`sh /root/openbox-autoinstall.sh`。

## 说明

- 本仓库为**私有**仓库：其中的 Open-Box 配置含个人节点信息，不要直接转公开；要转公开请先把 `files/root/openbox-config.tar.gz` 从提交历史里清掉。
- 私有仓库的 Actions 有免费分钟数（2000 分钟/月），一次全量编译约 180 分钟。
