#!/usr/bin/env bash
# Update the pinned WAHA image in docker-compose.prod.yml to the newest gows release.
# Never downgrades. Prints "current", "latest" and "changed" (also to $GITHUB_OUTPUT).
set -euo pipefail

COMPOSE_FILE="${COMPOSE_FILE:-deploy/portainer/docker-compose.prod.yml}"
IMAGE="devlikeapro/waha"
TAGS_URL="https://hub.docker.com/v2/namespaces/devlikeapro/repositories/waha/tags?page_size=100&name=gows-20"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

output() {
  echo "$1=$2"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "$1=$2" >>"$GITHUB_OUTPUT"
  fi
}

list_tags() {
  local url="$TAGS_URL" page
  while [[ -n "$url" && "$url" != "null" ]]; do
    page=$(curl -fsSL --retry 3 --max-time 30 "$url")
    jq -r '.results[].name' <<<"$page"
    url=$(jq -r '.next // empty' <<<"$page")
  done
}

resolve_digest() {
  docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' | jq -r '.digest'
}

current=$(sed -nE "s|^ *image: ${IMAGE}:gows-([0-9]+\.[0-9]+\.[0-9]+)@sha256:[0-9a-f]{64} *$|\1|p" "$COMPOSE_FILE")
[[ "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "pinned gows image not found in $COMPOSE_FILE"

tags=$(list_tags)
latest=$(sed -nE 's/^gows-([0-9]{4}\.[0-9]+\.[0-9]+)$/\1/p' <<<"$tags" | sort -V | tail -n 1)
[[ -n "$latest" ]] || fail "no gows release tag found on Docker Hub"

output current "$current"
output latest "$latest"

if [[ "$(printf '%s\n%s\n' "$current" "$latest" | sort -V | tail -n 1)" == "$current" ]]; then
  output changed false
  exit 0
fi

digest=$(resolve_digest "${IMAGE}:gows-${latest}")
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "invalid digest for gows-${latest}: $digest"

sed -i -E "s|^( *image: )${IMAGE}:gows-[^ ]+ *$|\1${IMAGE}:gows-${latest}@${digest}|" "$COMPOSE_FILE"
grep -qF "${IMAGE}:gows-${latest}@${digest}" "$COMPOSE_FILE" || fail "could not update $COMPOSE_FILE"
output changed true
