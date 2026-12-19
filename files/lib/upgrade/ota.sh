
type 'board_name' >/dev/null 2>/dev/null || . /lib/functions.sh

# 自建多源：固件更新界面会把这些线全部列出来供选择。
# 优先读 uci 的 ota.network.sources（list 类型，空格分隔），
# 没有配置时回落到内置的 4 条线。
export_ota_sources() {
	local list="$(uci -q get ota.network.sources)"
	if [ -z "$list" ]; then
		list="https://github.com/lynkliu/istoreos-r4s-build/releases/download/r4s-24.10 \
https://github.com/lynkliu/istoreos-r4s-build/releases/download/r4s-24.10-hw \
https://github.com/lynkliu/istoreos-r4s-build/releases/download/r4s-25.12 \
https://github.com/lynkliu/istoreos-r4s-build/releases/download/r4s-25.12-hw"
	fi
	echo "$list" | tr ' ' '\n' | sed '/^$/d'
	return 0
}

export_ota_url() {
	# 自建固件：/etc/config/ota 里配了 url_base 就优先用它（指向自己的 Release）
	local custom="$(uci -q get ota.network.url_base)"
	if [ -n "$custom" ]; then
		export -n OTA_URL_BASE="$custom"
		return 0
	fi
	local board="$(board_name)"
	case "$board" in
	friendlyarm,nanopi-r4s|\
	friendlyarm,nanopi-r4se|\
	friendlyarm,nanopi-r76s)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/${board##*-}"
		;;
	hlink,h28k|\
	linkease,easepi-r2|\
	linkfog,ala2|\
	radxa,e20c|\
	radxa,e24c|\
	radxa,e52c|\
	radxa,e54c|\
	easepi,ars4|\
	lyt,t68m)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/${board##*,}"
		;;
	easepi,a2)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/easepi-a2"
		;;
	easepi,r1)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/easepi-r1"
		;;
	easepi,r1-lite)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/easepi-r1-lite"
		;;
	lunzn,fastrhino-r66s|\
	lunzn,fastrhino-r68s)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/r6xs"
		;;
	friendlyarm,nanopi-r2c|\
	friendlyarm,nanopi-r2s)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/r2s"
		;;
	friendlyarm,nanopi-r3s|\
	friendlyarm,nanopi-r3s-lts)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/r3s"
		;;
	friendlyarm,nanopi-r5c|\
	friendlyelec,nanopi-r5s-c1|\
	friendlyarm,nanopi-r5s)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/r5s"
		;;
	friendlyarm,nanopi-r6s|\
	friendlyarm,nanopi-r6c)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/r6s"
		;;
	firefly,rk3568-roc-pc)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/station-p2"
		;;
	hinlink,opc-h66k|\
	hinlink,opc-h68k|\
	hinlink,opc-h69k)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/h6xk"
		;;
	hinlink,h88k-*|\
	hinlink,h88k)
		export -n OTA_URL_BASE="https://fw0.koolcenter.com/iStoreOS/h88k"
		;;
	*)
		return 1
		;;
	esac
}
