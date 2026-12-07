# 1. Findings

Everything here was observed on one Ultimate 2C Wireless, Wukong Edition (pad 1.09, dongle 1.03), unless it says it comes from [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake).

## The devices

| USB id | What it is | Vendor HID collection |
|---|---|---|
| `2DC8:310A` | The dongle with a pad linked, or the pad on its USB cable. They look the same by id. Tell them apart by reading flash `0x10000`: blank on the dongle, code on the pad. | `FF7A:0001`, 64-byte in / out (report ids) |
| `2DC8:301C` | The dongle with no pad linked. Its product string says "IDLE". | `FFA0:0001`, 64-byte in / out (report ids) |
| `2DC8:3208` | The resident bootloader, entered on the pad by holding L1 + R1 while plugging in the cable. | page `0x008C`, 65-byte in / out (no report id, see [docs/06](06-windows-hid-notes.md)) |

The pad and the dongle each have a Telink TC32 microcontroller (B80 / B87 family, not ARM Thumb). The dongle has a 128 KB flash, the pad a separate 512 KB one.

## What stock firmware gives Windows

* Over Bluetooth, Windows shows a level for the pad from the standard Bluetooth battery service. SDL documents a D-input report with the level in byte 14 (bits 0-6; bit 7 is charging), but in the Bluetooth mode tested here the pad sent only 11-byte input reports with no such byte. The Bluetooth value read 100 % on this unit after about 1.5 hours of play, while the 2.4 GHz value had fallen to 86 %, so it is not a usable reference. See [docs/07](07-status.md).
* Over 2.4 GHz and over the cable, Windows sees an Xbox 360 pad (XInput) and nothing useful beyond it. The battery reads wired / full, and byte 14 of the gamepad report is always 0. The vendor queries that other 8BitDo pads answer (`81 04 21 01 00 00 06`, `81 85 C0`) get no reply on this model, and 8BitDo's own Ultimate Software V2 has no battery read for this id either.
* The older community patches put the level into a spare byte of the 20-byte XInput report (report byte 18). Windows' Xbox driver discards bytes it does not know, so Windows applications cannot read it. Linux can, with usbmon or a patched xpad. For that reason this project answers a request on the separate vendor interface.

## The firmware format

* Update files (`.dat`) are a 28-byte header followed by the image. The header holds a version byte, the load address `0x6000`, the length, the product id (`0x301B` pad, `0x301C` dongle) and a CRC field. The payload has the marker `KNLT` at its offset 8, and everything is flashed at `0x6000`.
* There is no signature and no encryption. The only integrity check is a CRC-16/MODBUS (poly `0xA001`, init `0xFFFF`) over each data block of the update.
* Sizes: the dongle v1.03 payload is `0xA000` bytes, the pad v1.09 payload `0x12400` bytes.

## Flash layouts (as read back from the devices)

Dongle, 128 KB (reads above `0x20000` alias):

| Flash address | Contents |
|---|---|
| `0x00000-0x06000` | resident bootloader |
| `0x06000-0x10000` | bank A: application (`0xA000`) |
| `0x10000-0x12000` | blank |
| `0x12000` | OTA descriptor (52 bytes; length 0 means "nothing pending, boot bank A") |
| `0x13000-0x1D000` | bank B: application copy (equal to bank A on stock units) |
| `0x1E000` | RF / ADC calibration of this chip |
| `0x1F000` | anti-clone signature bound to this chip's flash unique id; the bootloader refuses to boot the app without the right one |

Pad, 512 KB: bootloader `0x0-0x5000`; bank A `0x6000-0x18400`; bank B `0x40000-0x52400`; configuration, MAC and keys around `0x73000-0x7F000`.

Never copy `0x1E000` / `0x1F000` or the pad's `0x73000+` area from another unit. They identify the silicon, which is why a full backup of your own devices comes first.

## Dual-bank updates and the writable window

An application-mode flash writes the inactive bank and then reboots into it. On the dongle the normal updater rewrites only the first `0x7000` bytes of the image (flash `0x6000-0xD000`), so a patch has to fit there. In this project's runs, both banks ended up holding the new image on both devices.

## Two address frames on the dongle

The dongle's image has two parts that run at different addresses. The first part (flash `0x6000` up to about `0x8400`) is RAM code and runs at the flash address minus `0x6000`. The rest runs from flash at its own address.

A disassembler that loads the file at `0x6000` shows calls from the RAM code into the flash part with targets shifted by `+0x6000`. For example, a call to `memset` at flash `0xCBB0` is shown as `0x12BB0`. Assemble the patch in one linker address frame with the hook sites, and write cross-block targets as `flash address + 0x6000`. The build script does this.

The 176-byte zero pad at flash `0x8350-0x8400` is the tail of the RAM-code block, so a shim placed there can be reached by a plain `tjl` from the hook sites.

## The read command

The dongle's updater is a USB-HID command interpreter (`81 05 <cmd>`). Its dispatcher, `iap_dispatch` (flash `0xD998`), is called from the USB interrupt handler, and it includes a read command. That makes it possible to back up the running device completely from Windows, bootloader and per-chip sectors included, without any special mode ([docs/02](02-updater-protocol.md), [docs/04](04-backup-and-recovery.md)).

The pad has the same command set over its cable. Its bootloader speaks a slightly different, address-based protocol that Windows can drive over HID.

This builds on [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake) (`findings/`, `flasher/`).
