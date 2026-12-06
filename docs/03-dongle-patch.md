# 3. The dongle patch

Source: [patches/dongle-battery-query.s](../patches/dongle-battery-query.s). Built by [tools/linux/build_patched_images.sh](../tools/linux/build_patched_images.sh).

## What it does

For the request `81 05 B0 00` (command `0xB0`, which no stock handler uses) the dongle replies with a 64-byte report in the updater's own framing:

```
02 05 00 00 B0 00 00 ... [18] = battery level, 0-100
```

Every other request goes to the original `iap_dispatch` exactly as before. The level is read from the radio frame the pad already sends, so the **pad must carry the battery relay patch**
([patches/pad-battery-ctrl.s](../patches/pad-battery-ctrl.s)); without it the bits are zero and the reply carries level 0.

## Where it hooks

`iap_dispatch` (flash `0xD998`) is the command interpreter of the dongle's updater. The USB interrupt handler (flash `0x635C`) copies each vendor OUT report to a stack buffer and calls it from **two places**, both in the
RAM-code block that the normal updater can rewrite:

| Call site (flash) | Stock bytes | Becomes |
|---|---|---|
| `0x6480` | `0d 90 8a 9a` (`tjl iap_dispatch`) | `tjl shim` |
| `0x64BA` | `0d 90 6d 9a` (`tjl iap_dispatch`) | `tjl shim` |

The shim sits at flash `0x8368`, in the zero pad `0x8350-0x8400`. It is 96 bytes; 56 are left. The first 24 bytes of that pad (`0x8350-0x8368`) are left free on purpose: that is where upstream's
own dongle patch (the relay of the level into the XInput report) puts its shim, so the two could be combined. **This project's image does not include that XInput relay**, and the combination has not been tried.

```
shim:    push {r4, r5, lr};  r4 = r0
         if r4[0..3] != 81 05 B0 00:  r0 = r4; call iap_dispatch; pop {r4, r5, pc}      <- the unchanged path
         buf = 64 bytes on the stack, zeroed (memset)
         buf[0]=02 buf[1]=05 buf[4]=B0
         rf  = *(0x8430F4)                                  ; the RF frame, same struct the XInput builder reads
         buf[18] = (rf[5] >> 3) | (rf[6] & 0x60)           ; the battery bits upstream's pad patch hides in the button word
         send_reply(buf, 0x40)                              ; the helper (flash 0xDD14) every handler uses
         pop {r4, r5, pc}
```

* `r0` and `r1` reach `iap_dispatch` untouched on the pass-through path; `r4` and `r5` are saved because the interrupt code uses them after the call.
* The update header in the reply is framed like the stock handlers' (`02 05`, status `00` at `[2]`, the command at `[4]`), so a client that handles any updater reply handles this one.
* Placement uses the single linker frame described in [docs/01](01-findings.md#two-address-frames-on-the-dongle-the-gotcha): cross-block call targets (`memset 0xCBB0`, `send_reply 0xDD14`, `iap_dispatch 0xD998`) are written as flash address plus `0x6000`.

## Why it fits the rules of the normal update path

The normal updater rewrites flash `0x6000-0xD000` of the image only. The two hook sites (`0x6480`, `0x64BA`) and the shim (`0x8368`) are inside it; the tail (USB init, the other handlers, strings) is untouched. That is why
the patch can be flashed with the ordinary update stream and needs no hardware programmer.

## How it was checked

* **Offline:** the build script reproduces, byte for byte, the image that was flashed; stock bytes at both hook sites and the all-zero slot are asserted before anything is written.
* **Stack:** the shim's frame is about 76 bytes (12 bytes of saved registers + the 64-byte buffer). The stock handlers it replaces on the same path (`iap_dispatch` plus the read handler with its 60 + 64 byte buffers) use well over 200, so it
  does not deepen the worst case.
* **On the hardware:** after flashing, the full 128 KB read-back (thousands of read commands through the pass-through path) was correct; `81 05 B0 00` on the idle dongle returned the expected frame 30 of 30 times (level 0, no pad);
  with the pad linked it returned 100 five of five times (pad fully charged). A normal read after 30 queries still worked.

## What is not checked

* That the value follows the real level while discharging (in progress), and its accuracy against Bluetooth.
* Behaviour right at the moment a pad links or drops (the RF frame keeps its last values; an idle dongle reports 0 only because no frame was ever received).
* Other dongle firmware versions: the hook addresses and stock bytes are for **v1.03** and the build script refuses anything else.

## Detecting the patch

A client can tell a patched dongle without guessing: read 8 bytes at flash `0x8368` with the read command. On stock firmware they are zero; on a patched one they are `30 65 04 EC 23 48 81 AB` (the shim's first instructions).
BatteryHub's driver does exactly that before it sends `B0` ([docs/07](07-batteryhub.md)).
