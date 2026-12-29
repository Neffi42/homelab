data "seerr_permission_set" "default_user" {
  request = true
}

data "seerr_permission_set" "cla" {
  request      = true
  auto_approve = true
}

resource "seerr_main_settings" "this" {
  app_title           = "Seerr"
  application_url     = "https://seerr.neffi.fr"
  media_server_type   = "jellyfin"
  default_permissions = data.seerr_permission_set.default_user.permissions
  # No local Seerr accounts: Jellyfin through Kanidm SSO is the only login path.
  local_login        = false
  media_server_login = true
  cache_images       = false
  hide_available     = false
  hide_requested     = false
  locale             = "en"
  new_plex_login     = true
  partial_requests   = true
  version_check      = true
}
