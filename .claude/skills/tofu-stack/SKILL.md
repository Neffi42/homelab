---
name: tofu-stack
description: Edit or inspect an OpenTofu stack under apps/oliver/tofu/tofu-controller (oauth, seerr) - add or rotate a Kanidm OAuth2 client, validate HCL, decode a stored plan, reconcile the Terraform object. Use when changing a tofu stack, adding an OIDC client for an app, rotating a client secret, or reading a tofu-controller plan.
---

Never run `tofu apply` locally: tofu-controller is the only writer to state. Validate with:

```bash
tofu -chdir=apps/oliver/tofu/tofu-controller/stacks/<stack> init -backend=false && \
tofu -chdir=apps/oliver/tofu/tofu-controller/stacks/<stack> validate
tofu fmt -check apps/oliver/tofu/tofu-controller/stacks/<stack>
kubectl kustomize apps/oliver/tofu/tofu-controller/config
```

In the sandbox, provider plugins need an unsandboxed run (go-plugin listens on a unix socket in `$TMPDIR`).

To read a stored plan, use the runner's OpenTofu version (`ghcr.io/flux-iac/tf-runner` bundles it; plan files don't load across versions):

```bash
kubectl -n tofu get secret tfplan-default-<name> -o jsonpath='{.data.tfplan}' | base64 -d | gunzip > tfplan
```

Apply by pushing what the user asks, then reconcile:

```bash
flux reconcile source git flux-system
flux reconcile kustomization tofu-controller-config
kubectl -n tofu annotate terraform <stack> \
  "reconcile.fluxcd.io/requestedAt=$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
kubectl -n tofu get terraform <stack> -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.message}{"\n"}{end}'
```

Done when the Terraform object is Ready with no plan error. Plans run on every new `flux-system` revision and every `spec.interval` (1h); `approvePlan: auto` applies changes right away, otherwise wait for `approvePlan: <plan id>` (`status.plan.pending`). `spec.parallelism` only reaches `apply`; the runner rejects `TF_CLI_ARGS_*`/`TF_VAR_*` env vars.

## Kanidm OAuth2 clients (`stacks/oauth/main.tf`)

A confidential client is a `kanidm_oauth2_basic` resource (`name`, `displayname`, `image_path = "${path.module}/icons/<name>.svg"`, `origin`, `redirect_uris`, one `scope_map` per group with its scopes, default `["openid", "profile", "email", "groups_name"]`; `prefer_short_username` when the app wants the short name) plus:

- a `lifecycle { replace_triggered_by = [terraform_data.oauth2_client_rotation["<name>"]] }` block;
- an entry in `local.oauth2_basic_clients` (feeds the `bitwarden_secret` write, key `kanidm-oauth2-<name>-client-secret`, project `ci-write`);
- an entry in `local.oauth2_client_rotation` (start at `1`);
- any URL variable in `variables.tf` (default to the `https://<app>.neffi.fr/` origin).

A **new client needs its `lifecycle` block and its rotation entry in two separate pushes**: OpenTofu also fires `replace_triggered_by` when the referenced `terraform_data` resource is created.

Rotate a secret by bumping the client's number in `local.oauth2_client_rotation` and pushing, then update the app's `ExternalSecret` `remoteRef.key` to the new UUID in the `oauth2_client_secret_ids` output. The Kanidm provider only reads a client secret on create, so rotation replaces the client; the oauth runner gets the write token from `tofu/tofu-bws` (`varsFrom` ExternalSecret `tofu-oauth-vars` in `config/externalSecret.yaml`). For the `bws` commands, use the `bitwarden-secrets` skill.

Variables reach the runner from `varsFrom` Secrets filled by `config/externalSecret.yaml`; values always arrive as strings (`jsondecode()` for structured ones). Stack state is the `kubernetes` backend, `tofu/tfstate-default-<secretSuffix>`; runners only exist in namespace `tofu` (`namespacedRoleBindings: true`).

## `seerr` stack notes

Live objects are imported into state; user 1 (API-key owner) stays unmanaged because Seerr v3.5.2 rejects self permission changes. `extra_payload_json` keeps the Radarr/Sonarr fields the provider does not model, since Seerr replaces the whole server entry on update.
