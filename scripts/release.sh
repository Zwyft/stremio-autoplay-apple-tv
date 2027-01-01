#!/usr/bin/env bash
# Prepare and publish a new tvOS release.
# Usage: scripts/release.sh <version>
#
# 1. Bump MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml.
# 2. Commit the bump.
# 3. Tag v<version> and push main plus the tag.
#
# Add release-notes/<version>.md before the tag run for hand-written notes.
# Without that file, the workflow writes notes from commits since the last tag.
set -euo pipefail

VERSION="${1:-}"
if ! [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
  echo "Usage: scripts/release.sh <version>   (example: scripts/release.sh 0.2.0)" >&2
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "Commit or stash your changes first." >&2
  exit 1
fi

PYTHON="${PYTHON:-python3}"
if ! command -v "$PYTHON" >/dev/null 2>&1; then
  PYTHON=python
fi

"$PYTHON" - "$VERSION" <<'PY'
import re
import sys

version = sys.argv[1]
path = "project.yml"
text = open(path, encoding="utf-8").read()
text, mv = re.subn(
    r'(MARKETING_VERSION:\s*")[^"]*(")',
    lambda m: m.group(1) + version + m.group(2),
    text,
)
text, cv = re.subn(
    r'(CURRENT_PROJECT_VERSION:\s*")(\d+)(")',
    lambda m: m.group(1) + str(int(m.group(2)) + 1) + m.group(3),
    text,
)
if mv != 1 or cv != 1:
    raise SystemExit("Could not update version fields in project.yml")
open(path, "w", encoding="utf-8", newline="\n").write(text)
PY

if [ ! -f "release-notes/${VERSION}.md" ]; then
  echo "Warning: release-notes/${VERSION}.md is missing. The workflow will write notes from commits since the last tag." >&2
fi

git add project.yml
git commit -m "Release ${VERSION}"
git tag -a "v${VERSION}" -m "Stremio Autoplay ${VERSION}"
git push origin HEAD:main
git push origin "v${VERSION}"
