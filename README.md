# kubeadm-stable-ip

서버 IP가 바뀌어도 깨지지 않는 단일 노드 kubeadm 클러스터를 만드는 방법과, 그것을 직접 깨뜨려 보고 확인한 기록입니다.

현장에 설치한 서버는 고객 사정으로 IP가 바뀌는 일이 있습니다. kubeadm은 설치할 때의 IP를 여러 곳에 적어 두기 때문에, IP가 바뀌면 클러스터를 다시 설치해야 했습니다. 업무에서 이 문제를 겪고 해결한 뒤, 같은 원리를 개인 환경에서 처음부터 다시 만들어 본 것입니다.

## 결과

같은 서버에서 두 가지 방식으로 설치하고, IP를 `192.168.50.10`에서 `192.168.60.10`으로 바꾼 뒤 상태를 봤습니다.

| 시점 | 평범한 설치 (LAN 주소로 advertise) | 고정 주소 설치 (dummy 인터페이스로 advertise) |
|---|---|---|
| 설치 직후 | API 정상, 서비스 HTTP 200 | API 정상, 서비스 HTTP 200 |
| IP 변경 직후 | **API 응답 없음**, 서비스는 아직 HTTP 200 | API 정상, 서비스 HTTP 200 |
| 컨테이너를 모두 내렸다 올린 뒤 | **etcd와 API 서버가 뜨지 않음**, 서비스 응답 없음 | API 정상, 서비스 HTTP 200 |
| 머신을 실제로 재시작한 뒤 | (해 보지 않음. 이미 죽은 상태) | API 정상, 서비스 HTTP 200 |

이 표는 가상 머신과 실제 서버 양쪽에서 같은 결과가 나왔습니다.

| 환경 | 출력 |
|---|---|
| macOS의 리눅스 가상 머신 (Ubuntu 24.04, arm64, v1.35.12) | [`naive.txt`](docs/results/naive.txt), [`stable.txt`](docs/results/stable.txt) |
| 실제 서버 (Ubuntu 24.04, x86_64, v1.35.2, NetworkManager) | [`server-naive.txt`](docs/results/server-naive.txt), [`server-stable.txt`](docs/results/server-stable.txt) |

실제 서버에서는 고정 주소 설치 상태로 서버를 진짜로 재부팅했고, 올라온 뒤에도 API와 서비스가 정상이었습니다.

눈여겨볼 점은 평범한 설치의 둘째 줄입니다. IP를 바꾼 직후에는 서비스가 계속 응답합니다. 이미 떠 있는 컨테이너와 iptables 규칙이 남아 있기 때문입니다. 겉으로는 멀쩡해 보이다가 서버를 재부팅하는 순간 올라오지 않습니다.

## 왜 깨지는가

```mermaid
flowchart LR
  subgraph A["평범한 설치"]
    direction TB
    A1["NIC eth0<br/>192.168.50.10 (고객이 준 주소)"]
    A2["API 서버 · etcd · kubelet<br/>192.168.50.10 에 묶임"]
    A1 --- A2
    A3["IP가 192.168.60.10 으로 바뀜"] -. "묶인 주소가 사라짐" .-> A2
    A2 --> A4["재시작하면 etcd가 뜨지 못함"]
  end
  subgraph B["고정 주소 설치"]
    direction TB
    B1["NIC eth0<br/>192.168.50.10 → 192.168.60.10"]
    B2["dummy 인터페이스 k8s0<br/>10.255.255.1 (서버 안에만 있음)"]
    B3["API 서버 · etcd · kubelet<br/>10.255.255.1 에 묶임"]
    B2 --- B3
    B1 -- "밖에서 들어오는 트래픽만<br/>(NodePort)" --> B3
    B3 --> B4["IP가 바뀌어도 그대로 동작"]
  end
```

kubeadm은 `--apiserver-advertise-address`로 받은 주소를 다음 위치에 적습니다.

- `/etc/kubernetes/*.conf`: kubelet, 컨트롤러 매니저, 스케줄러, 관리자 kubeconfig가 모두 `https://<그 주소>:6443`을 가리킵니다.
- etcd 매니페스트: `listen-peer-urls`, `listen-client-urls`, `advertise-client-urls`.
- API 서버 인증서의 SAN.
- kubelet의 노드 IP.

