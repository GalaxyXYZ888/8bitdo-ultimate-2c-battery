# 3. The dongle patch

Source: [patches/dongle-battery-query.s](../patches/dongle-battery-query.s). Built by [tools/linux/build_patched_images.sh](../tools/linux/build_patched_images.sh).

## What it does

For the request `81 05 B0 00` (command `0xB0`, which no stock handler uses) the dongle replies with a 64-byte report in the updater's own framing:

```
02 05 00 00 B0 00 00 ... [18] = battery level, 0-100
```

Every other request goes to the original `iap_dispatch` exactly as before. The level comes from the radio frame the pad already sends, so the pad must carry the battery relay patch ([patches/pad-battery-ctrl.s](../patches/pad-battery-ctrl.s)). Without it the bits are zero and the reply carries level 0.

## Where it hooks

`iap_dispatch` (flash `0xD998`) is the command interpreter of the dongle's updater. The USB interrupt handler (flash `0x635C`) copies each vendor OUT report to a stack buffer and calls it from two places, both in the RAM-code block that the normal updater can rewrite:

| Call site (flash) | Stock bytes | Becomes |
|---|---|---|
| `0x6480` | `0d 90 8a 9a` (`tjl iap_dispatch`) | `tjl shim` |
| `0x64BA` | `0d 90 6d 9a` (`tjl iap_dispatch`) | `tjl shim` |

The shim sits at flash `0x8368`, in the zero pad `0x8350-0x8400`. It is 96 bytes, which leaves 56. The first 24 bytes of the pad (`0x8350-0x8368`) are left free on purpose: jgus-org's own dongle patch, which relays the level into the XInput report, puts its shim there, so the two could be combined. This project's image does not include that XInput relay, and the combination has not been tried.

```
shim:    push {r4, r5, lr};  r4 = r0
         if r4[0..3] != 81 05 B0 00:  r0 = r4; call iap_dispatch; pop {r4, r5, pc}      <- the unchanged path
         buf = 64 bytes on the stack, zeroed (memset)
         buf[0]=02 buf[1]=05 buf[4]=B0
         rf  = *(0x8430F4)                                  ; the RF frame, same struct the XInput builder reads
         buf[18] = (rf[5] >> 3) | (rf[6] & 0x60)           ; the battery bits jgus-org's pad patch hides in the button word
         send_reply(buf, 0x40)                              ; the helper (flash 0xDD14) every handler uses
         pop {r4, r5, pc}
```

* `r0` and `r1` reach `iap_dispatch` untouched on the pass-through path. `r4` and `r5` are saved because the interrupt code uses them after the call.
* The reply header is framed like the stock handlers' (`02 05`, status `00` at `[2]`, the command at `[4]`), so a client that parses the updater's other replies can parse this one.
* The patch is assembled in one linker address frame, described in [docs/01](01-findings.md#two-address-frames-on-the-dongle). Cross-block call targets (`memset 0xCBB0`, `send_reply 0xDD14`, `iap_dispatch 0xD998`) are written as flash address plus `0x6000`.

## Why the normal update path can carry it

The normal updater rewrites only flash `0x6000-0xD000` of the image. The two hook sites (`0x6480`, `0x64BA`) and the shim (`0x8368`) are inside that range, and the tail (USB init, the other handlers, strings) is untouched. So the patch can be flashed with the ordinary update stream and needs no hardware programmer.

## How it was checked

* Offline: the build script reproduces the flashed image byte for byte. It asserts the stock bytes at both hook sites and the all-zero slot before writing anything.
* Stack: the shim's frame is about 76 bytes (12 bytes of saved registers plus the 64-byte buffer). The stock handlers on the same path (`iap_dispatch` plus the read handler with its 60-byte and 64-byte buffers) use well over 200, so the shim does not deepen the worst case.
* On the hardware: after flashing, the full 128 KB read-back (thousands of read commands through the pass-through path) was correct. `81 05 B0 00` on the idle dongle returned the expected frame 30 of 30 times (level 0, no pad). With the pad linked it returned 100 five times out of five, with the pad fully charged. A normal read after the 30 queries still worked.

## What is not checked

* How closely the value tracks the real level across the whole range. It fell steadily from 100 % with use and matched a fresh Bluetooth read at 86 % (see [docs/07](07-status.md)), but that is one comparison point.
* Behavior at the moment a pad links or drops. The RF frame keeps its last values. The idle dongle reported 0, presumably because it had received no frame.
* Other dongle firmware versions. The hook addresses and stock bytes are for v1.03, and the build script and the flasher refuse anything else.

## Detecting the patch

A client can detect a patched dongle: read 8 bytes at flash `0x8368` with the read command. On stock firmware they are zero. On a patched dongle they are `30 65 04 EC 23 48 81 AB`, the shim's first instructions.

## Reading the level from your own program

Any program can ask for the level without installing a driver, and the Xbox controller driver stays as it is.

1. Open the vendor HID collection of the linked dongle: `2DC8:310A`, usage page `0xFF7A`, usage `1`, 64-byte reports.
2. Check that the dongle is patched, as above, before sending anything else. The read request is `81 05 05 00` with the length `8` at `[6..7]` and the address `0x8368` at `[14..17]`; the bytes come back at `[18..]`.
3. Send `81 05 B0 00`, padded with zeros to 64 bytes.
4. In the reply that starts `02 05 00 00 B0 00`, byte 18 is the level. Treat `0` as "the pad has not reported yet".

A pad on its USB cable also appears as `2DC8:310A`. It does not carry the dongle patch, so the check in step 2 filters it out.
