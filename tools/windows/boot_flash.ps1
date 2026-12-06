# Boot-mode (2DC8:3208) restore tool for the 8BitDo Ultimate 2C pad / dongle: erase + write + read-back verify of an APP region from a backup file.
# Protocol per upstream flash2c.py (_boot): 64-byte frame [0]=5 [1..2]=cmd [5..6]=datalen [7..8]=crc16 [9..12]=param4 [13..16]=addr [17..]=data,
# Windows prepends the 0x00 report-id byte. cmd 8 = version, 5 = read, 4 = erase (param4 = size rounded to 4 KB), 3 = write (<=46 B blocks).
#
#   -Mode plan    (default) : reads only. Identifies the device (version type), reads the target region and says how many bytes differ from the backup.
#   -Mode restore -Execute  : erases the region, writes it from the backup, reads it back and compares. Re-runnable (idempotent).
# Hard limits (cannot be overridden): never the bootloader (0x0-0x6000) and never the per-chip sectors (dongle 0x1e000/0x1f000, pad 0x73000+).
#   pad    : only 0x6000..0x18400 (bank A) and 0x40000..0x52400 (bank B)          expected boot type 0x301B, backup 524288 bytes
#   dongle : only 0x6000..0x10000 (bank A) and 0x12000..0x1D000 (descriptor+B)    expected boot type 0x301C, backup 131072 bytes
param(
  [Parameter(Mandatory=$true)][ValidateSet('pad','dongle')][string]$Kind,
  [Parameter(Mandatory=$true)][string]$Backup,
  [Parameter(Mandatory=$true)][string]$Addr,        # e.g. 0x6000
  [Parameter(Mandatory=$true)][string]$Len,         # e.g. 0x12400
  [ValidateSet('plan','restore')][string]$Mode = 'plan',
  [switch]$Execute,
  [switch]$DumpReports                              # offline: print a hash of every report that would be sent (no device needed)
)
$ErrorActionPreference = 'Stop'
$addrN = [Convert]::ToUInt32($Addr, 16); $lenN = [Convert]::ToUInt32($Len, 16)
$prof = if ($Kind -eq 'pad') { @{ ranges=@(@(0x6000,0x18400),@(0x40000,0x52400)); type=0x301B; size=524288 } } else { @{ ranges=@(@(0x6000,0x10000),@(0x12000,0x1D000)); type=0x301C; size=131072 } }
$okRange = $false; foreach ($r in $prof.ranges) { if ($addrN -ge $r[0] -and ($addrN + $lenN) -le $r[1]) { $okRange = $true } }
if (-not $okRange) { throw ("region 0x{0:x}+0x{1:x} is outside the allowed $Kind app regions - refusing" -f $addrN, $lenN) }
if ($lenN -lt 1 -or ($addrN % 0x1000) -ne 0) { throw "address must be 4 KB aligned and length > 0" }
$bk = [IO.File]::ReadAllBytes($Backup)
if ($bk.Length -ne $prof.size) { throw "backup for '$Kind' must be $($prof.size) bytes (got $($bk.Length))" }
$src = New-Object byte[] $lenN; [Array]::Copy($bk, $addrN, $src, 0, $lenN)

