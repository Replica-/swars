<#
.SYNOPSIS
    Installs this fork of SyndWarsFX (the exe with the hardware renderer and the editors) over an installed SyndWarsFX game.

.DESCRIPTION
    The fork needs the data of an installed SyndWarsFX (data, levels, qdata, sound, ... folders), which comes from the
    original Syndicate Wars (CD or GOG) and the SyndWarsFX data packages. This script:

      1. looks for the installed game: the registry key of the official installer, the usual folders, the folder
         around this script, and the -Target parameter;
      2. if there is none, it can download the official SyndWarsFX installer and run it (it needs your own copy
         of Syndicate Wars - a CD or the GOG version - the game data cannot be downloaded);
      3. copies the exe, the DLLs and the conf folder of the fork into the game folder. The files they replace are
         kept: syndwarsfx.exe as syndwarsfx.exe.orig, the conf folder as conf.orig, once. config.ini is not touched.

    The files to copy are the "files" folder next to this script (as in the zip of the releases), or -Source.

.EXAMPLE
    ./install-fork.ps1
    ./install-fork.ps1 -Target "C:\Games\SyndWarsFX" -Shortcut
#>
param(
    [string]$Target = "",
    [string]$Source = "",
    [switch]$Shortcut,
    [switch]$NoPrompt
)

$ErrorActionPreference = "Stop"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$UpstreamRepo = "swfans/syndwarsfx"
$GogKey = "HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games\1207659193"

function Test-GameDir([string]$Path) {
    # The folders of the data which the fork does not bring
    return $Path -and (Test-Path -LiteralPath $Path -PathType Container) -and
        (Test-Path -LiteralPath (Join-Path $Path "data")) -and (Test-Path -LiteralPath (Join-Path $Path "levels"))
}

function Find-Games {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($Target) { $candidates.Add($Target) }
    foreach ($key in "HKLM:\Software\SyndWarsFX\CurrentVersion", "HKLM:\Software\WOW6432Node\SyndWarsFX\CurrentVersion", "HKCU:\Software\SyndWarsFX\CurrentVersion") {
        try { $p = (Get-ItemProperty -LiteralPath $key -ErrorAction Stop).InstallPath; if ($p) { $candidates.Add($p) } } catch {}
    }
    foreach ($base in $env:ProgramFiles, ${env:ProgramFiles(x86)}, "C:\Games", "D:\Games", "$env:USERPROFILE\Games", "$env:USERPROFILE\Desktop", "$env:USERPROFILE\Downloads") {
        if ($base) {
            $candidates.Add((Join-Path $base "SyndWarsFX"))
            $candidates.Add((Join-Path $base "SyndWars"))
            $candidates.Add((Join-Path $base "Syndicate Wars"))
        }
    }
    # The folder of this script, and its parent (the zip is often unpacked into the game folder)
    $candidates.Add($PSScriptRoot)
    $candidates.Add((Split-Path -Parent $PSScriptRoot))

    $found = @()
    foreach ($c in $candidates) {
        try { $full = [IO.Path]::GetFullPath($c) } catch { continue }
        if ((Test-GameDir $full) -and ($found -notcontains $full)) { $found += $full }
    }
    return $found
}

function Select-Folder([string]$Description) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = $Description
    if ($dlg.ShowDialog() -eq "OK") { return $dlg.SelectedPath }
    return ""
}

