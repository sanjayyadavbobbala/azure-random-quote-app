# azure-random-quote-app

This project is a demo public web application that serves a random famous quote from an Azure SQL database.

Quick notes:
- The Node/Express app is in `app/index.js`.
- Terraform configuration is in `terraform/` and creates an Azure Resource Group, SQL Server + Database, Key Vault, App Service Plan and Linux Web App.
- The database seed is in `terraform/seed.sql`.

Important: Do NOT commit Terraform state or secrets. This repository includes a GitHub Actions workflow (`.github/workflows/deploy.yml`) that runs Terraform in CI, deploys the app, and runs the SQL seed in an Azure Container Instance.

Required GitHub secrets for CI (set these in your repository settings -> Secrets):
- `AZURE_CREDENTIALS` — JSON credentials for `azure/login` (service principal).
- `TF_VAR_prefix` — name prefix for resources (e.g., `sanjayquoteapp01`).
- `TF_VAR_sql_admin_login` — SQL admin username.
- `TF_VAR_sql_admin_password` — SQL admin password.
- `TF_VAR_key_vault_admin_object_id` — object id for Key Vault admin.
- (Optional) `TF_VAR_location`, `TF_VAR_environment`, `TF_VAR_app_service_sku`.

Notes on GitHub OIDC (workload identity federation)
- This repo now contains Terraform code that creates an Azure AD Application + Service Principal and a federated identity credential allowing GitHub Actions (OIDC) to authenticate without a stored secret.
- Bootstrapping flow:
	1. First run: you still need an initial `AZURE_CREDENTIALS` service principal (or user) so Terraform can create the AD app/SP/federated credential.
	2. Terraform will output the created application/client id (`github_oidc_client_id`).
 3. After the initial apply succeeds, add the following repository secrets:
		 - `GITHUB_OIDC_CLIENT_ID` — set to the `github_oidc_client_id` output from Terraform.
		 - `AZURE_SUBSCRIPTION_ID` — your subscription id.
		 - `TF_VAR_tenant_id` — tenant id (if not already present).
	4. Remove `AZURE_CREDENTIALS` from repository secrets to force the workflow to use OIDC.

Using OIDC avoids storing long-lived client secrets in GitHub. See the Infrastructure section for more details.

Recommended manual steps before first run:
1. Rotate any local secrets you created earlier (this repo should not contain tfstate).
2. Push this repository to GitHub (do not include local `.terraform/` or `terraform.tfstate`).
3. Add the secrets above in the repository's Secrets UI.
4. Trigger a push to `main` to run the workflow.

If you'd like, I can also:
- Add more hardening (private endpoints for SQL, enable auditing, scale App Service to P1/P2 for HA).
- Convert Terraform state to a remote `azurerm` backend and show steps to bootstrap it.

What I implemented for you so far:
- Private Endpoint + private DNS for Azure SQL (SQL is configured to disable public network access).
- App Service regional VNet integration so the web app can reach the SQL private endpoint.
- Log Analytics + diagnostic settings for SQL and App Service.
- Autoscale setting for App Service plan and App Service SKU set to a production tier.
- GitHub Actions CI to bootstrap remote state, apply Terraform, deploy the app, and run seed SQL via an Azure Container Instance.

Next manual/CI steps you should run (important):
1. Provide Azure AD admin info via secrets: `TF_VAR_sql_ad_admin_object_id` and `TF_VAR_sql_ad_admin_login`. Terraform will configure a server AD admin so you can create AAD-contained users.
2. After the workflow runs, create a contained database user that maps the App Service's managed identity to a database user. Example SQL to run from Azure Cloud Shell or an authenticated client as the AD admin:

	```sql
	-- Connect as the Azure AD server admin (not the SQL admin)
	CREATE USER [<APP_MANAGED_IDENTITY_NAME>] FROM EXTERNAL PROVIDER;
	ALTER ROLE db_datareader ADD MEMBER [<APP_MANAGED_IDENTITY_NAME>];
	ALTER ROLE db_datawriter ADD MEMBER [<APP_MANAGED_IDENTITY_NAME>];
	```

	Replace `<APP_MANAGED_IDENTITY_NAME>` with the display name of the App Service principal (you can find it in the portal under the Web App's Identity -> Principal ID).

3. Update the application connection method to use AAD authentication via Managed Identity (recommended):
	- Your Web App already has `identity { type = "SystemAssigned" }` enabled in Terraform.
	- To have the app use Managed Identity, change connection logic to request an AAD token for `https://database.windows.net/` and connect using that token instead of a username/password. Example Node.js approach using `@azure/identity` and `tedious` or `mssql` with an access token.

If you want, I can add a runnable script and GitHub Actions step to create the contained DB user automatically using the Azure AD admin (the script would execute T-SQL against the DB as the AD admin). Confirm and I'll add that automation next.
# azure-random-quote-app