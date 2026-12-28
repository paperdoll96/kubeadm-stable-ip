#!/usr/bin/env bash
# 실험에 쓰는 주소와 공통 함수.
set -euo pipefail

LAN_IF="${LAN_IF:-eth0}"
LAN_OLD="${LAN_OLD:-192.168.50.10}"     # 설치할 때 고객이 준 주소
LAN_NEW="${LAN_NEW:-192.168.60.10}"     # 나중에 바뀐 주소
LAN_PREFIX="${LAN_PREFIX:-24}"
STABLE_IP="${STABLE_IP:-10.255.255.1}"  # 서버 안에만 있는 고정 주소
STABLE_IF="${STABLE_IF:-k8s0}"
POD_CIDR="10.244.0.0/24"
export KUBECONFIG=/etc/kubernetes/admin.conf

say() { printf '\n== %s\n' "$*"; }

write_kubeadm_config() {  # $1 = API 서버가 광고할 주소
  cat <<YAML | sudo tee /tmp/kubeadm.yaml >/dev/null
apiVersion: kubeadm.k8s.io/v1beta4
kind: InitConfiguration
localAPIEndpoint:
  advertiseAddress: "$1"
nodeRegistration:
  kubeletExtraArgs:
    - name: node-ip
      value: "$1"
---
apiVersion: kubeadm.k8s.io/v1beta4
kind: ClusterConfiguration
networking:
  podSubnet: "$POD_CIDR"
---
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration
failSwapOn: false
---
apiVersion: kubeproxy.config.k8s.io/v1alpha1
kind: KubeProxyConfiguration
conntrack:
  maxPerCore: 0   # 컨테이너형 테스트 머신에서는 nf_conntrack_max 를 못 바꾼다. 실제 서버에서는 지워도 된다.
YAML
}

init_cluster() {  # $1 = 광고 주소
  write_kubeadm_config "$1"
  sudo kubeadm init --config /tmp/kubeadm.yaml --ignore-preflight-errors=Swap,SystemVerification | tail -4
  sudo -E kubectl taint nodes --all node-role.kubernetes.io/control-plane- >/dev/null
  # 확인용 워크로드: nginx 파드 하나와 NodePort 30080
  sudo -E kubectl create deployment web --image=nginx:1.29-alpine >/dev/null
  sudo -E kubectl expose deployment web --port=80 --type=NodePort \
    --overrides='{"spec":{"ports":[{"port":80,"nodePort":30080}]}}' >/dev/null
  sudo -E kubectl wait --for=condition=Ready node --all --timeout=180s
  sudo -E kubectl rollout status deployment/web --timeout=180s
}
