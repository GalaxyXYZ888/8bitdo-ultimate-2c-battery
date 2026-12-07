# Windows flasher for the 8BitDo Ultimate 2C app-IAP, two targets:
#   -Target dongle : IDLE dongle 2DC8:301C (vendor page FFA0), 128 KB flash, image 0xA000, writable window 0x7000
#   -Target pad    : pad ON ITS CABLE 2DC8:310A (vendor page FF7A), 512 KB flash, image 0x12400, whole image writable
# Default mode is READ-ONLY. Writing needs  -Mode flash -Execute.
# It refuses any device whose application is not exactly stock dongle 1.03 / pad 1.09 or this project's patched build of them.
#
#   -Mode preflight : reads only. Checks the firmware in -Backup (see above), then finds exactly one matching device, checks its kind, dumps the whole flash and requires it to equal
#                     -Backup byte for byte, validates every report of -Stream. Sends nothing that writes.
#   -Mode flash -Execute : preflight, then sends the stream, aborts at the first missing ACK (before finalize the old bank stays active),
#                     waits for the device to return, dumps it to -OutAfter and lists the 4 KB sectors that changed versus the backup.
param(
  [Parameter(Mandatory=$true)][ValidateSet('dongle','pad')][string]$Target,
  [ValidateSet('preflight','flash')][string]$Mode = 'preflight',
  [Parameter(Mandatory=$true)][string]$Stream,
  [Parameter(Mandatory=$true)][string]$Backup,
  [string]$OutAfter = '',
  [string]$Path = '',
  [switch]$Execute
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Threading.Tasks;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;
public class Dev {
  [StructLayout(LayoutKind.Sequential)] public struct GUID { public uint a; public ushort b, c; [MarshalAs(UnmanagedType.ByValArray, SizeConst=8)] public byte[] d; }
  [StructLayout(LayoutKind.Sequential)] public struct DIDATA { public int cb; public GUID g; public int flags; public IntPtr r; }
  [StructLayout(LayoutKind.Sequential)] public struct CAPS { public ushort Usage, UsagePage, InLen, OutLen, FeatLen; [MarshalAs(UnmanagedType.ByValArray, SizeConst=17)] public ushort[] res; public ushort a,b,c,d,e,f,g,h,i,j; }
  [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out GUID g);
  [DllImport("hid.dll")] static extern bool HidD_GetPreparsedData(SafeFileHandle h, out IntPtr p);
  [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr p);
  [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr p, out CAPS c);
  [DllImport("setupapi.dll")] static extern IntPtr SetupDiGetClassDevs(ref GUID g, IntPtr e, IntPtr h, int f);
  [DllImport("setupapi.dll")] static extern bool SetupDiEnumDeviceInterfaces(IntPtr s, IntPtr i, ref GUID g, int idx, ref DIDATA d);
  [DllImport("setupapi.dll", CharSet=CharSet.Auto)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr s, ref DIDATA d, IntPtr det, int sz, out int req, IntPtr i);
  [DllImport("kernel32.dll", CharSet=CharSet.Auto, SetLastError=true)] static extern SafeFileHandle CreateFile(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);

  // Exactly one interface with this id fragment (e.g. "vid_2dc8&pid_301c"), vendor page + usage 1, 64-byte in/out.
  public static string Find(string idPart, int page) {
    GUID g; HidD_GetHidGuid(out g);
    IntPtr s = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, 0x12);
    var found = new List<string>();
    for (int i=0;;i++) {
      var d = new DIDATA(); d.cb = Marshal.SizeOf(typeof(DIDATA));
      if (!SetupDiEnumDeviceInterfaces(s, IntPtr.Zero, ref g, i, ref d)) break;
      int req; SetupDiGetDeviceInterfaceDetail(s, ref d, IntPtr.Zero, 0, out req, IntPtr.Zero);
      IntPtr buf = Marshal.AllocHGlobal(req); Marshal.WriteInt32(buf, IntPtr.Size==8?8:6);
      if (SetupDiGetDeviceInterfaceDetail(s, ref d, buf, req, out req, IntPtr.Zero)) {
        string p = Marshal.PtrToStringAuto(new IntPtr(buf.ToInt64()+4));
        if (p.ToLower().Contains(idPart)) {
          var h = CreateFile(p, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
          if (!h.IsInvalid) {
            IntPtr pp;
            if (HidD_GetPreparsedData(h, out pp)) { CAPS c; HidP_GetCaps(pp, out c); HidD_FreePreparsedData(pp);
              if (c.UsagePage == page && c.Usage == 1 && c.InLen == 64 && c.OutLen == 64) found.Add(p); }
            h.Close();
          }
        }
      }
      Marshal.FreeHGlobal(buf);
    }
    if (found.Count != 1) throw new Exception("expected exactly one " + idPart + " vendor interface, found " + found.Count);
    return found[0];
  }

  FileStream fs; Task<int> pend; byte[] rbuf;
  public Dev(string path) {
    var h = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero);   // overlapped, so a pending read never blocks a write
    if (h.IsInvalid) throw new Exception("open failed err=" + Marshal.GetLastWin32Error());
    fs = new FileStream(h, FileAccess.ReadWrite, 64, true);
  }
  public byte[] Read(int ms) {
    if (pend == null) { rbuf = new byte[64]; pend = fs.ReadAsync(rbuf, 0, 64); }
    if (!pend.Wait(ms)) return null;
    pend = null; return rbuf;
  }
  public int Drained;
  public void Drain() { Drained = 0; while (Drained < 8 && Read(15) != null) Drained++; }
  public void Write(byte[] r) { if (r.Length != 64) throw new Exception("report must be 64 bytes"); fs.Write(r, 0, 64); fs.Flush(); }

  // Flash read: 81 05 05 00 .. len@6 .. addr@14. Reply echoes len+addr, data at [18..]. Stale replies can never match another address.
  public byte[] ReadFlash(uint addr, int len) {
    var q = new byte[64]; q[0]=0x81; q[1]=5; q[2]=5; q[6]=(byte)len; q[7]=(byte)(len>>8);
    q[14]=(byte)addr; q[15]=(byte)(addr>>8); q[16]=(byte)(addr>>16); q[17]=(byte)(addr>>24);
    for (int attempt=0; attempt<3; attempt++) {
      if (attempt > 0) Drain();
      Write(q);
      var end = DateTime.Now.AddMilliseconds(1000);
      while (DateTime.Now < end) {
        var r = Read(Math.Max(1,(int)(end-DateTime.Now).TotalMilliseconds)); if (r == null) break;
        if (r[0]==2 && r[1]==5 && r[2]==0 && r[3]==0 && r[4]==5 && r[5]==0 && r[6]==q[6] && r[7]==q[7] && r[14]==q[14] && r[15]==q[15] && r[16]==q[16] && r[17]==q[17]) {
          var d = new byte[len]; Array.Copy(r, 18, d, 0, len); return d;
        }
      }
    }
    throw new Exception("no read reply at 0x" + addr.ToString("x"));
  }
  public byte[] DumpFlash(int size, Action<int> progress) {
    var all = new byte[size]; Drain();
    for (int a = 0; a < size; a += 46) { var d = ReadFlash((uint)a, Math.Min(46, size - a)); Array.Copy(d, 0, all, a, d.Length); if (progress != null && (a % 0x10000) < 46) progress(a); }
    return all;
  }
}
"@