주소가 서버에서 사라지면 kubeconfig들이 가리키는 곳이 없어져 API 호출이 끊깁니다. 재시작하면 etcd가 없는 주소에 포트를 열려다 죽습니다.

```
listen tcp 192.168.50.10:2380: bind: cannot assign requested address
```

## 어떻게 고쳤는가

바뀌는 주소를 쓰지 않습니다. 서버 안에만 있는 dummy 인터페이스를 만들어 고정 주소(`10.255.255.1/32`)를 주고, kubeadm에게 그 주소를 쓰게 합니다.

```
[NetDev]            # /etc/systemd/network/10-k8s0.netdev
Name=k8s0
Kind=dummy

[Network]           # /etc/systemd/network/10-k8s0.network
Address=10.255.255.1/32
```

```yaml
kind: InitConfiguration
localAPIEndpoint:
  advertiseAddress: "10.255.255.1"
nodeRegistration:
  kubeletExtraArgs:
    - name: node-ip
      value: "10.255.255.1"
```

dummy 인터페이스는 케이블과 무관하고 재부팅 뒤에도 systemd-networkd가 다시 만듭니다. LAN 주소는 밖에서 들어오는 트래픽에만 쓰이고, NodePort는 모든 주소에서 듣기 때문에 새 주소로 바로 접속됩니다.

## 한계

- **단일 노드 전용입니다.** dummy 주소는 서버 밖에서 닿지 않으므로 다른 노드가 이 주소로 조인할 수 없습니다. 여러 노드라면 VIP나 DNS 이름 같은 다른 방법이 필요합니다.
- **밖에서 kubectl을 쓰려면** API 서버 인증서에 접속할 이름을 SAN으로 넣어야 합니다(`apiServer.certSANs`). 이 저장소의 실험은 서버 안에서만 kubectl을 씁니다.
- **IP 변경은 흉내 낸 것입니다.** 실제 서버에서도 원격 접속이 끊기지 않게, NIC에 보조 주소를 붙이고 그 주소를 바꾸는 방식으로 했습니다. 서버의 주 IP를 바꾸는 것과 클러스터 입장에서는 같지만, DHCP나 게이트웨이까지 바뀌는 상황은 다루지 않았습니다.
- **가상 머신에서는** kube-proxy의 conntrack 설정을 하나 껐습니다(`scripts/lib.sh` 주석 참고). 실제 서버에서는 필요 없습니다.
- **고정 주소를 재부팅 뒤에도 남기는 방법은 서버마다 다릅니다.** systemd-networkd를 쓰는 서버와 NetworkManager를 쓰는 서버를 스크립트가 구분합니다. 실제 서버는 NetworkManager였고, 처음 쓴 systemd-networkd 설정만으로는 재부팅 뒤 주소가 사라졌을 것입니다.
- CNI는 데몬 없이 bridge 플러그인 설정 파일 하나를 씁니다. 단일 노드라서 가능한 구성입니다.

## 직접 해 보기

Ubuntu 24.04 머신 하나가 필요합니다. 네트워크 설정과 `/etc/kubernetes`를 건드리므로 버려도 되는 머신에서 하세요. `90-reset.sh`는 iptables 규칙도 모두 비웁니다.

```bash
./scripts/00-prereqs.sh              # containerd, kubeadm v1.35, bridge CNI

./scripts/10-init-naive.sh           # 평범한 설치
./scripts/40-check.sh
./scripts/30-change-ip.sh --reboot   # IP 변경 + 컨테이너 재시작
./scripts/40-check.sh 90             # 90초 기다린 뒤 확인 → 죽어 있음

./scripts/90-reset.sh

./scripts/20-init-stable.sh          # 고정 주소 설치
./scripts/30-change-ip.sh --reboot
./scripts/40-check.sh 90             # → 살아 있음
```

주소는 `scripts/lib.sh` 위쪽의 변수로 바꿀 수 있습니다.

## 실험한 버전

- 가상 머신: Kubernetes v1.35.12, containerd 2.2.1, Ubuntu 24.04.5 (2026-12-28)
- 실제 서버: Kubernetes v1.35.2, containerd 1.7.21, Ubuntu 24.04.4, 커널 7.0 (2026-12-31)
