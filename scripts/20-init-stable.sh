#!/usr/bin/env bash
# 고정 주소 설치: 서버 안에만 있는 dummy 인터페이스 주소를 API 서버 주소로 쓴다.
source "$(dirname "$0")/lib.sh"
say "dummy 인터페이스 $STABLE_IF 에 $STABLE_IP/32 를 준다 (재부팅 뒤에도 남게 등록)"
if systemctl is-active --quiet NetworkManager; then
  # NetworkManager 를 쓰는 서버 (Ubuntu 데스크톱 설치 등)
  sudo nmcli connection delete "$STABLE_IF" >/dev/null 2>&1 || true
  sudo nmcli connection add type dummy ifname "$STABLE_IF" con-name "$STABLE_IF" \
    ipv4.method manual ipv4.addresses "$STABLE_IP/32" ipv6.method disabled connection.autoconnect yes >/dev/null
  sudo nmcli connection up "$STABLE_IF" >/dev/null
else
  # systemd-networkd 를 쓰는 서버 (Ubuntu 서버 설치 기본)
  cat <<NETDEV | sudo tee "/etc/systemd/network/10-$STABLE_IF.netdev" >/dev/null
[NetDev]
Name=$STABLE_IF
Kind=dummy
NETDEV
  cat <<NETWORK | sudo tee "/etc/systemd/network/10-$STABLE_IF.network" >/dev/null
[Match]
Name=$STABLE_IF

[Network]
Address=$STABLE_IP/32
NETWORK
  sudo networkctl reload 2>/dev/null || true
  # networkd 가 돌지 않는 환경에서도 지금 바로 쓸 수 있게 직접 만든다.
  ip link show "$STABLE_IF" >/dev/null 2>&1 || sudo ip link add "$STABLE_IF" type dummy
  sudo ip link set "$STABLE_IF" up
  ip -4 addr show dev "$STABLE_IF" | grep -q "$STABLE_IP" || sudo ip addr add "$STABLE_IP/32" dev "$STABLE_IF"
fi
ip -4 -br addr show dev "$STABLE_IF"

# networkd 를 다시 읽히면 손으로 붙인 주소가 지워질 수 있어서 LAN 주소는 그 뒤에 붙인다.
say "LAN 주소 $LAN_OLD/$LAN_PREFIX 를 $LAN_IF 에 붙인다"
sudo ip addr add "$LAN_OLD/$LAN_PREFIX" dev "$LAN_IF"

say "kubeadm init (advertise = $STABLE_IP)"
init_cluster "$STABLE_IP"
