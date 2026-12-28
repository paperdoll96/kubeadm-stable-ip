#!/usr/bin/env bash
# containerd, kubeadm, kubelet, kubectl 과 단일 노드용 bridge CNI 를 설치한다.
set -euo pipefail
K8S_MINOR="${K8S_MINOR:-v1.35}"

# IPv6 경로가 막힌 망에서 apt 가 멈추지 않게 IPv4 로 고정한다.
echo 'Acquire::ForceIPv4 "true";' | sudo tee /etc/apt/apt.conf.d/99force-ipv4 >/dev/null

sudo apt-get update -qq
sudo apt-get install -y -qq apt-transport-https ca-certificates curl gpg containerd conntrack socat iptables >/dev/null

# 커널 설정: 브리지를 지나는 트래픽이 iptables 를 타게 하고 포워딩을 켠다.
printf 'overlay\nbr_netfilter\n' | sudo tee /etc/modules-load.d/k8s.conf >/dev/null
sudo modprobe overlay 2>/dev/null || true
sudo modprobe br_netfilter 2>/dev/null || true
cat <<'SYSCTL' | sudo tee /etc/sysctl.d/99-k8s.conf >/dev/null
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward = 1
SYSCTL
sudo sysctl --system >/dev/null

# containerd: kubelet 과 같은 systemd cgroup 드라이버를 쓴다.
sudo mkdir -p /etc/containerd
containerd config default | sed 's/SystemdCgroup = false/SystemdCgroup = true/' | sudo tee /etc/containerd/config.toml >/dev/null
sudo systemctl restart containerd
echo "runtime-endpoint: unix:///run/containerd/containerd.sock" | sudo tee /etc/crictl.yaml >/dev/null

# Kubernetes 패키지 저장소
sudo mkdir -p /etc/apt/keyrings
curl -4 -fsSL "https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/Release.key" | sudo gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/ /" | sudo tee /etc/apt/sources.list.d/kubernetes.list >/dev/null
sudo apt-get update -qq
sudo apt-get install -y -qq kubelet kubeadm kubectl cri-tools >/dev/null
sudo apt-mark hold kubelet kubeadm kubectl >/dev/null

# 단일 노드라 CNI 데몬 없이 bridge 플러그인 설정 파일 하나로 충분하다.
# kubernetes-cni 패키지가 /opt/cni/bin 에 플러그인을 깔아 둔다.
sudo mkdir -p /etc/cni/net.d
cat <<'CNI' | sudo tee /etc/cni/net.d/10-bridge.conflist >/dev/null
{
  "cniVersion": "1.0.0",
  "name": "bridge",
  "plugins": [
    { "type": "bridge", "bridge": "cni0", "isGateway": true, "ipMasq": true,
      "ipam": { "type": "host-local", "ranges": [[{ "subnet": "10.244.0.0/24" }]],
                "routes": [{ "dst": "0.0.0.0/0" }] } },
    { "type": "portmap", "capabilities": { "portMappings": true } }
  ]
}
CNI

kubeadm version -o short
containerd --version | awk '{print $1, $3}'