function Crc16([byte[]]$d) { $c = 0xFFFF; foreach ($x in $d) { $c = $c -bxor $x; for ($i=0; $i -lt 8; $i++) { if ($c -band 1) { $c = ($c -shr 1) -bxor 0xA001 } else { $c = $c -shr 1 } } }; return ($c -band 0xFFFF) }
# one 65-byte Windows buffer (0x00 report id + 64-byte upstream frame)
function BootReq([int]$cmd, [uint32]$a, [uint32]$p4, [int]$dlen, [byte[]]$data, [int]$crc) {
  if (@(3,4,5,8) -notcontains $cmd) { throw "command $cmd not allowed" }
  $r = New-Object byte[] 65; $r[1] = 5
  $r[2] = $cmd -band 0xFF; $r[3] = ($cmd -shr 8) -band 0xFF
  $r[6] = $dlen -band 0xFF; $r[7] = ($dlen -shr 8) -band 0xFF
  $r[8] = $crc -band 0xFF; $r[9] = ($crc -shr 8) -band 0xFF
  for ($i=0; $i -lt 4; $i++) { $r[10+$i] = ($p4 -shr (8*$i)) -band 0xFF; $r[14+$i] = ($a -shr (8*$i)) -band 0xFF }
  if ($data) { [Array]::Copy($data, 0, $r, 18, $data.Length) }
  return ,$r
}
# the full list of reports a restore would send (erase + non-blank 46-byte writes)
$eraseLen = [uint32]([Math]::Floor(([uint64]$lenN + 4095) / 4096) * 4096)
$reportsToSend = New-Object System.Collections.Generic.List[object]
$reportsToSend.Add((BootReq 4 $addrN $eraseLen 0 $null 0))
for ($off = 0; $off -lt $lenN; $off += 46) {
  $n = [Math]::Min(46, $lenN - $off); $blk = New-Object byte[] $n; [Array]::Copy($src, $off, $blk, 0, $n)
  if (($blk | Where-Object { $_ -ne 0xFF }).Count -eq 0) { continue }   # erased flash is already FF
  $reportsToSend.Add((BootReq 3 ($addrN + $off) $lenN $n $blk (Crc16 $blk)))
}
if ($DumpReports) {
  $sha = [Security.Cryptography.SHA256]::Create(); $all = New-Object System.IO.MemoryStream
  foreach ($r in $reportsToSend) { $all.Write($r, 0, 65) }
  Write-Host ("reports: {0}  sha256 over all 65-byte buffers: {1}" -f $reportsToSend.Count, ([BitConverter]::ToString($sha.ComputeHash($all.ToArray())).Replace('-','').ToLower()))
  Write-Host ("first (erase): " + (($reportsToSend[0][0..24] | ForEach-Object { $_.ToString('x2') }) -join ''))
  Write-Host ("second (write): " + (($reportsToSend[1][0..24] | ForEach-Object { $_.ToString('x2') }) -join ''))
  exit 0
}

Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Threading.Tasks;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;
public class BD {
  [StructLayout(LayoutKind.Sequential)] public struct GUID { public uint a; public ushort b, c; [MarshalAs(UnmanagedType.ByValArray, SizeConst=8)] public byte[] d; }
  [StructLayout(LayoutKind.Sequential)] public struct DIDATA { public int cb; public GUID g; public int flags; public IntPtr r; }
  [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out GUID g);
  [DllImport("setupapi.dll")] static extern IntPtr SetupDiGetClassDevs(ref GUID g, IntPtr e, IntPtr h, int f);
  [DllImport("setupapi.dll")] static extern bool SetupDiEnumDeviceInterfaces(IntPtr s, IntPtr i, ref GUID g, int idx, ref DIDATA d);
  [DllImport("setupapi.dll", CharSet=CharSet.Auto)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr s, ref DIDATA d, IntPtr det, int sz, out int req, IntPtr i);
  [DllImport("kernel32.dll", CharSet=CharSet.Auto, SetLastError=true)] static extern SafeFileHandle CreateFile(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
  public static string Find() {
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
        if (p.ToLower().Contains("vid_2dc8&pid_3208")) found.Add(p);
      }
      Marshal.FreeHGlobal(buf);
    }
    if (found.Count != 1) throw new Exception("expected exactly one 3208 bootloader interface, found " + found.Count);
    return found[0];
  }
  FileStream fs; Task<int> pend; byte[] rbuf;
  public BD(string path) {
    var h = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero);
    if (h.IsInvalid) throw new Exception("open failed err=" + Marshal.GetLastWin32Error());
    fs = new FileStream(h, FileAccess.ReadWrite, 65, true);
  }
  public byte[] Read(int ms) {
    if (pend == null) { rbuf = new byte[65]; pend = fs.ReadAsync(rbuf, 0, 65); }
    if (!pend.Wait(ms)) return null;
    pend = null; return rbuf;
  }
  public void Drain() { int n = 0; while (n < 8 && Read(15) != null) n++; }
  // send one request and return the first reply whose frame has [1]==5,[2]==0,[4]==cmd (Windows index +1); null on timeout
  public byte[] Xfer(byte[] req, int cmd, int ms) {
    Drain(); fs.Write(req, 0, 65); fs.Flush();
    var end = DateTime.Now.AddMilliseconds(ms);
    while (true) {
      int left = (int)(end - DateTime.Now).TotalMilliseconds; if (left < 1) return null;
      var r = Read(left); if (r == null) return null;
      if (r[1]==0 && r[2]==5 && r[3]==0 && r[5]==(byte)cmd) return r;
    }
  }
}
"@
function ReadRegion($dev, [uint32]$a, [int]$n) {
  $out = New-Object byte[] $n; $pos = 0
  while ($pos -lt $n) {
    $k = [Math]::Min(46, $n - $pos); $got = $null
    for ($t=0; $t -lt 3 -and $got -eq $null; $t++) {
      $r = $dev.Xfer((BootReq 5 ($a + $pos) $k $k $null 0), 5, 1500)
      if ($r -ne $null -and $r[7] -eq ($k -band 0xFF)) { $got = $r }   # echoed length
    }
    if ($got -eq $null) { throw ("no read reply at 0x{0:x}" -f ($a + $pos)) }
    [Array]::Copy($got, 19, $out, $pos, $k); $pos += $k
  }
  return ,$out
}

