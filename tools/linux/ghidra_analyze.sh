#!/usr/bin/env bash
# Headless Ghidra pass over a stripped application payload (flash 0x6000 = payload offset 0): finds the TC32 functions and exports the
# decompilation, function list, strings and string cross-references.
#
#   tools/linux/ghidra_analyze.sh <payload.bin> <outdir> <upstream-scripts-dir> [hi-hex]
#
#   payload.bin            a stripped payload from build_patched_images.sh (e.g. dongle_v103_stock.bin)
#   outdir                 gets decomp.c, functions.txt, strings.txt, string-xrefs.txt, ...
#   upstream-scripts-dir   the scripts/ folder of github.com/jgus-org/8bitdo-2c-re-flake (MIT): ExportAll.java, StringXrefs.java,
#                          ReportStats.java. Clone it next to this repo; they are not copied here.
#   hi-hex                 end of the code to scan, default 10000 (dongle); use 18400 for the pad
#
# Needs tools/linux/setup_ghidra.sh to have run. The output is derived from 8BitDo's firmware: keep it to yourself, do not publish it.
set -euo pipefail
[ $# -ge 3 ] || { sed -n '2,15p' "$0"; exit 2; }
PAYLOAD=$(realpath "$1"); OUT=$(mkdir -p "$2" && realpath "$2"); UPS=$(realpath "$3"); HI=${4:-10000}
HERE=$(cd "$(dirname "$0")" && pwd)
export JAVA_HOME=${JAVA_HOME:-$HOME/jdk25}; export PATH=$JAVA_HOME/bin:$PATH
GH=$(ls -d "${GHIDRA_DIR:-$HOME/ghidra-12.2}"/ghidra_* | head -1)
MODULE=${TC32_MODULE:-$HOME/tc32work/Ghidra_TELink_TC32}
for f in ExportAll.java StringXrefs.java ReportStats.java; do [ -f "$UPS/$f" ] || { echo "missing $UPS/$f"; exit 1; }; done

# 1) the TC32 processor module into the install, SLEIGH compiled
if [ ! -d "$GH/Ghidra/Processors/Telink_TC32" ]; then cp -a "$MODULE/Telink_TC32" "$GH/Ghidra/Processors/Telink_TC32"; fi
"$GH/support/sleigh" -a "$GH/Ghidra/Processors/Telink_TC32" 2>&1 | tail -2

# 2) scripts: upstream's plus our TC32 function finder (upstream's CreateFuncs.java looks for ARM 0xB5 prologues and finds only a handful)
SCRIPTS=$(mktemp -d); trap 'rm -rf "$SCRIPTS"' EXIT
cp "$UPS"/*.java "$SCRIPTS"/; cp "$HERE/CreateFuncsTC32.java" "$SCRIPTS"/
PROJ=$(mktemp -d); trap 'rm -rf "$SCRIPTS" "$PROJ"' EXIT

# 3) import as raw TC32 at 0x6000, find functions (twice: the second pass picks up what the first one exposed), export
"$GH/support/analyzeHeadless" "$PROJ" fw -import "$PAYLOAD" -processor Telink_TC32:LE:16:default -loader BinaryLoader -loader-baseAddr 0x6000 \
  -scriptPath "$SCRIPTS" -postScript ReportStats.java 2>&1 | grep -E "BLOCK|COUNTS|ERROR|Exception" | head -5 || true
"$GH/support/analyzeHeadless" "$PROJ" fw -process "$(basename "$PAYLOAD")" -noanalysis -scriptPath "$SCRIPTS" \
  -postScript CreateFuncsTC32.java 6000 "$HI" -postScript CreateFuncsTC32.java 6000 "$HI" \
  -postScript ExportAll.java "$OUT" -postScript StringXrefs.java "$OUT" 2>&1 | grep -E "CREATEFUNCS|EXPORT|STRINGXREFS|Exception|ERROR.*Script" | head -10
ls -la "$OUT"
