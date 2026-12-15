<#
    WinTweak – Windows-Optimierung mit Login und moderner Oberfläche
    ----------------------------------------------------------------
    • Start (öffentlich): irm https://raw.githubusercontent.com/oysaru/WinTweak/main/WinTweak.ps1 | iex
    • Start (privat):     irm https://raw.githubusercontent.com/oysaru/WinTweak/main/WinTweak.ps1 -Headers @{Authorization='token DEIN-TOKEN'} | iex
    • Login:  Passwort wird nur als PBKDF2-Hash (SHA-256, 150.000 Runden, Salt) gespeichert.
    • Alle Registry-Änderungen werden gesichert (%LOCALAPPDATA%\WinTweak) und sind umkehrbar.
#>

$WinTweakMain = {
$WinTweakVersion = '2.5'   # bei jeder Änderung erhöhen
# Optional: eigenes Hintergrundbild (Dateipfad oder https-Link). Leer = animierte Sturmszene.
$BackgroundImage = ''

# Windows-Funktionen (einmal kompiliert): Konsole, Fensterecken, Speicher freigeben
try {
    Add-Type -Name WT -Namespace Native -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
[DllImport("user32.dll")]   public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
[DllImport("dwmapi.dll")]   public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s);
[DllImport("psapi.dll")]    public static extern bool EmptyWorkingSet(System.IntPtr hProcess);
[DllImport("kernel32.dll")] public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
[StructLayout(LayoutKind.Sequential)]
public class MEMSTATUS {
    public uint dwLength = 64; public uint dwMemoryLoad;
    public ulong ullTotalPhys; public ulong ullAvailPhys; public ulong ullTotalPageFile; public ulong ullAvailPageFile;
    public ulong ullTotalVirtual; public ulong ullAvailVirtual; public ulong ullAvailExtendedVirtual;
}
[DllImport("kernel32.dll")] public static extern bool GlobalMemoryStatusEx([In, Out] MEMSTATUS m);
'@
} catch {}
# Konsolenfenster nur ausblenden, wenn als Datei gestartet (nicht per irm | iex)
if ($PSCommandPath) { try { [void][Native.WT]::ShowWindow([Native.WT]::GetConsoleWindow(), 0) } catch {} }
Write-Host 'WinTweak läuft – dieses Fenster offen lassen, bis du das Programm schließt.' -ForegroundColor Cyan

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$BackupDir  = Join-Path $env:LOCALAPPDATA 'WinTweak'
$BackupFile = Join-Path $BackupDir 'backup.json'
$State      = @{ RestoreDone = $false }
$OS         = Get-CimInstance Win32_OperatingSystem
$Build      = [int]$OS.BuildNumber
$HighPerf   = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$Balanced   = '381b4222-f694-41f0-9685-ff5bb260df2e'
$UltimatePlan    = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$MaxPlan         = '57a1d0e1-7b3d-4e8a-9c61-0a1f0c5e2b3d'   # eigener Plan „WinTweak Max Leistung“
$BestPerfOverlay = 'ded574b5-45a0-4f42-8737-46345c09c238'   # Windows-Modus „Beste Leistung“
$DebloatServices = @('DiagTrack', 'dmwappushservice')        # Telemetrie-Dienste
# Treiber-Schlüsselwörter für Stromsparfunktionen von Netzwerkkarten (sprachunabhängig)
$UsbPowerValues = @('EnhancedPowerManagementEnabled', 'SelectiveSuspendEnabled', 'AllowIdleIrpInD3', 'DeviceSelectiveSuspended')
$NicPowerKeywords = @(
    '*EEE', 'EEE', 'EEELinkAdvertisement', 'AdvancedEEE', 'EnableGreenEthernet', 'GreenEthernet',
    'PowerSavingMode', 'GigaLite', 'ULPMode', 'SipsEnabled', 'ReduceSpeedOnPowerDown',
    '*SelectiveSuspend', 'SelectiveSuspend', 'AutoPowerSaveModeEnabled', 'EnablePowerSaving',
    'EnableSavePowerNow', 'SavePowerNowEnabled', 'PowerDownPll', 'EnableAspm', 'EnableExtraPowerSaving',
    '*DeviceSleepOnDisconnect', 'DeviceSleepOnDisconnect', 'EnableDynamicPowerGating', 'uAPSDSupport'
)
# Zusätzliche Erkennung über den angezeigten Namen (Deutsch/Englisch)
$NicPowerNamePattern = '(?i)EEE|Energy[- ]?Eff|Energieeffiz|Green|Grün|Power ?Sav|Stromspar|Energiespar|Energie sparen|Idle Power|Leerlauf|ULP|Ultra Low|Low Power|Gigabit Lite|GigaLite|Selective Suspend|Selektiv|Power Down|Herunterfahren.*Geschwind|Geschwindigkeit.*reduz|MIMO|Power Gating|ASPM|Sleep on Disconnect|Ruhezustand bei'
$NicPowerExclude     = '(?i)Wake|Aktivierung|Reaktivierung|Wecken|Magic|Pattern|Muster|Offload|Abladung|Jumbo|Flow|Fluss|Interrupt|Buffer|Puffer|Priority|Priorität|VLAN|Checksum|Prüfsumme|Speed ?&|Speed and Duplex|Geschwindigkeit und Duplex|Roaming'
$BloatApps = @(
    'Microsoft.Copilot', 'Microsoft.BingNews', 'Microsoft.BingWeather', 'Microsoft.BingSearch',
    'Microsoft.GetHelp', 'Microsoft.Getstarted', 'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.People',
    'Microsoft.PowerAutomateDesktop', 'Microsoft.Todos', 'Microsoft.WindowsFeedbackHub', 'Microsoft.WindowsMaps',
    'Microsoft.ZuneVideo', 'Clipchamp.Clipchamp', 'Microsoft.549981C3F5F10', 'Microsoft.MicrosoftOfficeHub',
    'MicrosoftTeams', 'Microsoft.OutlookForWindows', 'microsoft.windowscommunicationsapps',
    'Microsoft.GamingApp', 'Microsoft.XboxApp'
)

# ---------------------------------------------------------------- Hilfsfunktionen
function Get-RegValue($Path, $Name) {
    try { (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop).$Name } catch { $null }
}

function Set-RegValue($Path, $Name, $Value, $Type) {
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

function Get-FolderSize($Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    $sum = (Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum).Sum
    return [double]$sum
}

function Clear-Folder($Path) {
    $before = Get-FolderSize $Path
    Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    return $before - (Get-FolderSize $Path)
}

function Get-ActiveScheme {
    $out = (powercfg /getactivescheme) | Out-String
    if ($out -match '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}') { return $Matches[0] }
    return $null
}

function Load-Backup {
    $b = @{}
    if (Test-Path $BackupFile) {
        try {
            $data = Get-Content $BackupFile -Raw | ConvertFrom-Json
            foreach ($p in $data.PSObject.Properties) { $b[$p.Name] = $p.Value }
        } catch {}
    }
    return $b
}

function Save-Backup($b) {
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
    $b | ConvertTo-Json -Depth 5 | Set-Content -Path $BackupFile -Encoding UTF8
}

# ---------------------------------------------------------------- NVIDIA Profile Inspector
$HasNvidia = $false
try { $HasNvidia = [bool](@(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.Name -match 'NVIDIA' }).Count) } catch {}
$NpiDir = Join-Path $BackupDir 'nvidiaProfileInspector'

# Einstellungen für das globale Profil (Base Profile). IDs laut NVIDIA NVAPI (NvApiDriverSettings.h)
$NvMaxSettings = @(
    @{ Name='Power management mode';                              Id=274197361;      Max=1;          Def=5 }   # Maximale Leistung bevorzugen
    @{ Name='Maximum pre-rendered frames';                        Id=8102046;   Max=1;          Def=0 }   # Modus niedrige Latenz: Ein
    @{ Name='Shader Cache';                                       Id=1675263; Max=1;          Def=1 }   # Shader-Cache: Ein
    @{ Name='Shader disk cache maximum size';                     Id=11306135;  Max=4294967295; Def=$null } # Shader-Cache-Größe: Unbegrenzt
    @{ Name='Threaded optimization';                              Id=549528094;      Max=1;          Def=0 }   # Threaded Optimization: Ein
    @{ Name='Texture filtering - Quality';                        Id=13510289;     Max=20;         Def=0 }   # Texturfilterung: Hohe Leistung
    @{ Name='Texture filtering - Anisotropic sample optimization'; Id=15151633;   Max=1;          Def=0 }
    @{ Name='Vertical Sync';                                      Id=11041231;       Max=138504007;    Def=1620202130 }   # V-Sync: Aus erzwingen (Standard: 3D-Anwendung entscheidet)
    @{ Name='Enable Ansel';                                       Id=276158834;       Max=0;          Def=1 }   # Ansel-Overlay aus
)

# Zusatz-Haken zum NVIDIA-Profil (IDs/Standardwerte laut NVIDIA NvApiDriverSettings.h; rBAR laut Profile-Inspector-Community)
$NvRefreshSettings = @(
    @{ Name='Preferred refresh rate'; Id=6600001; Max=1; Def=0 }                # Höchste verfügbare / Anwendung entscheidet
)
$NvOglSettings = @(
    @{ Name='OpenGL default swap interval'; Id=543843714; Max=4026531840; Def=1 }  # V-Sync OpenGL/Vulkan: Aus erzwingen / Standard
)
$NvRebarSettings = @(
    @{ Name='rBAR - Feature'; Id=983226; Max=1; Def=0 }
    @{ Name='rBAR - Options'; Id=983227; Max=1; Def=0 }
    @{ Name='rBAR - Size Limit'; Id=983295; Max='AAAAQAAAAAA='; Def=$null; Type='Binary' }   # 1 GB
)

function New-NipFile($path, $useDefaults, $settings = $NvMaxSettings) {
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine('<?xml version="1.0" encoding="utf-16"?>')
    [void]$sb.AppendLine('<ArrayOfProfile>')
    [void]$sb.AppendLine('  <Profile>')
    [void]$sb.AppendLine('    <ProfileName>Base Profile</ProfileName>')
    [void]$sb.AppendLine('    <Executeables />')
    [void]$sb.AppendLine('    <Settings>')
    foreach ($st in $settings) {
        $v = $(if ($useDefaults) { $st.Def } else { $st.Max })
        if ($null -eq $v) { continue }
        [void]$sb.AppendLine('      <ProfileSetting>')
        [void]$sb.AppendLine("        <SettingNameInfo>$($st.Name)</SettingNameInfo>")
        [void]$sb.AppendLine("        <SettingID>$($st.Id)</SettingID>")
        [void]$sb.AppendLine("        <SettingValue>$v</SettingValue>")
        [void]$sb.AppendLine("        <ValueType>$(if ($st.Type) { $st.Type } else { 'Dword' })</ValueType>")
        [void]$sb.AppendLine('      </ProfileSetting>')
    }
    [void]$sb.AppendLine('    </Settings>')
    [void]$sb.AppendLine('  </Profile>')
    [void]$sb.AppendLine('</ArrayOfProfile>')
    [IO.File]::WriteAllText($path, $sb.ToString(), [Text.Encoding]::Unicode)
}

function Get-ProfileInspector {
    $exe = Get-ChildItem -Path $NpiDir -Filter 'nvidiaProfileInspector.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($exe) { return $exe.FullName }
    Write-Log '   Lade NVIDIA Profile Inspector von GitHub (Orbmu2k) …'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $url = 'https://github.com/Orbmu2k/nvidiaProfileInspector/releases/download/2.4.0.31/nvidiaProfileInspector.zip'
    try {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/Orbmu2k/nvidiaProfileInspector/releases/latest' -UseBasicParsing -TimeoutSec 15
        $asset = $rel.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
        if ($asset) { $url = $asset.browser_download_url }
    } catch {}
    if (-not (Test-Path $NpiDir)) { New-Item -ItemType Directory -Path $NpiDir -Force | Out-Null }
    $zip = Join-Path $NpiDir 'npi.zip'
    $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try { Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 60 } finally { $ProgressPreference = $old }
    Expand-Archive -Path $zip -DestinationPath $NpiDir -Force
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    $exe = Get-ChildItem -Path $NpiDir -Filter 'nvidiaProfileInspector.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) { throw 'NVIDIA Profile Inspector konnte nicht geladen werden.' }
    return $exe.FullName
}

function Get-NvClassKeys {
    $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    foreach ($k in @(Get-ChildItem -LiteralPath $base -ErrorAction SilentlyContinue)) {
        if ($k.PSChildName -notmatch '^\d{4}$') { continue }
        $prov = Get-RegValue $k.PSPath 'ProviderName'
        if ($prov -match 'NVIDIA') { "$base\$($k.PSChildName)" }
    }
}

function Import-NvSet($settings, $useDefaults, $tag) {
    $exe = Get-ProfileInspector
    $nip = Join-Path $BackupDir ("nvidia_$tag" + $(if ($useDefaults) { '_standard' } else { '' }) + '.nip')
    New-NipFile $nip $useDefaults $settings
    $p = Start-Process -FilePath $exe -ArgumentList "-silent `"$nip`"" -Wait -PassThru -WindowStyle Hidden
    if ($p.ExitCode -ne 0) { throw "Profile Inspector meldet Fehler (Code $($p.ExitCode))." }
}

function Import-NvProfile($useDefaults) {
    $exe = Get-ProfileInspector
    $nip = Join-Path $BackupDir $(if ($useDefaults) { 'nvidia_standard.nip' } else { 'nvidia_max.nip' })
    New-NipFile $nip $useDefaults
    $p = Start-Process -FilePath $exe -ArgumentList "-silent `"$nip`"" -Wait -PassThru -WindowStyle Hidden
    if ($p.ExitCode -ne 0) { throw "Profile Inspector meldet Fehler (Code $($p.ExitCode))." }
}

# ---------------------------------------------------------------- Tweak-Definitionen
# Kind 'Toggle' = an/aus, umkehrbar  ·  Kind 'Action' = einmalige Aktion
function New-Tweak([hashtable]$h) {
    $defaults = @{ Kind='Toggle'; Reg=@(); Apply=$null; Revert=$null; Test=$null; Recommended=$false; MinBuild=0; Sub=$false; Parent=$null; NoAuto=$false; NeedNvidia=$false
                   Applied=$false; Toggle=$null; Badge=$null; BadgeText=$null }
    foreach ($k in $defaults.Keys) { if (-not $h.ContainsKey($k)) { $h[$k] = $defaults[$k] } }
    [pscustomobject]$h
}

$CDM = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'

