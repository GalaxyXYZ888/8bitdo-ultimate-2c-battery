# Notices

| Item | Terms |
|---|---|
| Everything in this repository except the items below | MIT, see [LICENSE](LICENSE) |
| `patches/pad-battery-ctrl.s` | From [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake) (MIT, Copyright (c) 2026 Joshua Gustafson), with the battery source address corrected by BenStein1 in that project's PR #12. A header comment was added here. |
| `tools/common/flashgen.py`, `tools/common/ref_boot.py` | Written here from the protocol as documented in that project's notes and flasher (`flasher/flash2c.py`, MIT), and checked byte for byte against the vendor updater's captured command streams. |
| 8BitDo firmware (`.dat` update files, payloads, flash dumps, decompilations, flash command streams) | 8BitDo's own code. The vendor states no license where it serves the files. It is not included here and should not be published. The scripts build from your own copy, and everything they produce from it stays with you. |
| Telink TC32 binutils (`tc32-elf-*`) | Downloaded by `tools/linux/setup_tc32.sh` from [flyskywhy/tc32](https://github.com/flyskywhy/tc32) at a pinned revision and checked against pinned hashes. Not redistributed here. That repository states no license. |
| Ghidra TC32 processor module | Cloned by `tools/linux/setup_ghidra.sh` from [trust1995/Ghidra_TELink_TC32](https://github.com/trust1995/Ghidra_TELink_TC32) at a pinned commit. Not redistributed here. |
| Ghidra, Temurin JDK | Downloaded from their publishers by `tools/linux/setup_ghidra.sh` and hash-checked. Not redistributed here. |
| BatteryHub (the Windows monitor) | GPL-3.0. Its 2C driver change is a pull request to that project and is not part of this repository. |

This project is not affiliated with, endorsed by or supported by 8BitDo. "8BitDo" and "Ultimate 2C" are their trademarks.
