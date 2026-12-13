#!/bin/sh
# [SANITIZED] 使用前需替换以下占位符：
#   <STUDENT_ID>         = 校园网账号（学号）
#   <PORTAL_HOST>        = 自助服务 / Portal 主机
# Kick the zombie AAA session, then force a fresh DHCP + portal auth.
# Usage: /etc/portal-kick.sh
ACC=<STUDENT_ID>
CK=/etc/portal-cookie.txt
URL="http://<PORTAL_HOST>:8080/selfservice/module/userself/web/userself_ajax.jsf?methodName=indexBean.kickUserBySelfForAjax"

IP=$(ifstatus wan | jsonfilter -e '@["ipv4-address"][0].address')
[ -z "$IP" ] && { logger -t kick "no wan ip"; exit 1; }

R=$(curl -s --max-time 10 -H "@$CK" -H "X-Requested-With: XMLHttpRequest" \
    -H "Content-Type: application/x-www-form-urlencoded; charset=UTF-8" \
    --data "key=$ACC:$IP" "$URL" 2>/dev/null)
logger -t kick "kick $ACC:$IP -> $R"

case "$R" in
  *true*) sleep 3; ifup wan; logger -t kick "re-dialed wan" ;;
  *) logger -t kick "kick failed, session expired?" ;;
esac