$Tweaks = @(
    # ---------- Leistung
    (New-Tweak @{ Id='PowerPlan'; Category='Leistung'; Title='Maximale Leistung (eigener Energieplan)'
        Desc='Eigener Plan auf Basis von „Ultimative Leistung“: alle Kerne aktiv, aggressiver Boost, kein Energiesparen bei PCIe, USB, WLAN und Festplatte, kein Standby am Netzteil. Mehr Wärme und Stromverbrauch.'
        Test  = { (Get-ActiveScheme) -eq $MaxPlan -or (Load-Backup).ContainsKey('PowerOverlay') }
        Apply = { param($backup)
            if (-not $backup.ContainsKey('PowerScheme')) { $backup['PowerScheme'] = @{ Value = (Get-ActiveScheme) } }

            # 1) Eigenen Plan anlegen (Ultimative Leistung -> Höchstleistung -> Ausbalanciert als Vorlage)
            if (-not (((powercfg /list) | Out-String) -match $MaxPlan)) {
                foreach ($base in @($UltimatePlan, $HighPerf, $Balanced)) {
                    powercfg -duplicatescheme $base $MaxPlan 2>$null | Out-Null
                    if ($LASTEXITCODE -eq 0) { break }
                }
                powercfg -changename $MaxPlan 'WinTweak Max Leistung' 'Kein Energiesparen - volle Leistung (WinTweak)' 2>$null | Out-Null
            }

            # 2) Alle Stromsparfunktionen aus (Netzteil + Akku). Nicht vorhandene Einstellungen werden übersprungen.
            $set = @(
                @('SUB_PROCESSOR','PROCTHROTTLEMIN',5,5)           # Minimaler CPU-Takt 5 % (100 % = eigener Haken darunter)
                @('SUB_PROCESSOR','PROCTHROTTLEMAX',100,100)       # Maximaler CPU-Takt 100 %
                @('SUB_PROCESSOR','PROCTHROTTLEMIN1',5,5)          # dto. für Effizienzkerne (Intel 12.+ Gen.)
                @('SUB_PROCESSOR','PROCTHROTTLEMAX1',100,100)
                @('SUB_PROCESSOR','CPMINCORES',100,100)            # Kein Core Parking – alle Kerne aktiv
                @('SUB_PROCESSOR','CPMINCORES1',100,100)
                @('SUB_PROCESSOR','PERFBOOSTMODE',2,2)             # Turbo-Boost: aggressiv
                @('SUB_PROCESSOR','PERFEPP',0,0)                   # Energie-/Leistungspräferenz: volle Leistung
                @('SUB_PROCESSOR','PERFEPP1',0,0)
                @('SUB_PCIEXPRESS','ASPM',0,0)                     # PCIe-Energiesparen aus (GPU, NVMe)
                @('SUB_DISK','DISKIDLE',0,0)                       # Festplatte nie abschalten
                @('2a737441-1930-4402-8d77-b2bebba308a3','48e6b7a6-50f5-4782-a5d4-53bb8f07e226',0,0)  # USB selektives Energiesparen aus
                @('19cbb8fa-5279-450e-9fac-8a3d5fedd0c1','12bbebe6-58d6-4636-95bb-3217ef867c1a',0,0)  # WLAN: Höchstleistung
                @('SUB_ENERGYSAVER','ESBATTTHRESHOLD',0,0)         # Energiesparmodus nie automatisch aktivieren
                @('SUB_SLEEP','STANDBYIDLE',0,$null)               # Am Netzteil nie in Standby
                @('SUB_SLEEP','HIBERNATEIDLE',0,$null)
            )
            foreach ($v in $set) {
                powercfg -setacvalueindex $MaxPlan $v[0] $v[1] $v[2] 2>$null | Out-Null
                if ($null -ne $v[3]) { powercfg -setdcvalueindex $MaxPlan $v[0] $v[1] $v[3] 2>$null | Out-Null }
            }

            # 3) Aktivieren – auf Geräten mit „Modern Standby“ geht das nicht, dann Windows-Modus „Beste Leistung“
            powercfg /setactive $MaxPlan 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0 -or (Get-ActiveScheme) -ne $MaxPlan) {
                powercfg /overlaysetactive $BestPerfOverlay 2>$null | Out-Null
                if ($LASTEXITCODE -ne 0) { throw 'Energieplan konnte nicht aktiviert werden.' }
                $backup['PowerOverlay'] = @{ Value = 'best' }
                Write-Log '   Dieses Gerät erlaubt keine eigenen Pläne – Windows-Modus „Beste Leistung“ gesetzt.'
            } else {
                Write-Log '   Plan „WinTweak Max Leistung“ aktiv.'
            } }
        Revert = { param($backup)
            $prev = $Balanced
            if ($backup.ContainsKey('PowerScheme') -and $backup['PowerScheme'].Value -and $backup['PowerScheme'].Value -ne $MaxPlan) {
                $prev = $backup['PowerScheme'].Value
            }
            powercfg /setactive $prev 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0) { powercfg /setactive $Balanced 2>$null | Out-Null }
            if ($backup.ContainsKey('PowerOverlay')) {
                powercfg /overlaysetactive '00000000-0000-0000-0000-000000000000' 2>$null | Out-Null
                $backup.Remove('PowerOverlay')
            }
            powercfg -delete $MaxPlan 2>$null | Out-Null
            $backup.Remove('PowerScheme') } })

    (New-Tweak @{ Id='CpuFull'; Category='Leistung'; Sub=$true; Parent='PowerPlan'; Title='CPU dauerhaft auf vollem Takt'
        Desc='Nur mit „Maximale Leistung“: Der Prozessor taktet nie herunter (Mindesttakt 100 %). Etwas schnellere Reaktion, aber deutlich mehr Wärme, Lüfterlärm und Stromverbrauch.'
        Test  = {
            if ((Get-ActiveScheme) -ne $MaxPlan) { return $false }
            $hex = [regex]::Matches(((powercfg /query $MaxPlan SUB_PROCESSOR PROCTHROTTLEMIN) | Out-String), '0x[0-9a-fA-F]{8}')
            ($hex.Count -ge 2) -and ([Convert]::ToInt32($hex[$hex.Count - 2].Value, 16) -eq 100) }
        Apply = { param($backup)
            if ((Get-ActiveScheme) -ne $MaxPlan) { throw 'Zuerst „Maximale Leistung“ aktivieren (auf diesem Gerät evtl. nicht möglich).' }
            foreach ($k in 'PROCTHROTTLEMIN','PROCTHROTTLEMIN1') {
                powercfg -setacvalueindex $MaxPlan SUB_PROCESSOR $k 100 2>$null | Out-Null
                powercfg -setdcvalueindex $MaxPlan SUB_PROCESSOR $k 100 2>$null | Out-Null
            }
            powercfg /setactive $MaxPlan 2>$null | Out-Null }
        Revert = { param($backup)
            foreach ($k in 'PROCTHROTTLEMIN','PROCTHROTTLEMIN1') {
                powercfg -setacvalueindex $MaxPlan SUB_PROCESSOR $k 5 2>$null | Out-Null
                powercfg -setdcvalueindex $MaxPlan SUB_PROCESSOR $k 5 2>$null | Out-Null
            }
            if ((Get-ActiveScheme) -eq $MaxPlan) { powercfg /setactive $MaxPlan 2>$null | Out-Null } } })

    (New-Tweak @{ Id='PowerThrottling'; Category='Leistung'; Title='CPU Power Throttling aus'; Recommended=$true
        Desc='Windows bremst Programme im Hintergrund nicht mehr aus (EcoQoS / „Effizienzmodus“) und schiebt sie nicht auf langsame Effizienzkerne. Hilft z. B. Discord, OBS, Musik oder Downloads neben dem Spiel. Leicht höherer Stromverbrauch.'
        Reg = @( @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'; Name='PowerThrottlingOff'; Value=1; Type='DWord' } ) })

    (New-Tweak @{ Id='DynamicTick'; Category='Leistung'; Title='Dynamic Tick deaktivieren (Boot-Einstellung)'
        Desc="Der System-Timer tickt immer gleichmäßig weiter, statt im Leerlauf Ticks auszulassen (bcdedit disabledynamictick). Benötigt Neustart.`n`n+ Vorteile: gleichmäßigere Timer und Reaktionszeiten, kann in LatencyMon ruhigere Werte zeigen, letzter Stromspar-Mechanismus beim Timer aus, jederzeit umkehrbar.`n`n– Nachteile: auf aktuellen Windows-11-PCs meist kein messbarer FPS- oder Input-Lag-Gewinn, CPU schläft im Leerlauf weniger tief (etwas mehr Strom und Wärme, bei Laptops kürzere Akkulaufzeit), ändert die Boot-Konfiguration – bei aktivem BitLocker kann Windows einmalig nach dem Wiederherstellungsschlüssel fragen."
        Test   = { ((bcdedit /enum '{current}') | Out-String) -match '(?im)^\s*disabledynamictick\s+(Yes|Ja)\s*$' }
        Apply  = { param($backup)
            $before = ((bcdedit /enum '{current}') | Out-String) -match '(?im)^\s*disabledynamictick\s+(Yes|Ja)\s*$'
            if (-not $backup.ContainsKey('DynamicTick')) { $backup['DynamicTick'] = @{ Value = $before } }
            bcdedit /set '{current}' disabledynamictick yes | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'bcdedit konnte die Boot-Einstellung nicht setzen.' }
            Write-Log '   Dynamic Tick deaktiviert – wirkt nach Neustart.' }
        Revert = { param($backup)
            $wasSet = $backup.ContainsKey('DynamicTick') -and $backup['DynamicTick'].Value
            if (-not $wasSet) { bcdedit /deletevalue '{current}' disabledynamictick | Out-Null }
            $backup.Remove('DynamicTick')
            Write-Log '   Dynamic Tick wieder auf Windows-Standard – wirkt nach Neustart.' } })

    (New-Tweak @{ Id='DevicePower'; Category='Leistung'; Title='Energiesparen für alle Geräte aus'
        Desc='Windows darf Netzwerkkarte, WLAN, USB-Hubs, Maus, Tastatur, Headset & Co. nicht mehr zum Stromsparen abschalten („Computer kann das Gerät ausschalten“). Verhindert Verbindungsabbrüche, Input-Aussetzer und Ping-Spitzen. Netzwerk-Änderungen wirken nach Neustart.'
        Test   = { (Load-Backup).ContainsKey('DevPower') }
        Apply  = { param($backup)
            $changed = @()
            foreach ($d in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)) {
                if ($d.Enable) {
                    try { Set-CimInstance -InputObject $d -Property @{ Enable = $false } -ErrorAction Stop; $changed += $d.InstanceName } catch {}
                }
            }
            $nics = @()
            foreach ($n in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)) {
                try { Disable-NetAdapterPowerManagement -Name $n.Name -NoRestart -ErrorAction Stop; $nics += $n.Name } catch {}
            }
            if (-not $backup.ContainsKey('DevPower')) { $backup['DevPower'] = @{ Value = $changed; Nics = $nics } }
            Write-Log "   $($changed.Count) Gerät(e) und $($nics.Count) Netzwerkadapter vom Energiesparen ausgenommen." }
        Revert = { param($backup)
            if ($backup.ContainsKey('DevPower')) {
                $names = @($backup['DevPower'].Value)
                foreach ($d in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)) {
                    if ($names -contains $d.InstanceName) { try { Set-CimInstance -InputObject $d -Property @{ Enable = $true } -ErrorAction Stop } catch {} }
                }
                foreach ($n in @($backup['DevPower'].Nics)) {
                    try { Enable-NetAdapterPowerManagement -Name $n -NoRestart -ErrorAction Stop } catch {}
                }
                $backup.Remove('DevPower')
            } } })

    (New-Tweak @{ Id='NicPower'; Category='Leistung'; Title='Netzwerkkarte: Energiesparen aus'
        Desc='Schaltet die Stromsparfunktionen im Treiber von LAN- und WLAN-Karte ab: Energy Efficient Ethernet (EEE), Green Ethernet, Power Saving Mode, Gigabit Lite, Ultra Low Power, System Idle Power Saver, Selective Suspend, WLAN-Energiesparen u. a. Gegen Ping-Spitzen und Mikro-Aussetzer. Wirkt nach Neustart.'
        Test   = { (Load-Backup).ContainsKey('NicPower') }
        Apply  = { param($backup)
            $phys  = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
            $props = @(Get-NetAdapterAdvancedProperty -Name * -AllProperties -ErrorAction SilentlyContinue | Where-Object { $phys -contains $_.Name })
            $n = 0; $seen = 0
            foreach ($pr in $props) {
                $label = $(if ($pr.DisplayName) { $pr.DisplayName } else { $pr.RegistryKeyword })
                # Weg 1: bekannte Treiber-Kennung -> Wert 0
                if ($NicPowerKeywords -contains $pr.RegistryKeyword) {
                    $seen++
                    $cur = "$(@($pr.RegistryValue)[0])"
                    if ($cur -eq '0') { continue }
                    $valid = @($pr.ValidRegistryValues)
                    if ($valid.Count -gt 0 -and -not ($valid -contains '0')) { continue }
                    try {
                        Set-NetAdapterAdvancedProperty -Name $pr.Name -RegistryKeyword $pr.RegistryKeyword -RegistryValue '0' -NoRestart -ErrorAction Stop
                        $key = "Nic|$($pr.Name)|$($pr.RegistryKeyword)"
                        if (-not $backup.ContainsKey($key)) { $backup[$key] = @{ Value = $cur } }
                        Write-Log "   $($pr.Name): $label aus"; $n++
                    } catch {}
                    continue
                }
                # Weg 2: am angezeigten Namen erkennen (Deutsch/Englisch) -> Anzeigewert „Deaktiviert/Aus“
                if (-not $pr.DisplayName) { continue }
                if ($pr.DisplayName -notmatch $NicPowerNamePattern -or $pr.DisplayName -match $NicPowerExclude) { continue }
                $seen++
                $opts = @($pr.ValidDisplayValues)
                $target = $opts | Where-Object { $_ -match '^(Disabled|Disable|Off|Deaktiviert|Deaktivieren|Aus|Ausgeschaltet|No SMPS|Kein SMPS)$' } | Select-Object -First 1
                if (-not $target -or $pr.DisplayValue -eq $target) { continue }
                try {
                    Set-NetAdapterAdvancedProperty -Name $pr.Name -DisplayName $pr.DisplayName -DisplayValue $target -NoRestart -ErrorAction Stop
                    $key = "NicD|$($pr.Name)|$($pr.DisplayName)"
                    if (-not $backup.ContainsKey($key)) { $backup[$key] = @{ Value = $pr.DisplayValue } }
                    Write-Log "   $($pr.Name): $label -> $target"; $n++
                } catch {}
            }
            $backup['NicPower'] = @{ Value = $n }
            if ($n -gt 0)        { Write-Log "   $n Einstellung(en) geändert – wirkt nach Neustart." }
            elseif ($seen -gt 0) { Write-Log "   $seen Stromspar-Option(en) gefunden – alle waren bereits aus." }
            else {
                Write-Log '   Dein Netzwerktreiber bietet keine bekannten Stromspar-Optionen an. Gefundene Optionen:'
                foreach ($pr in $props) { if ($pr.DisplayName) { Write-Log "     $($pr.Name): $($pr.DisplayName) = $($pr.DisplayValue)  [$($pr.RegistryKeyword)]" } }
            } }
        Revert = { param($backup)
            foreach ($key in @($backup.Keys | Where-Object { $_ -like 'Nic|*' })) {
                $parts = $key.Split('|')
                try { Set-NetAdapterAdvancedProperty -Name $parts[1] -RegistryKeyword $parts[2] -RegistryValue "$($backup[$key].Value)" -NoRestart -ErrorAction Stop } catch {}
                $backup.Remove($key)
            }
            foreach ($key in @($backup.Keys | Where-Object { $_ -like 'NicD|*' })) {
                $parts = $key.Split('|', 3)
                try { Set-NetAdapterAdvancedProperty -Name $parts[1] -DisplayName $parts[2] -DisplayValue "$($backup[$key].Value)" -NoRestart -ErrorAction Stop } catch {}
                $backup.Remove($key)
            }
            $backup.Remove('NicPower') } })

    (New-Tweak @{ Id='VisualFx'; Category='Leistung'; Title='Animationen reduzieren'
        Desc='Schaltet Fenster- und Taskleisten-Animationen ab. Spürbar flotter auf älteren PCs (wirkt nach Neuanmeldung).'
        Reg = @(
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name='VisualFXSetting'; Value=3; Type='DWord' }
            @{ Path='HKCU:\Control Panel\Desktop\WindowMetrics'; Name='MinAnimate'; Value='0'; Type='String'; Default='1' }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarAnimations'; Value=0; Type='DWord'; Default=1 }
        ) })

    (New-Tweak @{ Id='StartupDelay'; Category='Leistung'; Title='Autostart-Verzögerung entfernen'; Recommended=$true
        Desc='Autostart-Programme starten sofort nach der Anmeldung statt mit künstlicher Verzögerung.'
        Reg = @( @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; Name='StartupDelayInMSec'; Value=0; Type='DWord' } ) })

    (New-Tweak @{ Id='MenuDelay'; Category='Leistung'; Title='Menüs schneller öffnen'; Recommended=$true
        Desc='Verkürzt die Verzögerung beim Aufklappen von Untermenüs von 400 ms auf 100 ms.'
        Reg = @( @{ Path='HKCU:\Control Panel\Desktop'; Name='MenuShowDelay'; Value='100'; Type='String'; Default='400' } ) })

    (New-Tweak @{ Id='Hibernate'; Category='Leistung'; Title='Ruhezustand deaktivieren'
        Desc='Löscht hiberfil.sys und gibt mehrere GB frei. Deaktiviert damit auch den Schnellstart.'
        Test   = { (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled') -eq 0 }
        Apply  = { param($backup) powercfg /hibernate off }
        Revert = { param($backup) powercfg /hibernate on } })

    (New-Tweak @{ Id='Debloat'; Category='Leistung'; Kind='Group'; Title='Windows Debloat'
        Desc='Ein Schalter für alles darunter: KI, Ballast, Telemetrie, Werbung, Ortung und vorinstallierte Apps. Einzelne Punkte kannst du unten an- und abwählen. „Edge entfernen“ wird nie automatisch mit ausgewählt.' })

    (New-Tweak @{ Id='NoAI'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Windows-KI deaktivieren'
        Desc='Schaltet Copilot (inkl. Taskleisten-Knopf), Recall-Schnappschüsse, Click to Do, die KI in Paint (Cocreator, Generative Füllung, Image Creator) und im Editor sowie die Copilot-Seitenleiste in Edge ab.'
        Reg = @(
            @{ Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot'; Name='TurnOffWindowsCopilot'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; Name='TurnOffWindowsCopilot'; Value=1; Type='DWord' }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ShowCopilotButton'; Value=0; Type='DWord' }
            @{ Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI'; Name='DisableAIDataAnalysis'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name='DisableAIDataAnalysis'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name='AllowRecallEnablement'; Value=0; Type='DWord' }
            @{ Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI'; Name='DisableClickToDo'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name='DisableClickToDo'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name='DisableCocreator'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name='DisableGenerativeFill'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name='DisableImageCreator'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\WindowsNotepad'; Name='DisableAIFeatures'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='HubsSidebarEnabled'; Value=0; Type='DWord' }
        ) })

    (New-Tweak @{ Id='DebloatCore'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Hintergrund-Ballast entfernen'
        Desc='Entfernt Ballast im Hintergrund: Widgets und News, Chat-Symbol, automatisch installierte Werbe-Apps, Telemetrie-Dienst (DiagTrack), Update-Verteilung an fremde PCs, Edge-Hintergrundprozesse und Feedback-Abfragen.'
        Reg = @(
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name='AllowNewsAndInterests'; Value=0; Type='DWord' }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarMn'; Value=0; Type='DWord'; Default=1 }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name='DisableWindowsConsumerFeatures'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name='DODownloadMode'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='StartupBoostEnabled'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='BackgroundModeEnabled'; Value=0; Type='DWord' }
            @{ Path='HKCU:\Software\Microsoft\Siuf\Rules'; Name='NumberOfSIUFInPeriod'; Value=0; Type='DWord' }
        )
        Apply = { param($backup)
            foreach ($svc in $DebloatServices) {
                $sv = Get-Service -Name $svc -ErrorAction SilentlyContinue
                if (-not $sv) { continue }
                if (-not $backup.ContainsKey("Svc|$svc")) { $backup["Svc|$svc"] = @{ Value = "$($sv.StartType)" } }
                Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
                Set-Service -Name $svc -StartupType Disabled -ErrorAction SilentlyContinue
                Write-Log "   Dienst deaktiviert: $svc"
            } }
        Revert = { param($backup)
            foreach ($svc in $DebloatServices) {
                if (-not (Get-Service -Name $svc -ErrorAction SilentlyContinue)) { continue }
                $start = 'Automatic'
                if ($backup.ContainsKey("Svc|$svc") -and $backup["Svc|$svc"].Value) { $start = $backup["Svc|$svc"].Value }
                Set-Service -Name $svc -StartupType $start -ErrorAction SilentlyContinue
                if ($start -ne 'Disabled') { Start-Service -Name $svc -ErrorAction SilentlyContinue }
                $backup.Remove("Svc|$svc")
            } } })

    (New-Tweak @{ Id='Telemetry'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Telemetrie & Diagnosedaten aus'; Recommended=$true
        Desc='Diagnosedaten auf das Minimum der Windows-Edition, keine „maßgeschneiderten Erfahrungen“ aus Diagnosedaten, kein Senden von Eingabe- und Schreibdaten.'
        Reg = @(
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='AllowTelemetry'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection'; Name='AllowTelemetry'; Value=0; Type='DWord' }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; Name='TailoredExperiencesWithDiagnosticDataEnabled'; Value=0; Type='DWord'; Default=1 }
            @{ Path='HKCU:\Software\Microsoft\Input\TIPC'; Name='Enabled'; Value=0; Type='DWord' }
        ) })

    (New-Tweak @{ Id='Activity'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Aktivitätsverlauf & App-Start-Tracking aus'; Recommended=$true
        Desc='Windows speichert und sendet keinen Verlauf geöffneter Apps und Dateien mehr und protokolliert nicht, welche Programme du startest.'
        Reg = @(
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='PublishUserActivities'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='UploadUserActivities'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='EnableActivityFeed'; Value=0; Type='DWord' }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='Start_TrackProgs'; Value=0; Type='DWord'; Default=1 }
        ) })

    (New-Tweak @{ Id='AdId'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Personalisierte Werbung aus'; Recommended=$true
        Desc='Deaktiviert die Werbe-ID, mit der Apps dich für zielgerichtete Werbung verfolgen, und die Sprachlisten-Abfrage durch Webseiten.'
        Reg = @(
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; Name='Enabled'; Value=0; Type='DWord'; Default=1 }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'; Name='DisabledByGroupPolicy'; Value=1; Type='DWord' }
            @{ Path='HKCU:\Control Panel\International\User Profile'; Name='HttpAcceptLanguageOptOut'; Value=1; Type='DWord' }
        ) })

    (New-Tweak @{ Id='Tips'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Tipps, Vorschläge & Werbung überall aus'; Recommended=$true
        Desc='Keine Vorschläge und Werbung im Startmenü, in den Einstellungen, auf dem Sperrbildschirm und im Explorer, keine „Gerät fertig einrichten“-Hinweise, keine automatisch installierten Werbe-Apps.'
        Reg = @(
            @{ Path=$CDM; Name='SubscribedContent-338389Enabled'; Value=0; Type='DWord'; Default=1 }   # Tipps & Tricks
            @{ Path=$CDM; Name='SubscribedContent-338388Enabled'; Value=0; Type='DWord'; Default=1 }   # Startmenü-Vorschläge
            @{ Path=$CDM; Name='SubscribedContent-338387Enabled'; Value=0; Type='DWord'; Default=1 }   # Sperrbildschirm-Tipps
            @{ Path=$CDM; Name='SubscribedContent-338393Enabled'; Value=0; Type='DWord'; Default=1 }   # Vorschläge in Einstellungen
            @{ Path=$CDM; Name='SubscribedContent-353694Enabled'; Value=0; Type='DWord'; Default=1 }
            @{ Path=$CDM; Name='SubscribedContent-353696Enabled'; Value=0; Type='DWord'; Default=1 }
            @{ Path=$CDM; Name='SubscribedContent-310093Enabled'; Value=0; Type='DWord'; Default=1 }   # Willkommens-Erlebnis
            @{ Path=$CDM; Name='RotatingLockScreenOverlayEnabled'; Value=0; Type='DWord'; Default=1 }
            @{ Path=$CDM; Name='SystemPaneSuggestionsEnabled';    Value=0; Type='DWord'; Default=1 }
            @{ Path=$CDM; Name='SilentInstalledAppsEnabled';      Value=0; Type='DWord'; Default=1 }
            @{ Path=$CDM; Name='SoftLandingEnabled';              Value=0; Type='DWord'; Default=1 }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='Start_IrisRecommendations'; Value=0; Type='DWord'; Default=1 }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ShowSyncProviderNotifications'; Value=0; Type='DWord'; Default=1 }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement'; Name='ScoobeSystemSettingEnabled'; Value=0; Type='DWord'; Default=1 }
        ) })

    (New-Tweak @{ Id='EdgeAds'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Werbung & Tracking in Microsoft Edge aus'; Recommended=$true
        Desc='Keine Empfehlungen, Shopping-Hinweise, News-Feed auf der neuen Registerkarte und keine Datensammlung für personalisierte Werbung in Edge.'
        Reg = @(
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='PersonalizationReportingEnabled'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='ShowRecommendationsEnabled'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='SpotlightExperiencesAndRecommendationsEnabled'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='EdgeShoppingAssistantEnabled'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='NewTabPageContentEnabled'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='HideFirstRunExperience'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='DiagnosticData'; Value=0; Type='DWord' }
        ) })

    (New-Tweak @{ Id='BingSearch'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Bing-Websuche im Startmenü aus'; Recommended=$true
        Desc='Die Startmenü-Suche durchsucht nur noch deinen PC – schneller und ohne Webanfragen.'
        Reg = @( @{ Path='HKCU:\Software\Policies\Microsoft\Windows\Explorer'; Name='DisableSearchBoxSuggestions'; Value=1; Type='DWord' } ) })

    (New-Tweak @{ Id='Location'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='Ortungsdienste & „Mein Gerät suchen“ aus'
        Desc='Schaltet die Windows-Standortermittlung und den Standortzugriff für Apps ab und deaktiviert die Standortverfolgung von „Mein Gerät suchen“. Wetter und Karten kennen deinen Ort dann nicht mehr automatisch.'
        Reg = @(
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location'; Name='Value'; Value='Deny'; Type='String'; Default='Allow' }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location'; Name='Value'; Value='Deny'; Type='String'; Default='Allow' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors'; Name='DisableLocation'; Value=1; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice'; Name='AllowFindMyDevice'; Value=0; Type='DWord' }
            @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice'; Name='LocationSyncEnabled'; Value=0; Type='DWord' }
        ) })

    (New-Tweak @{ Id='SettingsHome'; Category='Leistung'; Sub=$true; Parent='Debloat'; Title='„Startseite“ in den Einstellungen ausblenden'; MinBuild=22621
        Desc='Blendet die Startseite der Windows-Einstellungen samt Microsoft-365- und Game-Pass-Werbung komplett aus. Die Einstellungen öffnen direkt bei „System“.'
        Reg = @( @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name='SettingsPageVisibility'; Value='hide:home'; Type='String' } ) })

    (New-Tweak @{ Id='BloatApps'; Category='Leistung'; Kind='Action'; Sub=$true; Parent='Debloat'; Title='Vorinstallierte Apps entfernen'
        Desc='Deinstalliert u. a. Copilot-App, Bing News/Wetter, Tipps, Hilfe, Solitaire, Karten, Filme & TV, Clipchamp, Power Automate, To Do, Feedback-Hub, Office-Hub, Outlook (neu + Mail/Kalender) und die Xbox-App. Die Xbox-Anmeldung für Spiele bleibt erhalten. Lässt sich über den Microsoft Store wieder installieren.'
        Apply = { param($backup)
            $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)
            $n = 0
            foreach ($app in $BloatApps) {
                $pk = @(Get-AppxPackage -AllUsers -Name $app -ErrorAction SilentlyContinue)
                if ($pk.Count -gt 0) {
                    $pk | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue
                    $n++; Write-Log "   entfernt: $app"
                }
                $prov | Where-Object DisplayName -eq $app |
                    Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null
                Update-UI
            }
            Write-Log "   $n App(s) entfernt." } })

    (New-Tweak @{ Id='RemoveEdge'; Category='Leistung'; Kind='Action'; Sub=$true; Parent='Debloat'; NoAuto=$true; Title='Microsoft Edge entfernen'
        Desc='Deinstalliert den Edge-Browser und verhindert die automatische Neuinstallation. WebView2 bleibt erhalten, damit andere Apps weiter funktionieren. Vorher unbedingt einen anderen Browser installieren!'
        Apply = { param($backup)
            $edgeDir = Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application'
            $setup = Get-ChildItem -Path "$edgeDir\*\Installer\setup.exe" -ErrorAction SilentlyContinue |
                     Sort-Object FullName -Descending | Select-Object -First 1
            if (-not $setup) { Write-Log '   Edge ist nicht installiert.'; return }
            $ok = [Windows.MessageBox]::Show(
                "Microsoft Edge wird jetzt deinstalliert.`n`nHast du bereits einen anderen Browser (z. B. Chrome, Firefox, Brave) installiert?`nOhne Browser kannst du keinen neuen mehr herunterladen.",
                'Edge entfernen', 'YesNo', 'Warning')
            if ($ok -ne 'Yes') { throw 'Abgebrochen – zuerst einen anderen Browser installieren.' }
            Set-RegValue 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdateDev' 'AllowUninstall' 1 'DWord'
            Set-RegValue 'HKLM:\SOFTWARE\Microsoft\EdgeUpdate' 'DoNotUpdateToEdgeWithChromium' 1 'DWord'
            Get-Process -Name msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Process -FilePath $setup.FullName -ArgumentList '--uninstall --system-level --verbose-logging --force-uninstall' -Wait -WindowStyle Hidden
            Start-Sleep -Seconds 2
            if (Test-Path (Join-Path $edgeDir 'msedge.exe')) {
                Write-Log '   Windows hat die Deinstallation blockiert – Edge ist noch vorhanden.'
            } else {
                Get-ChildItem "$env:PUBLIC\Desktop\Microsoft Edge.lnk", "$env:USERPROFILE\Desktop\Microsoft Edge.lnk" -ErrorAction SilentlyContinue |
                    Remove-Item -Force -ErrorAction SilentlyContinue
                Write-Log '   Microsoft Edge wurde entfernt.'
            } } })

    # ---------- GPU
    (New-Tweak @{ Id='HAGS'; Category='GPU'; Title='Hardwarebeschleunigte GPU-Planung'; MinBuild=19041; Recommended=$true
        Desc='Die Grafikkarte verwaltet ihren Speicher selbst statt über die CPU. Weniger Latenz, nötig für DLSS Frame Generation. Benötigt Neustart und eine aktuelle GPU (NVIDIA GTX 1000+, AMD RX 5000+).'
        Reg = @( @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name='HwSchMode'; Value=2; Type='DWord'; Default=1 } ) })

    (New-Tweak @{ Id='GameMode'; Category='GPU'; Title='Spielmodus aktivieren'; Recommended=$true
        Desc='Windows gibt laufenden Spielen Vorrang bei CPU und GPU und verschiebt Updates und Hintergrundaufgaben während des Spielens.'
        Reg = @(
            @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AutoGameModeEnabled'; Value=1; Type='DWord' }
            @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AllowAutoGameMode'; Value=1; Type='DWord' }
        ) })

    (New-Tweak @{ Id='GamePriority'; Category='GPU'; Title='Höchste Priorität für Spiele'; Recommended=$true
        Desc='Spiele bekommen beim Windows-Multimedia-Planer höchste GPU-, CPU- und Datenträger-Priorität. Hintergrundaufgaben erhalten weniger Reserve, das Netzwerk wird beim Spielen nicht gedrosselt.'
        Reg = @(
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='GPU Priority'; Value=8; Type='DWord'; Default=8 }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='Priority'; Value=6; Type='DWord'; Default=2 }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='Scheduling Category'; Value='High'; Type='String'; Default='Medium' }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='SFIO Priority'; Value='High'; Type='String'; Default='Normal' }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name='SystemResponsiveness'; Value=10; Type='DWord'; Default=20 }
            @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name='NetworkThrottlingIndex'; Value=-1; Type='DWord'; Default=10 }
        ) })

    (New-Tweak @{ Id='WindowedOpt'; Category='GPU'; Title='Optimierungen für Fenster-Spiele & VRR'; MinBuild=22621
        Desc='Spiele im Fenster- und randlosen Modus laufen mit derselben niedrigen Latenz wie im Vollbild und unterstützen Auto-HDR. G-Sync/FreeSync wird auch für ältere DirectX-11-Spiele genutzt.'
        Reg = @( @{ Path='HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'; Name='DirectXUserGlobalSettings'; Value='SwapEffectUpgradeEnable=1;VRROptimizeEnable=1;'; Type='String' } ) })

    (New-Tweak @{ Id='NoFSO'; Category='GPU'; Title='Vollbildoptimierungen deaktivieren'
        Desc='Echtes exklusives Vollbild statt Windows-Vollbildoptimierung. Kann bei älteren Spielen Input-Lag und Ruckler senken; bei neueren Spielen oft kein Unterschied. Alt+Tab dauert etwas länger.'
        Reg = @(
            @{ Path='HKCU:\System\GameConfigStore'; Name='GameDVR_FSEBehaviorMode'; Value=2; Type='DWord' }
            @{ Path='HKCU:\System\GameConfigStore'; Name='GameDVR_FSEBehavior'; Value=2; Type='DWord' }
            @{ Path='HKCU:\System\GameConfigStore'; Name='GameDVR_HonorUserFSEBehaviorMode'; Value=1; Type='DWord' }
            @{ Path='HKCU:\System\GameConfigStore'; Name='GameDVR_DXGIHonorFSEWindowsCompatible'; Value=1; Type='DWord' }
        ) })

    (New-Tweak @{ Id='NvProfile'; Category='GPU'; NeedNvidia=$true; Title='NVIDIA: Beste Treiber-Einstellungen (Profile Inspector)'
        Desc='Setzt global im NVIDIA-Treiber (sichtbar im NVIDIA Control Panel): Energieverwaltung auf maximale Leistung, Modus niedrige Latenz ein, Shader-Cache unbegrenzt, Threaded Optimization ein, Texturfilterung auf hohe Leistung, V-Sync aus, Ansel aus. Lädt dafür einmalig das Open-Source-Tool NVIDIA Profile Inspector.'
        Test   = { (Load-Backup).ContainsKey('NvProfile') }
        Apply  = { param($backup)
            Import-NvProfile $false
            $backup['NvProfile'] = @{ Value = (Get-Date).ToString('s') }
            Write-Log '   NVIDIA-Profil übernommen – im NVIDIA Control Panel unter „3D-Einstellungen verwalten“ sichtbar.' }
        Revert = { param($backup)
            Import-NvProfile $true
            $backup.Remove('NvProfile')
            Write-Log '   NVIDIA-Einstellungen auf Treiber-Standard zurückgesetzt.' } })

    (New-Tweak @{ Id='GpuP0'; Category='GPU'; NeedNvidia=$true; Parent='NvProfile'; Title='GPU immer im höchsten Leistungszustand (P0)'
        Desc='Nur mit dem NVIDIA-Profil: Die Grafikkarte taktet nie in Stromsparstufen herunter, auch nicht im Leerlauf. Keine Takt-Einbrüche beim Spielstart, aber deutlich mehr Wärme, Lüfterlärm und Stromverbrauch. Benötigt Neustart.'
        Test   = {
            $keys = @(Get-NvClassKeys)
            ($keys.Count -gt 0) -and (@($keys | Where-Object { (Get-RegValue $_ 'DisableDynamicPstate') -ne 1 }).Count -eq 0) }
        Apply  = { param($backup)
            $keys = @(Get-NvClassKeys)
            if (-not $keys.Count) { throw 'Kein NVIDIA-Treiberschlüssel gefunden.' }
            foreach ($k in $keys) {
                $key = "$k|DisableDynamicPstate"
                if (-not $backup.ContainsKey($key)) { $cur = Get-RegValue $k 'DisableDynamicPstate'; $backup[$key] = @{ Existed = ($null -ne $cur); Value = $cur } }
                Set-RegValue $k 'DisableDynamicPstate' 1 'DWord'
            }
            Write-Log '   GPU-Leistungszustand P0 fixiert – wirkt nach Neustart.' }
        Revert = { param($backup)
            foreach ($k in @(Get-NvClassKeys)) {
                $key = "$k|DisableDynamicPstate"; $e = $backup[$key]
                if ($e -and $e.Existed) { Set-RegValue $k 'DisableDynamicPstate' $e.Value 'DWord' }
                else { Remove-ItemProperty -LiteralPath $k -Name 'DisableDynamicPstate' -ErrorAction SilentlyContinue }
                $backup.Remove($key)
            } } })

    (New-Tweak @{ Id='NvRefresh'; Category='GPU'; NeedNvidia=$true; Parent='NvProfile'; Recommended=$true; Title='Bildwiederholrate: Höchste verfügbare'
        Desc='Spiele laufen immer mit der maximalen Hz-Zahl deines Monitors, auch wenn sie selbst eine niedrigere anfordern (z. B. 60 Hz auf einem 144-Hz-Monitor).'
        Test   = { (Load-Backup).ContainsKey('NvRefresh') }
        Apply  = { param($backup) Import-NvSet $NvRefreshSettings $false 'refresh'; $backup['NvRefresh'] = @{ Value = 1 } }
        Revert = { param($backup) Import-NvSet $NvRefreshSettings $true 'refresh'; $backup.Remove('NvRefresh') } })

    (New-Tweak @{ Id='NvOglVsync'; Category='GPU'; NeedNvidia=$true; Parent='NvProfile'; Title='V-Sync auch für OpenGL & Vulkan aus'
        Desc='Erzwingt V-Sync aus auch bei OpenGL- und Vulkan-Spielen (z. B. Minecraft, Doom, manche Emulatoren). Das normale V-Sync-Aus im NVIDIA-Profil gilt nur für DirectX.'
        Test   = { (Load-Backup).ContainsKey('NvOglVsync') }
        Apply  = { param($backup) Import-NvSet $NvOglSettings $false 'oglvsync'; $backup['NvOglVsync'] = @{ Value = 1 } }
        Revert = { param($backup) Import-NvSet $NvOglSettings $true 'oglvsync'; $backup.Remove('NvOglVsync') } })

    (New-Tweak @{ Id='NvRebar'; Category='GPU'; NeedNvidia=$true; Parent='NvProfile'; Title='Resizable BAR für alle Spiele erzwingen (experimentell)'
        Desc='NVIDIA aktiviert rBAR normalerweise nur für ausgewählte Spiele. Erzwungen kann es in manchen Spielen mehr FPS bringen, in anderen weniger oder Abstürze verursachen. Nur zum Ausprobieren. Voraussetzung: rBAR/„Above 4G Decoding“ im BIOS aktiv und RTX 3000 oder neuer.'
        Test   = { (Load-Backup).ContainsKey('NvRebar') }
        Apply  = { param($backup) Import-NvSet $NvRebarSettings $false 'rebar'; $backup['NvRebar'] = @{ Value = 1 } }
        Revert = { param($backup) Import-NvSet $NvRebarSettings $true 'rebar'; $backup.Remove('NvRebar') } })

    (New-Tweak @{ Id='ShaderCache'; Category='GPU'; Kind='Action'; Title='Shader-Cache leeren'
        Desc='Löscht den DirectX-, NVIDIA-, AMD- und Intel-Shader-Cache. Hilft gegen Ruckler und Grafikfehler nach Treiber-Updates. Beim nächsten Spielstart werden die Shader einmal neu erstellt.'
        Apply = { param($backup)
            $paths = @(
                "$env:LOCALAPPDATA\D3DSCache",
                "$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache",
                "$env:LOCALAPPDATA\AMD\DxCache", "$env:LOCALAPPDATA\AMD\DxcCache", "$env:LOCALAPPDATA\AMD\VkCache",
                "$env:LOCALAPPDATA\Intel\ShaderCache", "$env:LOCALAPPDATA\..\LocalLow\Intel\ShaderCache"
            )
            $freed = 0
            foreach ($p in $paths) { if (Test-Path -LiteralPath $p) { $freed += Clear-Folder $p } }
            Write-Log ('   {0:N1} MB Shader-Cache gelöscht' -f ($freed / 1MB)) } })

    # ---------- Oberfläche
    (New-Tweak @{ Id='FileExt'; Category='Oberfläche'; Title='Dateiendungen anzeigen'; Recommended=$true
        Desc='Zeigt Endungen wie .exe oder .pdf im Explorer an – praktisch und schützt vor getarnten Dateien.'
        Reg = @( @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='HideFileExt'; Value=0; Type='DWord'; Default=1 } ) })

    (New-Tweak @{ Id='ThisPC'; Category='Oberfläche'; Title='Explorer öffnet „Dieser PC“'
        Desc='Der Datei-Explorer startet mit deinen Laufwerken statt mit „Start/Schnellzugriff“.'
        Reg = @( @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='LaunchTo'; Value=1; Type='DWord'; Default=2 } ) })

    (New-Tweak @{ Id='ClassicMenu'; Category='Oberfläche'; Title='Klassisches Rechtsklick-Menü'; MinBuild=22000
        Desc='Windows 11: Zeigt sofort das vollständige Kontextmenü ohne „Weitere Optionen anzeigen“ (Explorer neu starten).'
        Test   = { Test-Path -LiteralPath 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' }
        Apply  = { param($backup)
            $k = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
            New-Item -Path $k -Force | Out-Null
            Set-ItemProperty -LiteralPath $k -Name '(default)' -Value '' }
        Revert = { param($backup)
            Remove-Item -LiteralPath 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}' -Recurse -Force -ErrorAction SilentlyContinue } })

    # ---------- Gaming
    (New-Tweak @{ Id='GameDVR'; Category='Gaming'; Title='Hintergrundaufnahme (Game DVR) aus'; Recommended=$true
        Desc='Die Xbox Game Bar nimmt nicht mehr dauerhaft im Hintergrund auf – kann FPS-Einbrüche verhindern.'
        Reg = @(
            @{ Path='HKCU:\System\GameConfigStore'; Name='GameDVR_Enabled'; Value=0; Type='DWord'; Default=1 }
            @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name='AppCaptureEnabled'; Value=0; Type='DWord' }
        ) })

    (New-Tweak @{ Id='MouseAccel'; Category='Gaming'; Title='Mausbeschleunigung aus'
        Desc='Deaktiviert „Zeigerbeschleunigung verbessern“ für präzisere, gleichmäßige Mausbewegungen.'
        Reg = @(
            @{ Path='HKCU:\Control Panel\Mouse'; Name='MouseSpeed';      Value='0'; Type='String'; Default='1' }
            @{ Path='HKCU:\Control Panel\Mouse'; Name='MouseThreshold1'; Value='0'; Type='String'; Default='6' }
            @{ Path='HKCU:\Control Panel\Mouse'; Name='MouseThreshold2'; Value='0'; Type='String'; Default='10' }
        ) })

    (New-Tweak @{ Id='StickyKeys'; Category='Gaming'; Title='Einrastfunktion (Sticky Keys) aus'; Recommended=$true
        Desc='Kein Popup mehr, wenn du 5× Shift drückst. Auch die Tastenkürzel für Anschlagverzögerung und Umschalttasten werden deaktiviert (wirkt nach Neuanmeldung).'
        Reg = @(
            @{ Path='HKCU:\Control Panel\Accessibility\StickyKeys'; Name='Flags'; Value='506'; Type='String'; Default='510' }
            @{ Path='HKCU:\Control Panel\Accessibility\Keyboard Response'; Name='Flags'; Value='122'; Type='String'; Default='126' }
            @{ Path='HKCU:\Control Panel\Accessibility\ToggleKeys'; Name='Flags'; Value='58'; Type='String'; Default='62' }
        ) })

    (New-Tweak @{ Id='UsbPower'; Category='Gaming'; Title='USB-Geräte: Energiesparen aus (Maus, Tastatur & Co.)'; Recommended=$true
        Desc='Windows darf Maus, Tastatur, Headset, Controller und USB-Hubs nie mehr zum Stromsparen abschalten oder in den Energiesparzustand schicken. Verhindert kurze Aussetzer, verzögerte erste Eingaben und Verbindungsabbrüche. Wirkt nach Neustart oder erneutem Einstecken.'
        Test   = { (Load-Backup).ContainsKey('UsbPower') }
        Apply  = { param($backup)
            # 1) „Computer kann das Gerät ausschalten, um Energie zu sparen“ für alle USB- und HID-Geräte aus
            $changed = @()
            foreach ($d in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)) {
                if ($d.Enable -and $d.InstanceName -match '^(USB|HID)\\') {
                    try { Set-CimInstance -InputObject $d -Property @{ Enable = $false } -ErrorAction Stop; $changed += $d.InstanceName } catch {}
                }
            }
            # 2) Treiber-Energiesparen (Selective Suspend, Enhanced Power Management) je USB-Gerät aus
            $regChanged = @()
            $root = 'HKLM:\SYSTEM\CurrentControlSet\Enum\USB'
            foreach ($dev in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
                foreach ($inst in @(Get-ChildItem -LiteralPath $dev.PSPath -ErrorAction SilentlyContinue)) {
                    $dp = Join-Path $inst.PSPath 'Device Parameters'
                    if (-not (Test-Path -LiteralPath $dp)) { continue }
                    foreach ($name in $UsbPowerValues) {
                        $cur = Get-RegValue $dp $name
                        if ($null -ne $cur -and $cur -ne 0) {
                            try {
                                New-ItemProperty -LiteralPath $dp -Name $name -Value 0 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
                                $regChanged += @{ Path = $dp; Name = $name; Value = $cur }
                            } catch {}
                        }
                    }
                }
            }
            if (-not $backup.ContainsKey('UsbPower')) { $backup['UsbPower'] = @{ Value = $changed; Reg = $regChanged } }
            Write-Log "   $($changed.Count) USB-Gerät(e) vom Abschalten ausgenommen, $($regChanged.Count) Treiber-Stromsparoption(en) aus." }
        Revert = { param($backup)
            if (-not $backup.ContainsKey('UsbPower')) { return }
            $names = @($backup['UsbPower'].Value)
            foreach ($d in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)) {
                if ($names -contains $d.InstanceName) { try { Set-CimInstance -InputObject $d -Property @{ Enable = $true } -ErrorAction Stop } catch {} }
            }
            foreach ($r in @($backup['UsbPower'].Reg)) {
                if ($r -and $r.Path) {
                    try { New-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $r.Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null } catch {}
                }
            }
            $backup.Remove('UsbPower') } })

    # ---------- Bereinigung (einmalige Aktionen)
    (New-Tweak @{ Id='Temp'; Category='Bereinigung'; Kind='Action'; Title='Temporäre Dateien löschen'; Recommended=$true
        Desc='Leert den Benutzer- und Windows-Temp-Ordner. Gesperrte Dateien werden übersprungen.'
        Apply = { param($backup)
            $freed = 0
            foreach ($p in @($env:TEMP, "$env:SystemRoot\Temp")) { $freed += Clear-Folder $p }
            Write-Log ('   {0:N1} MB freigegeben' -f ($freed / 1MB)) } })

    (New-Tweak @{ Id='UpdateCache'; Category='Bereinigung'; Kind='Action'; Title='Windows-Update-Cache leeren'
        Desc='Löscht bereits installierte Update-Downloads. Hilft auch bei hängenden Updates.'
        Apply = { param($backup)
            Stop-Service -Name wuauserv, bits -Force -ErrorAction SilentlyContinue
            $freed = Clear-Folder "$env:SystemRoot\SoftwareDistribution\Download"
            Start-Service -Name wuauserv, bits -ErrorAction SilentlyContinue
            Write-Log ('   {0:N1} MB freigegeben' -f ($freed / 1MB)) } })

    (New-Tweak @{ Id='RecycleBin'; Category='Bereinigung'; Kind='Action'; Title='Papierkorb leeren'
        Desc='Löscht den Inhalt des Papierkorbs endgültig.'
        Apply = { param($backup) Clear-RecycleBin -Force -ErrorAction SilentlyContinue } })

    (New-Tweak @{ Id='Dns'; Category='Bereinigung'; Kind='Action'; Title='DNS-Cache leeren'; Recommended=$true
        Desc='Behebt Probleme, wenn Webseiten nach Server-Umzügen nicht mehr richtig laden.'
        Apply = { param($backup)
            try { Clear-DnsClientCache -ErrorAction Stop } catch { ipconfig /flushdns | Out-Null } } })
) | Where-Object { $Build -ge $_.MinBuild -and (-not $_.NeedNvidia -or $HasNvidia) }
$Tweaks = @($Tweaks)
$TweakById = @{}
foreach ($t in $Tweaks) { $TweakById[$t.Id] = $t }

