#!/bin/sh
# Build locally; no developer account, notarization or distribution.
set -eu
umask 077
cd "$(dirname "$0")"
case "$1" in
  synthetic) mode="-D SYNTHETIC" ;;
  production) mode="" ;;
  *) exit 2 ;;
esac
test ! -e "$2"
# Keep the signed executable between releases: Keychain access belongs to
# this particular build, not to an arbitrary script in a new checkout.
/usr/bin/swiftc -swift-version 5 -O $mode Credentials.swift Enrollment.swift Tools.swift Archive.swift main.swift -o "$2"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier "local.cellarmanager.backup.$1" "$2"
/usr/bin/codesign --verify --strict "$2"
