const express = require("express");
const sql = require("mssql");
require("dotenv").config();
let DefaultAzureCredential;
try {
    // lazy require so local installs without @azure/identity still work until we add the dependency
    DefaultAzureCredential = require("@azure/identity").DefaultAzureCredential;
} catch (e) {
    DefaultAzureCredential = null;
}

const app = express();
const port = process.env.PORT || 8080;

// Read connection string directly from env (Key Vault)
const connectionString = process.env.SQL_CONNECTION_STRING || "";
const useManagedIdentity = (process.env.SQL_USE_MANAGED_IDENTITY || "false").toLowerCase() === "true";

if (!useManagedIdentity && !connectionString) {
    throw new Error("SQL_CONNECTION_STRING environment variable is not set and Managed Identity is not enabled");
}

let poolPromise = null;
async function getPool() {
    if (!useManagedIdentity) {
        if (!poolPromise) {
            poolPromise = sql.connect(connectionString);
        }
        return poolPromise;
    }

    // Managed Identity flow: acquire AAD token and connect using access token
    if (!DefaultAzureCredential) {
        throw new Error("@azure/identity is required for Managed Identity. Install the dependency or disable SQL_USE_MANAGED_IDENTITY.");
    }

    const server = process.env.SQL_SERVER;
    const database = process.env.SQL_DATABASE;
    if (!server || !database) {
        throw new Error("For Managed Identity, set SQL_SERVER and SQL_DATABASE environment variables (e.g. myserver.database.windows.net and mydb)");
    }

    // Always request a fresh token to avoid expiry during use. For higher performance, implement token refresh caching.
    const credential = new DefaultAzureCredential();
    const tokenResponse = await credential.getToken("https://database.windows.net/.default");
    const accessToken = tokenResponse && tokenResponse.token;
    if (!accessToken) {
        throw new Error("Failed to acquire access token for Azure SQL via Managed Identity");
    }

    const config = {
        server: server,
        options: {
            encrypt: true,
            database: database
        },
        authentication: {
            type: 'azure-active-directory-access-token',
            options: {
                token: accessToken
            }
        }
    };

    // return a new connection (not cached) to ensure token validity for each request
    return sql.connect(config);
}

app.get("/", async (req, res) => {
    try {
        const pool = await getPool();
        const result = await pool
            .request()
            .query("SELECT TOP 1 Text, Author FROM Quotes ORDER BY NEWID();");

        const quote = result.recordset[0];

        if (!quote) {
            res.status(200).send("<h1>No quotes found in database.</h1>");
            return;
        }

        const safeText = quote.Text;
        const safeAuthor = quote.Author || "Unknown";

        res.setHeader("Content-Security-Policy", "default-src 'self'; style-src 'self' 'unsafe-inline';");
        res.setHeader("X-Content-Type-Options", "nosniff");
        res.setHeader("X-Frame-Options", "DENY");

        res.send(`
      <!doctype html>
      <html lang="en">
      <head>
        <meta charset="utf-8">
        <title>Random Quote</title>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
          body {
            font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
            background: #0f172a;
            color: #e5e7eb;
            display: flex;
            align-items: center;
            justify-content: center;
            min-height: 100vh;
            margin: 0;
          }
          .card {
            background: #020617;
            border-radius: 16px;
            padding: 32px;
            max-width: 600px;
            box-shadow: 0 24px 60px rgba(0,0,0,0.5);
          }
          .quote {
            font-size: 1.5rem;
            line-height: 1.5;
            margin-bottom: 1rem;
          }
          .author {
            text-align: right;
            font-size: 1rem;
            color: #9ca3af;
          }
        </style>
      </head>
      <body>
        <div class="card">
          <div class="quote">“${safeText}”</div>
          <div class="author">— ${safeAuthor}</div>
        </div>
      </body>
      </html>
    `);
    } catch (err) {
        console.error("Error querying random quote:", err.message);
        res.status(500).send("<h1>Something went wrong fetching the quote.</h1>");
    }
});

app.listen(port, () => {
    console.log(`Random quote app listening on port ${port}`);
});
