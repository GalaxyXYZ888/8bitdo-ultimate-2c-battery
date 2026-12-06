# 4. Backups and recovery

## Take a backup first, and check it

`tools/windows/dump_flash.ps1` reads the whole flash of a device over the vendor channel with the updater's read command. It can only build that one request; it has no write or erase code.

```powershell
# find the interface paths
powershell -ExecutionPolicy Bypass -File tools\windows\hidlist.ps1

# two reads: is it the device you think, and does it match the firmware you expect?
powershell -ExecutionPolicy Bypass -File tools\windows\dump_flash.ps1 -Mode check -Payload dongle_v103_stock.bin -Path '<path of the 301C or 310A FF7A interface>'

# the dump, twice (dongle: 131072 bytes; pad: 524288 bytes)
powershell -ExecutionPolicy Bypass -File tools\windows\dump_flash.ps1 -Mode full -Size 131072 -Out dongle-1.bin -Path '<path>'
powershell -ExecutionPolicy Bypass -File tools\windows\dump_flash.ps1 -Mode full -Size 131072 -Out dongle-2.bin -Path '<path>'
```

A good backup satisfies all of these (this is how the dumps in this project were verified):

* the two dumps have the **same SHA-256**;
* bank A (`0x6000`) equals the stock payload you built from, and bank B equals bank A (dongle: `0x13000`; pad: `0x40000`);
* the dongle's OTA descriptor at `0x12000` has length 0 (offset `0x0C` holds the version, `0x30` a CRC);
* the dongle's `0x1E000` and `0x1F000` and the pad's `0x73000-0x7F000` are not blank (they hold the per-chip data; a blank `0x7F000` on a pad can be normal).

Store the files read-only and **copy them somewhere else**. They contain your devices' calibration, MAC and keys: do not publish them.

A dump takes about 20-40 seconds. Close any program that talks to the controller (BatteryHub, 8BitDo's software) while you do it.

## Recovery

### Application mode still works (the normal case)

If a flashed image misbehaves but the device still enumerates, flash the stock stream again with the same tool, passing the *current* state's dump as `-Backup` (the preflight compares against whatever file you give it):

```powershell
python tools\common\flashgen.py emit dongle_v103_stock.bin stream_dongle_STOCK.txt
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode flash -Execute -Stream stream_dongle_STOCK.txt -Backup dongle-after-patched.bin -OutAfter dongle-reverted.bin
```

The dongle patch only changes behaviour for the request `81 05 B0 00`; everything else, including the update commands, takes the original path, so the updater stays usable even if the new query were broken.

### The pad does not start (it shows up as `3208`, or does not enumerate at all)

The bootloader survives a bad application. Hold **L1 + R1** while plugging the pad in; it appears as `2DC8:3208`. `tools/windows/boot_flash.ps1` restores a region from your backup (erase, write, read back, compare):

```powershell
# read-only: identifies the device and says how many bytes differ from the backup
powershell -ExecutionPolicy Bypass -File tools\windows\boot_flash.ps1 -Kind pad -Backup pad-1.bin -Addr 0x6000 -Len 0x12400 -Mode plan
# then, if you mean it:
powershell -ExecutionPolicy Bypass -File tools\windows\boot_flash.ps1 -Kind pad -Backup pad-1.bin -Addr 0x6000 -Len 0x12400 -Mode restore -Execute
```

Hard limits in the tool: it refuses the bootloader (`0x0-0x6000`), the pad's `0x73000+` data, the dongle's `0x1E000` / `0x1F000`, any backup file of the wrong size, a boot type that does not match `-Kind`, and unaligned addresses. The pad path
(version, read, erase, write, verify on bank B) was **checked on a real pad**. The dongle path is the same code but **has not been run on a real dongle's bootloader**, and I do not know how to put an idle dongle into its bootloader on purpose
(it lands there by itself when its application fails to start); upstream documents a recovery recipe in `findings/dongle-recovery-and-anti-clone.md`.

### What cannot be recovered from a backup of another unit

`0x1E000` (calibration) and `0x1F000` (the anti-clone signature) are tied to the chip. Restoring *your own* dump is fine. Writing another unit's values is not: a wrong signature leaves the dongle in its bootloader. The
tools never write those sectors. If you have lost yours, upstream explains how the signature can be recomputed for the chip (`findings/dongle-recovery-and-anti-clone.md`).
