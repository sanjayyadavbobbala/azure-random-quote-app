/*
  Create an Azure AD Application + Service Principal and a Federated Identity Credential
  so GitHub Actions can authenticate to Azure using workload identity federation (OIDC).

  Notes:
  - This resource will be created by the initial Terraform apply (requires existing credentials).
  - After creation, you can remove long-lived credentials from GitHub and configure the workflow
    to use OIDC with the created client id.
*/

# Get current subscription context for role assignments
data "azurerm_client_config" "current" {}

variable "github_owner" {
  type        = string
  description = "GitHub repository owner (org or user)"
}

variable "github_repo" {
  type        = string
  description = "GitHub repository name"
}

variable "github_branch" {
  type        = string
  description = "Branch to allow federation for (refs/heads/<branch>)"
  default     = "main"
}

variable "github_oidc_app_object_id" {
  type        = string
  description = "Object ID of the existing GitHub OIDC Azure AD application"
  default     = ""  # if empty, will be looked up by display name
}

variable "github_oidc_app_client_id" {
  type        = string
  description = "Client ID of the existing GitHub OIDC Azure AD application"
  default     = ""  # if empty, will be retrieved from created app
}

# If app_object_id is not provided, create it
locals {
  github_oidc_app_exists = var.github_oidc_app_object_id != ""

  # Safely resolve object_id and client_id: if the user provided them as variables, use them;
  # otherwise use the created resource only when it exists (length > 0) to avoid indexing an empty tuple.
  github_oidc_app_object_id = var.github_oidc_app_object_id != "" ? var.github_oidc_app_object_id : (length(azuread_application.github_oidc_app) > 0 ? azuread_application.github_oidc_app[0].object_id : "")
  github_oidc_client_id     = var.github_oidc_app_client_id != "" ? var.github_oidc_app_client_id : (length(azuread_application.github_oidc_app) > 0 ? azuread_application.github_oidc_app[0].client_id : "")
}

# Only create the AD app if not already in state (count-based approach)
resource "azuread_application" "github_oidc_app" {
  count        = local.github_oidc_app_exists ? 0 : 1
  display_name = "${var.prefix}-github-oidc-app"
}

resource "azuread_service_principal" "github_oidc_sp" {
  client_id = local.github_oidc_client_id
}

# Federated identity credential to allow GitHub Actions OIDC tokens
resource "azuread_application_federated_identity_credential" "github_fed" {
  application_id = "/applications/${local.github_oidc_app_object_id}"
  display_name   = "github-${var.prefix}-cred"
  issuer         = "https://token.actions.githubusercontent.com"
  subject        = "repo:${var.github_owner}/${var.github_repo}:ref:refs/heads/${var.github_branch}"
  audiences      = ["api://AzureADTokenExchange"]
}

# Add federated identity for environment:production subject claim (for GitHub Actions environments)
resource "azuread_application_federated_identity_credential" "github_fed_env" {
  application_id = "/applications/${local.github_oidc_app_object_id}"
  display_name   = "github-${var.prefix}-env-production-cred"
  issuer         = "https://token.actions.githubusercontent.com"
  subject        = "repo:${var.github_owner}/${var.github_repo}:environment:production"
  audiences      = ["api://AzureADTokenExchange"]
}

# Grant the service principal Contributor role at subscription level so CI can create resource groups (e.g., for tfstate backend) and manage resources
resource "azurerm_role_assignment" "sp_subscription_assignment" {
  scope                = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  role_definition_name = "Contributor"
  principal_id         = azuread_service_principal.github_oidc_sp.object_id

  depends_on = [azuread_application_federated_identity_credential.github_fed]
}

output "github_oidc_client_id" {
  value       = local.github_oidc_client_id
  description = "Client ID (application id) for GitHub OIDC service principal. Use this in GitHub Actions to login via OIDC."
}

output "github_oidc_sp_object_id" {
  value       = azuread_service_principal.github_oidc_sp.object_id
  description = "Service principal object id (useful for role assignments)."
}
