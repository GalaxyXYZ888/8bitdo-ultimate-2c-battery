# 5. How the devices were flashed

This is a record of the order I used to get from a stock pair to a battery level on Windows. Every step that wrote to a device had a read-only step in front of it, and anything that did not match what is described here was a reason to stop. No support is offered.

I used Windows 11 with PowerShell 5.1 and Python 3, WSL2 (Ubuntu) for the build step, the dongle and the pad, and a USB cable for the pad.

The devices must run the same firmware this was done with: dongle 1.03 and pad 1.09. The build script checks the update files it is given, and the flasher checks the device: it refuses to write unless the firmware read from it is exactly stock 1.03 / 1.09 or this project's patch of them.

The check is about firmware, not edition. This was done on a Wukong Edition, whose stock firmware was byte-identical to 8BitDo's generic Ultimate 2C Wireless update files, so a standard Ultimate 2C Wireless on these versions should pass it. Other editions have not been tried.

## 0. The vendor files

Both update files come with 8BitDo's Ultimate Software V2 (`Config\updateFile\*.dat`) or from 8BitDo's update service (see `NOTES.md` in [jgus-org/8bitdo-2c-re-flake](https://github.com/jgus-org/8bitdo-2c-re-flake)). These are the files:

| File | Size | md5 |
|---|---|---|
| dongle v1.03 | 40988 bytes | `594b337c3fed92bfa3c5e8e462a36fcd` |
| pad v1.09 | 74780 bytes | `b24d58a5b394c8480a44a6858959e80a` |

The patches are for exactly these versions. A device on an older version has to be updated with 8BitDo's own software first.

## 1. Building the patched payloads (Linux / WSL)

```bash
tools/linux/setup_tc32.sh                      # assembler, hash-pinned
tools/linux/build_patched_images.sh dongle-v1.03.dat pad-v1.09.dat out/
```

The script prints the md5 checks, asserts the stock bytes at every patched place, and writes `dongle_v103_{stock,patched}.bin` and `pad_v109_{stock,patched}.bin`. The patched payloads differ from stock in 98 bytes (dongle) and 37 bytes (pad). A fresh run gives these SHA-256 values:

* patched dongle payload: `985debe5aa556ef0d5a58402e2578b47062ad5eba536afb82213931096da7088`
* patched pad payload: `9987e46358acb0247f9c13649b1486fd617aaf8f4b0072cb269121a1d1756347`

## 2. Making the flash streams (Windows, offline)

```powershell
python tools\common\flashgen.py emit out\dongle_v103_stock.bin   stream_dongle_STOCK.txt
python tools\common\flashgen.py emit out\dongle_v103_patched.bin stream_dongle_PATCHED.txt
python tools\common\flashgen.py emit out\pad_v109_stock.bin      stream_pad_STOCK.txt   ctrl
python tools\common\flashgen.py emit out\pad_v109_patched.bin    stream_pad_PATCHED.txt ctrl
```

I also checked that the generator reproduces the vendor's own captured stream for the stock image. The capture files are in the `test/` folder of jgus-org's repository. `python tools\common\flashgen.py check out\dongle_v103_stock.bin dongle-v103-flash.tmpl` should print `MATCH`. For the pad, add `ctrl` and use the pad template.

## 3. Backing up both devices

See [docs/04](04-backup-and-recovery.md). I did not go further until each device had two identical dumps and the copies were somewhere safe.

## 4. The dongle

Only the dongle was plugged in. The pad was off and unplugged so that it would not link, and 8BitDo's software and every other program that talks to the controller were closed.

```powershell
# read-only: checks the firmware, finds the idle dongle (301C), reads ALL of its flash and requires it to equal your backup
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode preflight -Stream stream_dongle_STOCK.txt -Backup dongle-1.bin

# write test with no change: flash the dongle's own stock image back (a few minutes including the read-back)
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode flash -Execute -Stream stream_dongle_STOCK.txt -Backup dongle-1.bin -OutAfter dongle-after-stock.bin
```

The write test had to report that no sectors changed, with `dongle-after-stock.bin` hashing the same as `dongle-1.bin`. Only then did I flash the patched stream:

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode flash -Execute -Stream stream_dongle_PATCHED.txt -Backup dongle-1.bin -OutAfter dongle-after-patched.bin
```

Every report was acknowledged, and these sectors changed: `0x06000 0x08000 0x13000 0x15000` (98 bytes per bank). The bootloader, `0x12000`, `0x1E000` and `0x1F000` stayed byte-identical to the backup. Then I tested the new request. The dongle was idle, so the level was 0:

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\b0_query.ps1 -Which idle    # expect: 02 05 00 00 b0 00 ... level byte [18] = 0
```

## 5. The pad

The pad was on its cable (normal mode, no buttons held) with the dongle idle. The pattern was the same, with `-Target pad`: a preflight that compares all 512 KB with the pad backup, the stock re-flash as a write test, then the patched stream. After the patch these sectors had changed: `0x0C000 0x18000 0x46000 0x52000` (37 bytes per bank).

Before flashing the pad I tested the way back in case it failed to start: I put it into the bootloader, ran `boot_flash.ps1 -Mode plan`, then restored bank B from my own backup. [docs/04](04-backup-and-recovery.md) has that procedure.

## 6. Reading the level

With the cable unplugged and the pad switched on in its 2.4 GHz mode, it links and Windows shows the dongle as `310A`.

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\b0_query.ps1 -Which linked -Repeat 5
```

The reply is `02 05 00 00 b0 00 ...` with the percentage in byte 18. To compare it with the value Bluetooth reports for the same pad, power-cycle the pad in Bluetooth mode first: Windows can keep showing the level it read when the pad connected, and here it stayed at 100 % for over an hour of play. A difference of a few percent is normal.

## Undoing it

Flashing the stock streams again the same way, with the current state's dump as `-Backup`, puts the stock firmware back. The pad can also be restored through its bootloader.
