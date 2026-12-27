#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")"/../../.. && pwd)"
out="$1"
obj="$(mktemp -d)"
trap 'rm -f "$obj/detector.o"; rmdir "$obj"' EXIT
link=-lc++
if [[ "$(uname -s)" == Linux ]]; then link=-lstdc++; fi
clang++ -std=c++17 -O3 -ffp-contract=off -Wall -Wextra -Werror -c "$root/Pagefin/PaperDetector.cpp" -o "$obj/detector.o"
swiftc -O -import-objc-header "$root/Pagefin/PaperDetector.h" "$root/Pagefin/Core/LiveShutter.swift" "$root/Pagefin/Core/BookPrint.swift" \
    "$root/Pagefin/LiveAnalysis.swift" "$root/scripts/replay/live/main.swift" "$obj/detector.o" -Xlinker "$link" -o "$out"
