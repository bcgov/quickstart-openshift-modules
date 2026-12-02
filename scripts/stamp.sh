#!/usr/bin/env bash
# Stamps a module onto a fresh copy of quickstart-openshift, the same way the
# devhub-templates quickstart-openshift scaffolder does:
#   1. fetch:plain  github.com/bcgov/quickstart-openshift/tree/main
#   2. fs:delete    backend
#   3. fetch:plain  quickstart-openshift-modules/<module> -> backend
# The module comes from this working copy, so unmerged changes can be tested
# before devhub-templates is asked to point at them.
#
# Not emulated: README templating from the devhub skeleton, the gold-cluster
# domain swap and GitHub repo/secret creation.
#
# Usage: scripts/stamp.sh <module> <target-dir>
#   e.g. scripts/stamp.sh backend-java-oracle .tmp/stamped
set -euo pipefail

usage() { echo "Usage: $0 <module> <target-dir>" >&2; exit 2; }
[ $# -eq 2 ] || usage

module="${1%/}"
target="$2"
modules_root="$(cd "$(dirname "$0")/.." && pwd)"
source_dir="${modules_root}/${module}"

[ -f "${source_dir}/openshift.deploy.yml" ] && [ -f "${source_dir}/Dockerfile" ] || {
  echo "Error: '${module}' is not a module (needs Dockerfile and openshift.deploy.yml in ${source_dir})" >&2
  exit 1
}
[ ! -e "${target}" ] || { echo "Error: target '${target}' already exists" >&2; exit 1; }

# 1. Fetch quickstart-openshift main as plain files (no git history, like fetch:plain)
git clone --quiet --depth 1 --branch main https://github.com/bcgov/quickstart-openshift.git "${target}"
rm -rf "${target}/.git"

# 2-3. Replace the default backend with the module. Copy only files git would
# publish (tracked or new, not ignored), so build output such as target/ stays out.
# Tracked files deleted locally are still listed by git; skip them.
rm -rf "${target}/backend"
mkdir "${target}/backend"
(
  cd "${source_dir}"
  git ls-files -z --cached --others --exclude-standard . |
    while IFS= read -r -d '' f; do
      if [ -e "$f" ] || [ -L "$f" ]; then printf '%s\0' "$f"; fi
    done |
    tar --null -T - -cf -
) | tar -C "${target}/backend" -xf -

echo "Stamped ${module} onto quickstart-openshift main at ${target}"
