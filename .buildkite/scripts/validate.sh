#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"

cd "$REPO_ROOT"

echo "Initializing Terraform..."
cp "$REPO_ROOT/.buildkite/terraform.lock.hcl" .terraform.lock.hcl
terraform init -lockfile=readonly -input=false -backend=false

echo "Validating Terraform configuration..."
terraform validate

echo "Running Terraform tests..."
terraform test

echo "✅ Terraform configuration is valid and tests passed"
exit 0
