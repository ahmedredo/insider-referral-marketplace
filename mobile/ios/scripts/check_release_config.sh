#!/bin/sh
# Release (App Store / TestFlight) builds must talk to a real HTTPS server: the app's default API_BASE is the local
# dev backend (http://localhost:8090), which would make a store build useless. Stops the archive otherwise.
#   flutter build ipa --dart-define=API_BASE=https://api.example.com
[ "$CONFIGURATION" = "Release" ] || exit 0
api=""
for d in $(echo "${DART_DEFINES:-}" | tr ',' ' '); do
  v=$(echo "$d" | base64 --decode 2>/dev/null) || continue
  case "$v" in API_BASE=*) api="${v#API_BASE=}" ;; esac
done
case "$api" in
  https://*) exit 0 ;;
  *)
    echo "error: Release builds need --dart-define=API_BASE=https://<your server> (got '${api:-nothing}')."
    exit 1
    ;;
esac
