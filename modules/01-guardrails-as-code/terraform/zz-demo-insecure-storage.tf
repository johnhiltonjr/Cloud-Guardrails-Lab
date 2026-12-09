# DEMO ONLY - intentionally violates C-02 (public network access).
# Purpose: prove the CI gate rejects it. Never merge. Never deploy.

resource "azurerm_storage_account" "demo_insecure" {
  name                     = "sthpgrddemoinsecure01"
  resource_group_name      = "rg-hp-grd-demo-scus-01"
  location                 = "southcentralus"
  account_tier             = "Standard"
  account_replication_type = "LRS"

  public_network_access_enabled   = true
  allow_nested_items_to_be_public = false
  https_traffic_only_enabled      = true
  min_tls_version                 = "TLS1_2"

  tags = {
    Owner       = "CloudSecurity"
    Environment = "Demo"
  }
}
