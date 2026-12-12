---
name: immich-ml
description: Add or remove the workstation node (numeroter-arch), and turn Immich machine learning (smart search, faces, OCR) on or off. Use when the user wants Immich ML, a face/CLIP/OCR backfill, more Immich job capacity (thumbnails, transcoding), or to add/remove the workstation node.
---

`numeroter-arch`, the user's workstation, joins the cluster on demand through
`scripts/workstation-node.sh`. The node carries the taint `dedicated=workstation:NoSchedule`. Its
k3s-agent service stays disabled, so it never joins on boot. While it is up, it runs two Immich pods:

- `immich-worker-workstation`: an Immich job worker (`IMMICH_WORKERS_EXCLUDE: api`: thumbnails,
  transcoding, metadata). It reaches the Immich files over NFS from oliver. The main `immich` pod on
  oliver is API-only (`IMMICH_WORKERS_INCLUDE: api`), so without the workstation only
  `immich-worker-pi` processes jobs: slowly, and no video transcoding on a GPU.
- `immich-machine-learning`, only when ML is wanted. ML runs nowhere else: oliver lacks the RAM, the
  Pi the CPU.

Two lines in the `immich` Flux Kustomization's `postBuild.substitute`
(`apps/oliver/photos/immich/ks.yaml`) drive them. Change only these lines:

- `IMMICH_WORKSTATION_WORKER`: the worker's `replicas`. `"3"` exactly while the node is up, whether ML
  is on or off. `"0"` before the node goes down: a worker left above `"0"` stays Pending, and the next
  HelmRelease upgrade times out. Each replica is an Immich instance that transcodes one video at a time
  (`videoConversion` concurrency 1, shared config). One replica left the GPU idle between videos, so
  replicas are the lever on GPU use. Consumer NVIDIA cards allow 8 NVENC sessions at once.
- `IMMICH_ML`: the `machine-learning` controller, Service and `ml-cache` volume (`enabled:` in
  `app/helmRelease.yaml`), and `machineLearning.enabled` in `app/externalSecret.yaml`. `"true"` only
  while the node is up. Any other order leaves a Pending ML pod, and Immich jobs fail against a missing
  ML service.

The worker needs `nfs-utils` on this host (the kubelet runs `mount.nfs`), and needs this host's LAN IP
(`192.168.1.22`) in oliver's `/etc/exports.d/immich.exports` and `ufw` rules (`.claude/CLAUDE.md`, NFS).
If this IP changes, the worker stays in `ContainerCreating` with a mount error.
It transcodes on the GPU (NVENC, `runtimeClassName: nvidia`): it needs `nvidia-container-toolkit` on this
host. k3s only detects the toolkit when the agent starts: after installing or upgrading it while the node
is up, the user runs `sudo systemctl restart k3s-agent` (running containers survive it; `up` alone is a
no-op on a running agent).

The script needs sudo with a password prompt, so the user runs `scripts/workstation-node.sh <cmd>` in
their own terminal (a `!` command has no TTY for sudo). `up` and `down` also add and remove the
runtime-only firewalld rules: if this host loses DNS or private routes while the node is up, those
rules are missing (a `firewall-cmd --reload` drops them).

Every toggle change: commit and push when the user asks, then
`flux reconcile kustomization immich --with-source`.

## Node up

1. `install`, only if `k3s` is missing here or `up` reports a version mismatch with oliver (after a
   k3s upgrade). It ssh's to oliver for the node token. `pacman -Q nfs-utils` must succeed; if it
   fails, the user runs `sudo pacman -S nfs-utils`.
2. `up`. Done when it exits 0: `kubectl get node numeroter-arch` is Ready.
3. Set `IMMICH_WORKSTATION_WORKER: "3"`, and `IMMICH_ML: "true"` too if the user wants ML (same push).
   Done when `immich-worker-workstation` is Running on `numeroter-arch` and its logs show
   `Microservices:` lines. With ML: also when the `immich-machine-learning` pod is Running on
   `numeroter-arch` and the `immich` pod has restarted (reloader, new config Secret).
4. With ML: the user runs Smart Search, Face Detection and OCR with "Missing" in Administration →
   Jobs. The models download from Hugging Face on the first job.

## ML on or off, node staying up

Set only `IMMICH_ML`, as in Node up step 3. Before `"false"`, wait for the user to say the ML job
queues (Smart Search, Face Detection, OCR) are empty. Off is done when the `immich-machine-learning`
Deployment no longer exists.

## Node down

1. With ML on: wait for the user to say the ML job queues are empty. The other queues need no wait:
   the jobs the worker was running go back to the queue, and the other workers pick them up.
2. Set `IMMICH_WORKSTATION_WORKER: "0"` and `IMMICH_ML: "false"` in one push. Done when the
   `immich-worker-workstation` Deployment has 0 pods and the `immich-machine-learning` Deployment no
   longer exists.
3. `down`. Done when it exits 0 and `kubectl get nodes` lists only oliver and raspberrypi.
