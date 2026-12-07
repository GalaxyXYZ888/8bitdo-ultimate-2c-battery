# 8. Status: what is proven and what is not

Hardware: Ultimate 2C Wireless, Wukong Edition; pad 1.09, dongle 1.03; Windows 11. One unit.

## Proven on the hardware

| Claim | How |
|---|---|
| The full flash of the dongle and the pad can be read from Windows over the vendor channel | Both were dumped twice with identical hashes. Bank A equals the stock payload, bank B equals bank A, and the descriptor is unchanged. |
| This project's flash-stream generator equals the vendor updater's | Byte for byte against the captured streams (dongle 663/663, pad 1714/1714), offline. |
| The write path works from Windows | Stock images were re-flashed on both devices. All reports were acknowledged, and fresh dumps were identical to the backups. |
| The patched images flash and change only what they should | Post-flash dumps show 98 bytes changed per bank on the dongle and 37 on the pad. The bootloader, descriptor, calibration, signature and config were untouched. |
| The pad's bootloader can be driven from Windows | `3208` appears as an HID device. Version, read, erase, write and read-back verify worked on bank B, which was identical to the backup afterwards. |
| The new query works | `81 05 B0 00` returned the expected frame 30 of 30 times on the idle dongle (level 0) and 5 of 5 times on the linked dongle (level 100). |
| BatteryHub's driver finds it | Its one-shot poll lists the pad over the 2.4 GHz receiver at the same value, with the signature probe in front. |
| The value is live and matches the pad's own reading | See the discharge check below. |

### The discharge check

With the pad fully charged the query read 100. After about 1.5 hours of play the level had fallen steadily (98, then 87, then 86 at 00:42), and BatteryHub's tray entry followed it. The 86 came from the same query, polled with BatteryHub's one-shot tool.

Bluetooth was no help at first. With the pad switched to Bluetooth, Windows and BatteryHub both still showed 100 %. After a power cycle of the pad, a fresh Bluetooth read gave 86 % (at 00:52, ten minutes after the 2.4 GHz reading of 86). So the 2.4 GHz value agrees with a fresh Bluetooth read to within a point.

The stale 100 % looks like Windows holding the value it read when the pad connected, since it changed as soon as the pad reconnected. That is an inference from what was observed, not something checked in Windows' internals. Reading the pad's Bluetooth gamepad reports directly did not help either: in the mode tested they are 11 bytes and carry no battery field.

This is one comparison at one level (about 86 %), taken ten minutes apart, so it does not show how the two track across the whole range.

## Not yet proven

* Agreement with Bluetooth across the range. One point at about 86 % is all there is, and a second comparison at a lower level would help.
* Other units, other editions (the standard Ultimate 2C has different USB strings) and other firmware versions. The build script refuses other versions.
* The dongle's own bootloader path for recovery. The pad's was tested.
* The combination with upstream's XInput-relay dongle patch. Space is left for it, but it was not tried.
* Link and unlink edge cases. A stale value after the pad switches off is possible in principle, but in practice an unlinked dongle goes back to idle (`301C`) and stops answering on `310A`.
* Long-term effects. Nothing about wear or battery impact has been measured. The pad runs 37 more bytes of code, and the dongle answers one more request.

## Problems met in this project's own runs

No device was left unrecoverable. One tool bug, an erase request built with a nonsense length, was caught offline by the cross-check before it reached a device. Another, a tool that hung on a synchronous handle, had only ever sent read requests.

Please open an issue with your results, especially from a second unit or a different firmware.