function Install-Official {
    # The official installer is in the releases of the upstream project, as a zip with the setup exe inside.
    Write-Host "Looking for the latest official SyndWarsFX installer ($UpstreamRepo) ..."
    $releases = Invoke-RestMethod "https://api.github.com/repos/$UpstreamRepo/releases?per_page=10" -Headers @{ "User-Agent" = "syndwarsfx-fork-installer" }
    $asset = $null
    foreach ($r in $releases) {
        $asset = $r.assets | Where-Object { $_.name -like "*win32-setup.zip" -and $_.name -notlike "*sdl1*" } | Select-Object -First 1
        if ($asset) { break }
    }
    if (-not $asset) { throw "No installer found in the releases of $UpstreamRepo. Download it by hand from https://github.com/$UpstreamRepo/releases" }

    $work = Join-Path $env:TEMP ("syndwarsfx-setup-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory $work | Out-Null
    $zip = Join-Path $work $asset.name
    Write-Host "Downloading $($asset.name) ($([math]::Round($asset.size / 1MB, 1)) MB) ..."
    Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing
    Expand-Archive -LiteralPath $zip -DestinationPath $work
    $setup = Get-ChildItem $work -Recurse -Filter *.exe | Select-Object -First 1
    if (-not $setup) { throw "The downloaded package has no installer in it." }

    Write-Host ""
    Write-Host "Starting the official installer. It copies the data from your own Syndicate Wars"
    Write-Host "(the original CD, or the GOG version) and downloads the SyndWarsFX data packages."
    Write-Host "Finish it, then this script goes on."
    Start-Process -FilePath $setup.FullName -Wait
}

function Test-CanWrite([string]$Path) {
    $probe = Join-Path $Path (".write-test-" + [guid]::NewGuid().ToString("N"))
    try { New-Item -ItemType File -Path $probe -ErrorAction Stop | Out-Null; Remove-Item -LiteralPath $probe; return $true } catch { return $false }
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---- the files to install
if (-not $Source) { $Source = Join-Path $PSScriptRoot "files" }
if (-not (Test-Path -LiteralPath (Join-Path $Source "syndwarsfx.exe"))) {
    throw "syndwarsfx.exe was not found in '$Source'. Use the zip of a release, or pass -Source <folder with the built files>."
}

# ---- the game
Write-Host "SyndWarsFX fork installer"
Write-Host ""
$games = @(Find-Games)

if ($games.Count -eq 0) {
    Write-Host "The installed SyndWarsFX game was not found."
    if ($NoPrompt) { throw "Pass -Target <the game folder>." }
    Write-Host "  1) I have it installed: choose its folder"
    Write-Host "  2) Download and run the official SyndWarsFX installer (needs your own copy of Syndicate Wars)"
    Write-Host "  3) Quit"
    switch (Read-Host "Choose 1, 2 or 3") {
        "1" {
            $dir = Select-Folder "Choose the folder of the installed SyndWarsFX (it has the data and levels folders)"
            if (-not (Test-GameDir $dir)) { throw "'$dir' has no data and levels folders: it is not an installed game." }
            $games = @($dir)
        }
        "2" {
            Install-Official
            $games = @(Find-Games)
            if ($games.Count -eq 0) { throw "The game is still not found. Run this script again, and choose its folder." }
        }
        default { exit 0 }
    }
}

if ($games.Count -gt 1 -and -not $NoPrompt) {
    Write-Host "Several installs found:"
    for ($i = 0; $i -lt $games.Count; $i++) { Write-Host "  $($i + 1)) $($games[$i])" }
    $n = [int](Read-Host "Install into which one?") - 1
    if ($n -lt 0 -or $n -ge $games.Count) { throw "Not a choice." }
    $game = $games[$n]
} else {
    $game = $games[0]
}
Write-Host "Game folder: $game"

if (Get-Process -Name syndwarsfx -ErrorAction SilentlyContinue) { throw "SyndWarsFX is running. Close it first." }

# ---- elevate for the folders like Program Files
if (-not (Test-CanWrite $game)) {
    if (Test-Admin) { throw "Cannot write into '$game'." }
    Write-Host "Administrator rights are needed for this folder; asking for them ..."
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Target", "`"$game`"", "-Source", "`"$Source`"", "-NoPrompt")
    if ($Shortcut) { $argList += "-Shortcut" }
    Start-Process powershell -Verb RunAs -ArgumentList $argList -Wait
    exit 0
}

# ---- copy, keeping what is replaced
$exe = Join-Path $game "syndwarsfx.exe"
if ((Test-Path $exe) -and -not (Test-Path "$exe.orig")) { Copy-Item $exe "$exe.orig"; Write-Host "Kept the old exe as syndwarsfx.exe.orig" }
$conf = Join-Path $game "conf"
if ((Test-Path $conf) -and -not (Test-Path "$conf.orig")) { Copy-Item $conf "$conf.orig" -Recurse; Write-Host "Kept the old conf folder as conf.orig" }

$count = 0
foreach ($f in Get-ChildItem -LiteralPath $Source -Recurse -File) {
    $rel = $f.FullName.Substring((Resolve-Path -LiteralPath $Source).Path.TrimEnd('\').Length + 1)
    if ($rel -ieq "config.ini") { continue }
    $dest = Join-Path $game $rel
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
    Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
    $count++
}
Write-Host "Copied $count files."

if ($Shortcut) {
    $lnk = Join-Path ([Environment]::GetFolderPath("Desktop")) "SyndWarsFX (fork).lnk"
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $s.TargetPath = $exe
    $s.Arguments = "/g"
    $s.WorkingDirectory = $game
    $s.Save()
    Write-Host "Shortcut: $lnk"
}

Write-Host ""
Write-Host "Done. Start $exe (switch the hardware renderer and the options in the pause menu)."
