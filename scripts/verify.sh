#!/usr/bin/env bash

set -euo pipefail

REPOSITORY_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export UV_CACHE_DIR="${UV_CACHE_DIR:-$REPOSITORY_ROOT/backend/.uv-cache}"

fail_missing_dependencies() {
  local message="$1"

  printf 'ERROR: %s\n' "$message" >&2
  exit 1
}

check_dependencies() {
  if ! command -v npm >/dev/null 2>&1; then
    fail_missing_dependencies "npm is unavailable; install the required Node.js toolchain."
  fi

  if ! command -v uv >/dev/null 2>&1; then
    fail_missing_dependencies "uv is unavailable; install uv before verification."
  fi

  if [[ ! -d "$REPOSITORY_ROOT/frontend/node_modules" ]]; then
    fail_missing_dependencies \
      "Frontend dependencies are missing. Run: cd frontend && npm ci"
  fi

  if ! (
    cd "$REPOSITORY_ROOT/frontend"
    npm ls --depth=0 --silent
  ) >/dev/null 2>&1; then
    fail_missing_dependencies \
      "Frontend dependencies are incomplete. Run: cd frontend && npm ci"
  fi

  if [[ ! -x "$REPOSITORY_ROOT/backend/.venv/bin/python" ]]; then
    fail_missing_dependencies \
      "Backend environment is missing. Run: cd backend && uv sync --frozen"
  fi

  if ! "$REPOSITORY_ROOT/backend/.venv/bin/python" -c \
    "import fastapi, httpx2, pytest, uvicorn" >/dev/null 2>&1; then
    fail_missing_dependencies \
      "Backend dependencies are incomplete. Run: cd backend && uv sync --frozen"
  fi

  if [[ ! -x "$REPOSITORY_ROOT/backend/.venv/bin/ruff" ]]; then
    fail_missing_dependencies \
      "Backend lint dependency is missing. Run: cd backend && uv sync --frozen"
  fi
}

run_step() {
  local label="$1"
  shift

  printf '\n==> %s\n' "$label"
  "$@"
}

run_frontend() {
  local script_name="$1"

  (
    cd "$REPOSITORY_ROOT/frontend"
    npm run "$script_name"
  )
}

run_backend() {
  (
    cd "$REPOSITORY_ROOT/backend"
    uv run --no-sync "$@"
  )
}

check_dependencies

run_step "Frontend lint" run_frontend lint
run_step "Frontend typecheck" run_frontend typecheck
run_step "Frontend tests" run_frontend test
run_step "Frontend production build" run_frontend build
run_step "Backend lint" run_backend ruff check app tests ../scripts/smoke_production.py
run_step "Backend unit tests" run_backend pytest tests/unit
run_step "Backend API tests" run_backend pytest tests/api
run_step "Backend static integration tests" run_backend pytest tests/integration
run_step "Same-origin production smoke test" run_backend python ../scripts/smoke_production.py

printf '\nAll configured verification steps passed.\n'