# ---------------------------------------------------------------- Tweak-Logik
function Test-Tweak($t) {
    if ($t.Test) { return [bool](& $t.Test) }
    foreach ($r in $t.Reg) {
        $v = Get-RegValue $r.Path $r.Name
        if ($null -eq $v -or "$v" -ne "$($r.Value)") { return $false }
    }
    return ($t.Reg.Count -gt 0)
}

function Invoke-Apply($t, $backup) {
    foreach ($r in $t.Reg) {
        $key = "$($r.Path)|$($r.Name)"
        if (-not $backup.ContainsKey($key)) {
            $cur = Get-RegValue $r.Path $r.Name
            $backup[$key] = @{ Existed = ($null -ne $cur); Value = $cur; Type = $r.Type }
        }
        Set-RegValue $r.Path $r.Name $r.Value $r.Type
    }
    if ($t.Apply) { & $t.Apply $backup }
}

function Invoke-Revert($t, $backup) {
    foreach ($r in $t.Reg) {
        $key = "$($r.Path)|$($r.Name)"
        $e = $backup[$key]
        if ($e -and $e.Existed)              { Set-RegValue $r.Path $r.Name $e.Value $e.Type }
        elseif (-not $e -and $r.ContainsKey('Default')) { Set-RegValue $r.Path $r.Name $r.Default $r.Type }
        else { Remove-ItemProperty -LiteralPath $r.Path -Name $r.Name -ErrorAction SilentlyContinue }
        $backup.Remove($key)
    }
    if ($t.Revert) { & $t.Revert $backup }
}

