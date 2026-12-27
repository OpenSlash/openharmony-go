#!/bin/sh
# Follows every upstream Go release with the openharmony patches.
#
# Each maintained line, an openharmony.go1.N branch, takes every new upstream
# go1.N.x in order: merge, verify, run the tests on OpenHarmony, push, then tag
# and release go1.N.x-openharmony.
# Each release candidate of the next Go version gets a trial port; its final
# release is ported into a new openharmony.go1.N branch. Once a port/go1.N
# branch holds patches ported by hand, each later release is merged into it
# instead, and the final release becomes openharmony.go1.N. Whatever does not
# merge, build or pass opens an issue and waits: while a "Sync ..." issue is open
# that line stops, so close it once the release is merged by hand.
#
#   sync-upstream.sh run      what the scheduled workflow does
#   sync-upstream.sh verify   build the toolchain in this checkout and check it
#   sync-upstream.sh tests DIR   then build what run-tests.sh runs on OpenHarmony
#
# Needs git, gh (GH_REPO, GH_TOKEN) and a Go to bootstrap from; verify also
# links a c-shared library when OHOS_SDK names the OpenHarmony native SDK.
# Run a copy from outside the checkout: it switches branches.
set -eu
upstream=${UPSTREAM:-https://github.com/golang/go.git}
remote=${FORK_REMOTE:-origin}
log=${RUNNER_TEMP:-/tmp}/sync-upstream.log
self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")

minor_of() { printf %s "$1" | sed -E 's/^(go1\.[0-9]+).*/\1/'; }
re() { printf %s "$1" | sed 's/\./\\./g'; }
fetch_tag() { git fetch --quiet --no-tags --filter=blob:none "$upstream" "+refs/tags/$1:refs/tags/$1"; }
has_issue() { # has_issue TITLE open|all
  [ -n "$(gh issue list --state "$2" --search "in:title \"$1\"" --json title --jq ".[] | select(.title == \"$1\") | .title")" ]
}

# report TITLE NOTE: one issue per title, with the tail of the log.
report() {
  {
    printf '%s\n\n' "$2"
    [ -z "${GITHUB_RUN_ID:-}" ] || printf 'Run: %s/%s/actions/runs/%s\n\n' "$GITHUB_SERVER_URL" "$GITHUB_REPOSITORY" "$GITHUB_RUN_ID"
    echo '```'
    tail -n 60 "$log"
    echo '```'
  } | gh issue create --title "$1" --body-file -
}

# A fresh cache: patched toolchains keep the upstream version, so the default
# cache would serve what an earlier build of the same version compiled.
verify() {
  GOCACHE=$(mktemp -d)
  export GOCACHE
  (cd src && ./make.bash)
  (
    export PATH="$PWD/bin:$PATH" GOROOT="$PWD" GOTOOLCHAIN=local GOFLAGS=
    GOOS=openharmony GOARCH=arm64 CGO_ENABLED=0 go build std
    GOOS=openharmony GOARCH=arm64 CGO_ENABLED=0 go vet std
    go test -short internal/platform go/build cmd/dist
    [ -n "${OHOS_SDK:-}" ] || { echo "OHOS_SDK not set: c-shared not checked"; exit 0; }
    cshared
  )
}

# What apps load: a cgo library using net, with a soname and TLS descriptors
# (stock Go emits the initial-exec model, which dlopen cannot place). A library
# links with undefined symbols by default and only fails to load: -z defs.
# cshared [DIR]: keeps the library in DIR.
cshared() {
  dir=$(mktemp -d)
  cat > "$dir/main.go" <<'GO'
package main

import "C"
import "net"

//export Lookup
func Lookup() C.int {
	addrs, _ := net.LookupHost("localhost")
	return C.int(len(addrs))
}

func main() {}
GO
  printf 'module cshared\n' > "$dir/go.mod"
  cc="$OHOS_SDK/llvm/bin/clang --target=aarch64-linux-ohos --sysroot=$OHOS_SDK/sysroot"
  (cd "$dir" && GOOS=openharmony GOARCH=arm64 CGO_ENABLED=1 CC="$cc" \
    go build -buildmode=c-shared -ldflags='-extldflags=-Wl,-soname,libcshared.so,-z,defs' -o libcshared.so .)
  readelf="$OHOS_SDK/llvm/bin/llvm-readelf"
  "$readelf" -d "$dir/libcshared.so" | grep -q 'SONAME.*libcshared.so' || { echo "c-shared: no soname"; exit 1; }
  if "$readelf" -r "$dir/libcshared.so" | grep -q R_AARCH64_TLS_TPREL; then echo "c-shared: initial-exec TLS"; exit 1; fi
  echo "c-shared: ok"
  [ -z "${1:-}" ] || cp "$dir/libcshared.so" "$1/"
  rm -rf "$dir"
}

# The SDK's clang runs on x86-64 only, so an arm64 machine gets the binaries:
# standard library tests, with cgo as apps have it and without, and a program
# that loads the c-shared library.
packages="runtime sync sync/atomic syscall time os os/exec os/signal net net/http crypto/tls"
tests() { # tests DIR
  mkdir -p "$1/cgo" "$1/nocgo"
  out=$(cd "$1" && pwd)
  export PATH="$PWD/bin:$PATH" GOROOT="$PWD" GOTOOLCHAIN=local GOFLAGS=
  cc="$OHOS_SDK/llvm/bin/clang --target=aarch64-linux-ohos --sysroot=$OHOS_SDK/sysroot"
  for p in $packages; do
    name=$(printf %s "$p" | tr / _).test
    GOOS=openharmony GOARCH=arm64 CGO_ENABLED=1 CC="$cc" go test -c -o "$out/cgo/$name" "$p"
    GOOS=openharmony GOARCH=arm64 CGO_ENABLED=0 go test -c -o "$out/nocgo/$name" "$p"
    echo "$p $name" >> "$out/packages"
  done
  cshared "$out"
  cat > "$out/load.c" <<'C'
#include <dlfcn.h>
#include <stdio.h>

int main(int argc, char **argv) {
	void *lib = argc > 1 ? dlopen(argv[1], RTLD_NOW) : NULL;
	int (*lookup)(void) = lib ? (int (*)(void))dlsym(lib, "Lookup") : NULL;
	if (!lookup) {
		fprintf(stderr, "c-shared: %s\n", dlerror());
		return 1;
	}
	int n = lookup();
	printf("c-shared: loaded, localhost has %d address(es)\n", n);
	return n > 0 ? 0 : 1;
}
C
  $cc -o "$out/load" "$out/load.c"
}

# In a script of its own: in "if ! verify" the shell would ignore set -e, and
# with it every failure but the last command's.
verified() { sh "$self" verify >> "$log" 2>&1; }

# passes TAG: runs the Verify workflow, whose tests need an arm64 machine, on
# HEAD through a temporary branch.
passes() {
  if [ ! -f .github/workflows/verify.yml ]; then
    echo "not tested on OpenHarmony: this branch has no .github, copy it from a maintained branch" >> "$log"
    return 1
  fi
  sha=$(git rev-parse HEAD)
  git push --quiet --force "$remote" "HEAD:refs/heads/sync/$1" &&
    gh workflow run verify.yml --ref "sync/$1" >> "$log" 2>&1 || return 1
  id= tries=0
  while [ -z "$id" ] && [ $tries -lt 30 ]; do
    sleep 10
    tries=$((tries + 1))
    id=$(gh run list --workflow verify.yml --event workflow_dispatch --commit "$sha" --limit 1 --json databaseId --jq '.[].databaseId') || id=
  done
  result=1
  if [ -z "$id" ]; then
    echo "the Verify run for $sha did not start" >> "$log"
  elif gh run watch "$id" --exit-status --interval 30 > /dev/null 2>&1; then
    result=0
  else
    gh run view "$id" --log-failed 2>&1 | cut -f 3- | cut -c 1-300 >> "$log" || true
    echo "Verify failed: $(gh run view "$id" --json url --jq .url)" >> "$log"
  fi
  git push --quiet "$remote" --delete "refs/heads/sync/$1" || true
  return $result
}

publish() { # publish TAG BRANCH
  git push --quiet "$remote" "HEAD:refs/heads/$2"
  git tag -a "$1-openharmony" -m "$1 with GOOS=openharmony"
  git push --quiet "$remote" "refs/tags/$1-openharmony"
  gh release create "$1-openharmony" --verify-tag --title "$1-openharmony" --notes \
    "Upstream [$1](https://go.dev/doc/devel/release#$1) with GOOS=openharmony.

\`git clone -b $2 https://github.com/$GH_REPO openharmony-go && cd openharmony-go/src && ./make.bash\`"
}

tags=
upstream_tags() {
  [ -n "$tags" ] || tags=$(git ls-remote --tags --refs "$upstream" 'go1.*' | sed 's#.*refs/tags/##')
  printf '%s\n' "$tags"
}

sync_line() { # sync_line BRANCH
  git switch --quiet --force -C "$1" "$remote/$1"
  current=$(head -n 1 VERSION)
  patch=${current##*.}
  for tag in $(upstream_tags | grep -E "^$(re "$(minor_of "$current")")\.[0-9]+$" | sort -t. -k3,3n); do
    [ "${tag##*.}" -gt "$patch" ] || continue
    title="Sync $tag into $1"
    if has_issue "$title" open; then echo "$title: waiting on its issue"; return; fi
    echo "== $title"
    fetch_tag "$tag"
    if ! git merge --no-edit -m "all: merge $tag into $1" "$tag" > "$log" 2>&1; then
      git diff --name-only --diff-filter=U >> "$log"
      git merge --abort
      report "$title" "Merging $tag conflicts: merge it by hand, push $1, then close this issue."
      return
    fi
    if ! verified; then
      git reset --quiet --hard "$remote/$1"
      report "$title" "$tag merges but does not build: fix it on $1, then close this issue."
      return
    fi
    if ! passes "$tag"; then
      git reset --quiet --hard "$remote/$1"
      report "$title" "$tag builds but does not pass the tests on OpenHarmony: fix it on $1, then close this issue."
      return
    fi
    publish "$tag" "$1"
  done
}

port_next() { # port_next NEWEST-BRANCH
  current=$(git show "$remote/$1:VERSION" | head -n 1)
  next="go1.$(( $(minor_of "$current" | cut -d. -f2) + 1 ))"
  final=$(upstream_tags | grep -xE "$(re "$next")\.0" || true)
  tag=${final:-$(upstream_tags | grep -E "^$(re "$next")rc[0-9]+$" | sort -t c -k2,2n | tail -n 1)}
  [ -n "$tag" ] || return 0
  title="Port to $tag"
  if has_issue "$title" all; then echo "$title: already tried"; return; fi
  echo "== $title"
  fetch_tag "$tag"
  : > "$log"
  if git rev-parse --quiet --verify "refs/remotes/$remote/port/$next" > /dev/null; then
    git switch --quiet --force -C "port/$next" "$remote/port/$next"
    if ! git merge --no-edit -m "all: merge $tag into port/$next" "$tag" >> "$log" 2>&1; then
      git diff --name-only --diff-filter=U >> "$log"
      git merge --abort
      report "$title" "Merging $tag into port/$next conflicts: merge it by hand and push port/$next."
      return
    fi
  else
    # Our commits, without CI files, which the workflow token cannot push.
    # Port by hand once, into port/$next with .github, to get CI there.
    fetch_tag "$current"
    commits=$(git rev-list --reverse --no-merges "$current..$remote/$1" -- . ':(exclude).github')
    git switch --quiet --force -C "port/$next" "$tag"
    for c in $commits; do
      if ! git cherry-pick -x "$c" >> "$log" 2>&1; then
        git diff --name-only --diff-filter=U >> "$log"
        git cherry-pick --abort
        report "$title" "$(git log -1 --format='%h %s' "$c") does not apply to $tag: port the patches by hand into port/$next (with .github from $1) and push it."
        return
      fi
    done
  fi
  if ! verified; then
    report "$title" "The patches apply to $tag but it does not build."
  elif { [ -n "$final" ] || [ -f .github/workflows/verify.yml ]; } && ! passes "$tag"; then
    report "$title" "The patches apply and build on $tag, but the tests on OpenHarmony do not pass."
  elif [ -n "$final" ]; then
    publish "$tag" "openharmony.$next"
    report "$title" "Ported to openharmony.$next and released $tag-openharmony. Test c-shared on a device before moving to it."
  else
    git push --quiet "$remote" "HEAD:refs/heads/port/$next"
    report "$title" "The patches apply and build on $tag; port/$next now holds them."
  fi
}

cd "$(git rev-parse --show-toplevel)"
case ${1:-} in
run)
  git fetch --quiet --prune "$remote" "+refs/heads/openharmony.go1.*:refs/remotes/$remote/openharmony.go1.*" \
    "+refs/heads/port/*:refs/remotes/$remote/port/*"
  lines=$(git for-each-ref --format='%(refname:lstrip=3)' "refs/remotes/$remote/openharmony.go1.*" | sort -t. -k3,3n)
  for line in $lines; do sync_line "$line"; done
  port_next "$(printf '%s\n' "$lines" | tail -n 1)"
  ;;
verify)
  verify
  ;;
tests)
  tests "${2:?tests needs a directory}"
  ;;
*)
  echo "usage: sync-upstream.sh run|verify|tests DIR" >&2
  exit 2
  ;;
esac
