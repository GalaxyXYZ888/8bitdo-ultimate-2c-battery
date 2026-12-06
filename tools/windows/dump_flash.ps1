# READ-ONLY flash dumper for the 8BitDo Ultimate 2C dongle (and pad over cable) via the vendor HID channel (FF7A:0001; the idle dongle 301C
# exposes FFA0:0001 instead: pass its path with -Path, listed by tools/windows/hidlist.ps1).
# The only request this script can build is the app-IAP "read flash" command:  81 05 05 00 <tag16> <len16> ... <addr32 @14>.
# It has no write/erase/flash builder at all. Close BatteryHub first (it also talks to this channel).
#
#   -Mode sim    : no hardware. Fake device built from -Payload (stock bytes at 0x6000, 0xFF elsewhere); tests the loop, framing, hash.
#   -Mode check  : hardware, ONE read of 32 bytes at 0x6000 (compared with -Payload head) + one at 0x10000 (device-kind hint).
#   -Mode full   : hardware, read 0 .. -Size in 32-byte chunks to -Out, then SHA-256.
param(
  [ValidateSet('sim','check','full')][string]$Mode = 'sim',
  [string]$Payload = '',
  [string]$Out = '',
  [UInt32]$Size = 0x20000,
  [string]$Path = ''
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;
public static class D {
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

  public static string FindVendorPath() {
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
        if (p.ToLower().Contains("vid_2dc8")) {
          var h = CreateFile(p, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
          if (!h.IsInvalid) {
            IntPtr pp;
            if (HidD_GetPreparsedData(h, out pp)) { CAPS c; HidP_GetCaps(pp, out c); HidD_FreePreparsedData(pp);
              if (c.UsagePage == 0xFF7A && c.Usage == 1 && c.InLen == 64 && c.OutLen == 64) found.Add(p); }
            h.Close();
          }
        }
      }
      Marshal.FreeHGlobal(buf);
    }
    if (found.Count != 1) throw new Exception("expected exactly one FF7A:0001 interface, found " + found.Count);
    return found[0];
  }

  // The ONLY request builder: flash read.
  public static byte[] ReadReq(uint addr, int len, ushort tag) {
    if (len < 1 || len > 46) throw new ArgumentException("len");
    var b = new byte[64];
    b[0]=0x81; b[1]=0x05; b[2]=0x05; b[3]=0x00;
    b[4]=(byte)tag; b[5]=(byte)(tag>>8);
    b[6]=(byte)len; b[7]=(byte)(len>>8);
    b[14]=(byte)addr; b[15]=(byte)(addr>>8); b[16]=(byte)(addr>>16); b[17]=(byte)(addr>>24);
    return b;
  }
  // Reply header echoes: [2..3]=status 0, [4..5]=cmd 5, [6..7]=len, [14..17]=addr (the tag field is overwritten by the firmware).
  public static bool ReplyMatches(byte[] r, byte[] req) {
    if (r[0]!=2 || r[1]!=5 || r[2]!=0 || r[3]!=0 || r[4]!=5 || r[5]!=0) return false;
    if (r[6]!=req[6] || r[7]!=req[7]) return false;
    for (int i=14;i<18;i++) if (r[i]!=req[i]) return false;
    return true;
  }

  public delegate byte[] Transport(byte[] req);
  public static Transport Open(string path, int timeoutMs) {
    var h = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (h.IsInvalid) throw new Exception("open failed err=" + Marshal.GetLastWin32Error());
    var fs = new FileStream(h, FileAccess.ReadWrite, 64, false);
    return delegate(byte[] req) {
      ushort tag = (ushort)(req[4] | (req[5] << 8));
      fs.Write(req, 0, 64); fs.Flush();
      var end = DateTime.Now.AddMilliseconds(timeoutMs);
      int stray = 0; var seen = new System.Text.StringBuilder();
      while (true) {
        var r = new byte[64];
        var t = fs.ReadAsync(r, 0, 64);
        int left = (int)(end - DateTime.Now).TotalMilliseconds;
        if (left < 1 || !t.Wait(left)) throw new Exception("timeout waiting for reply (tag " + tag + "); unmatched reports seen: " + stray + seen.ToString());
        if (ReplyMatches(r, req)) return r;
        if (stray < 6) seen.Append(" | ").Append(BitConverter.ToString(r, 0, 32));
        if (++stray > 20) throw new Exception("too many unrelated reports; first bytes: " + BitConverter.ToString(r, 0, 8));
      }
    };
  }
  // Fake device for -Mode sim: answers read requests from an in-memory flash image.
  public static Transport Sim(byte[] flash) {
    return delegate(byte[] req) {
      if (req[0]!=0x81 || req[1]!=5 || req[2]!=5 || req[3]!=0) throw new Exception("sim: non-read request refused");
      int len = req[6] | (req[7]<<8); uint addr = (uint)(req[14] | (req[15]<<8) | (req[16]<<16) | (req[17]<<24));
      var r = new byte[64]; r[0]=2; r[1]=5; r[4]=5; r[6]=req[6]; r[7]=req[7]; for (int k=14;k<18;k++) r[k]=req[k];
      for (int i=0;i<len;i++) r[18+i] = (addr+i) < flash.Length ? flash[addr+i] : (byte)0xFF;
      return r;
    };
  }
}
"@

