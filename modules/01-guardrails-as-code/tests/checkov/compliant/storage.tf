# Control: C-02
# Expected result: PASSED
# Static analysis only. Never deploy.

resource "azurerm_storage_account" "test" {
  name                     = "sthpcheckovtest01"
  resource_group_name      = "rg-hp-checkov-test"
  location                 = "southcentralus"
  account_tier             = "Standard"
  account_replication_type = "LRS"

  public_network_access_enabled   = false
  allow_nested_items_to_be_public = false
  https_traffic_only_enabled      = true
  min_tls_version                 = "TLS1_2"

  tags = {
    Owner       = "CloudSecurity"
    Environment = "Test"
  }
}