# ---------------------------------------------------------------- Login / Konto
# Optional: Zugangsdaten fest im Skript hinterlegen (gilt dann auf jedem PC).
# Leer lassen = beim ersten Start wird auf diesem PC ein Konto angelegt.
# Werte findest du nach dem ersten Anlegen in %LOCALAPPDATA%\WinTweak\account.json
$LoginUser = ''
$LoginSalt = ''
$LoginHash = ''

$AccountFile = Join-Path $BackupDir 'account.json'
$SessionFile = Join-Path $BackupDir 'session.dat'
$Iterations  = 150000
$Login       = @{ Fails = 0; LockedUntil = [datetime]::MinValue; Mode = 'login' }

function New-PasswordHash([string]$Password, [string]$SaltB64) {
    if (-not $SaltB64) {
        $salt = New-Object byte[] 16
        [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($salt)
        $SaltB64 = [Convert]::ToBase64String($salt)
    }
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($Password, [Convert]::FromBase64String($SaltB64),
                                                              $Iterations, [Security.Cryptography.HashAlgorithmName]::SHA256)
    $hash = [Convert]::ToBase64String($kdf.GetBytes(32))
    $kdf.Dispose()
    return @{ Salt = $SaltB64; Hash = $hash }
}

function Test-Equal([string]$a, [string]$b) {           # Vergleich in konstanter Zeit
    if ($a.Length -ne $b.Length) { return $false }
    $diff = 0
    for ($i = 0; $i -lt $a.Length; $i++) { $diff = $diff -bor ([int][char]$a[$i] -bxor [int][char]$b[$i]) }
    return ($diff -eq 0)
}

function Get-Account {
    if ($LoginUser -and $LoginSalt -and $LoginHash) { return @{ User = $LoginUser; Salt = $LoginSalt; Hash = $LoginHash } }
    if (Test-Path $AccountFile) {
        try { $a = Get-Content $AccountFile -Raw | ConvertFrom-Json; return @{ User = $a.User; Salt = $a.Salt; Hash = $a.Hash } } catch {}
    }
    return $null
}

function Save-Account($user, $pw) {
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
    $h = New-PasswordHash $pw
    @{ User = $user; Salt = $h.Salt; Hash = $h.Hash } | ConvertTo-Json | Set-Content -Path $AccountFile -Encoding UTF8
}

function Save-Session($acc) {
    $expires = (Get-Date).AddDays(30).Ticks
    $plain = "$($acc.User)|$expires|$($acc.Hash.Substring(0,12))"
    # DPAPI: nur dein Windows-Benutzerkonto auf diesem PC kann die Datei entschlüsseln
    ConvertTo-SecureString $plain -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -Path $SessionFile
}

function Test-Session($acc) {
    if (-not $acc -or -not (Test-Path $SessionFile)) { return $false }
    try {
        $ss   = Get-Content $SessionFile -Raw | ConvertTo-SecureString
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        $p = $plain.Split('|')
        return ($p[0] -eq $acc.User -and [long]$p[1] -gt (Get-Date).Ticks -and $p[2] -eq $acc.Hash.Substring(0,12))
    } catch { return $false }
}

# ---------------------------------------------------------------- Oberfläche (XAML)
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="WinTweak" Width="1180" Height="720" MinWidth="1020" MinHeight="620"
        WindowStartupLocation="CenterScreen" WindowStyle="None" ResizeMode="CanResize"
        Background="#0B0B0D" FontFamily="Segoe UI Variable Display, Segoe UI" Foreground="#E8E8EE">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="0" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>

  <Window.Resources>
    <SolidColorBrush x:Key="Accent" Color="#D2655F"/>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb"><Border CornerRadius="3" Background="#33FFFFFF"/></ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="4"/>
      <Setter Property="Foreground" Value="#D2655F"/>
      <Setter Property="Maximum" Value="100"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" CornerRadius="2" Background="#22FFFFFF"/>
              <Border x:Name="PART_Indicator" CornerRadius="2" Background="{TemplateBinding Foreground}" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Glass" TargetType="Border">
      <Setter Property="Background" Value="#B8111115"/>
      <Setter Property="BorderBrush" Value="#1CFFFFFF"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
      <Setter Property="Padding" Value="20"/>
    </Style>

    <Style x:Key="Input" TargetType="TextBox">
      <Setter Property="Foreground" Value="#E8E8EE"/>
      <Setter Property="CaretBrush" Value="#E8E8EE"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="Bd" Height="44" CornerRadius="8" Background="#0E0E11" BorderBrush="#1E1E23" BorderThickness="1" Padding="12,0">
              <ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#8AD2655F"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="PwInput" TargetType="PasswordBox">
      <Setter Property="Foreground" Value="#E8E8EE"/>
      <Setter Property="CaretBrush" Value="#E8E8EE"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="PasswordBox">
            <Border x:Name="Bd" Height="44" CornerRadius="8" Background="#0E0E11" BorderBrush="#1E1E23" BorderThickness="1" Padding="12,0">
              <ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#8AD2655F"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Placeholder" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#55555F"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Margin" Value="15,0,0,0"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="IsHitTestVisible" Value="False"/>
    </Style>

    <Style x:Key="SmallCheck" TargetType="CheckBox">
      <Setter Property="Foreground" Value="#7A7A86"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" Background="#121215" BorderBrush="#2A2A30" BorderThickness="1">
                <TextBlock x:Name="Mark" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="White"
                           HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
              </Border>
              <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Box" Property="Background" Value="#D2655F"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="#D2655F"/>
                <Setter TargetName="Mark" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="ToggleSwitch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Width="44" Height="24" Background="Transparent">
              <Border CornerRadius="12">
                <Border.Background><SolidColorBrush x:Name="TrackBrush" Color="#26262C"/></Border.Background>
              </Border>
              <Ellipse x:Name="Knob" Width="18" Height="18" Fill="#8A8A96" HorizontalAlignment="Left" Margin="3,0,0,0">
                <Ellipse.RenderTransform><TranslateTransform x:Name="Tx" X="0"/></Ellipse.RenderTransform>
              </Ellipse>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Trigger.EnterActions>
                  <BeginStoryboard>
                    <Storyboard>
                      <DoubleAnimation Storyboard.TargetName="Tx" Storyboard.TargetProperty="X" To="20" Duration="0:0:0.16"/>
                      <ColorAnimation Storyboard.TargetName="TrackBrush" Storyboard.TargetProperty="Color" To="#D2655F" Duration="0:0:0.16"/>
                    </Storyboard>
                  </BeginStoryboard>
                </Trigger.EnterActions>
                <Trigger.ExitActions>
                  <BeginStoryboard>
                    <Storyboard>
                      <DoubleAnimation Storyboard.TargetName="Tx" Storyboard.TargetProperty="X" To="0" Duration="0:0:0.16"/>
                      <ColorAnimation Storyboard.TargetName="TrackBrush" Storyboard.TargetProperty="Color" To="#26262C" Duration="0:0:0.16"/>
                    </Storyboard>
                  </BeginStoryboard>
                </Trigger.ExitActions>
                <Setter TargetName="Knob" Property="Fill" Value="White"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#E8E8EE"/>
      <Setter Property="Background" Value="#1C1C21"/>
      <Setter Property="Padding" Value="16,10"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.7"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="PrimaryBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Background">
        <Setter.Value>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#D96B63" Offset="0"/><GradientStop Color="#A8445A" Offset="1"/>
          </LinearGradientBrush>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="IconBtn" TargetType="Button">
      <Setter Property="Width" Value="54"/>
      <Setter Property="Height" Value="54"/>
      <Setter Property="Foreground" Value="#E8E8EE"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" CornerRadius="10" Background="#111114" BorderBrush="#26262C" BorderThickness="1">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="#D2655F"/>
                <Setter TargetName="Bd" Property="Background" Value="#17171B"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.7"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="LinkBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#5E5E6A"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <ContentPresenter x:Name="Cp" Margin="0,2"/>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#C8C8D0"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="ChromeBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#8A8A96"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="6">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#33FFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="NavBtn" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#8A8A96"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,2"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="8" Padding="14,10">
              <Grid>
                <Border x:Name="Bar" Width="3" Height="16" CornerRadius="2" Background="#D2655F"
                        HorizontalAlignment="Left" Margin="-14,0,0,0" Visibility="Hidden"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#131317"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#1A1A1F"/>
                <Setter TargetName="Bar" Property="Visibility" Value="Visible"/>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Logo -->
    <LinearGradientBrush x:Key="LogoBrush" StartPoint="0,0" EndPoint="1,1">
      <GradientStop Color="#E07A6E" Offset="0"/><GradientStop Color="#A8445A" Offset="1"/>
    </LinearGradientBrush>
    <Storyboard x:Key="ArtStory" Timeline.DesiredFrameRate="24">
                  <DoubleAnimationUsingKeyFrames Storyboard.TargetName="BoltGroup" Storyboard.TargetProperty="Opacity" Duration="0:0:8" RepeatBehavior="Forever">
                    <DiscreteDoubleKeyFrame KeyTime="0:0:0" Value="0"/>
                    <DiscreteDoubleKeyFrame KeyTime="0:0:5" Value="1"/>
                    <DiscreteDoubleKeyFrame KeyTime="0:0:5.08" Value="0.15"/>
                    <DiscreteDoubleKeyFrame KeyTime="0:0:5.18" Value="1"/>
                    <LinearDoubleKeyFrame KeyTime="0:0:5.9" Value="0"/>
                  </DoubleAnimationUsingKeyFrames>
                  <DoubleAnimationUsingKeyFrames Storyboard.TargetName="Flash" Storyboard.TargetProperty="Opacity" Duration="0:0:8" RepeatBehavior="Forever">
                    <DiscreteDoubleKeyFrame KeyTime="0:0:0" Value="0"/>
                    <DiscreteDoubleKeyFrame KeyTime="0:0:5" Value="0.10"/>
                    <DiscreteDoubleKeyFrame KeyTime="0:0:5.08" Value="0"/>
                    <DiscreteDoubleKeyFrame KeyTime="0:0:5.18" Value="0.07"/>
                    <LinearDoubleKeyFrame KeyTime="0:0:5.6" Value="0"/>
                  </DoubleAnimationUsingKeyFrames>
                  <DoubleAnimation Storyboard.TargetName="W1" Storyboard.TargetProperty="X" From="-25" To="25" Duration="0:0:7" AutoReverse="True" RepeatBehavior="Forever">
                    <DoubleAnimation.EasingFunction><SineEase EasingMode="EaseInOut"/></DoubleAnimation.EasingFunction>
                  </DoubleAnimation>
                  <DoubleAnimation Storyboard.TargetName="W2" Storyboard.TargetProperty="X" From="20" To="-20" Duration="0:0:5.5" AutoReverse="True" RepeatBehavior="Forever">
                    <DoubleAnimation.EasingFunction><SineEase EasingMode="EaseInOut"/></DoubleAnimation.EasingFunction>
                  </DoubleAnimation>
                  <DoubleAnimation Storyboard.TargetName="W3" Storyboard.TargetProperty="X" From="-15" To="15" Duration="0:0:4.5" AutoReverse="True" RepeatBehavior="Forever">
                    <DoubleAnimation.EasingFunction><SineEase EasingMode="EaseInOut"/></DoubleAnimation.EasingFunction>
                  </DoubleAnimation>
                  <DoubleAnimation Storyboard.TargetName="Glows" Storyboard.TargetProperty="Opacity" From="0.7" To="1" Duration="0:0:6" AutoReverse="True" RepeatBehavior="Forever"/>
                </Storyboard>
  </Window.Resources>

  <Grid Name="Root">
    <!-- ===================== Kunst-Hintergrund ===================== -->
    <Grid Name="ArtHost" ClipToBounds="True">
      <Viewbox Name="ArtView" Stretch="UniformToFill">
        <Canvas Name="Art" Width="1200" Height="720">
          <Rectangle Width="1200" Height="720">
            <Rectangle.Fill>
              <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                <GradientStop Color="#14122C" Offset="0"/><GradientStop Color="#221636" Offset="0.45"/>
                <GradientStop Color="#2A1630" Offset="0.7"/><GradientStop Color="#0D0A15" Offset="1"/>
              </LinearGradientBrush>
            </Rectangle.Fill>
          </Rectangle>
          <Canvas Name="Stars"><Canvas.CacheMode><BitmapCache/></Canvas.CacheMode></Canvas>
          <Canvas Name="Glows">
            <Canvas.CacheMode><BitmapCache/></Canvas.CacheMode>
            <Ellipse Canvas.Left="420" Canvas.Top="-40" Width="760" Height="420">
              <Ellipse.Fill><RadialGradientBrush><GradientStop Color="#664A5BC8" Offset="0"/><GradientStop Color="#004A5BC8" Offset="1"/></RadialGradientBrush></Ellipse.Fill>
            </Ellipse>
            <Ellipse Canvas.Left="500" Canvas.Top="150" Width="620" Height="380">
              <Ellipse.Fill><RadialGradientBrush><GradientStop Color="#70C04A5E" Offset="0"/><GradientStop Color="#00C04A5E" Offset="1"/></RadialGradientBrush></Ellipse.Fill>
            </Ellipse>
            <Ellipse Canvas.Left="820" Canvas.Top="220" Width="520" Height="360">
              <Ellipse.Fill><RadialGradientBrush><GradientStop Color="#55D06A6A" Offset="0"/><GradientStop Color="#00D06A6A" Offset="1"/></RadialGradientBrush></Ellipse.Fill>
            </Ellipse>
            <Ellipse Canvas.Left="360" Canvas.Top="300" Width="480" Height="300">
              <Ellipse.Fill><RadialGradientBrush><GradientStop Color="#50823A6E" Offset="0"/><GradientStop Color="#00823A6E" Offset="1"/></RadialGradientBrush></Ellipse.Fill>
            </Ellipse>
            <Path Data="M420,250 C520,200 600,300 720,240 S900,180 1000,260" Stroke="#40E07A86" StrokeThickness="3" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
            <Path Data="M480,330 C580,290 680,370 800,320 S980,280 1120,340" Stroke="#30A4B4FF" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
            <Path Data="M600,140 C680,110 760,170 860,130 S1020,100 1120,150" Stroke="#35E07A86" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
            <Path Data="M450,410 C560,380 650,440 760,400 S940,360 1080,420" Stroke="#30E07A86" StrokeThickness="2.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
          </Canvas>
          <Canvas Name="BoltGroup" Opacity="0">
<Ellipse Canvas.Left="780" Canvas.Top="-80" Width="420" Height="420">
            <Ellipse.Fill><RadialGradientBrush><GradientStop Color="#886F86E0" Offset="0"/><GradientStop Color="#006F86E0" Offset="1"/></RadialGradientBrush></Ellipse.Fill>
          </Ellipse>
            <Path Stroke="#339DB4FF" StrokeThickness="16" StrokeLineJoin="Round" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Data="M1010,0 L985,60 L1000,70 L955,140 L972,150 L925,230 L940,238 L885,330 M972,150 L1010,190 L1000,200 L1040,250 M955,140 L920,170 L928,178 L900,205"/>
            <Path Stroke="#F4EEFF" StrokeThickness="3.5" StrokeLineJoin="Round" Data="M1010,0 L985,60 L1000,70 L955,140 L972,150 L925,230 L940,238 L885,330 M972,150 L1010,190 L1000,200 L1040,250 M955,140 L920,170 L928,178 L900,205"/>
          </Canvas>
          <Path Fill="#15111F" Opacity="0.95"
                Data="M300,470 C420,420 500,440 560,400 C620,360 700,410 760,390 C840,360 920,420 1000,400 C1080,380 1160,430 1240,410 L1240,600 L300,600 Z"/>
          <Path Stroke="#40E07A7A" StrokeThickness="2"
                Data="M-60,520 C150,480 260,560 400,510 C540,460 640,540 800,500 C950,460 1060,530 1260,490 L1260,760 L-60,760 Z">
            <Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2B2550" Offset="0"/><GradientStop Color="#16132C" Offset="1"/></LinearGradientBrush></Path.Fill>
            <Path.RenderTransform><TranslateTransform x:Name="W1"/></Path.RenderTransform>
            <Path.CacheMode><BitmapCache/></Path.CacheMode>
          </Path>
          <Path Stroke="#55E07A7A" StrokeThickness="2"
                Data="M-60,580 C100,540 220,620 380,575 C520,535 620,610 780,565 C930,520 1040,600 1260,555 L1260,760 L-60,760 Z">
            <Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#45264A" Offset="0"/><GradientStop Color="#1B1330" Offset="1"/></LinearGradientBrush></Path.Fill>
            <Path.RenderTransform><TranslateTransform x:Name="W2"/></Path.RenderTransform>
            <Path.CacheMode><BitmapCache/></Path.CacheMode>
          </Path>
          <Path Stroke="#66E58080" StrokeThickness="2"
                Data="M-60,640 C90,610 200,680 360,645 C500,615 640,690 800,650 C960,610 1080,680 1260,640 L1260,760 L-60,760 Z">
            <Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#552440" Offset="0"/><GradientStop Color="#120E1C" Offset="1"/></LinearGradientBrush></Path.Fill>
            <Path.RenderTransform><TranslateTransform x:Name="W3"/></Path.RenderTransform>
            <Path.CacheMode><BitmapCache/></Path.CacheMode>
          </Path>
          <Path Fill="#0B0A10" Data="M880,740 C910,690 955,660 1000,672 C1040,640 1092,650 1120,690 C1160,668 1205,690 1240,740 Z"/>
          <Path Fill="#0B0A10" Data="M560,740 C590,702 630,690 660,706 C690,682 740,692 760,740 Z"/>
          <Rectangle Name="Flash" Width="1200" Height="720" Fill="#CFD8FF" Opacity="0" IsHitTestVisible="False"/>
        </Canvas>
      </Viewbox>
    </Grid>

    <!-- ===================== Login ===================== -->
    <Grid Name="LoginView">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="370"/>
        <ColumnDefinition Width="160"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Background="#F40B0B0D"/>
      <Border Grid.Column="1">
        <Border.Background>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
            <GradientStop Color="#F40B0B0D" Offset="0"/><GradientStop Color="#000B0B0D" Offset="1"/>
          </LinearGradientBrush>
        </Border.Background>
      </Border>

      <Grid Grid.Column="0" Margin="44,56,44,34">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <StackPanel HorizontalAlignment="Center">
          <Viewbox Height="92">
            <Grid Width="80" Height="80">
              <Ellipse Fill="#14D2655F"/>
              <Path Fill="{StaticResource LogoBrush}" Stretch="Uniform" Margin="18"
                    Data="M30,0 L6,38 L24,38 L16,64 L44,22 L26,22 L36,0 Z"/>
            </Grid>
          </Viewbox>
          <TextBlock Text="WinTweak" FontSize="22" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,14,0,0"/>
          <TextBlock Name="LoginSub" Text="Melde dich an, um fortzufahren" FontSize="12.5" Foreground="#6E6E7A" HorizontalAlignment="Center" Margin="0,4,0,0"/>
        </StackPanel>

        <StackPanel Grid.Row="2" Name="LoginForm">
          <StackPanel.RenderTransform><TranslateTransform x:Name="FormShake"/></StackPanel.RenderTransform>
          <Grid Margin="0,0,0,10">
            <TextBox Name="UserBox" Style="{StaticResource Input}"/>
            <TextBlock Name="UserPh" Style="{StaticResource Placeholder}" Text="Benutzername"/>
          </Grid>
          <Grid Margin="0,0,0,10">
            <PasswordBox Name="PassBox" Style="{StaticResource PwInput}"/>
            <TextBlock Name="PassPh" Style="{StaticResource Placeholder}" Text="Passwort"/>
          </Grid>
          <Grid Name="Pass2Row" Margin="0,0,0,10" Visibility="Collapsed">
            <PasswordBox Name="Pass2Box" Style="{StaticResource PwInput}"/>
            <TextBlock Name="Pass2Ph" Style="{StaticResource Placeholder}" Text="Passwort wiederholen"/>
          </Grid>
          <CheckBox Name="RememberCheck" Style="{StaticResource SmallCheck}" Content="Angemeldet bleiben" Margin="2,4,0,0"/>
          <TextBlock Name="LoginError" Foreground="#E58080" FontSize="12.5" TextWrapping="Wrap" Margin="2,12,0,0" Visibility="Collapsed"/>
        </StackPanel>

        <Button Grid.Row="4" Name="LoginBtn" Style="{StaticResource IconBtn}" Content="&#xE8AD;" HorizontalAlignment="Center" ToolTip="Anmelden"/>
        <StackPanel Grid.Row="5" Margin="0,24,0,0">
          <Button Name="ForgotLink" Style="{StaticResource LinkBtn}" Content="Passwort vergessen?"/>
          <TextBlock Name="LoginInfo" FontSize="11.5" Foreground="#44444E" HorizontalAlignment="Center" Margin="0,6,0,0"/>
        </StackPanel>
      </Grid>
    </Grid>

    <!-- ===================== Hauptansicht ===================== -->
    <Grid Name="MainView" Visibility="Collapsed" Opacity="0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="250"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Background="#F40B0B0D"/>
      <Border Grid.Column="1">
        <Border.Background>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
            <GradientStop Color="#F40B0B0D" Offset="0"/><GradientStop Color="#C00B0B0F" Offset="0.35"/>
            <GradientStop Color="#8C0B0B0F" Offset="1"/>
          </LinearGradientBrush>
        </Border.Background>
      </Border>

      <!-- Seitenleiste -->
      <Grid Grid.Column="0" Margin="20,26,20,24">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel Orientation="Horizontal" Margin="8,0,0,26">
          <Viewbox Height="30">
            <Path Fill="{StaticResource LogoBrush}" Data="M30,0 L6,38 L24,38 L16,64 L44,22 L26,22 L36,0 Z"/>
          </Viewbox>
          <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="WinTweak" FontSize="16" FontWeight="SemiBold"/>
            <TextBlock Name="UserLabel" FontSize="11.5" Foreground="#6E6E7A"/>
          </StackPanel>
        </StackPanel>
        <StackPanel Grid.Row="1" Name="NavPanel"/>
        <StackPanel Grid.Row="3">
          <CheckBox Name="AnimCheck" Style="{StaticResource SmallCheck}" IsChecked="True" Margin="4,0,0,10" Content="Hintergrund-Animation"/>
          <CheckBox Name="RestoreCheck" Style="{StaticResource SmallCheck}" IsChecked="True" Margin="4,0,0,14">
            <TextBlock Text="Vorher Wiederherstellungspunkt" TextWrapping="Wrap"/>
          </CheckBox>
          <TextBlock Name="PendingText" FontSize="12.5" Foreground="#7A7A86" Margin="4,0,0,0" Text="Keine Änderungen ausstehend"/>
          <ProgressBar Name="Progress" Height="3" Margin="4,10,4,0" Visibility="Hidden"/>
          <Button Name="ApplyBtn" Style="{StaticResource PrimaryBtn}" Margin="0,12,0,0" Content="Änderungen übernehmen"/>
          <Button Name="ExplorerLink" Style="{StaticResource LinkBtn}" Content="Explorer neu starten" Margin="0,16,0,0"/>
          <Button Name="RestoreLink" Style="{StaticResource LinkBtn}" Content="Wiederherstellungspunkt erstellen"/>
          <Button Name="LogoutLink" Style="{StaticResource LinkBtn}" Content="Abmelden"/>
        </StackPanel>
      </Grid>

      <!-- Inhalt -->
      <Grid Grid.Column="1" Margin="44,40,44,26">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel>
          <TextBlock Name="PageTitle" FontSize="30" FontWeight="SemiBold"/>
          <TextBlock Name="PageSub" FontSize="13" Foreground="#9A9AA6" Margin="0,6,0,0"/>
        </StackPanel>

        <Grid Name="PageHost" Grid.Row="1" Margin="0,26,0,0">

          <ScrollViewer Name="PageStart" VerticalScrollBarVisibility="Auto">
            <StackPanel MaxWidth="900" HorizontalAlignment="Left">
              <UniformGrid Columns="3">
                <Border Style="{StaticResource Glass}" Margin="0,0,12,0">
                  <StackPanel>
                    <TextBlock Text="PROZESSOR" FontSize="11" FontWeight="SemiBold" Foreground="#7A7A86"/>
                    <TextBlock Name="CpuText" Text="–" FontSize="26" FontWeight="SemiBold" Margin="0,8,0,0"/>
                    <ProgressBar Name="CpuBar" Margin="0,14,0,0"/>
                  </StackPanel>
                </Border>
                <Border Style="{StaticResource Glass}" Margin="6,0,6,0">
                  <StackPanel>
                    <TextBlock Text="ARBEITSSPEICHER" FontSize="11" FontWeight="SemiBold" Foreground="#7A7A86"/>
                    <TextBlock Name="RamText" Text="–" FontSize="26" FontWeight="SemiBold" Margin="0,8,0,0"/>
                    <ProgressBar Name="RamBar" Margin="0,14,0,0"/>
                  </StackPanel>
                </Border>
                <Border Style="{StaticResource Glass}" Margin="12,0,0,0">
                  <StackPanel>
                    <TextBlock Name="DiskLabel" Text="LAUFWERK" FontSize="11" FontWeight="SemiBold" Foreground="#7A7A86"/>
                    <TextBlock Name="DiskText" Text="–" FontSize="26" FontWeight="SemiBold" Margin="0,8,0,0"/>
                    <ProgressBar Name="DiskBar" Margin="0,14,0,0"/>
                  </StackPanel>
                </Border>
              </UniformGrid>
              <Border Style="{StaticResource Glass}" Margin="0,16,0,0" Padding="24">
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Name="ActiveText" FontSize="18" FontWeight="SemiBold"/>
                    <TextBlock Text="Wähle links eine Kategorie oder übernimm direkt die empfohlenen Einstellungen."
                               Foreground="#9A9AA6" FontSize="13" TextWrapping="Wrap" Margin="0,6,20,0"/>
                  </StackPanel>
                  <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button Name="RecBtn" Style="{StaticResource PrimaryBtn}" Content="Empfohlene wählen" Margin="0,0,10,0"/>
                    <Button Name="NoneBtn" Style="{StaticResource Btn}" Content="Alle aus"/>
                  </StackPanel>
                </Grid>
              </Border>
              <Border Style="{StaticResource Glass}" Margin="0,16,0,0">
                <StackPanel Orientation="Horizontal">
                  <TextBlock Text="&#xE83D;" FontFamily="Segoe MDL2 Assets" FontSize="18" Foreground="#D2655F" VerticalAlignment="Top" Margin="0,2,16,0"/>
                  <StackPanel>
                    <TextBlock Text="Alles umkehrbar" FontSize="14" FontWeight="SemiBold"/>
                    <TextBlock Foreground="#9A9AA6" FontSize="12.5" TextWrapping="Wrap" MaxWidth="640" Margin="0,4,0,0"
                               Text="Jede Registry-Änderung wird vorher gesichert und lässt sich per Schalter zurücksetzen. Nur die Bereinigungs-Aktionen sind endgültig."/>
                  </StackPanel>
                </StackPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>

          <Border Name="PageLog" Style="{StaticResource Glass}" Visibility="Hidden">
            <TextBox Name="LogBox" IsReadOnly="True" Background="Transparent" BorderThickness="0" Foreground="#A8A8B4"
                     FontFamily="Consolas" FontSize="12.5" TextWrapping="Wrap"
                     VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"/>
          </Border>
        </Grid>

        <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,16,0,0">
          <Ellipse Width="6" Height="6" Fill="#D2655F" VerticalAlignment="Center"/>
          <TextBlock Name="StatusText" Margin="10,0,0,0" FontSize="12" Foreground="#8A8A96" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
      </Grid>
    </Grid>

    <!-- Fenster-Knöpfe -->
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,8,8,0">
      <Button Name="MinBtn" Style="{StaticResource ChromeBtn}" Content="&#xE921;"/>
      <Button Name="CloseBtn" Style="{StaticResource ChromeBtn}" Content="&#xE8BB;"/>
    </StackPanel>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
foreach ($n in 'ArtHost','ArtView','Stars','LoginView','MainView','LoginSub','LoginForm','FormShake','UserBox','UserPh',
               'PassBox','PassPh','Pass2Row','Pass2Box','Pass2Ph','RememberCheck','LoginError','LoginBtn','ForgotLink','LoginInfo',
               'UserLabel','NavPanel','AnimCheck','RestoreCheck','Art','PendingText','Progress','ApplyBtn','ExplorerLink','RestoreLink','LogoutLink',
               'PageTitle','PageSub','PageHost','PageStart','PageLog','LogBox','StatusText',
               'CpuText','CpuBar','RamText','RamBar','DiskLabel','DiskText','DiskBar','ActiveText','RecBtn','NoneBtn','MinBtn','CloseBtn') {
    Set-Variable -Name $n -Value $window.FindName($n)
}

$BrushConv = New-Object Windows.Media.BrushConverter
function Brush($hex) { $BrushConv.ConvertFromString($hex) }
function Update-UI { $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background) }