# ---- target profile ---------------------------------------------------------------------------------------------------------------
if ($Target -eq 'dongle') { $P = @{ id='vid_2dc8&pid_301c'; page=0xFFA0; size=131072; image=0xA000; window=0x7000; version=0x67; reports=663; kindBlank=$true; name='dongle 1.03'
  stock='15caaa7c705629c768dc7c22417abf047cb06b499376c5c8b8fe14c0f606028c'; patched='985debe5aa556ef0d5a58402e2578b47062ad5eba536afb82213931096da7088' } }
else                      { $P = @{ id='vid_2dc8&pid_310a'; page=0xFF7A; size=524288; image=0x12400; window=0x12400; version=0x6D; reports=1714; kindBlank=$false; name='pad 1.09'
  stock='dfd443c77f831008aa453ee2c1c9cb6871c36f8947c548e61d4387fba0a9da70'; patched='9987e46358acb0247f9c13649b1486fd617aaf8f4b0072cb269121a1d1756347' } }
function HexShort($b, $n) { ($b[0..($n-1)] | ForEach-Object { $_.ToString('x2') }) -join '' }

# ---- stream validation -------------------------------------------------------------------------------------------------------------
$lines = Get-Content $Stream | Where-Object { $_.Trim() -ne '' }
$reports = foreach ($l in $lines) {
  $b = New-Object byte[] 64
  if ($l.Trim().Length -ne 128) { throw "bad stream line length" }
  for ($i=0; $i -lt 64; $i++) { $b[$i] = [Convert]::ToByte($l.Trim().Substring(2*$i, 2), 16) }
  ,$b
}
$allowed = @(0x00,0xC1,0xC3,0x04,0x03,0xC4,0x07)
$idxC4 = -1; $idx07 = -1
for ($i=0; $i -lt $reports.Count; $i++) {
  $r = $reports[$i]
  if ($r[0] -ne 0x81 -or $r[1] -ne 0x05) { throw "report $i : bad magic" }
  if ($allowed -notcontains $r[2]) { throw ("report {0}: command 0x{1:x2} not allowed" -f $i, $r[2]) }
  $a = [BitConverter]::ToUInt32($r, 14)
  if ($r[2] -eq 0x03) { $len = $r[6] + 256*$r[7]; if ($len -lt 1 -or $len -gt 46 -or ($a + $len) -gt $P.window) { throw "report $i : data write outside the writable window" } }
  if ($r[2] -eq 0x04 -and $a -ge $P.window) { throw "report $i : begin-sector outside window" }
  if ($r[2] -eq 0xC3) { $ea = [BitConverter]::ToUInt32($r, 18); $el = [BitConverter]::ToUInt32($r, 22); if ($ea -ge $P.image -or $el -gt 0x1000 -or ($ea+$el) -gt $P.image) { throw "report $i : c3 range outside image" } }
  if ($r[2] -eq 0xC4) { $idxC4 = $i; if ([BitConverter]::ToUInt32($r, 18) -ne $P.image -or [BitConverter]::ToUInt32($r, 22) -ne $P.version) { throw "c4 total/version mismatch" } }
  if ($r[2] -eq 0x07) { $idx07 = $i }
}
if ($reports.Count -ne $P.reports -or $idxC4 -lt 0 -or $idx07 -ne $idxC4 + 1) { throw "stream shape unexpected (count=$($reports.Count), c4=$idxC4, 07=$idx07)" }
$streamHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes(($lines -join "`n") + "`n"))).Replace('-','').ToLower()
Write-Host "stream OK ($Target): $($reports.Count) reports, finalize at #$idxC4, reset at #$idx07, text sha256 $streamHash"

