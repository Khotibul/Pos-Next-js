param(
    [string]$ExePath = "$PSScriptRoot\PosquDesktop\bin\Release\net8.0-windows\PosquDesktop.exe",
    [string]$Email = 'owner@demo-resto.local',
    [string]$Password = 'Password123!',
    [string]$ApiUrl = '',
    [int]$WideW = 1280,
    [int]$WideH = 820,
    [int]$NarrowW = 900,
    [int]$NarrowH = 600
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms
Add-Type -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
'@ -Name W4 -Namespace U4 | Out-Null
[U4.W4]::SetProcessDPIAware() | Out-Null

$results = [System.Collections.Generic.List[object]]::new()
function Add-Result([string]$step, [bool]$ok, [string]$detail = '') {
    $results.Add([pscustomobject]@{ Step = $step; Ok = $ok; Detail = $detail })
    $tag = if ($ok) { 'PASS' } else { 'FAIL' }
    Write-Output ("[$tag] " + $step + $(if ($detail) { " - " + $detail } else { '' }))
}

if (-not (Test-Path -LiteralPath $ExePath)) {
    Write-Output ("EXE NOT FOUND: " + $ExePath)
    exit 1
}

$p = Start-Process -FilePath $ExePath -PassThru
Start-Sleep -Seconds 6
$p.Refresh()
if ($p.HasExited) { Write-Output 'APP EXITED EARLY'; exit 1 }
$script:h = $p.MainWindowHandle
$script:p = $p
[U4.W4]::SetWindowPos($script:h, [IntPtr]::Zero, 0, 0, $WideW, $WideH, 0x0040) | Out-Null
[U4.W4]::SetForegroundWindow($script:h) | Out-Null
Start-Sleep -Milliseconds 800

function Update-Win {
    $script:p.Refresh()
    if ($script:p.MainWindowHandle -ne [IntPtr]::Zero) { $script:h = $script:p.MainWindowHandle }
    $script:win = [System.Windows.Automation.AutomationElement]::FromHandle($script:h)
}
Update-Win

function Find-AllText {
    Update-Win
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Text)
    return $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
}

function Test-Marker([string]$marker) {
    foreach ($t in (Find-AllText)) { if ($t.Current.Name -eq $marker) { return $true } }
    return $false
}

