/*
  Create an Azure AD Application + Service Principal and a Federated Identity Credential
  so GitHub Actions can authenticate to Azure using workload identity federation (OIDC).

  Notes:
  - This resource will be created by the initial Terraform apply (requires existing credentials).
  - After creation, you can remove long-lived credentials from GitHub and configure the workflow
    to use OIDC with the created client id.
*/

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

resource "azuread_application" "github_oidc_app" {
  display_name = "${var.prefix}-github-oidc-app"
}

resource "azuread_service_principal" "github_oidc_sp" {
  client_id = azuread_application.github_oidc_app.client_id
}

# Federated identity credential to allow GitHub Actions OIDC tokens
resource "azuread_application_federated_identity_credential" "github_fed" {
  application_object_id = azuread_application.github_oidc_app.object_id
  display_name          = "github-${var.prefix}-cred"
  issuer                = "https://token.actions.githubusercontent.com"
  subject               = "repo:${var.github_owner}/${var.github_repo}:ref:refs/heads/${var.github_branch}"
  audiences             = ["api://AzureADTokenExchange"]
}

# Grant the service principal Contributor role on the resource group so CI can apply changes there.
resource "azurerm_role_assignment" "sp_rg_assignment" {
  scope                = azurerm_resource_group.rg.id
  role_definition_name = "Contributor"
  principal_id         = azuread_service_principal.github_oidc_sp.object_id

  depends_on = [azuread_application_federated_identity_credential.github_fed]
}

output "github_oidc_client_id" {
  value       = azuread_application.github_oidc_app.client_id
  description = "Client ID (application id) for GitHub OIDC service principal. Use this in GitHub Actions to login via OIDC."
}

output "github_oidc_sp_object_id" {
  value       = azuread_service_principal.github_oidc_sp.object_id
  description = "Service principal object id (useful for role assignments)."
}
