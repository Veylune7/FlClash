#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONCORD_DIR="${ROOT_DIR}/concord"
PATCH_DIR="${ROOT_DIR}/patches/concord"

if [[ ! -d "${CONCORD_DIR}" ]]; then
  echo "concord directory not found: ${CONCORD_DIR}" >&2
  exit 1
fi

if [[ ! -d "${PATCH_DIR}" ]]; then
  exit 0
fi

shopt -s nullglob
patches=("${PATCH_DIR}"/*.patch)
if [[ "${#patches[@]}" -eq 0 ]]; then
  exit 0
fi

for patch in "${patches[@]}"; do
  name="$(basename "${patch}")"
  if git -C "${CONCORD_DIR}" apply --reverse --check "${patch}" 2>/dev/null; then
    echo "concord patch already applied: ${name}"
    continue
  fi
  if ! git -C "${CONCORD_DIR}" apply --check "${patch}"; then
    echo "concord patch failed to apply cleanly: ${name}" >&2
    echo "Hint: run 'git -C concord apply --3way ../patches/concord/${name}' and regenerate the patch." >&2
    exit 1
  fi
  git -C "${CONCORD_DIR}" apply "${patch}"
  echo "applied concord patch: ${name}"
done
