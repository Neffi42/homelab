---
name: new-workload
description: Add a new app/workload under apps/oliver - app directory layout, Flux Kustomization, OCIRepository, HelmRelease, ExternalSecret, non-root securityContext, egress NetworkPolicy, oauth2-proxy or kopiur component. Use when adding an app to the cluster or wiring hardening, auth or backups into an existing workload.
---

Normative rules live in `.claude/CLAUDE.md` (Conventions, Workload hardening); this is the sequence and the shapes to copy.

## Layout

`apps/oliver/<category>/<app>/` holds `ks.yaml` and `app/`. Add `config/` as a second Flux Kustomization (own `Terraform`-style `ks.yaml` with `dependsOn` on the `app` one) only when CRs apply after the workload, e.g. cert-manager's ClusterIssuer, external-secrets' ClusterSecretStore. Copy the shape from an existing sibling; don't invent one.

`app/kustomization.yaml` lists the resources:

```yaml
# yaml-language-server: $schema=https://json.schemastore.org/kustomization
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ./externalSecret.yaml
  - ./helmRelease.yaml
  - ./networkPolicy.yaml
```

## `ks.yaml`

Copy `apps/oliver/news/miniflux/ks.yaml`. Required parts: schema header, `namespace: flux-system`, `components: [../../../../components/app-template]` (paths relative to `spec.path`), `dependsOn` for every runtime dependency (`local-path`, `cnpg-cluster`, `dragonfly`, `kanidm`, `traefik`, `kopiur-config`, ...), `healthChecks` on the app's own `HelmRelease`, `path: ./apps/oliver/<category>/<app>/app`, `postBuild.substitute: {APP: <app>}`, `targetNamespace`, `sourceRef` to `flux-system`. `interval`, `prune`, `wait` come from the root Kustomization; per-app `ks.yaml` omits them. `app-template` adds the per-app `OCIRepository`; the `HelmRelease` uses `chartRef: {kind: OCIRepository, name: <app>}` and is pinned by Renovate.

## Secrets

Add an `ExternalSecret` (copy `apps/oliver/news/miniflux/app/externalSecret.yaml`): `secretStoreRef` `ClusterSecretStore/bitwarden-secretsmanager`, `target.creationPolicy: Owner`, `engineVersion: v2` template, `remoteRef.key` is the Bitwarden UUID (find or create it with the `bitwarden-secrets` skill). For an app authenticating via Kanidm, add its OAuth2 client with the `tofu-stack` skill, read the client secret UUID from the `oauth2_client_secret_ids` output, and template it in as `OAUTH2_CLIENT_SECRET` (or the variable the app expects).

## Hardening (both required unless listed as an exception in CLAUDE.md)

Pod `securityContext`: `runAsNonRoot: true`, explicit `runAsUser`/`runAsGroup` matching the volume owner, `fsGroup` when the app owns a PVC, `seccompProfile: {type: RuntimeDefault}`. Container `securityContext`: `allowPrivilegeEscalation: false`, `capabilities: {drop: ["ALL"]}`, `readOnlyRootFilesystem: true` when the image tolerates it.

`app/networkPolicy.yaml`, listed in `kustomization.yaml`:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: <app>-egress
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/name: <app>
      app.kubernetes.io/instance: <app>
  policyTypes: ["Egress"]
  egress:
    # DNS: kube-system namespace + k8s-app: kube-dns, port 53 UDP+TCP
    # in-cluster deps:
    #   Postgres primary: namespace database + cnpg.io/cluster: cnpg-cluster, port 5432
    #   pooler only (cnpg-pooler-rw, e.g. forgejo): matching pooler selector, port 5432
    #   Dragonfly: port 6379; peer apps: podSelector + container port
    # OIDC apps also need Traefik: namespace network, app.kubernetes.io/name: traefik, port 443
    # public internet: ipBlock 0.0.0.0/0 except 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10, 169.254.0.0/16, on the ports used
```

A pure server or static frontend has the policy with no `egress` rules (like dufs). NFS mounts need no rule. `oauth2-proxy` ships its own policy; don't copy it.

## Routing

An `HTTPRoute` picks `public` or `private` in `parentRefs` and always sets `namespace: network`. Cross-namespace `ExtensionRef` filters stay in the route's own namespace. With the `oauth2-proxy` component, send `PathPrefix /oauth2/` to `<app>-oauth2-proxy:4180` unfiltered and put the `ExtensionRef` filter to the Middleware on every other rule.

## Components (`components:` in `ks.yaml`)

- `app-template`: always.
- `kopiur`: add when the app has a PVC to back up. Keep the chart owning its PVC; set `postBuild.substitute.KOPIUR_PVC` (defaults to `${APP}`), override `KOPIUR_KEEPDAILY` only if different, `dependsOn: kopiur-config`, and add the `SnapshotPolicy` to `healthChecks` (copy `apps/oliver/media/seerr/ks.yaml`).
- `oauth2-proxy`: for apps without native OIDC; needs `postBuild.substitute.OAUTH2_PROXY_HOST` and `OAUTH2_PROXY_NAMESPACE`, `dependsOn: traefik`, the app's Kanidm client named `${APP}` (see `tofu-stack`) and the ExternalSecrets the component expects. Authorization stays in Kanidm's `scope_map`.

## Validate

```bash
kubectl kustomize apps/oliver/<category>/<app>/app
flux build kustomization <app> --path apps/oliver/<category>/<app>/app \
  --kustomization-file apps/oliver/<category>/<app>/ks.yaml --dry-run
```

Done when both commands succeed and the rendered output includes the manifest's own namespace, the component resources, and the substituted `APP`/`KOPIUR_*`/`OAUTH2_PROXY_*` values. Pasted `kubectl kustomize` alone does not apply `spec.components` or `postBuild`.
