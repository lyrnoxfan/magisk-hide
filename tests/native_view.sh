#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d);trap 'rm -rf "$build"' EXIT
c++ -std=c++17 -DFH_HOST -fPIC -shared -pthread companion/app/src/main/cpp/native.cpp -ldl -o "$build/libview.so"
c++ -std=c++17 -pthread tests/native_view.cpp -ldl -o "$build/probe"
mkdir -p "$build/files/secret" "$build/files/secret-sibling" "$build/unrelated"
printf private > "$build/files/secret/data.txt";printf public > "$build/files/secret-sibling/data.txt";printf unrelated > "$build/unrelated/data.txt"
ln -s secret "$build/files/alias"
timeout 30 env LD_PRELOAD="$build/libview.so" "$build/probe" "$build/files" selected
timeout 30 env LD_PRELOAD="$build/libview.so" "$build/probe" "$build/files" control
test "$(cat "$build/files/secret/data.txt")" = private
test ! -e "$build/files/secret/new.txt"
printf 'native host interposition only; not an LSPosed/Android integration test\n'
