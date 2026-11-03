$ErrorActionPreference = 'Stop'
$exe = 'F:\Website Js\Pos-Next-js\desktop-csharp\PosquDesktop\bin\Release\net8.0-windows\PosquDesktop.exe'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$p = Start-Process -FilePath $exe -PassThru
Start-Sleep -Seconds 6
$p.Refresh()
if ($p.HasExited) { Write-Output 'APP EXITED'; exit 1 }
$h = $p.MainWindowHandle
$win = [System.Windows.Automation.AutomationElement]::FromHandle($h)

function Refresh-Win { $script:win = [System.Windows.Automation.AutomationElement]::FromHandle($script:h) }
function Find-ByNameIn($root, [string]$name) {
    $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)
    return $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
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
function Invoke-ByName([string]$name) {
    Refresh-Win
    $el = Find-ByNameIn $script:win $name
    if (-not $el) { return $false }
    $btn = Get-InvokeAncestor $el
    if (-not $btn) { return $false }
    $inv = $null
    if ($btn.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$inv)) {
        $inv.Invoke()
        Start-Sleep -Milliseconds 1800
        return $true
    }
    return $false
}

# 1. nav ke Pengaturan
if (-not (Invoke-ByName 'Pengaturan')) { Write-Output 'FAIL: nav Pengaturan'; $p.Kill(); exit 1 }
Start-Sleep -Seconds 2
Refresh-Win

# 2. elemen pengaturan print ada
$fontLabel = Find-ByNameIn $script:win 'Ukuran font struk'
$previewBtn = $script:win.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, 'PreviewReceiptButton')))
$combo = $script:win.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, 'ReceiptFontScaleCombo')))
$testBtn = $script:win.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, 'TestPrinterButton')))

Write-Output ("LABEL font: " + ($null -ne $fontLabel))
Write-Output ("PREVIEW btn: " + ($null -ne $previewBtn))
Write-Output ("COMBO: " + ($null -ne $combo))
Write-Output ("TEST btn: " + ($null -ne $testBtn))
if (-not ($fontLabel -and $previewBtn -and $combo -and $testBtn)) { Write-Output 'FAIL: elemen pengaturan print tidak lengkap'; $p.Kill(); exit 1 }

# 3. pilih 140%
$expand = $null
if ($combo.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$expand)) {
    $expand.Expand()
    Start-Sleep -Milliseconds 700
}
$item = Find-ByNameIn ([System.Windows.Automation.AutomationElement]::RootElement) '140% (sangat besar)'
if (-not $item) { Write-Output 'FAIL: item combo 140% tidak ditemukan'; $p.Kill(); exit 1 }
$sel = $null
if ($item.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$sel)) {
    $sel.Select()
    Start-Sleep -Milliseconds 500
}
Write-Output ("COMBO dipilih: " + $item.Current.Name)
try { $expand.Collapse() } catch { }

# 4. buka pratinjau
$inv = $null
if ($previewBtn.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$inv)) {
    $inv.Invoke()
} else { Write-Output 'FAIL: preview tidak bisa diinvoke'; $p.Kill(); exit 1 }

$previewWin = $null
for ($i = 0; $i -lt 10; $i++) {
    Start-Sleep -Seconds 1
    $nameCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'Pratinjau Struk')
    $typeCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
    $andCond = New-Object System.Windows.Automation.AndCondition($nameCond, $typeCond)
    $previewWin = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
        [System.Windows.Automation.TreeScope]::Descendants, $andCond)
    if ($previewWin) { break }
}
if (-not $previewWin) { Write-Output 'FAIL: jendela Pratinjau Struk tidak terbuka'; $p.Kill(); exit 1 }
Write-Output 'JENDELA pratinjau terbuka'

# 5. isi struk contoh tampil (teks FlowDocument via TextPattern)
$text = ''
for ($i = 0; $i -lt 5 -and -not $text; $i++) {
    $nameCond0 = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'Pratinjau Struk')
    $typeCond0 = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
    $andCond0 = New-Object System.Windows.Automation.AndCondition($nameCond0, $typeCond0)
    $previewWin = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
        [System.Windows.Automation.TreeScope]::Descendants, $andCond0)
    if ($previewWin) {
        $els = $previewWin.FindAll([System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.Condition]::TrueCondition)
        foreach ($el in $els) {
            $tp = $null
            if ($el.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern, [ref]$tp)) {
                try { $text += $tp.DocumentRange.GetText(999999) + "`n" } catch { }
            }
        }
    }
    if (-not $text) { Start-Sleep -Seconds 1 }
}
Write-Output ("TEXT len=" + $text.Length)
$allOk = $true
foreach ($marker in @('INV-CONTOH-001', 'Nasi Goreng Spesial', 'Es Teh Manis', 'TOTAL', 'Budi Kusuma')) {
    $hit = $text.Contains($marker)
    if (-not $hit) { $allOk = $false }
    Write-Output ("MARKER [" + $marker + "] = " + $hit)
}

# 6. tutup pratinjau
$btns = $previewWin.FindAll([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Button)))
$closeBtn = $null
$btnNames = @()
foreach ($b in $btns) { $btnNames += $b.Current.Name; if ($b.Current.Name -eq 'Tutup') { $closeBtn = $b } }
Write-Output ("BUTTONS: " + ($btnNames -join ' | '))
$cinv = $null
if ($closeBtn -and $closeBtn.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$cinv)) {
    $cinv.Invoke()
    Start-Sleep -Milliseconds 1000
}
$nameCond2 = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'Pratinjau Struk')
$typeCond2 = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
$andCond2 = New-Object System.Windows.Automation.AndCondition($nameCond2, $typeCond2)
$still = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
    [System.Windows.Automation.TreeScope]::Descendants, $andCond2)
Write-Output ("pratinjau tertutup: " + ($null -eq $still))

if (-not $p.HasExited) { $p.Kill() }
if ($allOk -and ($null -eq $still)) { Write-Output 'RESULT: PASS'; exit 0 }
Write-Output 'RESULT: FAIL'; exit 1


