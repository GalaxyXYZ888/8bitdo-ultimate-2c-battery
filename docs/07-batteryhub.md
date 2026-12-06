# 7. BatteryHub

[BatteryHub](https://github.com/ferloom/Wireless-Device-Battery-Monitor) (GPL-3.0) is a Windows tray and taskbar battery monitor. A driver change lets it read this pad's level on the 2C dongle. The change lives in that project, not here. Pull request: _(to be linked once opened)_.

Until it is merged, you can build BatteryHub yourself from the pull request's branch (Rust, `cargo build --release --locked --bins`) and run `target\release\batteryhub-taskbar.exe`.

## What the driver does

The change is in `src/drivers/eightbitdo.rs`. For each `2DC8:310A` vendor collection (`FF7A:0001`) it does the following:

1. Probe: read 8 bytes at flash `0x8368` with the updater's read command, which is read-only. The reply is `02 05 00 00 05 00 08 00 ... [14..17] = 68 83 00 00 ... [18..25] = the bytes`.
2. If the bytes are `30 65 04 EC 23 48 81 AB` (this project's shim), send `81 05 B0 00` and take byte 18 of the reply `02 05 00 00 B0 00 ...` as the level. A level of 1 to 100 counts, and 0 means the pad has not reported yet.
3. Otherwise (a stock dongle, a pad on its cable, anything else), send only the older Ultimate 2 read that the driver already used, and list the pad only if it answers.

So the new request is never sent to a device that is not running the patch, and unpatched users see one extra read that is answered at once. The probe and the reply parser have unit tests, and the whole library suite (710 tests) passes.

## Limits

* It only helps people who flash the community patches. Stock firmware gives no level over 2.4 GHz.
* The probe is still a command on the vendor (update) channel. It is the updater's read-only read, but it is a command, and the maintainer decides whether that is acceptable.
* It has been verified on one unit so far (see [docs/08](08-status.md)).
