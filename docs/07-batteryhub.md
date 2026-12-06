# 7. BatteryHub

[BatteryHub](https://github.com/ferloom/Wireless-Device-Battery-Monitor) (GPL-3.0) is a Windows tray / taskbar battery monitor. A driver change makes it read this pad's level on the 2C dongle. It lives in that project, not here:
**pull request: _(to be linked once opened)_**. Until it is merged you can build BatteryHub yourself from the branch (Rust, `cargo build --release --locked --bins`) and run `target\release\batteryhub-taskbar.exe`.

## What the driver does (`src/drivers/eightbitdo.rs`)

For each `2DC8:310A` vendor collection (`FF7A:0001`):

1. **Probe**: read 8 bytes at flash `0x8368` with the updater's read command (read-only). Reply `02 05 00 00 05 00 08 00 ... [14..17] = 68 83 00 00 ... [18..25] = the bytes`.
2. If they are `30 65 04 EC 23 48 81 AB` (this project's shim): send `81 05 B0 00` and take byte 18 of `02 05 00 00 B0 00 ...` as the level (1-100; 0 means "the pad has not reported").
3. Otherwise (stock dongle, a pad on its cable, anything else) send only the older Ultimate 2 read the driver already used, and list the pad only if it answers.

So the new request is **never sent to a device that is not running the patch**, and unpatched users see one extra read answered immediately. There is a unit test for the probe and the reply parser; the whole library suite (710 tests) passes.

## Honest limits

* It only helps people who flash the community patches. Stock firmware gives no level over 2.4 GHz.
* The probe is still a command on the vendor (update) channel. It is the updater's read-only read, but it is a command; the maintainer decides whether that is acceptable.
* Verified on one unit so far (see [docs/08](08-status.md)).
