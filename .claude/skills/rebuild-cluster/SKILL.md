---
name: rebuild-cluster
description: Rebuild the oliver k3s cluster from scratch - gateway-api-crd host drop-in, flux-operator bootstrap, the two manual bootstrap secrets and the FluxInstance apply. Use when rebuilding the cluster or recreating flux-system / bitwarden-access-token bootstrap secrets.
---

Host config on oliver, before k3s first starts: `/etc/rancher/k3s/config.yaml.d/gateway-api-crd.yaml` containing `disable+: [gateway-api-crd]` (`+` appends to the main `disable:` list instead of replacing it). k3s 1.37+ ships its own `gateway-api-crd` chart plus the upstream `safe-upgrades` ValidatingAdmissionPolicy, which rejects Flux's experimental Gateway API CRDs and blocks `traefik` and everything behind it.

Then four manual steps; after that git takes over:

1. `helm install flux-operator oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator -n flux-system --create-namespace`
2. Create the `flux-system` Secret (Forgejo token). One of the **two pieces of state with no source of truth in this repo**; no `ExternalSecret` produces it:
   `flux-operator create secret basic-auth flux-system -n flux-system --username=git --password-stdin`
3. Create the `security/bitwarden-access-token` Secret (Bitwarden Secrets Manager machine-account token, the other piece of state): the `bitwarden-secretsmanager` `ClusterSecretStore` reads it, so every `ExternalSecret` stays unsynced until it exists:
   `kubectl create namespace security && kubectl -n security create secret generic bitwarden-access-token --from-file=token=/dev/stdin`
4. `kubectl apply -f flux/oliver/flux-instance.yaml`

Done when the `flux-system` Kustomization reconciles from the Forgejo in-cluster Service (`forgejo-http.forgejo.svc:3000`) and the cluster workloads come up.
