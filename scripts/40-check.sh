#!/usr/bin/env bash
# 클러스터가 살아 있는지 세 가지로 본다: API 응답, 노드와 파드 상태, 지금 LAN 주소로 들어오는 서비스.
source "$(dirname "$0")/lib.sh"
set +e
WAIT="${1:-0}"; sleep "$WAIT"
cur_lan=$(ip -4 -o addr show dev "$LAN_IF" | awk '{print $4}' | cut -d/ -f1 | grep -E "^(${LAN_OLD}|${LAN_NEW})$" | head -1)

say "API 서버 (admin.conf 가 가리키는 주소: $(sudo grep server: /etc/kubernetes/admin.conf | awk '{print $2}'))"
sudo -E kubectl --request-timeout=8s get --raw=/readyz 2>&1 | head -2

say "노드"
sudo -E kubectl --request-timeout=8s get nodes -o wide 2>&1 | cut -c1-110

say "컨트롤 플레인 컨테이너"
for c in etcd kube-apiserver kube-controller-manager kube-scheduler; do
  run=$(sudo crictl ps --name "^$c\$" -q 2>/dev/null | wc -l | tr -d ' ')
  all=$(sudo crictl ps -a --name "^$c\$" -q 2>/dev/null | wc -l | tr -d ' ')
  printf '%-26s 실행 중 %s, 죽은 것 포함 %s\n' "$c" "$run" "$all"
done

say "서비스 (현재 LAN 주소 $cur_lan 의 NodePort 30080)"
curl -s -o /dev/null -m 5 -w 'HTTP %{http_code}\n' "http://$cur_lan:30080/" || echo "응답 없음"
