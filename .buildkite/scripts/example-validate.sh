#!/bin/sh
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"

EXAMPLE_DIR="$1"

echo "Validating example: ${EXAMPLE_DIR}"

cd "$REPO_ROOT/examples/${EXAMPLE_DIR}"

echo "Initializing Terraform..."
cp "$REPO_ROOT/.buildkite/terraform.lock.hcl" .terraform.lock.hcl
terraform init -lockfile=readonly -input=false -backend=false

echo "Validating configuration..."
terraform validate

echo "✅ Example ${EXAMPLE_DIR} validated successfully"
