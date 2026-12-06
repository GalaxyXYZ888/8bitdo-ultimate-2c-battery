# 8. Status: what is proven, what is not

Hardware: Ultimate 2C Wireless, **Wukong Edition**; pad 1.09, dongle 1.03; Windows 11. One unit.

## Proven on the hardware

| Claim | How |
|---|---|
| The dongle's and pad's full flash can be read from Windows over the vendor channel | dumped both twice; hashes identical; bank A equals the stock payload, bank B equals bank A, descriptor unchanged |
| My flash-stream generator equals the vendor updater's | byte for byte against the captured streams (dongle 663/663, pad 1714/1714), offline |
| The write path works from Windows, with no change | stock images re-flashed on both devices; all reports acknowledged; fresh dumps identical to the backups |
| The patched images flash and change only what they should | post-flash dumps: 98 bytes changed per bank on the dongle, 37 on the pad; bootloader, descriptor, calibration, signature and config untouched |
| The pad's bootloader can be driven from Windows | `3208` as HID; version, read, erase, write and read-back verify on bank B, identical to the backup afterwards |
| The new query works | `81 05 B0 00` returns the expected frame: 30/30 on the idle dongle (level 0); 5/5 on the linked dongle (level 100) |
| BatteryHub's driver finds it | its one-shot poll lists the pad over the 2.4 GHz receiver at the same value, with the signature probe in front |

## Not yet proven

* **That the value is live.** The first reading was 100 % with the pad on charge. The level must drop while the pad is used and track Bluetooth to within a few percent. This is being tested; this file will be updated.
* **Other units**, other editions (the standard Ultimate 2C has different USB strings), other firmware versions (the build refuses them).
* **The dongle's own bootloader path** for recovery (the pad's was tested).
* **Combination with upstream's XInput-relay dongle patch.** Space is left for it; not tried.
* **Link / unlink edge cases**: a stale value after the pad switches off is possible in principle; in practice an unlinked dongle goes back to idle (`301C`) and stops answering on `310A`.
* **Long-term:** nothing about wear or battery impact has been measured. The pad runs 37 more bytes of code; the dongle answers one more request.

## Safety record of this project's own runs

No device was left unrecoverable. One tool bug (an erase request built with a nonsense length) was caught offline by the cross-check before it reached a device; another (a tool that hung on a synchronous handle) only ever sent read requests.

Please open an issue with your results, especially a second unit or a different firmware.
