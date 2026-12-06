#!/usr/bin/env bash
# Installs, under $HOME, what is needed to read the TC32 firmware in Ghidra (Linux / WSL2 Ubuntu; give WSL at least 6-8 GB of RAM):
#   ~/jdk25                         Temurin JDK 25 (Ghidra 12.2 refuses older ones)
#   ~/ghidra-12.2/ghidra_12.2_PUBLIC
#   ~/tc32work/Ghidra_TELink_TC32   the TC32 processor module (SLEIGH is compiled by ghidra_analyze.sh)
# Every download is checked against a pinned SHA-256 and refused on a mismatch. Run tools/linux/setup_tc32.sh for the assembler.
set -euo pipefail
mkdir -p ~/ghidra-setup && cd ~/ghidra-setup

JDK_URL="https://github.com/adoptium/temurin25-binaries/releases/download/jdk-25.0.5.1%2B2/OpenJDK25U-jdk_x64_linux_hotspot_25.0.5.1_2.tar.gz"
JDK_SHA="760f91b22c3efc9bd1b64ff950598231be82928cc807e30691a0e7a2995a62c0"
GH_URL="https://github.com/NationalSecurityAgency/ghidra/releases/download/Ghidra_12.2_build/ghidra_12.2_PUBLIC_20261016.zip"
GH_SHA="2c2cd776db3c1f6a097ba418922378ac3649cadd5e844a6f5f088ae628a7be67"
TC32_MODULE_REV="f466dac5f746ac65d57dbbf8eb534988e1076f53"

dl() { # url sha outfile
  [ -f "$3" ] || curl -fsSL -o "$3" "$1"
  got=$(sha256sum "$3" | cut -d' ' -f1)
  if [ "$got" = "$2" ]; then echo "hash OK  $3"; else echo "HASH MISMATCH $3 ($got)"; rm -f "$3"; exit 1; fi
}
dl "$JDK_URL" "$JDK_SHA" jdk25.tar.gz
dl "$GH_URL" "$GH_SHA" ghidra.zip

mkdir -p ~/jdk25 && tar -xzf jdk25.tar.gz -C ~/jdk25 --strip-components=1
mkdir -p ~/ghidra-12.2
if command -v unzip >/dev/null 2>&1; then unzip -q -o ghidra.zip -d ~/ghidra-12.2
else python3 -c "import zipfile,os; zipfile.ZipFile('ghidra.zip').extractall(os.path.expanduser('~/ghidra-12.2'))"; fi
GHDIR=$(ls -d ~/ghidra-12.2/ghidra_*)
# unpacking with Python drops the executable bits; without them every decompile silently fails
chmod -R u+x "$GHDIR/support" "$GHDIR/ghidraRun" "$GHDIR"/Ghidra/Features/Decompiler/os/linux_x86_64 2>/dev/null || true

mkdir -p ~/tc32work && cd ~/tc32work
[ -d Ghidra_TELink_TC32 ] || git clone -q https://github.com/trust1995/Ghidra_TELink_TC32.git
(cd Ghidra_TELink_TC32 && git checkout -q "$TC32_MODULE_REV" && git log -1 --format='TC32 module commit: %H')
~/jdk25/bin/java -version 2>&1 | head -1
echo "setup done: $GHDIR"
