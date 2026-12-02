#!/usr/bin/env bash
# Builds the Canvas submission zip (source, docs, README, results) from the last commit.
#   scripts/make_zip.sh [out.zip]
set -eu
cd "$(dirname "$0")/.."
out="${1:-asymptotic-lies.zip}"
git archive --format=zip --prefix=asymptotic-lies/ -o "$out" HEAD
echo "wrote $out ($(du -h "$out" | cut -f1)) from commit $(git rev-parse --short HEAD)"
if [ -n "$(git status --porcelain)" ]; then
    echo "note: uncommitted changes are not in the zip; commit first if you want them"
fi
