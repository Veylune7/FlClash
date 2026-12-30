#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRISM_DIR="${ROOT_DIR}/plugins/prism_ui"
PATCH_DIR="${ROOT_DIR}/patches/prism_ui"

if [[ ! -d "${PRISM_DIR}" ]]; then
  echo "prism_ui directory not found: ${PRISM_DIR}" >&2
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

tmp_dir="$(mktemp -d)"
cleanup() {
  rm -rf "${tmp_dir}"
}
trap cleanup EXIT

for patch in "${patches[@]}"; do
  name="$(basename "${patch}")"
  lf_patch="${tmp_dir}/${name}"
  tr -d '\r' < "${patch}" > "${lf_patch}"
  if git -C "${PRISM_DIR}" apply --reverse --check "${lf_patch}" 2>/dev/null; then
    echo "prism_ui patch already applied: ${name}"
    continue
  fi
  if ! git -C "${PRISM_DIR}" apply --check "${lf_patch}"; then
    echo "prism_ui patch failed to apply cleanly: ${name}" >&2
    echo "Hint: run 'git -C plugins/prism_ui apply --3way ../../patches/prism_ui/${name}' and regenerate the patch." >&2
    exit 1
  fi
  git -C "${PRISM_DIR}" apply "${lf_patch}"
  echo "applied prism_ui patch: ${name}"
done
