#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"

echo "Validating example configurations..."

for example in "$REPO_ROOT"/examples/*/; do
  if [ -d "$example" ]; then
    echo ""
    echo "🔍 Validating $example"
    (
      cd "$example"
      cp "$REPO_ROOT/.buildkite/terraform.lock.hcl" .terraform.lock.hcl
      terraform init -lockfile=readonly -input=false -backend=false
      terraform validate
    )
    echo "✅ $example is valid"
  fi
done

echo ""
echo "✅ All examples validated successfully"
exit 0
