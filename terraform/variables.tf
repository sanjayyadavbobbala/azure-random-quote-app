variable "prefix" {
  description = "Prefix for all resource names"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "centralus"   # <— change from "eastus" to "centralus"
}

variable "environment" {
  description = "Environment name (e.g., dev, prod)"
  type        = string
  default     = "dev"
}

variable "vnet_address_space" {
  description = "Address space for the VNet"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "subnet_prefix" {
  description = "Prefix for the subnet used by private endpoints and integration"
  type        = string
  default     = "10.0.1.0/24"
}

variable "sql_ad_admin_object_id" {
  description = "Object ID of the Azure AD user/group to set as SQL AD administrator (optional)"
  type        = string
  default     = ""
}

variable "sql_ad_admin_login" {
  description = "Login name (UPN) for the Azure AD administrator for SQL (e.g., admin@contoso.com) (optional)"
  type        = string
  default     = ""
}

variable "sql_admin_login" {
  description = "SQL admin login username"
  type        = string
}

variable "sql_admin_password" {
  description = "SQL admin login password"
  type        = string
  sensitive   = true
}

variable "tenant_id" {
  description = "Azure AD tenant ID"
  type        = string
}

variable "key_vault_admin_object_id" {
  description = "Object ID of the user allowed to administer Key Vault"
  type        = string
}

variable "app_service_sku" {
  description = "App Service Plan SKU (e.g., P1v3)"
  type        = string
  default     = "P1v3"       # default to a production SKU for HA
}
