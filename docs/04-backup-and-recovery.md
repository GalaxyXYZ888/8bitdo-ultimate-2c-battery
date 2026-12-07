# 4. Backups and recovery

## Back up first, and check the backup

`tools/windows/dump_flash.ps1` reads the whole flash of a device over the vendor channel with the updater's read command. It can build only that one request and has no write or erase code.

```powershell
# find the interface paths
powershell -ExecutionPolicy Bypass -File tools\windows\hidlist.ps1

# two reads: is it the device you think, and does it match the firmware you expect?
powershell -ExecutionPolicy Bypass -File tools\windows\dump_flash.ps1 -Mode check -Payload dongle_v103_stock.bin -Path '<path of the 301C or 310A FF7A interface>'

# the dump, twice (dongle: 131072 bytes; pad: 524288 bytes)
powershell -ExecutionPolicy Bypass -File tools\windows\dump_flash.ps1 -Mode full -Size 131072 -Out dongle-1.bin -Path '<path>'
powershell -ExecutionPolicy Bypass -File tools\windows\dump_flash.ps1 -Mode full -Size 131072 -Out dongle-2.bin -Path '<path>'
```

A good backup meets all of these. They are the checks the dumps in this project passed.

* The two dumps have the same SHA-256.
* Bank A (`0x6000`) equals the stock payload you built from, and bank B equals bank A (dongle: `0x13000`; pad: `0x40000`).
* On the dongle, the OTA descriptor at `0x12000` has a pending-update length of 0 (the 32-bit value at offset `0x20`).
* The dongle's `0x1E000` and `0x1F000` and the pad's `0x73000-0x7F000` are not blank, since they hold the per-chip data. A blank `0x7F000` on a pad can be normal.

Store the files read-only and copy them somewhere else. They contain your devices' calibration, MAC and keys, so do not publish them.

A dump takes about 20 to 40 seconds. Close any program that talks to the controller (8BitDo's software, a battery monitor) while you do it.

## Recovery

### The application still works

If a flashed image misbehaves but the device still enumerates, flash the stock stream again with the same tool. Pass the dump of the current state as `-Backup`, because the preflight compares against whatever file you give it:

```powershell
python tools\common\flashgen.py emit dongle_v103_stock.bin stream_dongle_STOCK.txt
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode flash -Execute -Stream stream_dongle_STOCK.txt -Backup dongle-after-patched.bin -OutAfter dongle-reverted.bin
```

The dongle patch changes behavior only for the request `81 05 B0 00`. Everything else, including the update commands, takes the original path, so the updater keeps working even if the new query misbehaves.

### The pad does not start

A pad that does not start either shows up as `3208` or does not enumerate at all. The bootloader survives a bad application. Hold L1 + R1 while plugging the pad in, and it appears as `2DC8:3208`. `tools/windows/boot_flash.ps1` then restores a region from your backup (erase, write, read back, compare):

```powershell
# read-only: identifies the device and says how many bytes differ from the backup
powershell -ExecutionPolicy Bypass -File tools\windows\boot_flash.ps1 -Kind pad -Backup pad-1.bin -Addr 0x6000 -Len 0x12400 -Mode plan
# then, if you mean it:
powershell -ExecutionPolicy Bypass -File tools\windows\boot_flash.ps1 -Kind pad -Backup pad-1.bin -Addr 0x6000 -Len 0x12400 -Mode restore -Execute
```

The tool has hard limits. It refuses the bootloader (`0x0-0x6000`), the pad's `0x73000+` data, the dongle's `0x1E000` and `0x1F000`, any backup file of the wrong size, a boot type that does not match `-Kind`, and unaligned addresses.

The pad path (version, read, erase, write and verify on bank B) was checked on a real pad. The dongle path is the same code but has not been run on a real dongle's bootloader. It is also not known how to put an idle dongle into its bootloader on purpose; it lands there by itself when its application fails to start. [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake) documents a recovery recipe in `findings/dongle-recovery-and-anti-clone.md`.

### Data that cannot come from another unit

`0x1E000` (calibration) and `0x1F000` (the anti-clone signature) are tied to the chip. Restoring your own dump is fine. Writing another unit's values is not, because a wrong signature leaves the dongle in its bootloader. The tools never write those sectors. If you have lost yours, jgus-org's project explains how the signature can be recomputed for the chip (`findings/dongle-recovery-and-anti-clone.md`).
