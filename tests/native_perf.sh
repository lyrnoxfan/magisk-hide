#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d);trap 'rm -rf "$build"' EXIT
c++ -O2 -std=c++17 -DFH_HOST -fPIC -shared -pthread companion/app/src/main/cpp/native.cpp -ldl -o "$build/libview.so"
c++ -O2 -std=c++17 tests/native_perf.cpp -ldl -o "$build/probe"
# No rules and a valid managed-root rule; never requires a real hidden file.
for rule in '' '/storage/emulated/0/Download/fixture/secret'; do
 env LD_PRELOAD="$build/libview.so" "$build/probe" "$rule"
done
