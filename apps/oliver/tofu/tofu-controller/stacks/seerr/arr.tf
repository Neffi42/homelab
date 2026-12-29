resource "seerr_radarr_server" "this" {
  name                   = "Radarr"
  hostname               = "radarr.media.svc.cluster.local"
  port                   = 7878
  use_ssl                = false
  external_url           = "https://radarr.neffi.fr"
  api_key                = var.radarr_api_key
  quality_profile_id     = 7
  quality_profile_name   = "[French MULTi.VF] HD Bluray + WEB"
  active_directory       = "/downloads/Movies"
  minimum_availability   = "released"
  tags                   = []
  is_4k                  = false
  is_default             = true
  sync_enabled           = true
  prevent_search         = false
  tag_requests_with_user = false
  extra_payload_json = jsonencode({
    overrideRule = []
  })
}

resource "seerr_sonarr_server" "this" {
  name                   = "Sonarr"
  hostname               = "sonarr.media.svc.cluster.local"
  port                   = 8989
  use_ssl                = false
  external_url           = "https://sonarr.neffi.fr"
  api_key                = var.sonarr_api_key
  quality_profile_id     = 7
  quality_profile_name   = "[French MULTi.VF] HD Bluray + WEB (1080p)"
  active_directory       = "/downloads/Shows"
  active_anime_directory = "/downloads/Shows"
  tags                   = []
  anime_tags             = []
  is_4k                  = false
  is_default             = true
  enable_season_folders  = true
  sync_enabled           = true
  prevent_search         = false
  tag_requests_with_user = false
  extra_payload_json = jsonencode({
    seriesType              = "standard"
    animeSeriesType         = "standard"
    activeAnimeProfileId    = 7
    activeAnimeProfileName  = "[French MULTi.VF] HD Bluray + WEB (1080p)"
    activeLanguageProfileId = 1
    monitorNewItems         = "all"
  })
}