# ---- identify -----------------------------------------------------------------------------------------------------------------------
$path = [BD]::Find(); Write-Host "bootloader: $path"
$dev = New-Object BD($path)
$v = $dev.Xfer((BootReq 8 0 4 4 $null 0), 8, 3000)
if ($v -eq $null) { throw "no version reply" }
# observed reply (Windows idx): [19]=0x1b [20]=0x30 -> type = [19] | [20]<<8
$type = $v[19] + 256*$v[20]
Write-Host ("boot type 0x{0:x4} (expected 0x{1:x4} for {2})" -f $type, $prof.type, $Kind)
if ($type -ne $prof.type) { throw "boot type does not match '$Kind' - refusing" }

# ---- plan: read the live region and compare ---------------------------------------------------------------------------------
Write-Host ("reading live 0x{0:x}..0x{1:x} ..." -f $addrN, ($addrN + $lenN))
$live = ReadRegion $dev $addrN ([int]$lenN)
$d = 0; for ($i=0; $i -lt $lenN; $i++) { if ($live[$i] -ne $src[$i]) { $d++ } }
Write-Host ("region currently differs from the backup in {0} byte(s); a restore would send {1} reports (1 erase + {2} writes)" -f $d, $reportsToSend.Count, ($reportsToSend.Count - 1))
if ($Mode -eq 'plan') { Write-Host "plan only; nothing was written."; exit 0 }
if (-not $Execute) { throw "-Mode restore needs -Execute" }

# ---- restore ------------------------------------------------------------------------------------------------------------------------
Write-Host "ERASING + WRITING - DO NOT UNPLUG" -ForegroundColor Yellow
$e = $dev.Xfer($reportsToSend[0], 4, 10000)
if ($e -eq $null) { throw "erase not acknowledged - stopped (region state unknown: re-run restore)" }
for ($i = 1; $i -lt $reportsToSend.Count; $i++) {
  $ok = $false
  for ($t=0; $t -lt 3 -and -not $ok; $t++) { $a = $dev.Xfer($reportsToSend[$i], 3, 2000); if ($a -ne $null) { $ok = $true } }
  if (-not $ok) { throw ("write #{0} not acknowledged after 3 tries - stopped; re-run restore" -f $i) }
  if ($i % 200 -eq 0) { Write-Host "  $i / $($reportsToSend.Count - 1)" }
}
Write-Host "verifying by reading back..."
$after = ReadRegion $dev $addrN ([int]$lenN)
$bad = 0; for ($i=0; $i -lt $lenN; $i++) { if ($after[$i] -ne $src[$i]) { $bad++ } }
if ($bad -eq 0) { Write-Host "VERIFY OK: region equals the backup." -ForegroundColor Green } else { Write-Host "VERIFY FAILED: $bad byte(s) differ - run restore again." -ForegroundColor Red; exit 2 }
