# 8BitDo Ultimate 2C: battery level over 2.4 GHz on Windows

Research, patches and tools that make the **battery percentage of an 8BitDo Ultimate 2C Wireless readable on Windows over its
2.4 GHz dongle**, with the normal Xbox controller driver left in place.

Stock firmware gives Windows no battery value over 2.4 GHz (only over Bluetooth). This project adds one, by patching the **dongle**
so it answers a small new request on its vendor HID channel, and the **pad** so it sends its level to the dongle (that half is the
work of [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake) and its contributors; see [credits](#credits)).

> **Status: works on the one unit it was tried on, not yet proven on others.** Tried on an Ultimate 2C Wireless **Wukong Edition**
> (pad firmware 1.09, dongle firmware 1.03) on Windows 11. The reading was 100 % with the pad fully charged; the check that it
> follows the real level while discharging is in progress. See [docs/08-status.md](docs/08-status.md) for exactly what is and is not proven.

> **Warning: this reflashes your controller and its dongle.** A wrong flash can leave a device unusable. The dongle also holds
> chip-specific data (RF calibration and an identity signature) that cannot be recreated or copied from another unit. Back up first,
> follow [the walkthrough](docs/05-flashing-walkthrough.md) in order, and do it at your own risk. Nothing here is affiliated with,
> or supported by, 8BitDo.

## What is in here

| Path | What |
|---|---|
| [docs/](docs/) | The findings, the updater protocol, how the dongle patch works, backup / recovery, a step-by-step walkthrough, Windows HID pitfalls, status |
| [patches/](patches/) | The two TC32 assembly patches (dongle: new battery query; pad: battery relay, with credits) |
| [tools/windows/](tools/windows/) | PowerShell tools: read-only flash dump, preflight + flasher, boot-mode restore, battery query, HID lister |
| [tools/common/](tools/common/) | `flashgen.py` (builds the flash command stream from a payload) and `ref_boot.py` (independent cross-check of the boot-mode reports) |
| [tools/linux/](tools/linux/) | Linux / WSL: TC32 assembler setup, Ghidra setup and analysis, and `build_patched_images.sh` that builds the patched payloads |

No 8BitDo firmware, flash dumps or anything derived from them is included, and none should be published: the vendor has stated no licence for it
([NOTICE.md](NOTICE.md)). You build from the update files of your own copy of 8BitDo's software.

## The short version

1. **Get the two vendor update files** (dongle v1.03, pad v1.09) and check their md5 values (the build script does).
2. **Build** the patched payloads on Linux / WSL: `tools/linux/build_patched_images.sh`.
3. **Back up** both devices with `tools/windows/dump_flash.ps1` (read-only, over the same USB channel; two dumps must hash the same).
4. **Preflight and flash** with `tools/windows/flash_dev.ps1`, first the stock image as a harmless write test, then the patched one. Each run first
   reads the whole device back and refuses to write unless it is byte-identical to your backup.
5. **Read the level** with `tools/windows/b0_query.ps1`, or from [BatteryHub](docs/07-batteryhub.md), whose 2C driver asks for it.

Details, checks and the recovery path are in [docs/05-flashing-walkthrough.md](docs/05-flashing-walkthrough.md).

## Why this works (one paragraph)

The dongle contains a USB-HID firmware updater whose command handlers are called from its USB interrupt in two places inside the part of the
image the normal updater is allowed to rewrite. Both call sites are redirected to a ~96-byte shim that, for the request `81 05 B0 00`, builds a
64-byte reply `02 05 00 00 B0 00 ... [18] = level %` using the relayed battery bits already present in the radio frame, and otherwise
calls the original handler. Windows' Xbox driver discards the extra byte the older patches put in the XInput report, which is why a request / reply on
the separate vendor interface is needed. The full story is in [docs/01-findings.md](docs/01-findings.md) and [docs/03-dongle-patch.md](docs/03-dongle-patch.md).

## Credits

* **[jgus-org / Joshua Gustafson](https://github.com/jgus-org/8bitdo-2c-re-flake)**: the firmware reverse engineering, the container and flash-protocol
  work, the flasher, the pad battery relay and the dongle's XInput relay. This project stands on it. MIT.
* **[BenStein1](https://github.com/BenStein1)**: found and fixed the pad's battery source (PR #12: 99 % constant to the real calculation), tested both patches on a
  Wukong Edition, and pointed at the dongle's vendor HID interface as the way to expose the level on Windows.
* [flyskywhy/tc32](https://github.com/flyskywhy/tc32) (Telink TC32 binutils) and [trust1995/Ghidra_TELink_TC32](https://github.com/trust1995/Ghidra_TELink_TC32) (the Ghidra processor module).
* [BatteryHub](https://github.com/ferloom/Wireless-Device-Battery-Monitor), the Windows battery monitor this was built for.

## Licence

The code and documents in this repository are MIT ([LICENSE](LICENSE)). The pad patch is upstream's MIT code (see its header and [NOTICE.md](NOTICE.md)).
