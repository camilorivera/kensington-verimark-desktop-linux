#!/usr/bin/env bash
set -euo pipefail

project_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../packaging/versions.env
source "${project_root}/packaging/versions.env"

upstream_dir="${project_root}/upstream/synaTudorMiS"
worktree_dir="${project_root}/worktrees/synaTudorMiS-verimark"
patch_file="${project_root}/${VERIMARK_PATCH}"
hardening_patch_file="${project_root}/${VERIMARK_HARDENING_PATCH}"

for command in git sha256sum; do
  if ! command -v "${command}" >/dev/null 2>&1; then
    echo "Required command is missing: ${command}" >&2
    exit 1
  fi
done
verify_patch()
{
  local file=$1 expected_hash=$2
  if [[ ! -f ${file} ]]; then
    echo "VeriMark libfprint patch is missing: ${file}" >&2
    exit 1
  fi
  if [[ $(sha256sum "${file}" | awk '{print $1}') != "${expected_hash}" ]]; then
    echo "VeriMark patch checksum mismatch; refusing to apply ${file}." >&2
    exit 1
  fi
}
verify_patch "${patch_file}" "${VERIMARK_PATCH_SHA256}"
verify_patch "${hardening_patch_file}" "${VERIMARK_HARDENING_PATCH_SHA256}"

if [[ ! -e ${upstream_dir} ]]; then
  git clone --filter=blob:none "${SYNATUDORMIS_REPOSITORY}" "${upstream_dir}"
elif [[ ! -d ${upstream_dir}/.git ]]; then
  echo "Existing upstream path is not a Git checkout: ${upstream_dir}" >&2
  exit 1
fi

git -C "${upstream_dir}" fetch origin "${SYNATUDORMIS_BASE_COMMIT}"
if ! git -C "${upstream_dir}" diff --quiet ||
   ! git -C "${upstream_dir}" diff --cached --quiet; then
  echo "Pinned upstream checkout has local changes; refusing to alter it." >&2
  exit 1
fi
git -C "${upstream_dir}" checkout --detach "${SYNATUDORMIS_BASE_COMMIT}"

if [[ ! -e ${worktree_dir} ]]; then
  mkdir -p "$(dirname -- "${worktree_dir}")"
  git -C "${upstream_dir}" worktree add --detach "${worktree_dir}" \
    "${SYNATUDORMIS_BASE_COMMIT}"
fi
if ! git -C "${worktree_dir}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Existing worktree path is not a Git checkout: ${worktree_dir}" >&2
  exit 1
fi
if ! git -C "${worktree_dir}" diff --quiet ||
   ! git -C "${worktree_dir}" diff --cached --quiet; then
  echo "VeriMark worktree has local changes; refusing to overwrite them." >&2
  exit 1
fi

current_tree=$(git -C "${worktree_dir}" rev-parse HEAD^{tree})
if [[ ${current_tree} == "${VERIMARK_PATCHED_TREE}" ]]; then
  echo "VeriMark libfprint source is already prepared."
  exit 0
fi
current_commit=$(git -C "${worktree_dir}" rev-parse HEAD)
if [[ ${current_commit} == "${SYNATUDORMIS_BASE_COMMIT}" ]]; then
  git -C "${worktree_dir}" am --committer-date-is-author-date "${patch_file}"
  current_tree=$(git -C "${worktree_dir}" rev-parse HEAD^{tree})
fi
if [[ ${current_tree} != "${VERIMARK_PATCH_TREE}" ]]; then
  echo "VeriMark worktree is neither the pinned base nor a known patched tree." >&2
  exit 1
fi

git -C "${worktree_dir}" am --committer-date-is-author-date \
  "${hardening_patch_file}"
current_tree=$(git -C "${worktree_dir}" rev-parse HEAD^{tree})
if [[ ${current_tree} != "${VERIMARK_PATCHED_TREE}" ]]; then
  echo "Applied patch produced an unexpected source tree." >&2
  exit 1
fi

echo "VeriMark libfprint source prepared at ${worktree_dir}."