function Start-Anim($target, $prop, $from, $to, $ms, $onDone) {
    $a = New-Object Windows.Media.Animation.DoubleAnimation
    if ($null -ne $from) { $a.From = $from }
    $a.To = $to
    $a.Duration = New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($ms))
    $e = New-Object Windows.Media.Animation.CubicEase; $e.EasingMode = 'EaseOut'; $a.EasingFunction = $e
    if ($onDone) { $a.Add_Completed($onDone) }
    $target.BeginAnimation($prop, $a)
}

function Write-Log($msg) {
    $LogBox.AppendText("[$(Get-Date -Format 'HH:mm:ss')] $msg`r`n")
    $LogBox.ScrollToEnd()
    $StatusText.Text = $msg.Trim()
    Update-UI
}

# ---------------------------------------------------------------- Hintergrund
$rnd = New-Object Random 7
for ($i = 0; $i -lt 80; $i++) {
    $e = New-Object Windows.Shapes.Ellipse
    $s = 1 + $rnd.NextDouble() * 1.6
    $e.Width = $s; $e.Height = $s; $e.Fill = Brush '#FFFFFF'; $e.Opacity = 0.25 + $rnd.NextDouble() * 0.6
    [Windows.Controls.Canvas]::SetLeft($e, 330 + $rnd.NextDouble() * 870)
    [Windows.Controls.Canvas]::SetTop($e, $rnd.NextDouble() * 260)
    [void]$Stars.Children.Add($e)
}
if ($BackgroundImage) {
    try {
        $bmp = New-Object Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.UriSource = [Uri]$BackgroundImage; $bmp.CacheOption = 'OnLoad'; $bmp.EndInit()
        $ib = New-Object Windows.Media.ImageBrush $bmp; $ib.Stretch = 'UniformToFill'
        $ArtHost.Background = $ib; $ArtView.Visibility = 'Collapsed'
    } catch {}
}

