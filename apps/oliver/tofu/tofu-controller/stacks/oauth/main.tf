terraform {
  required_version = ">= 1.12.1"

  required_providers {
    kanidm = {
      source  = "seanlatimer/kanidm"
      version = "~> 0.1.10"
    }
    bitwarden = {
      source  = "maxlaverse/bitwarden"
      version = "0.24.0"
    }
  }

  backend "kubernetes" {
    secret_suffix = "oauth"
    namespace     = "tofu"
  }
}

provider "kanidm" {
  url   = var.kanidm_url
  token = var.kanidm_token
}

# Secrets Manager machine account, token from BWS_ACCESS_TOKEN.
provider "bitwarden" {
  client_implementation = "embedded"
  server                = "https://vault.bitwarden.eu"
}

resource "kanidm_person" "neffi" {
  name        = "neffi"
  displayname = "Neffi"
  mail        = ["me@neffi.fr"]
}

resource "kanidm_person" "cla" {
  name        = "cla"
  displayname = "Clara Touraine"
  mail        = [var.cla_mail]
}

resource "kanidm_person" "bot_oliver" {
  name        = "bot-oliver"
  displayname = "Bot Oliver"
  mail        = [var.bot_oliver_mail]
}

# Policies merge to the smallest auth-expiry, so a longer session must be set on the builtin
# default group itself. Destroying this removes the account_policy class from idm_all_persons.
resource "kanidm_account_policy" "all_persons" {
  group              = "idm_all_persons"
  authsession_expiry = 604800

  lifecycle {
    prevent_destroy = true
  }
}

# Kanidm forces a 24h default here, and the smallest expiry of all policies wins.
resource "kanidm_account_policy" "all_accounts" {
  group              = "idm_all_accounts"
  authsession_expiry = 604800
  privilege_expiry   = 600

  lifecycle {
    prevent_destroy = true
  }
}

resource "kanidm_group" "app_admins" {
  name        = "app_admins"
  description = "Administrator team for downstream apps"

  members = [
    kanidm_person.neffi.id,
  ]
}

resource "kanidm_group" "forgejo_users" {
  name        = "forgejo_users"
  description = "Forgejo users"

  members = [
    kanidm_person.neffi.id,
    kanidm_person.bot_oliver.id,
  ]
}

resource "kanidm_group" "continuwuity_users" {
  name        = "continuwuity_users"
  description = "Continuwuity users"

  members = [
    kanidm_person.neffi.id,
  ]
}

resource "kanidm_group" "jellyfin_users" {
  name        = "jellyfin_users"
  description = "Jellyfin users"

  members = [
    kanidm_person.neffi.id,
    kanidm_person.cla.id,
  ]
}

resource "kanidm_group" "home_users" {
  name        = "home_users"
  description = "Home users (cam.neffi.fr, home.neffi.fr)"

  members = [
    kanidm_person.neffi.id,
    kanidm_person.cla.id,
  ]
}

resource "kanidm_group" "opencloud_users" {
  name        = "opencloud_users"
  description = "OpenCloud users"

  members = [
    kanidm_person.neffi.id,
    kanidm_person.cla.id,
  ]
}

# Space Admin is the only role allowed to create project spaces; it also manages every project space.
resource "kanidm_group" "opencloud_space_admins" {
  name        = "opencloud_space_admins"
  description = "OpenCloud space admins"

  members = [
    kanidm_person.cla.id,
  ]
}

resource "kanidm_group" "immich_users" {
  name        = "immich_users"
  description = "Immich users"

  members = [
    kanidm_person.neffi.id,
    kanidm_person.cla.id,
  ]
}

# Public: the OpenCloud desktop and mobile apps can't hold a secret and send none (PKCE only).
# The desktop client also needs `kanidm system oauth2 enable-localhost-redirects opencloud`
# and `kanidm system oauth2 set-refresh-token-expiry opencloud 604800`: the provider has no
# attribute for either.
resource "kanidm_oauth2_public" "opencloud" {
  name                  = "opencloud"
  displayname           = "OpenCloud"
  image_path            = "${path.module}/icons/opencloud.svg"
  origin                = var.opencloud_url
  prefer_short_username = true

  redirect_uris = [
    var.opencloud_url,
    "${var.opencloud_url}oidc-callback.html",
    "${var.opencloud_url}oidc-silent-redirect.html",
    "oc://android.opencloud.eu",
    "oc://ios.opencloud.eu",
    "http://127.0.0.1/",
    "http://localhost/",
  ]

  scope_map {
    group  = kanidm_group.opencloud_users.id
    scopes = ["openid", "profile", "email", "offline_access"]
  }

  claim_map {
    name   = "roles"
    join   = "array"
    group  = kanidm_group.app_admins.id
    values = ["opencloudAdmin"]
  }

  claim_map {
    name   = "roles"
    join   = "array"
    group  = kanidm_group.opencloud_space_admins.id
    values = ["opencloudSpaceAdmin"]
  }

  claim_map {
    name   = "roles"
    join   = "array"
    group  = kanidm_group.opencloud_users.id
    values = ["opencloudUser"]
  }
}