# ---- firmware check (offline, before any device is opened) --------------------------------------------------------------------------
# The application in the backup must be exactly the firmware these images are made for, stock or patched. The preflight below then
# requires the live device to equal the backup, so this covers the device too. Only SHA-256 values are stored here, no firmware.
$bk = [IO.File]::ReadAllBytes($Backup)
if ($bk.Length -ne $P.size) { throw "backup must be $($P.size) bytes" }
$appHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bk, 0x6000, $P.image)).Replace('-','').ToLower()
if     ($appHash -eq $P.stock)   { Write-Host "firmware check: stock $($P.name)" }
elseif ($appHash -eq $P.patched) { Write-Host "firmware check: patched $($P.name)" }
else { throw "FIRMWARE CHECK FAILED: the application at 0x6000 is neither stock $($P.name) nor this project's patch of it (sha256 $appHash). Nothing was written. Do not flash this device with these images." }

# ---- device preflight (reads only) -------------------------------------------------------------------------------------------------
if (-not $Path) { $Path = [Dev]::Find($P.id, $P.page) }
Write-Host "device: $Path"
$dev = New-Object Dev($Path)
$head = $dev.ReadFlash(0x6000, 32); $k10 = $dev.ReadFlash(0x10000, 32)
if ((HexShort $head 32) -ne (HexShort $bk[0x6000..0x601F] 32)) { throw "0x6000 head differs from the backup: wrong device or already modified" }
$isBlank = (($k10 | Where-Object { $_ -ne 0xFF }).Count -eq 0)
if ($isBlank -ne $P.kindBlank) { throw "device kind mismatch: 0x10000 blank=$isBlank but target is '$Target' - refusing (a linked dongle looks like a pad!)" }
Write-Host "reading the whole flash to compare with the backup..."
$t0 = Get-Date
$live = $dev.DumpFlash($P.size, [Action[int]]{ param($a) Write-Host ("  0x{0:x5}" -f $a) })
for ($i=0; $i -lt $live.Length; $i++) { if ($live[$i] -ne $bk[$i]) { throw ("live flash differs from backup at 0x{0:x} - refusing" -f $i) } }
Write-Host ("PREFLIGHT OK: the {0} is byte-identical to the backup ({1} s)." -f $Target, [int]((Get-Date) - $t0).TotalSeconds) -ForegroundColor Green
if ($Mode -eq 'preflight') { Write-Host "preflight only; nothing was written."; exit 0 }
if (-not $Execute) { throw "-Mode flash needs -Execute" }
if (-not $OutAfter) { throw "-OutAfter required for flash" }

