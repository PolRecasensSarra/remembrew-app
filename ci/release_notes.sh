#!/usr/bin/env bash
# Prints the release notes (Markdown) for a tag: the commits since the
# previous tag, grouped by kind. Usage: ci/release_notes.sh v1.2.0
set -euo pipefail

tag="${1:?usage: release_notes.sh <tag>}"
# In GitHub Actions, link to the repository the workflow runs in, so a move
# or rename never leaves stale links behind.
if [ -n "${GITHUB_REPOSITORY:-}" ]; then
  default_url="${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY"
else
  default_url="https://github.com/PolRecasensSarra/brewari-app"
fi
repo_url="${REPO_URL:-$default_url}"
prev="$(git describe --tags --abbrev=0 "${tag}^" 2>/dev/null || true)"
range="${prev:+$prev..}$tag"

new=() fixes=() improvements=() maintenance=()
while IFS= read -r subject; do
  [ -z "$subject" ] && continue
  case "$subject" in
    Fix*|fix*) fixes+=("$subject") ;;
    *[Tt]est*|*CI*|*README*|*[Rr]oadmap*|Ignore*|*gitignore*|Scaffold*|"Initial commit"|Bump*)
      maintenance+=("$subject") ;;
    Add*|New*|Introduce*|Support*) new+=("$subject") ;;
    *) improvements+=("$subject") ;;
  esac
done < <(git log --no-merges --reverse --format='%s' "$range")

section() {
  local title="$1"; shift
  [ "$#" -eq 0 ] && return
  printf '### %s\n\n' "$title"
  printf -- '- %s\n' "$@"
  printf '\n'
}

printf '## What changed\n\n'
section 'New' ${new[@]+"${new[@]}"}
section 'Improvements' ${improvements[@]+"${improvements[@]}"}
section 'Fixes' ${fixes[@]+"${fixes[@]}"}
section 'Maintenance' ${maintenance[@]+"${maintenance[@]}"}
if [ -n "$prev" ]; then
  printf '**Full changes:** %s/compare/%s...%s\n' "$repo_url" "$prev" "$tag"
else
  printf '_First release._\n'
fi