resource "kanidm_oauth2_basic" "forgejo" {
  name        = "forgejo"
  displayname = "Forgejo"
  image_path  = "${path.module}/icons/forgejo.svg"
  origin      = var.forgejo_url

  redirect_uris = [
    "${var.forgejo_url}user/oauth2/kanidm/callback"
  ]
  allow_insecure_client_disable_pkce = true

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  scope_map {
    group  = kanidm_group.forgejo_users.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["forgejo"]]
  }
}

resource "kanidm_oauth2_basic" "continuwuity" {
  name        = "continuwuity"
  displayname = "Continuwuity"
  image_path  = "${path.module}/icons/continuwuity.svg"
  origin      = var.continuwuity_url

  redirect_uris = [
    "${var.continuwuity_url}_continuwuity/oidc/complete"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  scope_map {
    group  = kanidm_group.continuwuity_users.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["continuwuity"]]
  }
}

resource "kanidm_oauth2_basic" "jellyfin" {
  name        = "jellyfin"
  displayname = "Jellyfin"
  image_path  = "${path.module}/icons/jellyfin.svg"
  origin      = var.jellyfin_url

  redirect_uris = [
    "${var.jellyfin_url}sso/OID/redirect/kanidm"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  scope_map {
    group  = kanidm_group.jellyfin_users.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["jellyfin"]]
  }
}

resource "kanidm_oauth2_basic" "go2rtc" {
  name        = "go2rtc"
  displayname = "go2rtc"
  image_path  = "${path.module}/icons/go2rtc.svg"
  origin      = var.go2rtc_url

  redirect_uris = [
    "${var.go2rtc_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  scope_map {
    group  = kanidm_group.home_users.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["go2rtc"]]
  }
}

# Public (PKCE only): hass-oidc-auth's recommended mode, nothing to write to Bitwarden.
resource "kanidm_oauth2_public" "home_assistant" {
  name                  = "home-assistant"
  displayname           = "Home Assistant"
  image_path            = "${path.module}/icons/home-assistant.svg"
  origin                = "${var.home_assistant_url}auth/oidc/welcome"
  prefer_short_username = true

  redirect_uris = [
    "${var.home_assistant_url}auth/oidc/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups"]
  }

  scope_map {
    group  = kanidm_group.home_users.id
    scopes = ["openid", "profile", "email", "groups"]
  }
}

resource "kanidm_oauth2_basic" "dufs" {
  name        = "dufs"
  displayname = "dufs"
  image_path  = "${path.module}/icons/dufs.svg"
  origin      = var.dufs_url

  redirect_uris = [
    "${var.dufs_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["dufs"]]
  }
}

resource "kanidm_oauth2_basic" "firefox" {
  name        = "firefox"
  displayname = "firefox"
  image_path  = "${path.module}/icons/firefox.svg"
  origin      = var.firefox_url

  redirect_uris = [
    "${var.firefox_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["firefox"]]
  }
}

resource "kanidm_oauth2_basic" "miniflux" {
  name                  = "miniflux"
  displayname           = "Miniflux"
  image_path            = "${path.module}/icons/miniflux.svg"
  origin                = var.miniflux_url
  prefer_short_username = true

  redirect_uris = [
    "${var.miniflux_url}oauth2/oidc/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["miniflux"]]
  }
}

resource "kanidm_oauth2_public" "bazarr" {
  name                  = "bazarr"
  displayname           = "Bazarr"
  image_path            = "${path.module}/icons/bazarr.svg"
  origin                = var.bazarr_url
  prefer_short_username = true

  redirect_uris = [
    "${var.bazarr_url}auth/oidc/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email"]
  }
}

resource "kanidm_oauth2_basic" "jackett" {
  name        = "jackett"
  displayname = "Jackett"
  image_path  = "${path.module}/icons/jackett.svg"
  origin      = var.jackett_url

  redirect_uris = [
    "${var.jackett_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email"]
  }
}

resource "kanidm_oauth2_basic" "prowlarr" {
  name        = "prowlarr"
  displayname = "Prowlarr"
  image_path  = "${path.module}/icons/prowlarr.svg"
  origin      = var.prowlarr_url

  redirect_uris = [
    "${var.prowlarr_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["prowlarr"]]
  }
}

resource "kanidm_oauth2_basic" "radarr" {
  name                  = "radarr"
  displayname           = "Radarr"
  image_path            = "${path.module}/icons/radarr.svg"
  origin                = var.radarr_url
  prefer_short_username = true

  redirect_uris = [
    "${var.radarr_url}signin-oidc"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["radarr"]]
  }
}

