#!/bin/sh

set -u

if [ -x /koolshare/scripts/mihomomerlin_config.sh ]; then
    /bin/sh /koolshare/scripts/mihomomerlin_config.sh stop >/dev/null 2>&1
fi

rm -f /koolshare/init.d/S99mihomomerlin.sh /koolshare/init.d/N99mihomomerlin.sh
rm -f /koolshare/scripts/mihomomerlin_config.sh
rm -f /koolshare/scripts/mihomomerlin_status.sh
rm -f /koolshare/scripts/mihomomerlin_download.sh
rm -f /koolshare/webs/Module_mihomomerlin.asp
rm -f /koolshare/res/icon-mihomomerlin.png
rm -f /tmp/upload/mihomomerlin.log /tmp/upload/mihomomerlin_core.log
rm -f /koolshare/scripts/mihomomerlin_uninstall.sh /tmp/mihomomerlin-core
rm -rf /koolshare/mihomomerlin
dbus remove mihomomerlin_task
dbus remove mihomomerlin_pid
dbus remove mihomomerlin_last_log
dbus remove softcenter_module_mihomomerlin_name

dbus remove mihomomerlin_acl
dbus remove mihomomerlin_proxy_group
dbus remove mihomomerlin_enable
dbus remove mihomomerlin_tun
dbus remove mihomomerlin_udp
dbus remove mihomomerlin_sub_url
dbus remove mihomomerlin_mixed_port
dbus remove mihomomerlin_redir_port
dbus remove mihomomerlin_tproxy_port
dbus remove mihomomerlin_dns_port
dbus remove mihomomerlin_api_port
dbus remove mihomomerlin_applied_dns_port
dbus remove mihomomerlin_applied_api_port
dbus remove mihomomerlin_api_secret
dbus remove mihomomerlin_state
dbus remove mihomomerlin_last_error
dbus remove mihomomerlin_arch
dbus remove mihomomerlin_kernel
dbus remove mihomomerlin_core_version
dbus remove mihomomerlin_config_mtime
dbus remove softcenter_module_mihomomerlin_install
dbus remove softcenter_module_mihomomerlin_version
dbus remove softcenter_module_mihomomerlin_title
dbus remove softcenter_module_mihomomerlin_description

exit 0
