output "web_app_url" {
  description = "Public URL of the web app"
  value       = azurerm_linux_web_app.app.default_hostname
}

output "sql_server_name" {
  description = "SQL server name"
  value       = azurerm_mssql_server.sql.name
}

output "sql_database_name" {
  description = "SQL database name"
  value       = azurerm_mssql_database.app.name
}
