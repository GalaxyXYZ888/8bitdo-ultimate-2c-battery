# 6. Windows HID notes

Things that cost time while building the tools.

## Reports and report ids

* The vendor interfaces `FF7A:0001` (linked dongle, pad on cable) and `FFA0:0001` (idle dongle) report `in = out = 64` in `HidP_GetCaps`. That count includes the report-id byte, so the first byte of the 64 is the id (`0x81` for requests, `0x02` for replies), which is also the first byte of the updater frame. A `WriteFile` of those 64 bytes and a `ReadFile` of 64 bytes is all it takes.
* The bootloader interface (`3208`, page `0x008C`) reports `65 / 65`. It has no report id, so Windows wants a leading `00` byte before the 64-byte frame and puts one in front of every reply (frame byte *n* is buffer byte *n + 1*).
* A linked dongle and a pad on its cable both enumerate as `2DC8:310A`. Read flash `0x10000` before doing anything that depends on knowing which one it is.

## Overlapped I/O

Open the handle with `FILE_FLAG_OVERLAPPED`, and create the `FileStream` with `isAsync: true`. With a synchronous handle, a pending `ReadFile` blocks every `WriteFile` on the same handle, so a "drain old reports first" step deadlocks.

Keep one outstanding read at a time and reuse it after a timeout. A second `ReadAsync` queued behind an abandoned one loses the reply.

## Reading fast

Do not flush before every request. Replies carry the length and address that were asked for, so a stale reply can never be mistaken for the current one. Dropping the per-read flush turned a 129 s full-flash comparison into 23 s.

## Replies echo length and address, not your tag

The updater overwrites the param field with the command, so a request tag does not come back. Match on the echoed length (`[6..7]`) and address (`[14..17]`).

## PowerShell traps

* Variable names are case-insensitive. A script variable `$addr` overwrote the `[string]$Addr` parameter and silently turned an address into text, and the reports built from it were wrong (an erase of a nonsense length). It was caught only because the generated reports are compared with an independent Python implementation (`tools/common/ref_boot.py`). Cross-check anything that can write.
* Hex literals above `0x7FFFFFFF` are negative `Int32` in Windows PowerShell 5.1, so a mask such as `-bnot 0xFFF` misbehaves. Use `[uint32]` and `[uint64]` arithmetic.
* `Start-Sleep` loops and one-line `Out-String` buffering can make a working script look hung. Print progress as it happens.

## Other programs

8BitDo's own software, battery monitors and anything else that opens the vendor collection compete for the same channel, so close them before a dump or a flash. Reading the XInput interface at the same time (a game, a controller test page) should be fine, because it is a separate interface, but that was not tested specifically.

## Power

Do not let the PC sleep and do not unplug anything during a flash. The tools stop at the first missing acknowledgement before the finalize command, when nothing has been activated yet. After finalize they tell you to leave everything connected.
