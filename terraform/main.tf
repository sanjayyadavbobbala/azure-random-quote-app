terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.0"
    }
  }
}

provider "azurerm" {
  features {}

  # Subscription and tenant should be provided by environment (recommended)
  # or via the Azure login action in CI. Avoid hard-coding these values in
  # source control so secrets/IDs are not leaked.
}

provider "azuread" {
  # configuration through environment or managed identity
}


# Resource Group
resource "azurerm_resource_group" "rg" {
  name     = "${var.prefix}-rg"
  location = var.location
}

# Azure SQL Server
resource "azurerm_mssql_server" "sql" {
  name                         = "${var.prefix}-sqlsrv"
  resource_group_name          = azurerm_resource_group.rg.name
  location                     = azurerm_resource_group.rg.location
  version                      = "12.0"
  administrator_login          = var.sql_admin_login
  administrator_login_password = var.sql_admin_password

  minimum_tls_version           = "1.2"
  # Disable public network access; we'll use Private Endpoint for connectivity
  public_network_access_enabled = false

  tags = {
    environment = var.environment
    pii         = "true"
  }
}

# Azure SQL Database
resource "azurerm_mssql_database" "app" {
  name           = "${var.prefix}-quotes-db"
  server_id      = azurerm_mssql_server.sql.id
  sku_name       = "GP_Gen5_2"
  max_size_gb    = 5
  zone_redundant = true

  tags = {
    environment = var.environment
    pii         = "true"
  }
}

# Note: firewall rules are intentionally not added; connectivity is handled via Private Endpoint
# Note: Azure AD admin for SQL will need to be configured via Azure Portal or az cli after initial apply

# Key Vault
resource "azurerm_key_vault" "kv" {
  name                        = "${var.prefix}kv"
  location                    = azurerm_resource_group.rg.location
  resource_group_name         = azurerm_resource_group.rg.name
  tenant_id                   = var.tenant_id
  sku_name                    = "standard"
  soft_delete_retention_days  = 7
  purge_protection_enabled    = true

  access_policy {
    tenant_id = var.tenant_id
    object_id = var.key_vault_admin_object_id

    secret_permissions = ["Get", "Set", "List", "Delete"]
  }

  tags = {
    environment = var.environment
    pii         = "true"
  }
}

# Connection string in Key Vault
locals {
  sql_connection_string = "Server=tcp:${azurerm_mssql_server.sql.fully_qualified_domain_name},1433;Initial Catalog=${azurerm_mssql_database.app.name};Persist Security Info=False;User ID=${var.sql_admin_login};Password=${var.sql_admin_password};MultipleActiveResultSets=False;Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;"
}

resource "azurerm_key_vault_secret" "sql_connection_string" {
  name         = "sql-connection-string"
  value        = local.sql_connection_string
  key_vault_id = azurerm_key_vault.kv.id
}

# App Service Plan
resource "azurerm_service_plan" "asp" {
  name                = "${var.prefix}-asp"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  os_type             = "Linux"
  sku_name            = var.app_service_sku

  tags = {
    environment = var.environment
  }
}

# Virtual Network for private endpoints and integration
resource "azurerm_virtual_network" "vnet" {
  name                = "${var.prefix}-vnet"
  address_space       = var.vnet_address_space
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  tags = {
    environment = var.environment
  }
}

resource "azurerm_subnet" "integration_subnet" {
  name                 = "${var.prefix}-subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.subnet_prefix]

  delegation {
    name = "delegation"
    service_delegation {
      name = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }

  service_endpoints = ["Microsoft.Sql"]
}

# Private Endpoint for Azure SQL
resource "azurerm_private_endpoint" "sql_pe" {
  name                = "${var.prefix}-sql-pe"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  subnet_id           = azurerm_subnet.privateendpoint_subnet.id

  private_service_connection {
    name                           = "sql-psc"
    is_manual_connection           = false
    private_connection_resource_id = azurerm_mssql_server.sql.id
    subresource_names              = ["sqlServer"]
  }

  tags = {
    environment = var.environment
  }
}

# App Service regional VNet integration (Swift)
resource "azurerm_app_service_virtual_network_swift_connection" "app_vnet_integration" {
  app_service_id = azurerm_linux_web_app.app.id
  subnet_id      = azurerm_subnet.integration_subnet.id
}


# Linux Web App
resource "azurerm_linux_web_app" "app" {
  name                = "${var.prefix}-quote-web"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  service_plan_id     = azurerm_service_plan.asp.id

  https_only = true

  identity {
    type = "SystemAssigned"
  }

  site_config {
  always_on           = true
  minimum_tls_version = "1.2"
  ftps_state          = "FtpsOnly"
  http2_enabled       = true

  application_stack {
    node_version = "18-lts"
  }
}

  app_settings = {
    "SQL_CONNECTION_STRING"     = "@Microsoft.KeyVault(SecretUri=${azurerm_key_vault_secret.sql_connection_string.id})"
    "NODE_ENV"                  = "production"
    "WEBSITE_RUN_FROM_PACKAGE"  = "1"
    "PII_MODE"                  = "strict"
  }

  tags = {
    environment = var.environment
  }
}

# Log Analytics workspace to collect diagnostics
resource "azurerm_log_analytics_workspace" "law" {
  name                = "${var.prefix}-law"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = "PerGB2018"
  retention_in_days   = 30

  tags = {
    environment = var.environment
  }
}

# Enable Defender for SQL (Security Center pricing tier)
resource "azurerm_security_center_subscription_pricing" "sql_defender" {
  resource_type = "SqlServers"
  tier          = "Standard"
}

# Diagnostic setting to send SQL and Web App logs to Log Analytics
resource "azurerm_monitor_diagnostic_setting" "sql_diagnostics" {
  name               = "sql-to-law"
  target_resource_id = azurerm_mssql_database.app.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.law.id

  enabled_log {
    category = "SQLSecurityAuditEvents"
  }

  metric {
    category = "AllMetrics"
    enabled  = true
  }
}

resource "azurerm_monitor_diagnostic_setting" "webapp_diagnostics" {
  name               = "webapp-to-law"
  target_resource_id = azurerm_linux_web_app.app.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.law.id

  enabled_log {
    category = "AppServiceHTTPLogs"
  }

  metric {
    category = "AllMetrics"
    enabled  = true
  }
}

# Autoscale (monitoring) for the App Service Plan
resource "azurerm_monitor_autoscale_setting" "webapp_autoscale" {
  name                = "${var.prefix}-autoscale"
  resource_group_name = azurerm_resource_group.rg.name
  target_resource_id  = azurerm_service_plan.asp.id
  location            = azurerm_resource_group.rg.location

  profile {
    name = "auto-scale-profile"
    capacity {
      default = 2
      minimum = 1
      maximum = 3
    }
  }

  tags = {
    environment = var.environment
  }
}

# Web App access to Key Vault
resource "azurerm_key_vault_access_policy" "app_policy" {
  key_vault_id = azurerm_key_vault.kv.id
  tenant_id    = var.tenant_id
  object_id    = azurerm_linux_web_app.app.identity[0].principal_id

  secret_permissions = [
    "Get", "List"
  ]
}

# Additional subnet for Private Endpoint (no delegation)
resource "azurerm_subnet" "privateendpoint_subnet" {
  name                 = "${var.prefix}-pe-subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.0.2.0/24"]

  service_endpoints = ["Microsoft.Sql"]
}