$CH = 32
function Read-Chunk($tr, [UInt32]$addr, [int]$len, [UInt16]$tag) {
  $r = $tr.Invoke([D]::ReadReq($addr, $len, $tag))
  $d = New-Object byte[] $len
  [Array]::Copy($r, 18, $d, 0, $len)
  return ,$d
}
function Hex($b) { ($b | ForEach-Object { $_.ToString('x2') }) -join '' }

if ($Mode -eq 'sim') {
  if (-not $Payload) { throw '-Payload required for sim' }
  $img = New-Object byte[] 0x20000; for ($i=0; $i -lt $img.Length; $i++) { $img[$i] = 0xFF }
  $pl = [IO.File]::ReadAllBytes($Payload); [Array]::Copy($pl, 0, $img, 0x6000, $pl.Length)
  $tr = [D]::Sim($img)
} else {
  if (-not $Path) { $Path = [D]::FindVendorPath() }
  Write-Host "device: $Path"
  $tr = [D]::Open($Path, 1000)
}

if ($Mode -eq 'check') {
  $a = Read-Chunk $tr 0x6000 $CH 1
  Write-Host ("0x006000: " + (Hex $a))
  if ($Payload) {
    $pl = [IO.File]::ReadAllBytes($Payload); $exp = New-Object byte[] $CH; [Array]::Copy($pl, 0, $exp, 0, $CH)
    if ((Hex $a) -eq (Hex $exp)) { Write-Host 'MATCHES the first bytes of -Payload (same firmware at 0x6000).' } else { Write-Host 'differs from the first bytes of -Payload' }
  }
  $b = Read-Chunk $tr 0x10000 $CH 2
  Write-Host ("0x010000: " + (Hex $b) + "   (blank FF.. = dongle, app code = pad)")
  exit 0
}

if (-not $Out) { throw '-Out required' }
$buf = New-Object byte[] $Size
$n = [int][Math]::Ceiling($Size / $CH); $tag = 100
for ($i = 0; $i -lt $n; $i++) {
  $addr = [UInt32]($i * $CH); $len = [Math]::Min($CH, [int]($Size - $addr))
  $tag = ($tag + 1) -band 0xFFFF
  $d = $null
  for ($try = 0; $try -lt 3 -and $d -eq $null; $try++) { try { $d = Read-Chunk $tr $addr $len $tag } catch { if ($try -eq 2) { throw } } }
  [Array]::Copy($d, 0, $buf, $addr, $len)
  if ($i % 512 -eq 0) { Write-Host ("  0x{0:x6} / 0x{1:x6}" -f $addr, $Size) }
}
[IO.File]::WriteAllBytes($Out, $buf)
$sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($buf)).Replace('-','').ToLower()
Write-Host "wrote $Out ($Size bytes) sha256=$sha"
if ($Mode -eq 'sim' -and $Payload) {
  $pl = [IO.File]::ReadAllBytes($Payload)
  $same = $true; for ($i=0; $i -lt $pl.Length; $i++) { if ($buf[0x6000+$i] -ne $pl[$i]) { $same = $false; break } }
  Write-Host ("sim self-check: payload region identical = $same")
}
