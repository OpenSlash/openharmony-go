#!/bin/sh
# Runs what "sync-upstream.sh tests DIR" built: run-tests.sh DIR, on
# OpenHarmony/arm64 with GOROOT set to this checkout. Every test runs, also
# after a failure.
dir=$1
failed=
# Artifacts lose the executable bit.
chmod +x "$dir/load" "$dir"/cgo/* "$dir"/nocgo/*
"$dir/load" "$dir/libcshared.so" || failed="$failed c-shared"
while read -r p name; do
  for mode in cgo nocgo; do
    echo "== $p ($mode)"
    (cd "$GOROOT/src/$p" && "$dir/$mode/$name" -test.short -test.timeout=5m) < /dev/null ||
      failed="$failed $p($mode)"
  done
done < "$dir/packages"
[ -z "$failed" ] || { echo "failed:$failed"; exit 1; }
