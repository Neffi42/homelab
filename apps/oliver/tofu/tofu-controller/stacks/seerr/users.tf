# User 1 is the API-key owner; Seerr v3.5.2 rejects permission changes on it.
resource "seerr_user_permissions" "cla" {
  user_id     = 2
  permissions = data.seerr_permission_set.cla.permissions
}
