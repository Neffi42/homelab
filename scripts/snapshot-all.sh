#!/usr/bin/env bash
# Take a manual kopiur snapshot of every SnapshotPolicy (or only the given ones) and wait for them.
# usage: scripts/snapshot-all.sh [namespace/policy ...]
# Needs a working KUBECONFIG (the nix dev shell sets it).
set -euo pipefail

TIMEOUT=${TIMEOUT:-1800}
SUFFIX=manual-$(date -u +%Y%m%d%H%M%S)

if (($#)); then
  policies=("$@")
else
  mapfile -t policies < <(kubectl get snapshotpolicy -A -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}{"\n"}{end}')
fi
((${#policies[@]})) || { echo "no SnapshotPolicy found" >&2; exit 1; }

for p in "${policies[@]}"; do
  [[ $p == */* && -n ${p#*/} ]] || { echo "expected namespace/policy, got: $p" >&2; exit 1; }
  kubectl -n "${p%%/*}" get snapshotpolicy "${p#*/}" -o name >/dev/null
done

for p in "${policies[@]}"; do
  ns=${p%%/*} name=${p#*/}
  kubectl create -f - <<EOF
apiVersion: kopiur.home-operations.com/v1alpha1
kind: Snapshot
metadata:
  name: $name-$SUFFIX
  namespace: $ns
  labels:
    kopiur.home-operations.com/config: $name
spec:
  deletionPolicy: Delete
  policyRef:
    name: $name
EOF
done

phase() { kubectl -n "${1%%/*}" get snapshot "${1#*/}-$SUFFIX" -o jsonpath='{.status.phase}'; }

echo "waiting for ${#policies[@]} snapshot(s) ($SUFFIX)"
deadline=$((SECONDS + TIMEOUT))
pending=("${policies[@]}")
failed=0
while ((${#pending[@]})); do
  left=()
  for p in "${pending[@]}"; do
    case $(phase "$p") in
      Succeeded | Unchanged) echo "ok      $p" ;;
      Failed)
        echo "FAILED  $p: $(kubectl -n "${p%%/*}" get snapshot "${p#*/}-$SUFFIX" -o jsonpath='{.status.message}')"
        failed=1
        ;;
      *) left+=("$p") ;;
    esac
  done
  pending=("${left[@]}")
  ((${#pending[@]})) || break
  if ((SECONDS >= deadline)); then
    for p in "${pending[@]}"; do echo "TIMEOUT $p ($(phase "$p"))"; done
    exit 1
  fi
  sleep 10
done
exit "$failed"
