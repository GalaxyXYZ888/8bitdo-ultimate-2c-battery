# READ-ONLY probe of a device in bootloader mode (2DC8:3208): (1) get-boot-version (cmd 8), (2) read 32 bytes at -Addr (cmd 5).
# Only these two request types can be built. No erase/write command exists in this script.
param([string]$Addr = '0x6000')
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Threading.Tasks;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;
public class B {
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
  FileStream fs;
  public B(string path) {
    var h = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero);
    if (h.IsInvalid) throw new Exception("open failed err=" + Marshal.GetLastWin32Error());
    fs = new FileStream(h, FileAccess.ReadWrite, 65, true);
  }
  // jgus-org boot report: [0]=5 [1..2]=cmd [5..6]=datalen [7..8]=crc [9..12]=param4 [13..16]=addr   (64 bytes); Windows prepends the 0 report-id byte.
  public static byte[] Req(int cmd, uint addr, int param4, int datalen) {
    if (cmd != 8 && cmd != 5) throw new Exception("only cmd 8 (version) and 5 (read) are allowed");
    var r = new byte[65]; r[1]=5; r[2]=(byte)cmd; r[3]=(byte)(cmd>>8);
    r[6]=(byte)datalen; r[7]=(byte)(datalen>>8);
    r[10]=(byte)param4; r[11]=(byte)(param4>>8);
    r[14]=(byte)addr; r[15]=(byte)(addr>>8); r[16]=(byte)(addr>>16); r[17]=(byte)(addr>>24);
    return r;
  }
  Task<int> pend; byte[] rbuf;
  public List<byte[]> Ask(byte[] req, int ms) {
    var got = new List<byte[]>();
    fs.Write(req, 0, req.Length); fs.Flush();
    var end = DateTime.Now.AddMilliseconds(ms);
    while (got.Count < 4) {
      if (pend == null) { rbuf = new byte[65]; pend = fs.ReadAsync(rbuf, 0, 65); }
      int left = (int)(end - DateTime.Now).TotalMilliseconds;
      if (left < 1 || !pend.Wait(left)) break;
      pend = null; got.Add(rbuf);
    }
    return got;
  }
}
"@
$path = [B]::Find(); Write-Host "bootloader: $path"
$b = New-Object B($path)
function Show($label, $reps) { Write-Host "$label : $($reps.Count) report(s)"; foreach ($r in $reps) { Write-Host ("   " + (($r[0..39] | ForEach-Object { $_.ToString('x2') }) -join ' ')) } }
Show 'get-boot-version (cmd 8)' ($b.Ask([B]::Req(8, 0, 4, 4), 3000))
$a = [Convert]::ToUInt32($Addr, 16)
Show ("read 32 B at $Addr (cmd 5)") ($b.Ask([B]::Req(5, $a, 32, 32), 3000))
