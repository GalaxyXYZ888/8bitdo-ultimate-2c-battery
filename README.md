# 8BitDo Ultimate 2C: battery level over 2.4 GHz on Windows

Research notes and tools from getting battery reporting working on my own controller. This is not a maintained project, and there is no support.

## ⚠️ YOU CAN BRICK YOUR CONTROLLER OR DONGLE ⚠️

**THIS PROJECT REFLASHES THE FIRMWARE OF BOTH DEVICES, THE CONTROLLER PAD AND THE DONGLE. THE BACKUPS AND SAFETY CHECKS LOWER THE RISK. THEY DO NOT REMOVE IT. A DEVICE CAN END UP PERMANENTLY DEAD.**

* It has been tried on one unit only.
* Recovery has been tested on the controller, not on the dongle.
* Never write another unit's dump to your device. The dongle holds data tied to its own chip (RF calibration and an identity signature).
* Back up both devices first and keep to the order in [how I flashed them](docs/05-flashing-walkthrough.md).

There is no warranty, and nothing here is affiliated with or supported by 8BitDo. Flashing may also void your warranty with them.

This is my own research and my own solution. I will not be helping or supporting anyone with it: I will not troubleshoot problems, and I am not accountable for errors, damage or bricked devices. If you want to try it, go ahead, at your own risk.

## What this project does

This project adds battery level reporting over the 2.4 GHz dongle to the 8BitDo Ultimate 2C Wireless, so Windows can show the percentage. With stock firmware you only get it over Bluetooth. The normal Xbox controller driver stays in place.

It works by patching both devices: the controller sends its level to the dongle, and the dongle answers a new request on its vendor HID channel. The controller half is the work of [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake) and its contributors (see [credits](#credits)). This repository has the patches, the tools to back up and flash both devices from Windows, and the research behind them.

> Status: tried on one unit, an Ultimate 2C Wireless Wukong Edition (pad firmware 1.09, dongle firmware 1.03) on Windows 11. The reading was 100 % with the pad fully charged and fell steadily with use, and at 86 % it matched a fresh Bluetooth read from the same pad. [docs/07-status.md](docs/07-status.md) lists what is and is not proven.

## What is in the repository

| Path | Contents |
|---|---|
| [docs/](docs/) | Findings, the updater protocol, the dongle patch, backup and recovery, how the devices were flashed, Windows HID pitfalls, status |
| [patches/](patches/) | The two TC32 assembly patches: the dongle's battery query, and the pad's battery relay (with credits) |
| [tools/windows/](tools/windows/) | PowerShell tools: read-only flash dump, preflight and flasher, boot-mode restore, battery query, HID lister |
| [tools/common/](tools/common/) | `flashgen.py`, which builds the flash command stream from a payload, and `ref_boot.py`, an independent cross-check of the boot-mode reports |
| [tools/linux/](tools/linux/) | Linux and WSL: TC32 assembler setup, Ghidra setup and analysis, and `build_patched_images.sh`, which builds the patched payloads |

No 8BitDo firmware, flash dumps or anything derived from them is included, and none should be published, because the vendor states no license for it ([NOTICE.md](NOTICE.md)). The tools build from the update files in your own copy of 8BitDo's software.

## How it was done

1. I took the two vendor update files (dongle v1.03, pad v1.09). The build script checks their md5 values.
2. I built the patched payloads on WSL with `tools/linux/build_patched_images.sh`.
3. I backed up both devices with `tools/windows/dump_flash.ps1`, which is read-only, and checked that two dumps of each device hashed the same.
4. I flashed with `tools/windows/flash_dev.ps1`: first the stock image as a write test that changes nothing, then the patched one. Before writing, the tool stops unless the firmware is exactly stock dongle 1.03 / pad 1.09 (or this project's patch of them) and the whole device matches the backup byte for byte.
5. The level can then be read with `tools/windows/b0_query.ps1` or from any program ([how to ask for it](docs/03-dongle-patch.md#reading-the-level-from-your-own-program)).

[docs/05-flashing-walkthrough.md](docs/05-flashing-walkthrough.md) has the commands and checks, and [docs/04-backup-and-recovery.md](docs/04-backup-and-recovery.md) the recovery path.

## How it works

The dongle has a USB-HID firmware updater. Two places in its USB interrupt handler call the updater's command dispatcher, and both lie inside the part of the image that the normal update path can rewrite. The patch redirects both to a shim of about 96 bytes. For the request `81 05 B0 00` the shim builds a 64-byte reply, `02 05 00 00 B0 00 ... [18] = level %`, from the battery bits the pad already sends in its radio frame. Every other request goes to the original handler.

Older patches put the level into a spare byte of the XInput report, but Windows' Xbox driver discards that byte, so this uses a request and reply on the separate vendor interface. [docs/01-findings.md](docs/01-findings.md) and [docs/03-dongle-patch.md](docs/03-dongle-patch.md) give the details.

## Credits

* [jgus-org / Joshua Gustafson](https://github.com/jgus-org/8bitdo-2c-re-flake): the firmware reverse engineering, the container and flash-protocol work, the flasher, the pad battery relay and the dongle's XInput relay. This project builds on it (MIT).
* [BenStein1](https://github.com/BenStein1): found and fixed the pad's battery source in PR #12 (a constant 99 % became the real calculation), tested both patches on a Wukong Edition, and suggested the dongle's vendor HID interface as the way to expose the level on Windows.
* [flyskywhy/tc32](https://github.com/flyskywhy/tc32) (Telink TC32 binutils) and [trust1995/Ghidra_TELink_TC32](https://github.com/trust1995/Ghidra_TELink_TC32) (the Ghidra processor module).

## License

The code and documents here are MIT ([LICENSE](LICENSE)). The pad patch is jgus-org's MIT code; see its header and [NOTICE.md](NOTICE.md).
