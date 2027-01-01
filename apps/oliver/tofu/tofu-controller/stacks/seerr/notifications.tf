resource "seerr_notification_discord" "this" {
  enabled            = true
  notification_types = ["MEDIA_PENDING", "MEDIA_AUTO_APPROVED"]
  discord = {
    webhook_url = var.discord_webhook_url
  }
}
