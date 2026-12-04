#!/usr/bin/env bash
set -euo pipefail
trap 'echo "build-crypto-macos.sh: FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR
root="$(cd "$(dirname "$0")/.." && pwd)"
# Check a file contains every listed architecture. Uses `lipo -archs`, because
# newer lipo versions accept only one architecture after -verify_arch.
has_archs() {
  local file="$1" found arch; shift
  found=" $(lipo -archs "$file") "
  for arch in "$@"; do
    case "$found" in *" $arch "*) ;; *) echo "$file is missing $arch (has:$found)" >&2; return 1 ;; esac
  done
}
crypto_root="$root/.deps/openssl-universal"
mkdir -p "$root/.deps"
if [[ -f "$crypto_root/lib/libcrypto.a" && -f "$crypto_root/lib/libssl.a" && -f "$crypto_root/OPENSSL-LICENSE.txt" ]]; then
  has_archs "$crypto_root/lib/libcrypto.a" arm64 x86_64
  exit 0
fi
version="3.5.8"
source_dir="$root/.deps/openssl-source"
if [[ ! -d "$source_dir/.git" ]]; then
  git clone --depth 1 --branch "openssl-$version" https://github.com/openssl/openssl.git "$source_dir"
fi
for architecture in arm64 x86_64; do
  build_dir="$root/.deps/openssl-build-$architecture"
  install_dir="$root/.deps/openssl-$architecture"
  if [[ -f "$install_dir/lib/libcrypto.a" && -f "$install_dir/lib/libssl.a" ]]; then
    echo "build-crypto-macos.sh: OpenSSL for $architecture already built"
    continue
  fi
  mkdir -p "$build_dir"
  (
    cd "$build_dir"
    MACOSX_DEPLOYMENT_TARGET=12.0 perl "$source_dir/Configure" "darwin64-$architecture-cc" no-shared no-tests no-apps --prefix="$install_dir" --libdir=lib
    make -j "$(sysctl -n hw.ncpu)"
    make install_sw
  )
done
echo "build-crypto-macos.sh: combining arm64 and x86_64 into $crypto_root"
mkdir -p "$crypto_root/lib" "$crypto_root/include"
cp -R "$root/.deps/openssl-arm64/include/openssl" "$crypto_root/include/"
lipo -create "$root/.deps/openssl-arm64/lib/libcrypto.a" "$root/.deps/openssl-x86_64/lib/libcrypto.a" -output "$crypto_root/lib/libcrypto.a"
lipo -create "$root/.deps/openssl-arm64/lib/libssl.a" "$root/.deps/openssl-x86_64/lib/libssl.a" -output "$crypto_root/lib/libssl.a"
has_archs "$crypto_root/lib/libcrypto.a" arm64 x86_64
has_archs "$crypto_root/lib/libssl.a" arm64 x86_64
cp "$source_dir/LICENSE.txt" "$crypto_root/OPENSSL-LICENSE.txt"
echo "build-crypto-macos.sh: done"