function Wait-Marker([string]$marker, [int]$seconds) {
    for ($i = 0; $i -lt $seconds; $i++) {
        if (Test-Marker $marker) { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

function Find-Nav([string]$name) {
    Update-Win
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::NameProperty, $name)
    $all = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
    foreach ($el in $all) {
        if ($el.Current.AutomationId -eq 'PageTitleElement') { continue }
        $r = $el.Current.BoundingRectangle
        if ($r.Width -le 0 -or $r.Height -le 0) { continue }
        return $el
    }
    return $null
}

function Get-WindowRect {
    Update-Win
    return $script:win.Current.BoundingRectangle
}

function Ensure-Visible([string]$name) {
    $wr = Get-WindowRect
    for ($i = 0; $i -lt 12; $i++) {
        $el = Find-Nav $name
        if (-not $el) { return $false }
        $r = $el.Current.BoundingRectangle
        $bottomLimit = $wr.Bottom - 8
        $topLimit = $wr.Top + 8
        if ($r.Y -ge $topLimit -and ($r.Y + $r.Height) -le $bottomLimit) { return $true }
        if (($r.Y + $r.Height) -gt $bottomLimit) { $delta = -240 } else { $delta = 240 }
        $wdelta = [uint32]([int64]0x100000000 + $delta)
        $mx = [int]($wr.X + 140)
        $my = [int]($wr.Y + [Math]::Min($wr.Height - 60, [Math]::Max(60, $wr.Height / 2)))
        [U4.W4]::SetCursorPos($mx, $my) | Out-Null
        Start-Sleep -Milliseconds 150
        [U4.W4]::mouse_event(0x0800, 0, 0, $wdelta, [UIntPtr]::Zero)
        Start-Sleep -Milliseconds 450
        $wr = Get-WindowRect
    }
    return $false
}

function Click-Point([int]$x, [int]$y) {
    [U4.W4]::SetCursorPos($x, $y) | Out-Null
    Start-Sleep -Milliseconds 250
    [U4.W4]::mouse_event(0x02, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 120
    [U4.W4]::mouse_event(0x04, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 1200
}

function Click-Near([double]$relX, [double]$relY) {
    $wr = Get-WindowRect
    Click-Point ([int]($wr.X + $relX)) ([int]($wr.Y + $relY))
}

function Get-LoginError {
    foreach ($t in (Find-AllText)) {
        $n = $t.Current.Name
        if ($n -and $n.Length -lt 160 -and $n -match 'Gagal|Terjadi|salah|verifikasi|koneksi|server|tidak ditemukan') { return $n }
    }
    return $null
}

function Get-InvokeAncestor([System.Windows.Automation.AutomationElement]$el) {
    $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
    $node = $el
    for ($i = 0; $i -lt 6 -and $node; $i++) {
        $inv = $null
        if ($node.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$inv)) { return $node }
        $node = $walker.GetParent($node)
    }
    return $null
}

function Invoke-Nav([string]$navName, [string]$stepLabel) {
    $nav = Find-Nav $navName
    if (-not $nav) {
        Add-Result $stepLabel $false 'item navigasi tidak ditemukan'
        return $false
    }
    $btn = Get-InvokeAncestor $nav
    if ($btn) {
        $inv = $null
        if ($btn.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$inv)) {
            $inv.Invoke()
            Start-Sleep -Milliseconds 1500
            return $true
        }
    }
    if (-not (Ensure-Visible $navName)) {
        Add-Result $stepLabel $false 'item navigasi tidak bisa di-scroll tampil'
        return $false
    }
    $nav = Find-Nav $navName
    if (-not $nav) {
        Add-Result $stepLabel $false 'item navigasi tidak ditemukan'
        return $false
    }
    $r = $nav.Current.BoundingRectangle
    Click-Point ([int]($r.X + $r.Width / 2)) ([int]($r.Y + $r.Height / 2))
    return $true
}

# --- login (only if login window is shown) ---
Update-Win
$emailInput = $script:win.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, 'EmailInput')))
if ($emailInput) {
    Add-Result 'Login window terdeteksi' $true

    if ($ApiUrl) {
        $toggle = Find-Nav 'Pengaturan server'
        if ($toggle) {
            Click-Near ($toggle.Current.BoundingRectangle.X - (Get-WindowRect).X + 40) ($toggle.Current.BoundingRectangle.Y - (Get-WindowRect).Y + 10)
            Start-Sleep -Milliseconds 600
            Update-Win
            $edits = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants,
                (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                    [System.Windows.Automation.ControlType]::Edit)))
            foreach ($ed in $edits) {
                if ($ed.Current.AutomationId -eq 'EmailInput') { continue }
                $er = $ed.Current.BoundingRectangle
                if ($er.Width -le 0) { continue }
                Click-Point ([int]($er.X + $er.Width / 2)) ([int]($er.Y + $er.Height / 2))
                [System.Windows.Forms.SendKeys]::SendWait('^a')
                Start-Sleep -Milliseconds 150
                [System.Windows.Forms.SendKeys]::SendWait($ApiUrl)
                Start-Sleep -Milliseconds 300
                Add-Result 'ApiUrl di-set' $true $ApiUrl
                break
            }
        } else {
            Add-Result 'ApiUrl di-set' $false 'tombol Pengaturan server tidak ditemukan'
        }
    }

    $r = $emailInput.Current.BoundingRectangle
    Click-Point ([int]($r.X + $r.Width / 2)) ([int]($r.Y + $r.Height / 2))
    [System.Windows.Forms.SendKeys]::SendWait('^a')
    Start-Sleep -Milliseconds 150
    [System.Windows.Forms.SendKeys]::SendWait($Email)
    Start-Sleep -Milliseconds 300

    Update-Win
    $pw = $script:win.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
        (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, 'PasswordInput')))
    $pr = $pw.Current.BoundingRectangle
    Click-Point ([int]($pr.X + $pr.Width / 2)) ([int]($pr.Y + $pr.Height / 2))
    [System.Windows.Forms.SendKeys]::SendWait($Password)
    Start-Sleep -Milliseconds 300
    [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')

    $loggedIn = $false
    for ($i = 0; $i -lt 25; $i++) {
        Start-Sleep -Seconds 1
        $script:p.Refresh()
        if ($script:p.HasExited) { Write-Output 'APP EXITED AFTER LOGIN'; exit 1 }
        Update-Win
        [U4.W4]::SetWindowPos($script:h, [IntPtr]::Zero, 0, 0, $WideW, $WideH, 0x0040) | Out-Null
        [U4.W4]::SetForegroundWindow($script:h) | Out-Null
        if (Test-Marker 'RINGKASAN HARI INI') { $loggedIn = $true; break }
        $err = Get-LoginError
        if ($err) { break }
    }
    if ($loggedIn) {
        Add-Result "Login $Email" $true
    } else {
        $err = Get-LoginError
        Add-Result "Login $Email" $false $(if ($err) { $err } else { 'timeout: marker dashboard tidak muncul' })
        if (-not $script:p.HasExited) { $script:p.Kill() }
        exit 1
    }
} else {
    Add-Result 'Login (auto-session)' $true 'jendela login tidak muncul, pakai sesi tersimpan'
    if (-not (Wait-Marker 'RINGKASAN HARI INI' 15)) {
        Add-Result 'Dashboard termuat' $false 'marker RINGKASAN HARI INI tidak ditemukan'
        if (-not $script:p.HasExited) { $script:p.Kill() }
        exit 1
    }
}

