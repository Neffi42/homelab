---
name: immich-ml
description: Add or remove the workstation node (numeroter-arch), and turn Immich machine learning (smart search, faces, OCR) on or off. Use when the user wants Immich ML, a face/CLIP/OCR backfill, more Immich job capacity (thumbnails, transcoding), or to add/remove the workstation node.
---

`numeroter-arch`, the user's workstation, joins the cluster on demand through
`scripts/workstation-node.sh`. The node carries the taint `dedicated=workstation:NoSchedule`. Its
k3s-agent service stays disabled, so it never joins on boot. While it is up, it runs two Immich pods:

- `immich-worker-workstation`: an Immich job worker (`IMMICH_WORKERS_EXCLUDE: api`: thumbnails,
  transcoding, metadata). It reaches the Immich files over NFS from oliver. While the node is up, the
  main `immich` pod on oliver is API-only and transcoding uses NVENC. While it is down, the main pod
  runs jobs again next to `immich-worker-pi`, and transcoding is software-only.
- `immich-machine-learning`, only when ML is wanted. ML runs nowhere else: oliver lacks the RAM, the
  Pi the CPU. It runs the `-cuda` image on the GPU (`runtimeClassName: nvidia`). CUDA uses the GPU's
  compute cores, separate from the NVENC/NVDEC engines the workers use.

Four lines in the `immich` Flux Kustomization's `postBuild.substitute`
(`apps/oliver/photos/immich/ks.yaml`) drive them. Change only these lines. Their defaults (`:=` in the
manifests) are the "node down" values, so a removed line fails safe.

| Line | Node up | Node down |
|---|---|---|
| `IMMICH_WORKSTATION_WORKER` | `"4"` | `"0"` |
| `IMMICH_SERVER_WORKERS` | `api` | `api,microservices` |
| `IMMICH_FFMPEG_ACCEL` | `nvenc` | `disabled` |
| `IMMICH_ML` | `"true"` or `"false"` | `"false"` |

- `IMMICH_WORKSTATION_WORKER`: the worker's `replicas`, whether ML is on or off. A worker left above
  `"0"` on a missing node stays Pending, and the next HelmRelease upgrade times out. Each replica is an
  Immich instance that transcodes one video at a time (`videoConversion` concurrency 1, shared config).
  With 3 replicas the RTX 4060's single NVENC engine averaged 55% with idle gaps, so replicas are the
  lever on GPU use. Consumer NVIDIA cards allow 8 NVENC sessions at once.
- `IMMICH_SERVER_WORKERS`: `IMMICH_WORKERS_INCLUDE` of the main `immich` pod. `api` frees oliver's CPU
  for uploads and Postgres. Left at `api` with the node down, only the Pi processes jobs.
- `IMMICH_FFMPEG_ACCEL`: `ffmpeg.accel` in `app/externalSecret.yaml`, shared by every instance. With
  `nvenc`, the instances without a GPU fail twice per video before software encoding (two `ERROR` lines).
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
3. Set the "Node up" column in one push, `IMMICH_ML: "true"` only if the user wants ML. Done when the
   `immich-worker-workstation` pods are Running on `numeroter-arch`, their logs show
   `with NVENC-accelerated` lines, and the restarted `immich` pod (reloader, new config Secret) logs no
   `Microservices:` lines. With ML: also when the `immich-machine-learning` pod is Running on
   `numeroter-arch`.
4. With ML: the user runs Smart Search, Face Detection and OCR with "Missing" in Administration →
   Jobs. The models download from Hugging Face on the first job.

## ML on or off, node staying up

Set only `IMMICH_ML`, as in Node up step 3. Before `"false"`, wait for the user to say the ML job
queues (Smart Search, Face Detection, OCR) are empty. Off is done when the `immich-machine-learning`
Deployment no longer exists.

## Node down

1. With ML on: wait for the user to say the ML job queues are empty. The other queues need no wait:
   the jobs the worker was running go back to the queue, and the other workers pick them up.
2. Set the "Node down" column in one push. Done when the `immich-worker-workstation` Deployment has
   0 pods, the `immich-machine-learning` Deployment no longer exists, and the restarted `immich` pod
   logs `Microservices:` lines again.
3. `down`. Done when it exits 0 and `kubectl get nodes` lists only oliver and raspberrypi.
