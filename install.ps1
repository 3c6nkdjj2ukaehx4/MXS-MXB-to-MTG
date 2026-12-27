# Installs the mod loader (UE4SS) and this project's mod into Motocross The Game.
#
#   .\install.ps1                install, or update the mod
#   .\install.ps1 -Off           switch mods off (do this before playing online)
#   .\install.ps1 -On            switch them back on
#   .\install.ps1 -Uninstall     remove everything this script added
param(
    [string]$Game = "C:\Program Files (x86)\Steam\steamapps\common\Motocross The Game\MotocrossTheGame\Binaries\Win64",
    [switch]$On, [switch]$Off, [switch]$Uninstall
)
$ErrorActionPreference = "Stop"

# A pinned build of UE4SS (MIT licence): the first with Unreal Engine 5.7 support that was tried here.
$url  = "https://github.com/UE4SS-RE/RE-UE4SS/releases/download/experimental-latest/UE4SS_v4.0.0-83-gbe802251.zip"
$hash = "3BF0F9D3AA128D59888456AF60880F57AF80CDCED4DB81698BCB31D5053C36B4"

$exe = Join-Path $Game "MotocrossTheGameSteam-Win64-Shipping.exe"
if (-not (Test-Path $exe)) { throw "Motocross The Game was not found in $Game (use -Game <folder>)" }
if (Get-Process "MotocrossTheGameSteam-Win64-Shipping" -ErrorAction SilentlyContinue) { throw "Close the game first." }

$proxy = Join-Path $Game "dwmapi.dll"
$parked = Join-Path $Game "dwmapi.dll.off"
$loader = Join-Path $Game "ue4ss"

if ($Off) {
    if (Test-Path $proxy) { Move-Item $proxy $parked -Force }
    "Mods are OFF. The game is as it was."; return
}
if ($On) {
    if (Test-Path $parked) { Move-Item $parked $proxy -Force }
    if (-not (Test-Path $proxy)) { throw "Nothing to switch on: run .\install.ps1 first." }
    "Mods are ON."; return
}
if ($Uninstall) {
    foreach ($item in $proxy, $parked, $loader) { if (Test-Path $item) { Remove-Item $item -Recurse -Force } }
    "Removed."; return
}

if (-not (Test-Path (Join-Path $loader "UE4SS.dll"))) {
    if (Test-Path $proxy) { throw "There is already a dwmapi.dll in the game folder that this script did not put there." }
    $work = Join-Path $env:TEMP ("ue4ss-" + [guid]::NewGuid())
    New-Item -ItemType Directory $work | Out-Null
    try {
        $zip = Join-Path $work "ue4ss.zip"
        "Downloading UE4SS..."
        Invoke-WebRequest $url -OutFile $zip -UseBasicParsing
        $actual = (Get-FileHash $zip -Algorithm SHA256).Hash
        if ($actual -ne $hash) { throw "The download does not match the expected file (got $actual). Nothing was installed." }
        Expand-Archive $zip -DestinationPath $work
        Copy-Item (Join-Path $work "dwmapi.dll") $proxy
        Copy-Item (Join-Path $work "ue4ss") $loader -Recurse
    } finally { Remove-Item $work -Recurse -Force }
}

# Where this game keeps the functions UE4SS cannot find by itself.
$signatures = Join-Path $loader "UE4SS_Signatures"
New-Item -ItemType Directory -Force $signatures | Out-Null
Copy-Item (Join-Path $PSScriptRoot "signatures\*.lua") $signatures -Force

# UE4SS's hooks into level loading and script calls are not needed, and fewer hooks mean fewer ways to
# crash the game while a track loads.
$settings = Join-Path $loader "UE4SS-settings.ini"
$text = Get-Content $settings -Raw
foreach ($hook in "HookProcessInternal", "HookProcessLocalScriptFunction", "HookInitGameState", "HookLoadMap",
                  "HookCallFunctionByNameWithArguments", "HookBeginPlay", "HookEndPlay") {
    $text = [regex]::Replace($text, "(?m)^($hook\s*=\s*)\d", '${1}0')
}
Set-Content $settings $text -Encoding ascii -NoNewline

# Only this project's mod is enabled; UE4SS's sample mods (cheats, console) stay off.
$mods = Join-Path $loader "Mods"
foreach ($mod in Get-ChildItem (Join-Path $PSScriptRoot "mod") -Directory) {
    $target = Join-Path $mods $mod.Name
    New-Item -ItemType Directory -Force (Join-Path $target "Scripts") | Out-Null
    Copy-Item (Join-Path $mod.FullName "Scripts\*") (Join-Path $target "Scripts") -Recurse -Force
}
$list = Get-ChildItem (Join-Path $PSScriptRoot "mod") -Directory | ForEach-Object { "$($_.Name) : 1" }
Set-Content (Join-Path $mods "mods.txt") $list -Encoding ascii
if (Test-Path (Join-Path $mods "mods.json")) { Remove-Item (Join-Path $mods "mods.json") }
# The tracks stay in this project's Mods folder; the mod is told where that is.
$tracks = Join-Path $PSScriptRoot "Mods"
New-Item -ItemType Directory -Force $tracks | Out-Null
Set-Content (Join-Path $mods "MTGModTracks\mods_dir.txt") $tracks -Encoding ascii
if (Test-Path $parked) { Move-Item $parked $proxy -Force }
"Installed. Start the game with MotocrossTheGameSteam-Win64-Shipping.exe (Steam running)."
