#!/usr/bin/env bash
#
# Single source of truth for the go-sse version: the VERSION file in the
# repository root (plain semver, e.g. 2.0.1, no "v" prefix).
#
# Everything else is derived from it:
#   - app/Makefile reads it (binary -ldflags, image tag, Docker label);
#   - app/docker-compose.yaml gets it from the GO_SSE_VERSION variable that
#     "make -C app compose-up" exports;
#   - helm-chart/Chart.yaml "appVersion" is written by "set" (Helm cannot read
#     an external file) and helm-chart/values.yaml "image.tag" stays empty, so
#     the chart deploys the image tagged with "appVersion".
#
# The chart has its own "version" in helm-chart/Chart.yaml, bumped by hand when
# the chart changes. It is NOT managed here.
#
# Usage:
#   scripts/version.sh get            # print the version
#   scripts/version.sh set X.Y.Z      # write VERSION and update every derived file
#   scripts/version.sh check          # fail if a derived file is out of sync
#
# NOTE: keep this script compatible with Bash 3.2 and BSD sed (macOS).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${REPO_ROOT}/VERSION"
CHART_FILE="${REPO_ROOT}/helm-chart/Chart.yaml"
VALUES_FILE="${REPO_ROOT}/helm-chart/values.yaml"
CHANGELOG_FILE="${REPO_ROOT}/app/CHANGELOG.md"
# Docs that show the version in examples (image tag, -ldflags, sample JSON output)
DOC_FILES="README.md docs/04-observability.md docs/05-configuration.md docs/06-kubernetes.md"
# Extended regex of the version references in the docs (the version is the last X.Y.Z of the match)
DOC_REGEX='go-sse:[0-9]+\.[0-9]+\.[0-9]+|main\.version=[0-9]+\.[0-9]+\.[0-9]+|"service":"go-sse","version":"[0-9]+\.[0-9]+\.[0-9]+"'
SEMVER_REGEX='^[0-9]+\.[0-9]+\.[0-9]+$'

die() {
  echo "[ERROR] $*" >&2
  exit 1
}

usage() {
  sed -n '17,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 2
}

validate() {
  [[ "$1" =~ ${SEMVER_REGEX} ]] || die "invalid version '$1' (expected X.Y.Z, without the 'v' prefix)"
}

get_version() {
  [ -f "${VERSION_FILE}" ] || die "file not found: ${VERSION_FILE}"
  local version
  version="$(tr -d '[:space:]' < "${VERSION_FILE}")"
  validate "${version}"
  echo "${version}"
}

# Prints the appVersion of Chart.yaml without the quotes
chart_app_version() {
  sed -n 's/^appVersion:[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}[[:space:]]*$/\1/p' "${CHART_FILE}"
}

# Prints the image.tag of values.yaml without the quotes
values_image_tag() {
  awk '/^image:/ { in_image = 1; next }
       /^[^[:space:]#]/ { in_image = 0 }
       in_image && /^[[:space:]]+tag:/ { sub(/^[[:space:]]+tag:[[:space:]]*/, ""); gsub(/"/, ""); print; exit }' "${VALUES_FILE}"
}

# Prints "file:line:version" for every version reference found in the docs
doc_versions() {
  local file
  for file in ${DOC_FILES}; do
    grep -noE "${DOC_REGEX}" "${REPO_ROOT}/${file}" \
      | sed -E "s#^([0-9]+):(.*[^0-9.])?([0-9]+\.[0-9]+\.[0-9]+)([^0-9.].*)?\$#${file}:\1:\3#" || true
  done
}

# Portable in-place sed (GNU and BSD)
sed_in_place() {
  local expression="$1" file="$2"
  sed -i.bak -E "${expression}" "${file}"
  rm -f "${file}.bak"
}

cmd_set() {
  local new="${1:-}" old file semver
  [ -n "${new}" ] || usage
  validate "${new}"
  old="$(get_version)"
  semver='[0-9]+\.[0-9]+\.[0-9]+'

  printf '%s\n' "${new}" > "${VERSION_FILE}"
  sed_in_place "s/^appVersion:.*/appVersion: \"${new}\"/" "${CHART_FILE}"

  for file in ${DOC_FILES}; do
    sed_in_place "s/go-sse:${semver}/go-sse:${new}/g; s/main\\.version=${semver}/main.version=${new}/g; s/\"service\":\"go-sse\",\"version\":\"${semver}\"/\"service\":\"go-sse\",\"version\":\"${new}\"/g" "${REPO_ROOT}/${file}"
  done

  echo "[OK] version ${old} -> ${new}: VERSION, helm-chart/Chart.yaml (appVersion) and the docs (${DOC_FILES})"
  echo "Next steps:"
  echo "  1. Add the '## [${new}] - YYYY-MM-DD' section to app/CHANGELOG.md"
  echo "  2. Bump 'version' in helm-chart/Chart.yaml and run 'make -C helm-chart gen-docs'"
  echo "  3. Run 'make lint test chart-lint chart-test', then 'make -C app image' after the merge"
}

cmd_check() {
  local version errors=0 app_version tag line
  version="$(get_version)"

  app_version="$(chart_app_version)"
  if [ "${app_version}" != "${version}" ]; then
    echo "[ERROR] helm-chart/Chart.yaml appVersion is '${app_version}', expected '${version}' (run: scripts/version.sh set ${version})" >&2
    errors=$((errors + 1))
  fi

  tag="$(values_image_tag)"
  if [ -n "${tag}" ]; then
    echo "[ERROR] helm-chart/values.yaml image.tag must be empty (it defaults to the chart appVersion), found '${tag}'" >&2
    errors=$((errors + 1))
  fi

  if ! grep -qE "^## \[${version//./\\.}\]" "${CHANGELOG_FILE}"; then
    echo "[ERROR] app/CHANGELOG.md has no '## [${version}]' section" >&2
    errors=$((errors + 1))
  fi

  while IFS= read -r line; do
    [ -n "${line}" ] || continue
    if [ "${line##*:}" != "${version}" ]; then
      echo "[ERROR] ${line%:*} shows version ${line##*:}, expected ${version}" >&2
      errors=$((errors + 1))
    fi
  done <<< "$(doc_versions)"

  [ "${errors}" -eq 0 ] || die "${errors} file(s) out of sync with VERSION (${version})"
  echo "[OK] every file matches VERSION (${version})"
}

case "${1:-}" in
  get) get_version ;;
  set) shift; cmd_set "$@" ;;
  check) cmd_check ;;
  *) usage ;;
esac
