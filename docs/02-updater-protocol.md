# 2. The updater protocol (as used here)

Most of this comes from the reverse engineering in [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake). Items marked "checked" were confirmed on hardware for this project.

## Application mode (`81 05`), pad on cable or dongle

The reports are 64 bytes on the vendor HID collection. On Windows the report id is the first byte, so the 64 bytes below are exactly what `WriteFile` gets.

```
request   [0]=81 [1]=05 [2..3]=command (u16 LE) [4..5]=param  [6..7]=length  [8..9]=CRC-16/MODBUS of the data  [10..13]  [14..17]=address (u32 LE)  [18..63]=data (<=46 bytes)
reply     [0]=02 [1]=05 [2]=status (0 = ok) [3]=0 [4..5]=command echo  [6..7]=length echo ... [14..17]=address echo  [18..]=data
```

The request's header is bytes 2-17, and it is echoed back. The firmware overwrites the `[4..5]` param field with the command, so a request tag does not come back. Match replies on the length and address echoes.

| Command | Meaning |
|---|---|
| `0x05` | Read flash (read-only): length `[6..7]` (at most 46), address `[14..17]`, data in the reply at `[18..]`. Checked on the dongle (idle and linked) and the pad (cable). |
| `0x00`, `0xC1` | Session start / handshake |
| `0xC3` | Sector-range command (`addr u32, len u32, CC CC CC CC` in the data). Used before writing a sector, and re-issued for every sector after the data in the vendor's stream. Its exact semantics are not fully traced. |
| `0x04` | Begin sector |
| `0x03` | Write data (at most 46 bytes), with the data's CRC at `[8..9]` and the address at `[14..17]` |
| `0xC4` | Finalize: total image length and the version byte stamped by the vendor stream |
| `0x07` | Reset (reboot into the new image) |
| `0x02`, `0x0B` | Raw write, multi-write (not used here) |
| `0xB0` | Battery query, added by this project's dongle patch (see [docs/03](03-dongle-patch.md)) |

A complete application update runs in this order:

1. Session start (repeated 4 times for the pad, once for the dongle).
2. For each 4 KB sector: `0xC3`, `0x04`, then the `0x03` data reports.
3. A verify pass of `0xC3` for every sector.
4. `0xC4`, `0x07`, and a closing session.

`tools/common/flashgen.py` builds exactly this stream. It reproduces the vendor updater's captured streams byte for byte (checked: dongle 663 of 663 reports, pad 1714 of 1714; the captures are in jgus-org's repository under `test/*.tmpl`). The dongle profile writes only the first `0x7000` bytes while `0xC4` still declares the whole image length, a vendor quirk.

### Before you send anything

* Every command above except `0x05` changes flash. The read command is a pure read: its handler calls the flash-read routine and a debug print.
* The dongle must be idle (pad off or unplugged) for an application-mode flash, and a pad is flashed on its cable. A dongle with a pad linked also enumerates as `310A`, so confirm the target by reading flash `0x10000` first. The tools do this and refuse on a mismatch.

## Bootloader mode (`2DC8:3208`), checked on the pad

The pad enters it when you hold L1 + R1 while plugging it in. The frames are 64 bytes with no report id on the wire (Windows adds a leading `00`):

```
frame  [0]=05 [1..2]=command [5..6]=data length [7..8]=CRC-16/MODBUS of the data [9..12]=param [13..16]=address [17..]=data
reply  [0]=00 [1]=05 [2]=00 [4]=command ...   (data of a read at [18..])
```

| Command | Meaning |
|---|---|
| `8` | Version (the reply carries the device type: `0x301B` for the pad) |
| `5` | Read (length and param are the byte count, at most 46) |
| `4` | Erase at the address (param is the size rounded up to 4 KB) |
| `3` | Write at most 46 bytes (param is the total length) |

`tools/windows/boot_flash.ps1` implements erase, write and read-back verify on this protocol, and its reports match an independent re-implementation byte for byte. Erase, write and verify were checked on the real pad's bank B.
