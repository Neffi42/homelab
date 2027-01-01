resource "jellyfin_system_configuration" "this" {
  server_name                 = "jellyfin-oliver"
  ui_culture                  = "en-US"
  preferred_metadata_language = "en"
  metadata_country_code       = "FR"
  log_file_retention_days     = 3
  activity_log_retention_days = 30
  quick_connect_available     = true
  enable_metrics              = false

  cast_receiver_applications = [
    { id = "F007D354", name = "Stable" },
    { id = "6F511C87", name = "Unstable" },
  ]
}

resource "jellyfin_networking_configuration" "this" {
  base_url                  = ""
  enable_https              = false
  enable_ipv4               = true
  enable_ipv6               = false
  enable_remote_access      = true
  auto_discovery            = true
  known_proxies             = ["10.42.0.0/16"]
  ignore_virtual_interfaces = true
  virtual_interface_names   = ["veth"]
}

resource "jellyfin_encoding_configuration" "this" {
  # Intel N100 QuickSync: decodes HEVC/VP9/AV1 and encodes H.264, which browsers play.
  hardware_acceleration_type             = "qsv"
  qsv_device                             = "/dev/dri/renderD128"
  enable_hardware_encoding               = true
  enable_throttling                      = true
  enable_intel_low_power_h264_hw_encoder = true
  enable_subtitle_extraction             = true
  allow_hevc_encoding                    = false
  allow_av1_encoding                     = false
  hardware_decoding_codecs               = ["h264", "hevc", "mpeg2video", "vc1", "vp8", "vp9", "av1"]
  enable_decoding_color_depth10_hevc     = true
  enable_decoding_color_depth10_vp9      = true
}

resource "jellyfin_branding_configuration" "this" {
  splashscreen_enabled = false

  login_disclaimer = chomp(<<-EOT
    <form action="${var.jellyfin_url}sso/OID/start/kanidm">
      <button class="raised block emby-button button-submit">
        Sign in with SSO
      </button>
    </form>
  EOT
  )

  custom_css = chomp(<<-EOT
    @import url("https://cdn.jsdelivr.net/gh/lscambo13/ElegantFin@main/Theme/ElegantFin-jellyfin-theme-build-latest-minified.css");

    a.raised.emby-button {
      padding: 0.9em 1em;
      color: inherit !important;
    }

    .disclaimerContainer {
      display: block;
    }

    .manualLoginForm {
      display: none;
    }
  EOT
  )
}
