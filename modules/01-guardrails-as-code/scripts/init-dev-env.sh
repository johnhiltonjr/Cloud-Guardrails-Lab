#!/usr/bin/env bash

# Harbor & Pine Insurance
# Module 01 - Guardrails as Code
# Development Environment Initialization
#
# Usage:
# source modules/01-guardrails-as-code/scripts/init-dev-env.sh

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    echo "[FAIL] This script must be sourced."
    echo "Usage: source ${BASH_SOURCE[0]}"
    exit 1
fi

_hpi_init_dev_env() {
    local script_dir
    local repo_root

    script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" \
        || return 1

    repo_root="$(cd "$script_dir/../../.." && pwd)" \
        || return 1

    if [[ ! -f "$repo_root/.venv/bin/activate" ]]; then
        echo "[FAIL] Python virtual environment not found"
        return 1
    fi

    cd "$repo_root" || return 1

    source .venv/bin/activate || return 1

    export MODULE_ROOT="modules/01-guardrails-as-code"
    export TF_DIR="$MODULE_ROOT/terraform"
    export POLICY_DIR="$MODULE_ROOT/policy"
    export CKV_CONFIG="$MODULE_ROOT/.checkov.yml"
    export EVIDENCE_DIR="$MODULE_ROOT/evidence/week-02/checkov"
    export CKV_PARSE_ERROR_FAIL=true
    export WORKFLOW=".github/workflows/guardrails.yml"

    for cmd in git python checkov terraform jq; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            echo "[FAIL] Required command missing: $cmd"
            return 1
        fi
        echo "[PASS] Required command: $cmd"
    done

    if [[ ! -f "$WORKFLOW" || ! -f "$CKV_CONFIG" ]]; then
        echo "[FAIL] Required configuration file missing"
        return 1
    fi

    echo
    echo "=========================================="
    echo "HARBOR & PINE DEVELOPMENT ENVIRONMENT"
    echo "=========================================="
    echo "Repository: $repo_root"
    echo "Module:     $MODULE_ROOT"
    echo "Workflow:   $WORKFLOW"
    echo "Branch:     $(git branch --show-current)"
    echo "Checkov:    $(checkov --version)"
    echo "=========================================="

    git status --short
}

_hpi_init_dev_env