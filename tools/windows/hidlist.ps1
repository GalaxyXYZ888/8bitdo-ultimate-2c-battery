Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using Microsoft.Win32.SafeHandles;
public static class H {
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
  public static List<string> Paths(string filter) {
    var res = new List<string>(); GUID g; HidD_GetHidGuid(out g);
    IntPtr s = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, 0x12);
    for (int i=0;;i++) {
      var d = new DIDATA(); d.cb = Marshal.SizeOf(typeof(DIDATA));
      if (!SetupDiEnumDeviceInterfaces(s, IntPtr.Zero, ref g, i, ref d)) break;
      int req; SetupDiGetDeviceInterfaceDetail(s, ref d, IntPtr.Zero, 0, out req, IntPtr.Zero);
      IntPtr buf = Marshal.AllocHGlobal(req); Marshal.WriteInt32(buf, IntPtr.Size==8?8:6);
      if (SetupDiGetDeviceInterfaceDetail(s, ref d, buf, req, out req, IntPtr.Zero)) {
        string p = Marshal.PtrToStringAuto(new IntPtr(buf.ToInt64()+4));
        if (p.ToLower().Contains(filter)) res.Add(p);
      }
      Marshal.FreeHGlobal(buf);
    }
    return res;
  }
  public static string Info(string path) {
    var h = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (h.IsInvalid) return "open failed";
    IntPtr p; if (!HidD_GetPreparsedData(h, out p)) return "no preparsed";
    CAPS c; HidP_GetCaps(p, out c); HidD_FreePreparsedData(p); h.Close();
    return string.Format("page=0x{0:X4} usage=0x{1:X4} in={2} out={3} feat={4}", c.UsagePage, c.Usage, c.InLen, c.OutLen, c.FeatLen);
  }
}
"@
foreach ($p in [H]::Paths("vid_2dc8")) { "$p`n   $([H]::Info($p))" }
