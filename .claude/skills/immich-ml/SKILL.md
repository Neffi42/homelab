---
name: immich-ml
description: Turn Immich machine learning (smart search, faces, OCR) on or off. Use when the user wants Immich ML, a face/CLIP/OCR backfill, or to add/remove the workstation node (numeroter-arch).
---

Immich ML runs only on `numeroter-arch`, the user's workstation, joined to the cluster on demand by
`scripts/workstation-node.sh`: oliver lacks the RAM, the Pi the CPU. The node carries the taint
`dedicated=workstation:NoSchedule` and its k3s-agent service stays disabled, so it never joins on boot.

The toggle is one line: `IMMICH_ML` in the `immich` Flux Kustomization's `postBuild.substitute`
(`apps/oliver/photos/immich/ks.yaml`). It drives the `machine-learning` controller, Service and
`ml-cache` volume (`enabled:` in `app/helmRelease.yaml`) and `machineLearning.enabled` in
`app/externalSecret.yaml`. Change only that line. The node is up while `IMMICH_ML` is `"true"`; any
other order leaves a Pending ML pod and Immich jobs failing against a missing ML service.

The script needs sudo with a password prompt, so the user runs `scripts/workstation-node.sh <cmd>` in
their own terminal (a `!` command has no TTY for sudo). `up` and `down` also add and remove the
runtime-only firewalld rules: if this host loses DNS or private routes while the node is up, those
rules are missing (a `firewall-cmd --reload` drops them).

## On

1. `install`, only if `k3s` is missing here or `up` reports a version mismatch with oliver (after a
   k3s upgrade). It ssh's to oliver for the node token.
2. `up`. Done when it exits 0: `kubectl get node numeroter-arch` is Ready.
3. Set `IMMICH_ML: "true"`, commit and push when the user asks, then
   `flux reconcile kustomization immich --with-source`. Done when the `immich-machine-learning` pod
   is Running on `numeroter-arch` and the `immich` pod has restarted (reloader, new config Secret).
4. The user runs Smart Search, Face Detection and OCR with "Missing" in Administration → Jobs. The
   models download from Hugging Face on the first job.

## Off

Wait for the user to say the job queues are empty.

1. Set `IMMICH_ML: "false"`, commit and push when the user asks, reconcile as above. Done when the
   `immich-machine-learning` Deployment no longer exists.
2. `down`. Done when it exits 0 and `kubectl get nodes` lists only oliver and raspberrypi.