# ---- flash ---------------------------------------------------------------------------------------------------------------------------
Write-Host "FLASHING $($reports.Count) reports - DO NOT UNPLUG" -ForegroundColor Yellow
$ok = 0
for ($i=0; $i -lt $reports.Count; $i++) {
  $r = $reports[$i]
  if ($i -gt $idx07) { break }   # after the reset command nothing more is sent
  $ack = $null
  $tries = if ($r[2] -eq 0x00 -or $r[2] -eq 0xC1) { 5 } else { 1 }   # session pings may need repeating; data/erase commands are never resent
  for ($try=0; $try -lt $tries -and $ack -eq $null; $try++) {
    $dev.Drain()
    try { $dev.Write($r) } catch { if ($i -ge $idx07) { Write-Host "write ended at #$i (device reset): $($_.Exception.Message)"; $ack = 'reset'; break } else { throw } }
    for ($t=0; $t -lt 4 -and $ack -eq $null; $t++) { $x = $dev.Read(800); if ($x -ne $null -and $x[0] -eq 2 -and ($x[1] -eq 5 -or $x[1] -eq 0x22)) { $ack = $x } }
  }
  if ($ack -eq $null -and $i -lt $idx07) {
    if ($i -lt $idxC4) { throw ("NO ACK for report #{0} (cmd 0x{1:x2}) before finalize: stopped. Nothing was activated; old bank stays active." -f $i, $r[2]) }
    throw ("NO ACK for report #{0} (cmd 0x{1:x2}) at/after finalize - STOP, do not unplug, see docs/04-backup-and-recovery.md" -f $i, $r[2])
  }
  $ok++
  if ($i % 100 -eq 0) { Write-Host "  #$i / $($reports.Count) acked=$ok" }
}
Write-Host "stream sent; waiting for the device to reboot..."
Start-Sleep -Seconds 8
$p2 = $null
for ($w=0; $w -lt 30 -and -not $p2; $w++) { try { $p2 = [Dev]::Find($P.id, $P.page) } catch { Start-Sleep -Seconds 2 } }
if (-not $p2) { throw "device did not come back within the wait - check Device Manager (bootloader 3208?) and see docs/04-backup-and-recovery.md" }
$dev2 = New-Object Dev($p2)
$after = $dev2.DumpFlash($P.size, $null)
[IO.File]::WriteAllBytes($OutAfter, $after)
$changed = @()
for ($s=0; $s -lt $P.size; $s += 4096) { for ($k=$s; $k -lt $s+4096; $k++) { if ($after[$k] -ne $bk[$k]) { $changed += ('0x{0:x5}' -f $s); break } } }
Write-Host "sectors changed versus backup: $($changed -join ' ')"
Write-Host "saved $OutAfter"
