---
name: bitwarden-secrets
description: Look up, read or create Bitwarden Secrets Manager secrets with bws (project UUIDs, tokens, ExternalSecret remoteRef keys). Use when looking up a secret's UUID for an ExternalSecret, creating or reading a secret value, or adding a remoteRef.
---

`bws` is in the dev shell. It always needs `--server-url https://vault.bitwarden.eu` (the default is the US server). Read a token into `BWS_ACCESS_TOKEN` without printing it; never put the token or a secret value in a command argument or output.

Two machine accounts:

- Read-only: `kubectl -n security get secret bitwarden-access-token -o jsonpath='{.data.token}' | base64 -d`. It reads both projects: `homelab` (`9c2dcea8-a6e0-47f8-9d30-b3f40145c63b`, the project the `bitwarden-secretsmanager` `ClusterSecretStore` is scoped to) and `ci-write` (`94043aae-da1a-4c68-adac-b50700d2311a`, where the `oauth` stack writes OAuth2 client secrets).
- Write: `BWS_ACCESS_TOKEN` in secret `tofu/tofu-bws` (`kubectl -n tofu get secret tofu-bws -o jsonpath='{.data.BWS_ACCESS_TOKEN}' | base64 -d`). It writes to `ci-write` (`94043aae-da1a-4c68-adac-b50700d2311a`), the project holding the OAuth2 client secrets.

List keys without dumping values:

```bash
export BWS_ACCESS_TOKEN=$(kubectl -n security get secret bitwarden-access-token -o jsonpath='{.data.token}' | base64 -d)
for p in 9c2dcea8-a6e0-47f8-9d30-b3f40145c63b 94043aae-da1a-4c68-adac-b50700d2311a; do
  bws --server-url https://vault.bitwarden.eu secret list "$p" -o json \
    | jq -r '.[] | [.id,.key,.note] | @tsv'
done
```

Create a secret, taking its value from an environment variable (e.g. read from a running pod):

```bash
export BWS_ACCESS_TOKEN=$(kubectl -n tofu get secret tofu-bws -o jsonpath='{.data.BWS_ACCESS_TOKEN}' | base64 -d)
VALUE=$(kubectl -n <namespace> exec deploy/<app> -- sh -c 'cat /path/to/config' | jq -r '.field')
bws --server-url https://vault.bitwarden.eu secret create <key> "$VALUE" \
  94043aae-da1a-4c68-adac-b50700d2311a --note "<what uses it>" -o json | jq -r '.id'
```

The printed UUID is the `remoteRef.key` for the app's `ExternalSecret`. Only create a secret when no existing Bitwarden entry holds the value: reuse the existing UUID otherwise. Secrets added by hand are not in OpenTofu state; only the `oauth` stack's `bitwarden_secret` resources are (keys `kanidm-oauth2-<app>-client-secret`, note `Managed by iac/oauth`, UUIDs in the `oauth2_client_secret_ids` output).
