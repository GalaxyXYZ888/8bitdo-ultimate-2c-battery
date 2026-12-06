# Sends exactly ONE request: 81 05 B0 00 (the battery query added by the dongle patch) to the idle dongle (301C) or a linked one (310A FF7A),
# then prints what comes back. Re-uses the transport class from flash_dev.ps1. Writes nothing to flash.
param([ValidateSet('idle','linked')][string]$Which = 'idle', [int]$Repeat = 1)
$ErrorActionPreference = 'Stop'
$S = Split-Path -Parent $MyInvocation.MyCommand.Path
$src = Get-Content "$S\flash_dev.ps1" -Raw
$m = [regex]::Match($src, 'Add-Type -TypeDefinition @"\r?\n(.*?)\r?\n"@', 'Singleline')
Add-Type -TypeDefinition $m.Groups[1].Value
if ($Which -eq 'idle') { $path = [Dev]::Find('vid_2dc8&pid_301c', 0xFFA0) } else { $path = [Dev]::Find('vid_2dc8&pid_310a', 0xFF7A) }
Write-Host "device: $path"
$d = New-Object Dev($path)
$d.Drain()
for ($n = 1; $n -le $Repeat; $n++) {
  $q = New-Object byte[] 64; $q[0] = 0x81; $q[1] = 0x05; $q[2] = 0xB0; $q[3] = 0x00
  $d.Write($q)
  $got = 0
  for ($t = 0; $t -lt 3; $t++) {
    $r = $d.Read(1000)
    if ($r -eq $null) { break }
    $got++
    Write-Host ("reply {0}.{1}: {2}" -f $n, $got, (($r[0..31] | ForEach-Object { $_.ToString('x2') }) -join ' '))
    Write-Host ("   -> level byte [18] = {0}" -f $r[18])
  }
  if ($got -eq 0) { Write-Host "request ${n}: NO REPLY" }
  Start-Sleep -Milliseconds 300
}
