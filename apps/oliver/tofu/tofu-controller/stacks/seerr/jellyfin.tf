locals {
  jellyfin_libraries = {
    movies = "f137a2dd21bbc1b99aa5c0f6bf02a805"
    shows  = "a656b907eb3a73532e40e44b968d0225"
  }
}

resource "seerr_jellyfin_settings" "this" {
  ip                = "jellyfin.media.svc.cluster.local"
  port              = 8096
  use_ssl           = false
  external_hostname = "https://jellyfin.neffi.fr"
  api_key           = var.jellyfin_api_key
}

resource "seerr_jellyfin_library_settings" "this" {
  enabled_libraries = values(local.jellyfin_libraries)
}
