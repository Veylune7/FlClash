#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONCORD_DIR="${ROOT_DIR}/concord"
PATCH_DIR="${ROOT_DIR}/patches/concord"

# An uninitialised submodule is an empty directory, and git would then apply the
# patch to the parent repository; only a checked-out submodule has a .git entry.
if [[ ! -e "${CONCORD_DIR}/.git" ]]; then
  echo "concord submodule is not checked out: ${CONCORD_DIR}" >&2
  echo "Run: git submodule update --init concord" >&2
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
  if git -C "${CONCORD_DIR}" apply --reverse --check "${lf_patch}" 2>/dev/null; then
    echo "concord patch already applied: ${name}"
    continue
  fi
  if ! git -C "${CONCORD_DIR}" apply --check "${lf_patch}"; then
    echo "concord patch failed to apply cleanly: ${name}" >&2
    echo "Hint: run 'git -C concord apply --3way ../patches/concord/${name}' and regenerate the patch." >&2
    exit 1
  fi
  git -C "${CONCORD_DIR}" apply "${lf_patch}"
  echo "applied concord patch: ${name}"
done