# Windows 11: abgerundete Ecken + dunkler Rahmen
$window.Add_SourceInitialized({
    try {
        $hwnd = (New-Object Windows.Interop.WindowInteropHelper $window).Handle
        $v = 2; [void][Native.WT]::DwmSetWindowAttribute($hwnd, 33, [ref]$v, 4)
        $v = 1; [void][Native.WT]::DwmSetWindowAttribute($hwnd, 20, [ref]$v, 4)
    } catch {}
})

# ---------------------------------------------------------------- Seiten & Navigation
$ToggleStyle = $window.FindResource('ToggleSwitch')
$NavStyle    = $window.FindResource('NavBtn')
$Icons = @{ 'Leistung'=[char]0xE945; 'Datenschutz'=[char]0xE72E; 'Oberfläche'=[char]0xE771; 'Gaming'=[char]0xE7FC; 'GPU'=[char]0xE950; 'Bereinigung'=[char]0xE74D }
$GpuText = 'Grafikkarte, Spiele-Priorität und Shader-Cache.'
try {
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop |
              Where-Object { $_.Name -notmatch 'Basic|Remote|Virtual|Parsec|Meta' })
    if ($gpus.Count) { $GpuText = 'Erkannt: ' + (($gpus | ForEach-Object { "$($_.Name) (Treiber $($_.DriverVersion))" }) -join '  ·  ') }
} catch {}
$CatSub = @{
    'Leistung'    = 'Mehr Tempo für Start, Menüs und Energieverwaltung.'
    'Datenschutz' = 'Weniger Daten an Microsoft, keine Werbung im System.'
    'Oberfläche'  = 'Kleine Komfort-Verbesserungen für Explorer und Menüs.'
    'Gaming'      = 'Weniger Störungen und präzisere Eingaben beim Spielen.'
    'GPU'         = $GpuText
    'Bereinigung' = 'Einmalige Aufräum-Aktionen – werden beim Übernehmen ausgeführt.'
}
$Pages    = [ordered]@{ 'Start' = $PageStart }
$PageInfo = @{ 'Start' = @{ Title = 'Übersicht'; Sub = 'Systemstatus und Schnellaktionen' }
               'Log'   = @{ Title = 'Protokoll'; Sub = 'Alles, was WinTweak in dieser Sitzung getan hat' } }
