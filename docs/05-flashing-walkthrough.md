# 5. Walkthrough: from a stock pair to a battery level on Windows

Follow the steps in order. Every step that writes has a read-only step in front of it. Stop at the first thing that does not look as described and ask (open an issue) rather than pressing on.

**You need:** Windows 10/11 with PowerShell 5.1 and Python 3; Linux or WSL2 (Ubuntu) for the build step; the dongle and the pad; a USB cable for the pad; a way to keep two copies of your backups.
**You must have the same firmware as this was done with: dongle 1.03 and pad 1.09.** Anything else is refused by the build script.

## 0. Get the vendor files

Both update files come with 8BitDo's Ultimate Software V2 (`Config\updateFile\*.dat`) or from 8BitDo's update service (see upstream's `NOTES.md`). The expected files:

| File | Size | md5 |
|---|---|---|
| dongle v1.03 | 40988 bytes | `594b337c3fed92bfa3c5e8e462a36fcd` |
| pad v1.09 | 74780 bytes | `b24d58a5b394c8480a44a6858959e80a` |

Update your devices to those versions with 8BitDo's own software first if they are older (the pad and dongle patches are for exactly these).

## 1. Build the patched payloads (Linux / WSL)

```bash
tools/linux/setup_tc32.sh                      # assembler, hash-pinned
tools/linux/build_patched_images.sh dongle-v1.03.dat pad-v1.09.dat out/
```

It prints the md5 checks, asserts the stock bytes at every patched place, and writes `dongle_v103_{stock,patched}.bin` and `pad_v109_{stock,patched}.bin` (98 and 37 bytes differ from stock).
On a fresh run the SHA-256 of the patched dongle payload is `985debe5aa556ef0d5a58402e2578b47062ad5eba536afb82213931096da7088` and of the patched pad payload `9987e46358acb0247f9c13649b1486fd617aaf8f4b0072cb269121a1d1756347`.

## 2. Make the flash streams (Windows, offline)

```powershell
python tools\common\flashgen.py emit out\dongle_v103_stock.bin   stream_dongle_STOCK.txt
python tools\common\flashgen.py emit out\dongle_v103_patched.bin stream_dongle_PATCHED.txt
python tools\common\flashgen.py emit out\pad_v109_stock.bin      stream_pad_STOCK.txt   ctrl
python tools\common\flashgen.py emit out\pad_v109_patched.bin    stream_pad_PATCHED.txt ctrl
```

Optional but worth it: check that your generator reproduces the vendor's own captured stream for the stock image (the capture files are in upstream's `test/` folder):
`python tools\common\flashgen.py check out\dongle_v103_stock.bin dongle-v103-flash.tmpl` should print `MATCH` (add `ctrl` and the pad template for the pad).

## 3. Back up both devices

See [docs/04](04-backup-and-recovery.md). Do not continue until each has two identical dumps and you have copied them somewhere safe.

## 4. The dongle

Only the dongle plugged in, the pad **off and unplugged** (so it does not link), BatteryHub and other 8BitDo software closed.

```powershell
# read-only: finds the idle dongle (301C), checks it is a dongle, reads ALL of its flash and requires it to equal your backup
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode preflight -Stream stream_dongle_STOCK.txt -Backup dongle-1.bin

# write test with no change: flash the dongle's own stock image back (a few minutes including the read-back)
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode flash -Execute -Stream stream_dongle_STOCK.txt -Backup dongle-1.bin -OutAfter dongle-after-stock.bin
```

The result must say that **no sectors changed** and `dongle-after-stock.bin` must hash like `dongle-1.bin`. Then the real one:

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\flash_dev.ps1 -Target dongle -Mode flash -Execute -Stream stream_dongle_PATCHED.txt -Backup dongle-1.bin -OutAfter dongle-after-patched.bin
```

Expected: every report acknowledged; sectors changed `0x06000 0x08000 0x13000 0x15000` (98 bytes per bank); the bootloader, `0x12000`, `0x1E000` and `0x1F000` byte-identical to the backup. Test the new request (idle dongle, so level 0):

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\b0_query.ps1 -Which idle    # expect: 02 05 00 00 b0 00 ... level byte [18] = 0
```

## 5. The pad

Pad on its **cable** (normal mode, no buttons held), dongle idle. Same pattern with `-Target pad`: preflight (compares all 512 KB with your pad backup), the stock re-flash as a write test, then the patched stream. Expected sectors changed after the patch:
`0x0C000 0x18000 0x46000 0x52000` (37 bytes per bank). If a pad ever fails to start, see the bootloader restore in [docs/04](04-backup-and-recovery.md); you can test that path *before* the real flash by putting the pad into the bootloader and running
`boot_flash.ps1 -Mode plan`, then restoring bank B from your own backup.

## 6. Read the level

Unplug the cable, switch the pad on in its 2.4 GHz mode and wait for it to link; Windows then shows the dongle as `310A`.

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\b0_query.ps1 -Which linked -Repeat 5
```

You get `02 05 00 00 b0 00 ...` and the percentage in byte 18. Compare it with the value Bluetooth reports for the same pad; a few percent of difference is normal (BenStein1 saw 72 % against 70 %). A level that never moves is a sign of the wrong battery source (the original
upstream source reads a constant 99).

## Undoing it

Flash the stock streams again the same way (pass the current state's dump as `-Backup`), or use the bootloader restore for the pad.
