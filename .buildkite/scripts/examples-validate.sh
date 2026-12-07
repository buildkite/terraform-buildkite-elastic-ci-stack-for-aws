#!/bin/sh
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"

echo "--- Running terraform validate on all examples"

EXAMPLES="basic complete custom-ami-debian-ubuntu existing-vpc scheduled-scaling spot-instances"
EXIT_CODE=0

for example in $EXAMPLES; do
  echo "+++ Validating example: ${example}"
  cd "$REPO_ROOT/examples/${example}"

  echo "Running terraform init..."
  cp "$REPO_ROOT/.buildkite/terraform.lock.hcl" .terraform.lock.hcl
  if ! terraform init -lockfile=readonly -input=false -backend=false; then
    echo "^^^ +++"
    echo "❌ Terraform init failed for ${example}"
    EXIT_CODE=1
    cd "$REPO_ROOT"
    continue
  fi

  echo "Running terraform validate..."
  if ! terraform validate; then
    echo "^^^ +++"
    echo "❌ Terraform validation failed for ${example}"
    EXIT_CODE=1
  else
    echo "✅ Example ${example} validated successfully"
  fi

  cd "$REPO_ROOT"
done

if [ $EXIT_CODE -ne 0 ]; then
  echo "--- :x: One or more examples failed validation"
  exit 1
fi

echo "--- :white_check_mark: All examples passed validation"
