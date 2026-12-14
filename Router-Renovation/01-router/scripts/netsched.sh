#!/bin/sh
# [SANITIZED] 使用前需替换以下占位符：
#   <PORTAL_HOST>        = 自助服务 / Portal 主机
# /etc/netsched.sh - unified WAN scheduler
# cron: */5 * * * * /etc/netsched.sh
#
# Why epoch minutes instead of "date +%M": BusyBox sh treats 08/09 as
# invalid octal, so $((08)) throws a syntax error. Using total minutes
# avoids leading-zero parsing entirely.

CK=/etc/portal-cookie.txt
KEEP="http://<PORTAL_HOST>:8080/selfservice/module/webcontent/web/onlinedevice_list.jsf"

# local hour without leading zero (08 -> 8)
H=$(date +%H); H=${H#0}; [ -z "$H" ] && H=0
MINS=$(( $(date +%s) / 60 ))

# 1) keepalive: every 10 minutes, all day long
#    runs during 00-06 too, because the intranet host stays reachable
if [ $((MINS % 10)) -eq 0 ]; then
  curl -s -o /dev/null --max-time 8 -H "@$CK" "$KEEP"
fi

# 2) morning rebuild: 06:00-06:04
#    campus opens at 06:00; force a fresh DHCP + portal session
if [ "$H" = "6" ] && [ $((MINS % 60)) -lt 5 ]; then
  logger -t netsched "morning rebuild"
  ifdown wan; sleep 2; ifup wan
  exit 0
fi

# 3) daytime health check + auto kick (07:00-23:59 only)
#    three consecutive failures (15 min) before touching anything
if [ "$H" -ge 7 ]; then
  #	--resolve pins the IP so a dead DNS upstream cannot fake a outage
  if curl -s -o /dev/null --max-time 10 --resolve www.baidu.com:443:223.109.82.212 https://www.baidu.com; then
    echo 0 > /tmp/nf
  else
    n=$(( $(cat /tmp/nf 2>/dev/null || echo 0) + 1 ))
    echo $n > /tmp/nf
    if [ "$n" -ge 3 ]; then
      logger -t netsched "wan dead x$n, kick"
      /etc/portal-kick.sh
      echo 0 > /tmp/nf
    fi
  fi
fi
