#!/usr/bin/env bash
# 평범한 설치: 고객이 준 LAN 주소를 그대로 API 서버 주소로 쓴다.
source "$(dirname "$0")/lib.sh"
say "LAN 주소 $LAN_OLD/$LAN_PREFIX 를 $LAN_IF 에 붙인다"
sudo ip addr add "$LAN_OLD/$LAN_PREFIX" dev "$LAN_IF"
say "kubeadm init (advertise = $LAN_OLD)"
init_cluster "$LAN_OLD"
