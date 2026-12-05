'use strict';
'require view';
'require dom';
'require poll';
'require uci';
'require rpc';
'require form';
'require ui';

var callGetStatus = rpc.declare({ object: 'luci.l2tpvpn', method: 'get_status', expect: {} });
var callRestart = rpc.declare({ object: 'luci.l2tpvpn', method: 'restart', expect: { result: 'OK' } });

function statusBadge(s) {
	if (!s.enabled)
		return E('span', { 'class': 'ifacebadge', 'style': 'color:#999' }, [_('已停用')]);
	if (s.running)
		return E('span', { 'class': 'ifacebadge', 'style': 'color:#2e7d32' }, [_('运行中')]);
	return E('span', { 'class': 'ifacebadge', 'style': 'color:#c62828' }, [_('已停止')]);
}

function renderStatus(s) {
	var pubip = s.auto_detect ? _('自动探测') : (s.public_ip || _('未知'));
	return E('div', {}, [
		E('div', { 'class': 'cbi-value' }, [
			E('label', {}, [_('服务状态')]),
			E('div', {}, [statusBadge(s)])
		]),
		E('div', { 'class': 'cbi-value' }, [
			E('label', {}, [_('拨入地址')]),
			E('div', {}, [E('code', [pubip])])
		]),
		E('div', { 'class': 'cbi-value' }, [
			E('label', {}, [_('活动连接')]),
			E('div', {}, [E('code', [s.connections || '0'])])
		]),
		E('div', { 'class': 'cbi-value' }, [
			E('label', {}, [_('地址池')]),
			E('div', {}, [E('code', [s.pool || '—'])])
		]),
		E('div', { 'class': 'cbi-value' }, [
			E('label', {}, [_('VPN 网关地址')]),
			E('div', {}, [E('code', [s.pool_local || '—'])])
		]),
		E('div', { 'class': 'cbi-value' }, [
			E('label', {}, [_('可访问内网')]),
			E('div', {}, [E('code', [s.subnet || '—'])])
		]),
		E('div', { 'class': 'cbi-value' }, [
			E('label', {}, [_('下发 DNS')]),
			E('div', {}, [E('code', [s.dns || '—'])])
		])
	]);
}

function handleRestart(ev) {
	var btn = ev.currentTarget;
	btn.classList.add('spinning');
	btn.disabled = true;
	callRestart().then(function() {
		ui.addNotification(null, E('p', [_('配置已应用，服务已重载。')]));
	}).catch(function() {
		ui.addNotification(null, E('p', [_('服务重载失败，请查看日志。')]));
	}).finally(function() {
		btn.classList.remove('spinning');
		btn.disabled = false;
	});
}

return view.extend({
	load: function() {
		return Promise.all([ callGetStatus(), uci.load('l2tpvpn') ]);
	},

	render: function(data) {
		var m, s, o;
		var status = (data && data[0]) || {};

		m = new form.Map('l2tpvpn', _('L2TP/IPsec VPN'),
			_('基于原生 strongSwan（IKEv1，PSK）+ xl2tpd 的 L2TP VPN 服务，Win10 与 iPhone 系统自带客户端即可拨入，无需安装第三方应用。保存设置后自动重载生效。'));

		s = m.section(form.NamedSection, 'vpn', 'vpn', _('VPN 设置'));
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', _('启用 VPN 服务'),
			_('停用后将停止 L2TP/IPsec 服务，防火墙规则保留。'));
		o.rmempty = false;

		o = s.option(form.Value, 'username', _('VPN 账号'),
			_('PPP 拨入用户名（CHAP/MS-CHAPv2 认证）。'));
		o.rmempty = false;

		o = s.option(form.Value, 'password', _('VPN 密码'),
			_('PPP 拨入密码。'));
		o.rmempty = false;
		o.password = true;

		o = s.option(form.Value, 'psk', _('预共享密钥（PSK）'),
			_('与 VPN 客户端共享的 IPsec 预共享密钥，两端必须一致。'));
		o.rmempty = false;
		o.password = true;

		o = s.option(form.Value, 'public_ip', _('公网 IP / 域名'),
			_('留空则自动探测公网地址；DDNS 域名或固定公网 IP 可在此填写。仅用于客户端拨入地址展示，不绑定监听接口。'));
		o.placeholder = _('自动探测');

		o = s.option(form.Value, 'dns1', _('主 DNS'), _('推送给 VPN 客户端的 DNS 服务器。默认填 VPN 网关，走路由器本机解析与分流。'));
		o.datatype = 'ip4addr';
		o.placeholder = '192.168.42.1';

		o = s.option(form.Value, 'dns2', _('备 DNS'), _('推送给 VPN 客户端的备用 DNS 服务器，可留空。'));
		o.datatype = 'ip4addr';
		o.placeholder = '221.5.88.88';

		o = s.option(form.Value, 'subnet', _('可访问内网网段'),
			_('VPN 拨入后允许访问的本地内网网段，通常为路由器 LAN 网段。'));
		o.placeholder = '192.168.2.0/24';

		o = s.option(form.Value, 'pool', _('虚拟地址池范围'),
			_('分配给拨入客户端的虚拟 IP 范围（起始-结束）。'));
		o.placeholder = '192.168.42.10-192.168.42.250';

		o = s.option(form.Value, 'pool_local', _('VPN 网关地址'),
			_('VPN 网段内路由器自身地址，一般无需修改。'));
		o.datatype = 'ip4addr';
		o.placeholder = '192.168.42.1';

		o = s.option(form.Value, 'pool_subnet', _('VPN 网段'),
			_('虚拟地址池所属网段，一般无需修改。'));
		o.placeholder = '192.168.42.0/24';

		var statusBox = E('div', { 'class': 'cbi-section' }, [
			E('h3', [_('状态')]),
			E('div', { 'id': 'l2tp-status' }, [renderStatus(status)]),
			E('div', { 'class': 'right' }, [
				E('button', { 'class': 'btn cbi-button', 'click': handleRestart }, [_('应用并重载')])
			])
		]);

		var st = m.section(form.GridSection, '_status');
		st.render = L.bind(function() { return statusBox; }, this);

		return m.render().then(function(nodes) {
			poll.add(function() {
				return callGetStatus().then(function(st) {
					var box = document.querySelector('#l2tp-status');
					if (box) dom.content(box, renderStatus(st));
				});
			}, 5);
			return nodes;
		});
	}
});