$CatPages = @()

foreach ($cat in ($Tweaks | Select-Object -ExpandProperty Category -Unique)) {
    $sv = New-Object Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = 'Auto'; $sv.Visibility = 'Hidden'
    $list = New-Object Windows.Controls.StackPanel
    $list.MaxWidth = 900; $list.HorizontalAlignment = 'Left'; $list.Margin = [Windows.Thickness]::new(0,0,12,0)
    $sv.Content = $list
    [void]$PageHost.Children.Add($sv)
    $Pages[$cat] = $sv; $CatPages += $sv
    $PageInfo[$cat] = @{ Title = $cat; Sub = $CatSub[$cat] }

    foreach ($t in ($Tweaks | Where-Object Category -eq $cat)) {
        $card = New-Object Windows.Controls.Border
        $card.Background = Brush '#B8111115'; $card.BorderBrush = Brush '#1CFFFFFF'
        $card.BorderThickness = [Windows.Thickness]::new(1)
        $card.CornerRadius = [Windows.CornerRadius]::new(12)
        $card.Padding = [Windows.Thickness]::new(20,16,20,16)
        $card.Margin = $(if ($t.Sub -or $t.Parent) { [Windows.Thickness]::new(36,0,0,10) } else { [Windows.Thickness]::new(0,0,0,10) })
        $card.Add_MouseEnter({ $this.BorderBrush = Brush '#66D2655F' })
        $card.Add_MouseLeave({ $this.BorderBrush = Brush '#1CFFFFFF' })

        $grid = New-Object Windows.Controls.Grid
        foreach ($w in @([Windows.GridLength]::new(1,[Windows.GridUnitType]::Star), [Windows.GridLength]::Auto, [Windows.GridLength]::Auto)) {
            $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$grid.ColumnDefinitions.Add($cd)
        }
        $text  = New-Object Windows.Controls.StackPanel
        $title = New-Object Windows.Controls.TextBlock
        $title.FontSize = 14.5; $title.FontWeight = 'SemiBold'
        [void]$title.Inlines.Add((New-Object Windows.Documents.Run $t.Title))
        if ($t.Recommended) {
            $r = New-Object Windows.Documents.Run '   EMPFOHLEN'
            $r.FontSize = 10; $r.Foreground = Brush '#D2655F'
            [void]$title.Inlines.Add($r)
        }
        $desc = New-Object Windows.Controls.TextBlock
        $desc.Text = $t.Desc; $desc.FontSize = 12.5; $desc.Foreground = Brush '#9A9AA6'
        $desc.TextWrapping = 'Wrap'; $desc.Margin = [Windows.Thickness]::new(0,5,24,0)
        [void]$text.Children.Add($title); [void]$text.Children.Add($desc)

        $badge = New-Object Windows.Controls.Border
        $badge.CornerRadius = [Windows.CornerRadius]::new(6)
        $badge.Padding = [Windows.Thickness]::new(9,3,9,3)
        $badge.Margin = [Windows.Thickness]::new(0,0,18,0); $badge.VerticalAlignment = 'Center'
        $btext = New-Object Windows.Controls.TextBlock
        $btext.FontSize = 11; $btext.FontWeight = 'SemiBold'
        $badge.Child = $btext
        [Windows.Controls.Grid]::SetColumn($badge, 1)

        $toggle = New-Object Windows.Controls.CheckBox
        $toggle.Style = $ToggleStyle
        $toggle.Tag = $t.Id
        $toggle.Add_Click({ Update-Pending })
        if ($t.Kind -eq 'Group') { $toggle.Add_Click({ Set-GroupChildren $this.Tag ([bool]$this.IsChecked) }) }
        [Windows.Controls.Grid]::SetColumn($toggle, 2)

        [void]$grid.Children.Add($text); [void]$grid.Children.Add($badge); [void]$grid.Children.Add($toggle)
        $card.Child = $grid
        [void]$list.Children.Add($card)
        $t.Toggle = $toggle; $t.Badge = $badge; $t.BadgeText = $btext
    }
}
$Pages['Log'] = $PageLog

$Nav = @{ Current = $null }
$PageCache = New-Object Windows.Media.BitmapCache
function Show-Page($key) {
    if ($Nav.Current -eq $key) { return }
    $Nav.Current = $key
    foreach ($k in @($Pages.Keys)) { $Pages[$k].Visibility = $(if ($k -eq $key) { 'Visible' } else { 'Hidden' }) }
    $PageTitle.Text = $PageInfo[$key].Title
    $PageSub.Text   = $PageInfo[$key].Sub
    if ($key -eq 'Start') { Update-Stats }
    # Während der kurzen Überblendung als Bild auf der Grafikkarte halten, danach wieder normal
    $page = $Pages[$key]
    $page.CacheMode = $PageCache
    Start-Anim $page ([Windows.UIElement]::OpacityProperty) 0 1 160 { $page.CacheMode = $null }.GetNewClosure()
}

$NavItems = @(@{ Key = 'Start'; Glyph = [char]0xE80F; Text = 'Übersicht' })
foreach ($k in @($Pages.Keys)) { if ($Icons.ContainsKey($k)) { $NavItems += @{ Key = $k; Glyph = $Icons[$k]; Text = $k } } }
$NavItems += @{ Key = 'Log'; Glyph = [char]0xE81C; Text = 'Protokoll' }
$NavButtons = @{}
foreach ($item in $NavItems) {
    $rb = New-Object Windows.Controls.RadioButton
    $rb.Style = $NavStyle; $rb.GroupName = 'nav'; $rb.Tag = $item.Key
    $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
    $g = New-Object Windows.Controls.TextBlock
    $g.Text = $item.Glyph; $g.FontFamily = 'Segoe MDL2 Assets'; $g.FontSize = 14; $g.Width = 24; $g.VerticalAlignment = 'Center'
    $l = New-Object Windows.Controls.TextBlock
    $l.Text = $item.Text; $l.Margin = [Windows.Thickness]::new(8,0,0,0); $l.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($g); [void]$sp.Children.Add($l)
    $rb.Content = $sp
    $rb.Add_Checked({ Show-Page $this.Tag })
    [void]$NavPanel.Children.Add($rb)
    $NavButtons[$item.Key] = $rb
}

# ---------------------------------------------------------------- Zustand
function Set-Badge($t, $text, $bg, $fg) {
    $t.BadgeText.Text = $text; $t.BadgeText.Foreground = Brush $fg; $t.Badge.Background = Brush $bg
}

function Get-Pending {
    @($Tweaks | Where-Object {
        if ($_.Kind -eq 'Group') { $false }
        elseif ($_.Kind -eq 'Action') { [bool]$_.Toggle.IsChecked }
        else { [bool]$_.Toggle.IsChecked -ne $_.Applied }
    })
}

function Set-GroupChildren($id, $on) {
    foreach ($c in @($Tweaks | Where-Object Parent -eq $id)) {
        if (-not $on) { $c.Toggle.IsChecked = $false }
        elseif (-not $c.NoAuto) { $c.Toggle.IsChecked = $true }
    }
    Update-Pending
}

function Update-Pending {
    # Unterpunkte nur nutzbar, wenn der übergeordnete Haken an ist
    foreach ($c in @($Tweaks | Where-Object { $_.Parent })) {
        $par = $TweakById[$c.Parent]
        if (-not $par) { continue }
        if ($par.Toggle.IsChecked) { $c.Toggle.IsEnabled = $true }
        else { $c.Toggle.IsChecked = $false; $c.Toggle.IsEnabled = $false }
    }
    foreach ($t in $Tweaks) {
        $on = [bool]$t.Toggle.IsChecked
        if ($t.Kind -eq 'Group') {
            $kids = @($Tweaks | Where-Object { $_.Parent -eq $t.Id -and $_.Kind -eq 'Toggle' })
            $done = @($kids | Where-Object Applied).Count
            $chg  = @($Tweaks | Where-Object { $_.Parent -eq $t.Id } | Where-Object {
                        ($_.Kind -eq 'Action' -and $_.Toggle.IsChecked) -or ($_.Kind -eq 'Toggle' -and [bool]$_.Toggle.IsChecked -ne $_.Applied) }).Count
            if ($chg)      { Set-Badge $t "$chg Änderung$(if ($chg -ne 1) {'en'})" '#3A2A1E' '#F5B36B' }
            elseif ($done) { Set-Badge $t "$done/$($kids.Count) aktiv" '#1A3326' '#5EE59A' }
            else           { Set-Badge $t 'Standard' '#1F1F24' '#8A8A96' }
            continue
        }
        if ($t.Kind -eq 'Action') {
            if ($on) { Set-Badge $t 'Wird ausgeführt' '#3A2A1E' '#F5B36B' } else { Set-Badge $t 'Aktion' '#2A1E2A' '#E08AA0' }
        } elseif ($on -ne $t.Applied) {
            Set-Badge $t ($(if ($on) { 'Wird aktiviert' } else { 'Wird zurückgesetzt' })) '#3A2A1E' '#F5B36B'
        } elseif ($t.Applied) {
            Set-Badge $t 'Aktiv' '#1A3326' '#5EE59A'
        } else {
            Set-Badge $t 'Standard' '#1F1F24' '#8A8A96'
        }
    }
    $n = @(Get-Pending).Count
    if ($n -eq 0) { $PendingText.Text = 'Keine Änderungen ausstehend'; $PendingText.Foreground = Brush '#7A7A86' }
    else { $PendingText.Text = "$n Änderung$(if ($n -ne 1) {'en'}) ausstehend"; $PendingText.Foreground = Brush '#F5B36B' }
}

function Refresh-State {
    foreach ($t in $Tweaks) {
        if ($t.Kind -eq 'Action') { $t.Toggle.IsChecked = $false }
        elseif ($t.Kind -eq 'Toggle') { $t.Applied = Test-Tweak $t; $t.Toggle.IsChecked = $t.Applied }
    }
    foreach ($g in @($Tweaks | Where-Object Kind -eq 'Group')) {
        $g.Applied = @($Tweaks | Where-Object { $_.Parent -eq $g.Id -and $_.Applied }).Count -gt 0
        $g.Toggle.IsChecked = $g.Applied
    }
    $toggles = @($Tweaks | Where-Object Kind -eq 'Toggle')
    $ActiveText.Text = "$(@($toggles | Where-Object Applied).Count) von $($toggles.Count) Optimierungen aktiv"
    Update-Pending
}

function Set-Busy($busy) {
    foreach ($c in @($ApplyBtn, $RecBtn, $NoneBtn, $ExplorerLink, $RestoreLink, $LogoutLink) + $CatPages) { $c.IsEnabled = -not $busy }
    $window.Cursor = $(if ($busy) { [Windows.Input.Cursors]::Wait } else { $null })
    $Progress.Visibility = $(if ($busy) { 'Visible' } else { 'Hidden' })
    Update-UI
}

