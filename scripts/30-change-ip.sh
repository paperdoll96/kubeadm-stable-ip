#!/usr/bin/env bash
# 고객사에서 서버 IP 를 바꾼 상황을 흉내 낸다. --reboot 를 주면 재부팅한 것처럼 컨테이너를 모두 내렸다 올린다.
source "$(dirname "$0")/lib.sh"
say "LAN 주소 변경: $LAN_OLD → $LAN_NEW"
sudo ip addr del "$LAN_OLD/$LAN_PREFIX" dev "$LAN_IF"
sudo ip addr add "$LAN_NEW/$LAN_PREFIX" dev "$LAN_IF"
ip -4 -br addr show dev "$LAN_IF"

if [[ "${1:-}" == "--reboot" ]]; then
  say "재부팅 흉내: kubelet 을 멈추고 컨테이너를 모두 지운 뒤 다시 켠다"
  sudo systemctl stop kubelet
  sudo crictl rm -fa >/dev/null 2>&1 || true
  sudo crictl rmp -fa >/dev/null 2>&1 || true
  sudo systemctl start kubelet
fi
