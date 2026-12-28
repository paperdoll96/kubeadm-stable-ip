#!/usr/bin/env bash
# 실험 흔적을 지운다.
source "$(dirname "$0")/lib.sh"
set +e
sudo kubeadm reset -f >/dev/null 2>&1
sudo rm -rf /etc/kubernetes /var/lib/etcd /var/lib/cni /root/.kube
sudo ip link del cni0 2>/dev/null
sudo iptables -F; sudo iptables -t nat -F; sudo iptables -X 2>/dev/null
for a in "$LAN_OLD" "$LAN_NEW"; do sudo ip addr del "$a/$LAN_PREFIX" dev "$LAN_IF" 2>/dev/null; done
sudo ip link del "$STABLE_IF" 2>/dev/null
sudo rm -f "/etc/systemd/network/10-$STABLE_IF.netdev" "/etc/systemd/network/10-$STABLE_IF.network"
echo "reset done"
