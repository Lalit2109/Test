#!/usr/bin/env bash
# Cut a new template release: tag immutable vX.Y.Z, then move major tag vX.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION_FILE="VERSION"
[[ -f "$VERSION_FILE" ]] || { echo "VERSION file missing"; exit 1; }
NEW_VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"

[[ "$NEW_VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "VERSION must be vMAJOR.MINOR.PATCH; got $NEW_VERSION"; exit 1; }
MAJOR="${NEW_VERSION%%.*}"

if git rev-parse "$NEW_VERSION" >/dev/null 2>&1; then
  echo "Tag $NEW_VERSION already exists. Bump VERSION and retry."
  exit 1
fi

echo "Releasing $NEW_VERSION (major moving tag: $MAJOR)"
git tag -a "$NEW_VERSION" -m "Release $NEW_VERSION"
git tag -fa "$MAJOR" -m "Move $MAJOR -> $NEW_VERSION"
git push origin "$NEW_VERSION"
git push -f origin "$MAJOR"

echo "Done. Consumers pinning refs/tags/$MAJOR now resolve to $NEW_VERSION."
