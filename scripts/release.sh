#!/usr/bin/env bash
# Release a new version of Ripple.
#
#   ./scripts/release.sh 1.0.6 "What changed in this version"
#
# 1. checks the version is new and higher than the last release
# 2. writes it into pubspec.yaml (1.0.6+10006), so app and tag always agree
# 3. commits everything, tags v1.0.6, pushes
# GitHub Actions then builds the signed APK and publishes the release.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

VERSION="${1:-}"
NOTES="${2:-}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || [ -z "$NOTES" ]; then
  sed -n '4p' "$0"; exit 1
fi
IFS=. read -r MA MI PA <<< "$VERSION"
if (( MI > 99 || PA > 99 )); then echo "Minor and patch must be 0-99."; exit 1; fi
CODE=$((MA * 10000 + MI * 100 + PA))
TAG="v$VERSION"

git fetch --tags --quiet
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "$TAG already exists. Pick the next number."; exit 1
fi
LAST=$(git tag --list 'v*.*.*' --sort=-v:refname | head -1)
if [ -n "$LAST" ] && [ "$(printf '%s\n%s\n' "$LAST" "$TAG" | sort -V | tail -1)" != "$TAG" ]; then
  echo "$TAG is not higher than the last release $LAST."; exit 1
fi
if [ "$(git branch --show-current)" != "main" ]; then
  echo "Release from the main branch."; exit 1
fi

# The version in the app = the tag.
sed -i -E "s/^version: .*/version: $VERSION+$CODE/" pubspec.yaml

echo "Releasing $TAG (version code $CODE), last release: ${LAST:-none}"
git status --short
read -r -p "Commit all of the above and release? [y/N] " OK
[ "$OK" = "y" ] || { git checkout -- pubspec.yaml; echo "Cancelled."; exit 1; }

git add -A
git commit -m "$NOTES"
git tag -a "$TAG" -m "$NOTES"
git push
git push origin "$TAG"
echo "Pushed $TAG. Follow the build: https://github.com/RoH0HaN/ripple/actions"
