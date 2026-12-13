#!/bin/sh
# [SANITIZED] 使用前需替换以下占位符：
#   <PORTAL_HOST>        = 自助服务 / Portal 主机
# Keep the self-service JSESSIONID alive; it expires when idle.
curl -s -o /dev/null --max-time 8 -H "@/etc/portal-cookie.txt" \
  "http://<PORTAL_HOST>:8080/selfservice/module/webcontent/web/onlinedevice_list.jsf"
