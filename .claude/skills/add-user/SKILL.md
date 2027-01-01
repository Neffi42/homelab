---
name: add-user
description: Register a new person in Kanidm through the oauth OpenTofu stack (person, email Bitwarden secret, app groups) and issue their credential reset token. Use whenever the user asks to create or add a homelab user, give someone access to Jellyfin, Seerr, Immich, OpenCloud, Forgejo, Continuwuity, Home Assistant or cam, or mentions a new Kanidm account or onboarding a user.
---

# Register a new user

Collect only what is missing:
- Kanidm username and display name.
- Bitwarden secret UUID of their email. If absent, look for `kanidm-mail-<name>` in
  both projects that ESO reads, `homelab` (`9c2dcea8-a6e0-47f8-9d30-b3f40145c63b`) and
  `ci-write` (`94043aae-da1a-4c68-adac-b50700d2311a`):
  ```bash
  export BWS_ACCESS_TOKEN=$(kubectl -n security get secret bitwarden-access-token -o jsonpath='{.data.token}' | base64 -d)
  for p in 9c2dcea8-a6e0-47f8-9d30-b3f40145c63b 94043aae-da1a-4c68-adac-b50700d2311a; do
    bws --server-url https://vault.bitwarden.eu secret list "$p" -o json \
      | jq -r '.[] | [.id,.key] | @tsv' | grep kanidm-mail
  done
  ```
  That token is read-only. If the secret is missing, the user creates it in Bitwarden.
- Apps they need (table below).

## Apps to Kanidm groups

Kanidm groups are the only authorization: a person in no group cannot log into any app.
Group definitions live in `apps/oliver/tofu/tofu-controller/stacks/oauth/main.tf`.

| App | Group |
|---|---|
| Jellyfin | `jellyfin_users` |
| Seerr | `jellyfin_users` (Seerr login is Jellyfin only, see below) |
| Immich | `immich_users` |
| OpenCloud | `opencloud_users` (add `opencloud_space_admins` for Space Admin) |
| Forgejo | `forgejo_users` (additional to `app_admins`) |
| Continuwuity | `continuwuity_users` |
| cam (go2rtc), home (Home Assistant) | `home_users` |
| Admin of every app | `app_admins` |

### Seerr

`seerr_main_settings` sets `local_login: false`, `media_server_login: true`, so every
Jellyfin user got a Seerr account on first login. Its default permissions are
`request` only, no `auto_approve` (`apps/oliver/tofu/tofu-controller/stacks/seerr/main.tf`).
Leave default behavior alone.

Only if the user should auto-approve, after their first Seerr login:
- get their Seerr user id (`/api/v1/user` through a port-forward to
  `svc/seerr` in namespace `media`, port 5055);
- add a `seerr_user_permissions` resource in
  `apps/oliver/tofu/tofu-controller/stacks/seerr/users.tf` with a matching
  `data.seerr_permission_set` (copy the `cla` shape with `auto_approve = true`);
- add an `import { to = ..., id = "<user id>" }` block in `stacks/seerr/imports.tf`.

## Files to edit

1. `apps/oliver/tofu/tofu-controller/config/externalSecret.yaml`: add
   `<name>_mail` to `tofu-oauth-vars` with the Bitwarden UUID. `varsFrom` turns
   each key into `TF_VAR_<key>`.
2. `stacks/oauth/variables.tf`: add `variable "<name>_mail"` (string, sensitive).
3. `stacks/oauth/main.tf`:
   - add `resource "kanidm_person" "<resource_name>"` with `name`, `displayname`,
     `mail = [var.<name>_mail]`. Use underscores in the Terraform name when the
     Kanidm name has hyphens (`bot-oliver` -> `bot_oliver`).
   - add `kanidm_person.<resource_name>.id` to each requested group's `members`.

Do not commit or push unless the user asks.

## Validate

```bash
tofu -chdir=apps/oliver/tofu/tofu-controller/stacks/oauth init -backend=false -input=false
tofu -chdir=apps/oliver/tofu/tofu-controller/stacks/oauth validate
tofu fmt -check apps/oliver/tofu/tofu-controller/stacks/oauth
kubectl kustomize apps/oliver/tofu/tofu-controller/config
```

Never run `tofu apply` locally.

## Apply

After the user pushes:

```bash
flux reconcile source git flux-system
flux reconcile kustomization tofu-controller-config
for _ in $(seq 1 60); do
  kubectl -n tofu get secret tofu-oauth-vars -o jsonpath='{.data.<name>_mail}' | grep -q . && break
  sleep 1
done
kubectl -n tofu annotate terraform oauth \
  "reconcile.fluxcd.io/requestedAt=$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
kubectl -n tofu get terraform oauth -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.message}{"\n"}{end}'
```

The wait matters: the `Terraform` runner reads `tofu-oauth-vars`, and a plan
started before ESO updates it fails on the missing `TF_VAR_<name>_mail`.
Done when the oauth `Terraform` is Ready with no plan error.

## Onboard credentials

Terraform creates the Kanidm account without credentials; the person registers
their own via a one-time reset token. Authenticate as an admin first
(`kanidm login --name admin`), then:

```bash
kanidm person credential create-reset-token <name> --ttl 86400
```

Send the user the printed `https://auth.neffi.fr/ui/reset?token=...` link (or
the token) out of band. The token is single-use, valid 1h by default and 24h
max. They open the link to register a passkey/password, then can log into their
apps. `kanidm person credential send-reset-token` needs outbound email, which
Kanidm does not have here.

## Jellyfin canonical links

The SSO plugin records `email -> Jellyfin user ID` in `CanonicalLinks` on each
login. The jellyfin stack reads the live map from the plugin API
(`data.http.sso_plugin_configuration` in `stacks/jellyfin/plugins.tf`) at plan
time, so logins no longer drift and need no Bitwarden secret or manual sync.
