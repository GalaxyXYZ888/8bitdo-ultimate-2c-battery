#!/usr/bin/env bash
# Builds the patched dongle (v1.03) and pad (v1.09) application payloads from YOUR copies of 8BitDo's firmware files.
#
#   tools/linux/build_patched_images.sh <dongle-v1.03.dat> <pad-v1.09.dat> <outdir>
#
# Needs the TC32 binutils from tools/linux/setup_tc32.sh (TC32_BIN, default ~/tc32work/bin) and python3. Runs on Linux or WSL.
# 8BitDo's firmware is not redistributable, so this repository contains none: get the two .dat files from 8BitDo's updater
# (see docs/05-flashing-walkthrough.md) and check the printed md5 values.
#
# Output (all raw "payloads": the .dat minus its 28-byte header, loaded at flash 0x6000):
#   dongle_v103_stock.bin   dongle_v103_patched.bin   pad_v109_stock.bin   pad_v109_patched.bin
# Then, on the machine with the devices, generate the flash streams with:  python tools/common/flashgen.py emit <payload> <stream.txt> [ctrl]
set -euo pipefail

[ $# -eq 3 ] || { sed -n '2,12p' "$0"; exit 2; }
DONGLE_DAT=$1; PAD_DAT=$2; OUT=$3
HERE=$(cd "$(dirname "$0")" && pwd)
PATCHES=$(cd "$HERE/../../patches" && pwd)
T=${TC32_BIN:-$HOME/tc32work/bin}
for t in as ld objcopy; do [ -x "$T/tc32-elf-$t" ] || { echo "missing $T/tc32-elf-$t - run tools/linux/setup_tc32.sh"; exit 1; }; done
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT

check_md5() { # file expected what
  got=$(md5sum "$1" | cut -d' ' -f1)
  if [ "$got" = "$2" ]; then echo "ok   $3 md5 $got"; else echo "WRONG $3: md5 $got, expected $2 (different firmware version?) - refusing"; exit 1; fi
}
check_md5 "$DONGLE_DAT" 594b337c3fed92bfa3c5e8e462a36fcd "dongle v1.03 (40988 bytes)"
check_md5 "$PAD_DAT"    b24d58a5b394c8480a44a6858959e80a "pad v1.09 (74780 bytes)"

tail -c +29 "$DONGLE_DAT" > "$OUT/dongle_v103_stock.bin"
tail -c +29 "$PAD_DAT"    > "$OUT/pad_v109_stock.bin"

# ---- dongle: two trampolines in the RAM-code block + the shim in the zero pad ------------------------------------------------------
# Linker symbols are image addresses; code in the RAM-code block (img 0x6000-0x8400, runs at img-0x6000) calls flash-text functions
# (img >= 0x8400, runs at its img address) through targets written as img address + 0x6000.
cat > "$WORK/dongle.ld" <<'LD'
memset       = 0xcbb0 + 0x6000;
send_reply   = 0xdd14 + 0x6000;
iap_dispatch = 0xd998 + 0x6000;
SECTIONS {
  .tramp1 0x6480 : { *(.tramp1) }
  .tramp2 0x64ba : { *(.tramp2) }
  .shim   0x8368 : { *(.shim) }
}
LD
"$T/tc32-elf-as" "$PATCHES/dongle-battery-query.s" -o "$WORK/dongle.o"
"$T/tc32-elf-ld" -T "$WORK/dongle.ld" "$WORK/dongle.o" -o "$WORK/dongle.elf"
for s in tramp1 tramp2 shim; do "$T/tc32-elf-objcopy" -O binary --only-section=.$s "$WORK/dongle.elf" "$WORK/dongle_$s.bin"; done

# ---- pad: trampoline at 0xc8f0 + shim in the zero gap at 0x18280 (jgus-org's layout; battery source 0x843415 from PR #12) -------------
cat > "$WORK/pad.ld" <<'LD'
battery = 0x843415;
button_word = 0x84342c;
SECTIONS {
  .tramp 0xc8f0 : { *(.tramp) }
  .shim  0x18280 : { *(.shim) }
}
LD
"$T/tc32-elf-as" "$PATCHES/pad-battery-ctrl.s" -o "$WORK/pad.o"
"$T/tc32-elf-ld" -T "$WORK/pad.ld" "$WORK/pad.o" -o "$WORK/pad.elf"
for s in tramp shim; do "$T/tc32-elf-objcopy" -O binary --only-section=.$s "$WORK/pad.elf" "$WORK/pad_$s.bin"; done

python3 - "$OUT" "$WORK" <<'PY'
import sys
out, work = sys.argv[1], sys.argv[2]
LB = 0x6000                      # flash address of payload offset 0
def patch(stock, patched, places):
    data = bytearray(open(f"{out}/{stock}", "rb").read()); n0 = len(data)
    for addr, binname, old_hex in places:
        new = open(f"{work}/{binname}", "rb").read(); off = addr - LB
        old = bytes(data[off:off + len(new)])
        if old_hex is None:
            assert old == bytes(len(new)), f"slot at {addr:#x} is not empty: {old.hex()}"
        else:
            assert old == bytes.fromhex(old_hex), f"stock bytes at {addr:#x} are {old.hex()}, expected {old_hex}"
        data[off:off + len(new)] = new
        print(f"  {patched}: {len(new):3d} B at flash {addr:#07x}  (was {old.hex()[:16]}{'...' if len(old) > 8 else ''})")
    assert len(data) == n0
    open(f"{out}/{patched}", "wb").write(data)
    print(f"  {patched}: {sum(1 for a, b in zip(open(f'{out}/{stock}', 'rb').read(), data) if a != b)} bytes differ from stock")
patch("dongle_v103_stock.bin", "dongle_v103_patched.bin",
      [(0x6480, "dongle_tramp1.bin", "0d908a9a"), (0x64ba, "dongle_tramp2.bin", "0d906d9a"), (0x8368, "dongle_shim.bin", None)])
patch("pad_v109_stock.bin", "pad_v109_patched.bin",
      [(0xc8f0, "pad_tramp.bin", "11080450"), (0x18280, "pad_shim.bin", None)])
PY
echo; sha256sum "$OUT"/*.bin