resource "kanidm_oauth2_basic" "readeck" {
  name                  = "readeck"
  displayname           = "Readeck"
  image_path            = "${path.module}/icons/readeck.svg"
  origin                = var.readeck_url
  prefer_short_username = true

  redirect_uris = [
    "${var.readeck_url}login/oidc"
  ]

  # Readeck only requests "groups" (group SPNs), never "groups_name".
  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["readeck"]]
  }
}

resource "kanidm_oauth2_basic" "sonarr" {
  name        = "sonarr"
  displayname = "Sonarr"
  image_path  = "${path.module}/icons/sonarr.svg"
  origin      = var.sonarr_url

  redirect_uris = [
    "${var.sonarr_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["sonarr"]]
  }
}

resource "kanidm_oauth2_basic" "traefik" {
  name        = "traefik"
  displayname = "Traefik"
  image_path  = "${path.module}/icons/traefik.svg"
  origin      = var.traefik_url

  redirect_uris = [
    "${var.traefik_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["traefik"]]
  }
}

resource "kanidm_oauth2_basic" "flux" {
  name        = "flux"
  displayname = "Flux"
  image_path  = "${path.module}/icons/flux.svg"
  origin      = var.flux_url

  redirect_uris = [
    "${var.flux_url}oauth2/callback"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["flux"]]
  }
}

resource "kanidm_oauth2_basic" "immich" {
  name                  = "immich"
  displayname           = "Immich"
  image_path            = "${path.module}/icons/immich.svg"
  origin                = var.immich_url
  prefer_short_username = true

  redirect_uris = [
    "${var.immich_url}auth/login",
    "${var.immich_url}user-settings",
    "app.immich:///oauth-callback",
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email"]
  }

  scope_map {
    group  = kanidm_group.immich_users.id
    scopes = ["openid", "profile", "email"]
  }

  claim_map {
    name   = "immich_role"
    join   = "csv"
    group  = kanidm_group.app_admins.id
    values = ["admin"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["immich"]]
  }
}

resource "kanidm_oauth2_basic" "grafana" {
  name                  = "grafana"
  displayname           = "Grafana"
  image_path            = "${path.module}/icons/grafana.svg"
  origin                = var.grafana_url
  prefer_short_username = true

  redirect_uris = [
    "${var.grafana_url}login/generic_oauth"
  ]

  scope_map {
    group  = kanidm_group.app_admins.id
    scopes = ["openid", "profile", "email", "groups_name"]
  }

  claim_map {
    name   = "grafana_role"
    join   = "array"
    group  = kanidm_group.app_admins.id
    values = ["GrafanaAdmin"]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.oauth2_client_rotation["grafana"]]
  }
}

locals {
  oauth2_basic_clients = {
    continuwuity = kanidm_oauth2_basic.continuwuity
    dufs         = kanidm_oauth2_basic.dufs
    firefox      = kanidm_oauth2_basic.firefox
    flux         = kanidm_oauth2_basic.flux
    forgejo      = kanidm_oauth2_basic.forgejo
    grafana      = kanidm_oauth2_basic.grafana
    go2rtc       = kanidm_oauth2_basic.go2rtc
    immich       = kanidm_oauth2_basic.immich
    jackett      = kanidm_oauth2_basic.jackett
    jellyfin     = kanidm_oauth2_basic.jellyfin
    miniflux     = kanidm_oauth2_basic.miniflux
    prowlarr     = kanidm_oauth2_basic.prowlarr
    radarr       = kanidm_oauth2_basic.radarr
    readeck      = kanidm_oauth2_basic.readeck
    sonarr       = kanidm_oauth2_basic.sonarr
    traefik      = kanidm_oauth2_basic.traefik
  }

  # Bump a client's number to rotate its secret: the Kanidm provider only reads it on create,
  # so rotating replaces the client.
  oauth2_client_rotation = {
    continuwuity = 1
    dufs         = 1
    firefox      = 1
    flux         = 1
    forgejo      = 1
    grafana      = 1
    go2rtc       = 1
    immich       = 1
    jackett      = 1
    jellyfin     = 2
    miniflux     = 1
    prowlarr     = 1
    radarr       = 1
    readeck      = 1
    sonarr       = 1
    traefik      = 1
  }
}

resource "terraform_data" "oauth2_client_rotation" {
  for_each = local.oauth2_client_rotation

  input = each.value
}

resource "bitwarden_secret" "oauth2_client_secret" {
  for_each = local.oauth2_basic_clients

  key        = "kanidm-oauth2-${each.key}-client-secret"
  value      = each.value.client_secret
  project_id = var.bitwarden_project_id
  note       = "Managed by iac/oauth"
}
