#!/usr/bin/env bash
# Build the server checkouts together. Keep standalone Hy2 and TUIC on the
# V2bX third_party copies even if go.work contains older development paths.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
parent=${1:-$(dirname "$here")}
server=$(cd "$parent/V2bX" && pwd)
test -f "$parent/sing-box_mod/go.mod"
os=${GOOS:-linux}
arch=${GOARCH:-amd64}
output=${2:-"$here/output/V2bX-performance-$os-$arch"}
[[ "$output" = /* ]] || output="$PWD/$output"
mkdir -p "$(dirname "$output")"
stage=$(mktemp -d)
cleanup() {
  local entry
  for entry in "$stage/local.mod" "$stage/local.sum"; do
    if [[ -f "$entry" ]]; then rm -- "$entry"; fi
  done
  rmdir "$stage"
}
trap cleanup EXIT
cp "$server/go.mod" "$stage/local.mod"
cp "$server/go.sum" "$stage/local.sum"
cd "$server"
export GOWORK=off GOEXPERIMENT=jsonv2
go mod edit -modfile="$stage/local.mod" -replace github.com/sagernet/sing-box=../sing-box_mod
if [[ -f ../sing-anytls/go.mod ]]; then
  go mod edit -modfile="$stage/local.mod" -replace github.com/sagernet/sing-anytls=../sing-anytls
fi
GOOS="$os" GOARCH="$arch" CGO_ENABLED=0 go build -modfile="$stage/local.mod" -mod=readonly \
  -tags 'sing xray hysteria2 with_quic with_grpc with_utls with_wireguard with_acme with_gvisor' \
  -trimpath -ldflags '-X github.com/InazumaV/V2bX/cmd.version=v1.4.12-perf-local -s -w -buildid=' \
  -o "$output" .
(
 cd "$(dirname "$output")"
 name=$(basename "$output")
 if command -v sha256sum >/dev/null; then
   sha256sum "$name" > "$name.sha256"
 else
   shasum -a 256 "$name" > "$name.sha256"
 fi
)
printf 'Built %s\nChecksum %s.sha256\n' "$output" "$output"
