#!/usr/bin/env bash
# Join this workstation to the cluster on demand, as a tainted k3s agent that never starts on boot.
# usage: scripts/workstation-node.sh install|up|down
#   install  install (or upgrade) k3s-agent at oliver's k3s version, service left disabled
#   up       start the agent and wait for the node to be Ready
#   down     drain and delete the node, then stop the agent and all its pods
# Needs sudo here, ssh access + sudo on oliver (install only), and a working KUBECONFIG.
set -euo pipefail

SERVER=oliver
SERVER_IP=192.168.1.42
NODE=numeroter-arch
TAINT=dedicated=workstation:NoSchedule
FW_ZONE=home

server_version() { kubectl get node "$SERVER" -o jsonpath='{.status.nodeInfo.kubeletVersion}'; }

install() {
  local version iface ip token
  version=$(server_version)
  # Pin flannel to the NIC that routes to oliver: this machine has two on the same /24.
  read -r iface ip < <(ip -4 route get "$SERVER_IP" | sed -nE 's/.* dev (\S+).* src (\S+).*/\1 \2/p')
  [[ -n $iface && -n $ip ]] || { echo "no route to $SERVER_IP" >&2; exit 1; }
  token=$(ssh -t "$SERVER" 'sudo cat /var/lib/rancher/k3s/server/node-token' | tr -d '\r' | tail -n1)
  [[ $token == K10* ]] || { echo "unexpected node token from $SERVER" >&2; exit 1; }

  echo "installing k3s-agent $version ($iface, $ip)"
  curl -sfL https://get.k3s.io | \
    INSTALL_K3S_VERSION="$version" INSTALL_K3S_SKIP_ENABLE=true \
    K3S_URL="https://$SERVER_IP:6443" K3S_TOKEN="$token" \
    sh -s - agent --node-name "$NODE" --node-ip "$ip" --flannel-iface "$iface" --node-taint "$TAINT"
}

# Runtime-only firewalld rules (gone on reload/reboot), per https://docs.k3s.io/installation/requirements:
# VXLAN, kubelet and node-exporter from the LAN, and the pod/service CIDRs trusted. Without them,
# kube-proxy here sends this host's own traffic to the Traefik IPs (DNS, every private route) into a
# pod network whose replies firewalld drops.
firewall() {
  local op=$1 port cidr
  systemctl is-active -q firewalld || return 0
  for port in 8472/udp 10250/tcp 9100/tcp; do
    sudo firewall-cmd -q --zone="$FW_ZONE" --"$op"-port="$port"
  done
  for cidr in 10.42.0.0/16 10.43.0.0/16; do
    sudo firewall-cmd -q --zone=trusted --"$op"-source="$cidr"
  done
}

up() {
  local installed version
  command -v k3s >/dev/null || { echo "k3s not installed: run $0 install" >&2; exit 1; }
  installed=$(k3s --version | awk 'NR==1 {print $3}')
  version=$(server_version)
  [[ $installed == "$version" ]] || { echo "k3s $installed here, $version on $SERVER: run $0 install" >&2; exit 1; }

  firewall add
  sudo systemctl start k3s-agent
  timeout 300 bash -c "until kubectl get node $NODE >/dev/null 2>&1; do sleep 2; done"
  kubectl wait node/"$NODE" --for=condition=Ready --timeout=5m
}

down() {
  local found
  # Delete the node before stopping the agent, or it lingers NotReady and alerts.
  found=$(kubectl get node "$NODE" --ignore-not-found -o name)
  if [[ -n $found ]]; then
    kubectl drain "$NODE" --ignore-daemonsets --delete-emptydir-data --timeout=5m
    kubectl delete node "$NODE"
  fi
  # Stopping the unit alone leaves the pods' containers running.
  sudo /usr/local/bin/k3s-killall.sh
  firewall remove
}

case "${1:-}" in
  install | up | down) "$1" ;;
  *) echo "usage: $0 install|up|down" >&2; exit 1 ;;
esac
