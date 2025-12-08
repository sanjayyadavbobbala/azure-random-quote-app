#!/usr/bin/env bash
set -euo pipefail

# bootstrap_oidc.sh
# Helper to read Terraform outputs and set GitHub repository secrets for OIDC
# Usage: ./scripts/bootstrap_oidc.sh [owner/repo]
# Prereqs: terraform, gh, az, jq installed and authenticated where needed.

REPO_ARG="${1:-}"

check_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "Required command '$1' not found. Install it and try again." >&2; exit 2; }
}

check_cmd terraform
check_cmd gh
check_cmd az
check_cmd jq

echo "Reading Terraform outputs..."
TF_JSON=$(terraform output -json 2>/dev/null || true)
if [ -z "$TF_JSON" ]; then
  echo "No Terraform outputs found in the current directory. Run 'terraform apply' first (or run this from the terraform directory)." >&2
  exit 3
fi

CLIENT_ID=$(printf '%s' "$TF_JSON" | jq -r '.github_oidc_client_id.value // empty')
if [ -z "$CLIENT_ID" ]; then
  echo "Terraform output 'github_oidc_client_id' not found. Ensure terraform apply created the OIDC app." >&2
  exit 4
fi

echo "Determining GitHub repository..."
if [ -n "$REPO_ARG" ]; then
  REPO="$REPO_ARG"
else
  # Try gh to detect repo
  if gh repo view --json name,owner >/dev/null 2>&1; then
    REPO=$(gh repo view --json name,owner -q '.owner.login + "/" + .name')
  else
    echo "Could not detect GitHub repo automatically. Provide owner/repo as first arg." >&2
    exit 5
  fi
fi

echo "Setting GitHub secrets on repository: $REPO"

echo "Setting AZURE_OIDC_CLIENT_ID (GitHub secret names cannot start with GITHUB_)"
gh secret set AZURE_OIDC_CLIENT_ID --repo "$REPO" --body "$CLIENT_ID"

echo "Querying Azure subscription and tenant (az login required)"
SUB_ID=$(az account show --query id -o tsv 2>/dev/null || true)
TENANT_ID=$(az account show --query tenantId -o tsv 2>/dev/null || true)

if [ -n "$SUB_ID" ]; then
  echo "Setting AZURE_SUBSCRIPTION_ID"
  gh secret set AZURE_SUBSCRIPTION_ID --repo "$REPO" --body "$SUB_ID"
else
  echo "Warning: could not determine Azure subscription id (not logged in). Please set AZURE_SUBSCRIPTION_ID manually." >&2
fi

if [ -n "$TENANT_ID" ]; then
  echo "Setting TF_VAR_tenant_id"
  gh secret set TF_VAR_tenant_id --repo "$REPO" --body "$TENANT_ID"
else
  echo "Warning: could not determine Azure tenant id (not logged in). Please set TF_VAR_tenant_id manually." >&2
fi

echo "Bootstrap complete."
echo "Next steps:"
echo " - Remove the initial AZURE_CREDENTIALS secret from the repo to switch to OIDC-based auth." 
echo " - Ensure other TF_VAR_* secrets remain (prefix, sql admin user/pass) as needed for bootstrap/app deployment." 

exit 0
