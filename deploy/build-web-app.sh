#!/usr/bin/env bash
# Builds the Flutter app for browsers (prolinkcareers.com/app) into web/app-dist, which the website image copies.
# Run from the repository root before `docker build ./web`. Needs Flutter on PATH.
set -euo pipefail
cd "$(dirname "$0")/../mobile"
flutter build web --release --base-href /app/ --no-web-resources-cdn --csp --no-source-maps --no-wasm-dry-run
rm -rf ../web/app-dist
cp -R build/web ../web/app-dist
echo "Web app built into web/app-dist"
