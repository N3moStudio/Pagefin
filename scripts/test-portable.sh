#!/bin/bash
# Use the same checker on macOS and Linux. No account or private documents needed.
set -euo pipefail
cd "$(dirname "$0")/.."
export PYTHONDONTWRITEBYTECODE=1
out="$PWD/build/portable"
mkdir -p "$out"
swift test
swiftc -O Pagefin/Core/*.swift scripts/stack-check/main.swift -o "$out/stack-check"
"$out/stack-check"
swiftc -O Pagefin/Core/PaperEdges.swift scripts/corners/main.swift -o "$out/corners"
"$out/corners"
p="$PWD/scripts/replay/live"
bash "$p/build.sh" "$out/portrait"
python3 "$p/test_live.py"
python3 "$p/test_audit.py"
python3 "$p/test_paired_study.py"
python3 "$p/test_pilot_pdf.py"
python3 "$p/benchmark.py" "$out/portrait" --out "$out"
python3 "$p/contrast.py" "$out/portrait" --out "$out/contrast.csv"
python3 "$p/noise.py" "$out/portrait" --out "$out/noise.csv"
python3 "$p/faint_cards.py" "$out/portrait" --out "$out/faint-cards.csv"
python3 "$p/faint_cards.py" "$out/portrait" --stress --out "$out/faint-stress.csv"
python3 "$p/conditions.py" "$out/portrait" --out "$out/conditions.csv"
for group in tickets lights receipts; do
    python3 "$p/print_checks.py" "$out/portrait" --group "$group" --out "$out/$group.csv"
done
echo "Portable checks passed. iPhone testing is a separate step in scripts/test-ios.sh."
