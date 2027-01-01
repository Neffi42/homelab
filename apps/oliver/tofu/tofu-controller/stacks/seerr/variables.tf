variable "seerr_endpoint" {
  description = "Url of the Seerr instance to administrate"
  type        = string
  default     = "http://seerr.media.svc:5055"
}

variable "seerr_api_key" {
  description = "Seerr API key, from /app/config/settings.json on the seerr PVC"
  type        = string
  sensitive   = true
}

variable "jellyfin_api_key" {
  description = "Jellyfin API key used by Seerr"
  type        = string
  sensitive   = true
}

variable "radarr_api_key" {
  description = "Radarr API key used by Seerr"
  type        = string
  sensitive   = true
}

variable "sonarr_api_key" {
  description = "Sonarr API key used by Seerr"
  type        = string
  sensitive   = true
}

variable "discord_webhook_url" {
  description = "Discord webhook URL for Seerr notifications"
  type        = string
  sensitive   = true
}
