#!/bin/sh
# GUI session required. Compile only the disposable native test executable.
set -eu
umask 077
cd "$(dirname "$0")/.."
base="$(mktemp -d /private/tmp/cm-enrollment-test.XXXXXXXX)"
printf 'Empty dialog screenshots and test artifacts: %s\n' "$base"
/usr/bin/swiftc -swift-version 5 -O -D SYNTHETIC -D ENROLLMENT_TEST \
  Credentials.swift Enrollment.swift tests/main.swift -o "$base/test"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier local.cellarmanager.backup.enrollment-test "$base/test"
/usr/bin/codesign --verify --strict "$base/test"
for lang in fr en; do
  mkdir "$base/$lang"
  cp "$base/test" "$base/$lang/test"
  if [ "$lang" = fr ]; then
    "$base/fr/test" -AppleLanguages '(fr)' --french
  else
    "$base/en/test" -AppleLanguages '(en)'
  fi
done
