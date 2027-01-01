# Starts Online Boxing 3D Demo with translated menu text. The game files are not modified.
param(
    [string]$Game = 'D:\SteamLibrary\steamapps\common\OnlineBoxing3DDemo\boxing.exe'
)
$ErrorActionPreference = 'Stop'
$log = New-Object 'System.Collections.Generic.List[string]'
try {
    Add-Type -Path "$PSScriptRoot\Patcher.cs", "$PSScriptRoot\Builders.cs"
    $words = New-Object 'System.Collections.Generic.Dictionary[string,string]'
    foreach ($line in [IO.File]::ReadAllLines("$PSScriptRoot\uk.tsv", [Text.Encoding]::UTF8)) {
        if ($line.StartsWith('#')) { continue }
        $pair = $line.Split("`t")
        if ($pair.Count -eq 2 -and $pair[1]) { $words[$pair[0]] = $pair[1] }
    }
    # Lets the game reach Steam when it is not started by the Steam client itself.
    $env:SteamAppId = '4793540'
    $env:SteamGameId = '4793540'
    $id = [Ob3dPatcher]::Launch($Game, $words, $log)
    $log.Add("started, process id $id")
    $id
}
catch {
    $log.Add("ERROR: $_")
    throw
}
finally {
    [IO.File]::WriteAllLines("$PSScriptRoot\last-run.log", $log)
}