$Stat = @{ Idle = 0L; Busy = 0L; Drive = $null }
function Update-Stats {
    try {
        $idle = 0L; $kern = 0L; $user = 0L
        if ([Native.WT]::GetSystemTimes([ref]$idle, [ref]$kern, [ref]$user)) {
            $total = $kern + $user                      # Kernel-Zeit enthält die Leerlaufzeit
            $dT = $total - $Stat.Busy; $dI = $idle - $Stat.Idle
            if ($Stat.Busy -gt 0 -and $dT -gt 0) {
                $cpu = [int][math]::Round((1 - $dI / $dT) * 100)
                $cpu = [math]::Max(0, [math]::Min(100, $cpu))
                $CpuText.Text = "$cpu %"; $CpuBar.Value = $cpu
            }
            $Stat.Busy = $total; $Stat.Idle = $idle
        }
    } catch {}
    try {
        $m = New-Object 'Native.WT+MEMSTATUS'
        if ([Native.WT]::GlobalMemoryStatusEx($m)) {
            $used = $m.ullTotalPhys - $m.ullAvailPhys
            $RamText.Text = '{0:N1} / {1:N0} GB' -f ($used / 1GB), ($m.ullTotalPhys / 1GB)
            $RamBar.Value = $m.dwMemoryLoad
        }
    } catch {}
    try {
        if (-not $Stat.Drive) { $Stat.Drive = New-Object IO.DriveInfo $env:SystemDrive }
        $d = $Stat.Drive
        $DiskLabel.Text = "LAUFWERK $env:SystemDrive"
        $DiskText.Text  = '{0:N0} GB frei' -f ($d.AvailableFreeSpace / 1GB)
        $DiskBar.Value  = (1 - $d.AvailableFreeSpace / $d.TotalSize) * 100
    } catch {}
}
$StatsTimer = New-Object Windows.Threading.DispatcherTimer
$StatsTimer.Interval = [TimeSpan]::FromSeconds(2)
$StatsTimer.Add_Tick({
    if ($MainView.Visibility -eq 'Visible' -and $PageStart.Visibility -eq 'Visible' -and $window.IsActive) { Update-Stats }
})

function New-RestorePoint {
    Write-Log 'Erstelle Wiederherstellungspunkt … (kann eine Minute dauern)'
    $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $old = Get-RegValue $k 'SystemRestorePointCreationFrequency'
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        Set-RegValue $k 'SystemRestorePointCreationFrequency' 0 'DWord'
        Checkpoint-Computer -Description "WinTweak $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        $State.RestoreDone = $true
        Write-Log '✔ Wiederherstellungspunkt erstellt.'
        return $true
    } catch {
        Write-Log "✖ Wiederherstellungspunkt fehlgeschlagen: $($_.Exception.Message)"
        return $false
    } finally {
        if ($null -eq $old) { Remove-ItemProperty -LiteralPath $k -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue }
        else { Set-RegValue $k 'SystemRestorePointCreationFrequency' $old 'DWord' }
    }
}

# ---------------------------------------------------------------- Ressourcen sparen
$ArtStory    = $window.FindResource('ArtStory')
$SettingsDir = $BackupDir
$AnimOffFile = Join-Path $SettingsDir 'animation.off'
$Idle        = @{ Started = $false; Paused = $false }

function Start-Art {
    if (-not $AnimCheck.IsChecked -or $BackgroundImage) { return }
    if (-not $Idle.Started) { $ArtStory.Begin($Art, $true); $Idle.Started = $true; $Idle.Paused = $false }
    elseif ($Idle.Paused)   { $ArtStory.Resume($Art); $Idle.Paused = $false }
}
function Pause-Art {
    if ($Idle.Started -and -not $Idle.Paused) { $ArtStory.Pause($Art); $Idle.Paused = $true }
}
function Stop-Art {
    if ($Idle.Started) { $ArtStory.Stop($Art); $Idle.Started = $false; $Idle.Paused = $false }
}
function Clear-Memory {
    [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
    try { [void][Native.WT]::EmptyWorkingSet((Get-Process -Id $PID).Handle) } catch {}
}

# Fenster im Hintergrund / minimiert: alles anhalten, Priorität senken, RAM freigeben
$window.Add_Deactivated({ Pause-Art })
$window.Add_Activated({
    Start-Art
    try { (Get-Process -Id $PID).PriorityClass = 'Normal' } catch {}
    if ($MainView.Visibility -eq 'Visible' -and $PageStart.Visibility -eq 'Visible') { Update-Stats }
})
$window.Add_StateChanged({
    if ($window.WindowState -eq 'Minimized') {
        Pause-Art
        try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch {}
        Clear-Memory
    }
})
$AnimCheck.IsChecked = -not (Test-Path $AnimOffFile)
$AnimCheck.Add_Click({
    if ($AnimCheck.IsChecked) {
        Remove-Item $AnimOffFile -ErrorAction SilentlyContinue
        Start-Art
    } else {
        if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir -Force | Out-Null }
        New-Item -ItemType File -Path $AnimOffFile -Force | Out-Null
        Stop-Art
    }
})

# ---------------------------------------------------------------- Login-Logik
function Set-LoginMode($mode) {
    $Login.Mode = $mode
    if ($mode -eq 'create') {
        $LoginSub.Text = 'Lege dein Konto für dieses Programm an'
        $Pass2Row.Visibility = 'Visible'
        $LoginBtn.ToolTip = 'Konto erstellen'
        $LoginInfo.Text = 'Mind. 8 Zeichen · wird nur als Hash gespeichert'
        $ForgotLink.Visibility = 'Collapsed'
    } else {
        $LoginSub.Text = 'Melde dich an, um fortzufahren'
        $Pass2Row.Visibility = 'Collapsed'
        $LoginBtn.ToolTip = 'Anmelden'
        $LoginInfo.Text = ''
        $ForgotLink.Visibility = 'Visible'
    }
}

function Show-LoginError($msg) {
    $LoginError.Text = $msg; $LoginError.Visibility = 'Visible'
    $a = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    $a.Duration = New-Object Windows.Duration ([TimeSpan]::FromMilliseconds(420))
    $i = 0
    foreach ($x in 0, -10, 10, -8, 8, -4, 4, 0) {
        [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.LinearDoubleKeyFrame $x, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($i * 55)))))
        $i++
    }
    $FormShake.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $a)
}

function Update-Placeholders {
    $UserPh.Visibility  = $(if ($UserBox.Text)      { 'Hidden' } else { 'Visible' })
    $PassPh.Visibility  = $(if ($PassBox.Password)  { 'Hidden' } else { 'Visible' })
    $Pass2Ph.Visibility = $(if ($Pass2Box.Password) { 'Hidden' } else { 'Visible' })
}

function Enter-Main($user) {
    $UserLabel.Text = "Angemeldet als $user  ·  v$WinTweakVersion"
    $PassBox.Password = ''; $Pass2Box.Password = ''; Update-Placeholders
    $LoginError.Visibility = 'Collapsed'
    Start-Anim $LoginView ([Windows.UIElement]::OpacityProperty) 1 0 250 { $LoginView.Visibility = 'Collapsed' }
    $MainView.Visibility = 'Visible'
    Start-Anim $MainView ([Windows.UIElement]::OpacityProperty) 0 1 450 $null
    if (-not $State.Started) {
        $State.Started = $true
        $NavButtons['Start'].IsChecked = $true
        Write-Log "WinTweak v$WinTweakVersion – Willkommen, $user. Aktueller Zustand wird geprüft …"
        Refresh-State
        Write-Log "$(@($Tweaks | Where-Object { $_.Kind -eq 'Toggle' -and $_.Applied }).Count) Optimierung(en) bereits aktiv."
        Clear-Memory
    } else { Update-Stats }
    $StatsTimer.Start()
}

function Invoke-Login {
    $user = $UserBox.Text.Trim()
    $pw   = $PassBox.Password
    if ((Get-Date) -lt $Login.LockedUntil) {
        Show-LoginError ("Zu viele Fehlversuche. Bitte {0} s warten." -f [int]($Login.LockedUntil - (Get-Date)).TotalSeconds); return
    }
    if ($Login.Mode -eq 'create') {
        if ($user.Length -lt 3)            { Show-LoginError 'Benutzername: mindestens 3 Zeichen.'; return }
        if ($pw.Length -lt 8)              { Show-LoginError 'Passwort: mindestens 8 Zeichen.'; return }
        if ($pw -cne $Pass2Box.Password)   { Show-LoginError 'Die Passwörter stimmen nicht überein.'; return }
        Save-Account $user $pw
        $acc = Get-Account
        if ($RememberCheck.IsChecked) { Save-Session $acc }
        Set-LoginMode 'login'
        Enter-Main $user
        return
    }
    $acc = Get-Account
    $window.Cursor = [Windows.Input.Cursors]::Wait; Update-UI
    $ok = $false
    if ($acc -and $user -ieq $acc.User) { $ok = Test-Equal (New-PasswordHash $pw $acc.Salt).Hash $acc.Hash }
    $window.Cursor = $null
    if ($ok) {
        $Login.Fails = 0
        if ($RememberCheck.IsChecked) { Save-Session $acc } else { Remove-Item $SessionFile -ErrorAction SilentlyContinue }
        Enter-Main $acc.User
    } else {
        $Login.Fails++
        if ($Login.Fails -ge 5) {
            $Login.LockedUntil = (Get-Date).AddSeconds(30 * [math]::Pow(2, $Login.Fails - 5))
            Show-LoginError 'Zu viele Fehlversuche – Anmeldung vorübergehend gesperrt.'
        } else {
            Show-LoginError "Benutzername oder Passwort falsch. ($($Login.Fails)/5)"
        }
        $PassBox.Password = ''; Update-Placeholders; $PassBox.Focus() | Out-Null
    }
}

# ---------------------------------------------------------------- Ereignisse
$window.Add_MouseLeftButtonDown({
    if ($_.GetPosition($window).Y -le 64) { try { $window.DragMove() } catch {} }
})
$MinBtn.Add_Click({ $window.WindowState = 'Minimized' })
$CloseBtn.Add_Click({ $window.Close() })
$window.Add_Closed({ $StatsTimer.Stop(); Stop-Art })

$UserBox.Add_TextChanged({ Update-Placeholders })
$PassBox.Add_PasswordChanged({ Update-Placeholders })
$Pass2Box.Add_PasswordChanged({ Update-Placeholders })
$LoginBtn.Add_Click({ Invoke-Login })
$window.Add_KeyDown({
    if ($_.Key -eq 'Return' -and $LoginView.Visibility -eq 'Visible') { Invoke-Login }
})

$ForgotLink.Add_Click({
    if ($LoginUser -and $LoginHash) {
        $msg = "Die Zugangsdaten sind fest im Skript hinterlegt.`n`nUm ein neues Passwort zu setzen, leere `$LoginUser, `$LoginSalt und `$LoginHash im Skript und lege beim nächsten Start ein neues Konto an."
    } else {
        $msg = "Aus Sicherheitsgründen kann das Passwort nicht angezeigt werden.`n`nZum Zurücksetzen lösche diese Datei und starte WinTweak neu:`n$AccountFile`n`nDeine Optimierungen und Sicherungen bleiben erhalten."
    }
    [void][Windows.MessageBox]::Show($msg, 'Passwort vergessen', 'OK', 'Information')
})

$LogoutLink.Add_Click({
    Remove-Item $SessionFile -ErrorAction SilentlyContinue
    $StatsTimer.Stop()
    $RememberCheck.IsChecked = $false
    Start-Anim $MainView ([Windows.UIElement]::OpacityProperty) 1 0 250 { $MainView.Visibility = 'Collapsed' }
    $LoginView.Visibility = 'Visible'
    Start-Anim $LoginView ([Windows.UIElement]::OpacityProperty) 0 1 400 $null
    $PassBox.Focus() | Out-Null
})

$RecBtn.Add_Click({
    foreach ($t in $Tweaks) { if ($t.Recommended) { $t.Toggle.IsChecked = $true } }
    foreach ($t in $Tweaks) { if ($t.Recommended -and $t.Parent) { $TweakById[$t.Parent].Toggle.IsChecked = $true } }
    Update-Pending
    Write-Log 'Empfohlene Optimierungen ausgewählt – mit „Änderungen übernehmen“ anwenden.'
})
$NoneBtn.Add_Click({
    foreach ($t in $Tweaks) { $t.Toggle.IsChecked = $false }
    Update-Pending
})

$RestoreLink.Add_Click({ Set-Busy $true; [void](New-RestorePoint); Set-Busy $false })

$ExplorerLink.Add_Click({
    Write-Log 'Starte Explorer neu …'
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 1500
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    Write-Log '✔ Explorer neu gestartet.'
})

$ApplyBtn.Add_Click({
    $pending = @(Get-Pending)
    if ($pending.Count -eq 0) { Write-Log 'Keine Änderungen ausgewählt.'; return }
    Set-Busy $true
    if ($RestoreCheck.IsChecked -and -not $State.RestoreDone) {
        if (-not (New-RestorePoint)) {
            $a = [Windows.MessageBox]::Show('Der Wiederherstellungspunkt konnte nicht erstellt werden. Trotzdem fortfahren?', 'WinTweak', 'YesNo', 'Warning')
            if ($a -ne 'Yes') { Set-Busy $false; return }
        }
    }
    $Progress.Minimum = 0; $Progress.Maximum = $pending.Count; $Progress.Value = 0
    $backup = Load-Backup
    $ok = 0
    foreach ($t in $pending) {
        try {
            if ($t.Kind -eq 'Action')    { Write-Log "▶ $($t.Title)"; Invoke-Apply $t $backup }
            elseif ($t.Toggle.IsChecked) { Write-Log "▶ Aktiviere: $($t.Title)"; Invoke-Apply $t $backup }
            else                         { Write-Log "↺ Setze zurück: $($t.Title)"; Invoke-Revert $t $backup }
            $ok++
        } catch { Write-Log "✖ Fehler bei $($t.Title): $($_.Exception.Message)" }
        $Progress.Value++
        Update-UI
    }
    Save-Backup $backup
    Refresh-State
    Set-Busy $false
    $Progress.Maximum = 100
    Write-Log "✔ Fertig: $ok von $($pending.Count) Änderungen übernommen. Manche wirken erst nach Explorer-Neustart oder Neuanmeldung."
})

# ---------------------------------------------------------------- Start
$State.Started = $false
$window.Add_ContentRendered({
    Start-Art
    $acc = Get-Account
    if (-not $acc) { Set-LoginMode 'create' }
    elseif (Test-Session $acc) { Enter-Main $acc.User; return }
    else { Set-LoginMode 'login'; $UserBox.Text = $acc.User }
    Update-Placeholders
    if ($UserBox.Text) { $PassBox.Focus() | Out-Null } else { $UserBox.Focus() | Out-Null }
})

[void]$window.ShowDialog()
}

# ---------------------------------------------------------------- Start mit Admin-Rechten
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
               [Security.Principal.WindowsBuiltInRole]::Administrator)
$isSTA   = [Threading.Thread]::CurrentThread.ApartmentState -eq 'STA'

if ($isAdmin -and $isSTA -and $PSVersionTable.PSVersion.Major -le 5) {
    . $WinTweakMain
} else {
    # Programm lokal ablegen und mit Administratorrechten neu starten
    # (funktioniert auch bei privatem Repository, da nicht erneut heruntergeladen wird)
    $file = Join-Path $env:TEMP 'WinTweak.ps1'
    [IO.File]::WriteAllText($file, $WinTweakMain.ToString(), (New-Object Text.UTF8Encoding $true))
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$file`""
    Write-Host 'WinTweak wird mit Administratorrechten gestartet ...' -ForegroundColor Cyan
}