Add-Result 'Dashboard termuat' $true

# --- pass 1: ukuran lebar ---
$pass1 = @(
    @{ Nav = 'Produk';      Marker = 'Total produk' },
    @{ Nav = 'Kasir / POS'; Marker = 'Keranjang' },
    @{ Nav = 'Laporan';     Marker = 'Total penjualan' },
    @{ Nav = 'Dashboard';   Marker = 'RINGKASAN HARI INI' }
)
foreach ($t in $pass1) {
    $step = "[$WideW x $WideH] nav $($t.Nav)"
    if (-not (Invoke-Nav $t.Nav $step)) { continue }
    if (Wait-Marker $t.Marker 10) {
        Add-Result $step $true $t.Marker
    } else {
        Add-Result $step $false "marker '$($t.Marker)' tidak muncul"
    }
}

# --- pass 2: resize sempit (responsive) ---
[U4.W4]::SetWindowPos($script:h, [IntPtr]::Zero, 0, 0, $NarrowW, $NarrowH, 0x0040) | Out-Null
[U4.W4]::SetForegroundWindow($script:h) | Out-Null
Start-Sleep -Seconds 1

if (Invoke-Nav 'Dashboard' 'pre-resize nav Dashboard') { Wait-Marker 'RINGKASAN HARI INI' 8 | Out-Null }
$stillDashboard = Test-Marker 'RINGKASAN HARI INI'
Add-Result "Resize ke $NarrowW x $NarrowH (dashboard tetap tampil)" $stillDashboard

$pass2 = @(
    @{ Nav = 'Produk';    Marker = 'Total produk' },
    @{ Nav = 'Dashboard'; Marker = 'RINGKASAN HARI INI' }
)
foreach ($t in $pass2) {
    $step = "[$NarrowW x $NarrowH] nav $($t.Nav)"
    if (-not (Invoke-Nav $t.Nav $step)) { continue }
    if (Wait-Marker $t.Marker 10) {
        Add-Result $step $true $t.Marker
    } else {
        Add-Result $step $false "marker '$($t.Marker)' tidak muncul"
    }
}

if (-not $script:p.HasExited) { $script:p.Kill() }

$failed = @($results | Where-Object { -not $_.Ok })
Write-Output ('---- SUMMARY: ' + ($results.Count - $failed.Count) + '/' + $results.Count + ' PASS ----')
if ($failed.Count -gt 0) {
    $failed | ForEach-Object { Write-Output ('FAILED: ' + $_.Step + ' - ' + $_.Detail) }
    exit 1
}
exit 0
