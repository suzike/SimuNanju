Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class WinMove {
  public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr hWnd, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool repaint);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static List<IntPtr> Find(string needle) {
     var res = new List<IntPtr>();
     EnumWindows(delegate(IntPtr h, IntPtr l) {
        var sb = new StringBuilder(512);
        GetWindowTextW(h, sb, 512);
        if (sb.ToString().Contains(needle)) res.Add(h);
        return true;
     }, IntPtr.Zero);
     return res;
  }
}
"@
Add-Type -AssemblyName System.Windows.Forms
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$needle = if ($args.Count -ge 1) { $args[0] } else { 'simunanju' }
# Geometry override: needle x y w h. Defaults to the right half of the screen.
$half = [int]($screen.Width / 2)
$x = if ($args.Count -ge 2) { [int]$args[1] } else { $half + 8 }
$y = if ($args.Count -ge 3) { [int]$args[2] } else { 40 }
$w = if ($args.Count -ge 4) { [int]$args[3] } else { $half - 24 }
$h = if ($args.Count -ge 5) { [int]$args[4] } else { [Math]::Min(1050, $screen.Height - 80) }
$hs = [WinMove]::Find($needle)
Write-Output ("found " + $hs.Count + " window(s) matching '" + $needle + "' -> " + $x + "," + $y + " " + $w + "x" + $h)
$i = 0
foreach ($hwnd in $hs) {
  [WinMove]::ShowWindow($hwnd, 9) | Out-Null          # SW_RESTORE
  [WinMove]::MoveWindow($hwnd, $x + ($i % 2) * 24, $y + ($i % 2) * 24, $w, $h, $true) | Out-Null
  [WinMove]::SetForegroundWindow($hwnd) | Out-Null
  Write-Output ("moved handle " + $hwnd)
  $i++
}
