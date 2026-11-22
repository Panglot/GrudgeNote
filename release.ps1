# Builds PlayerMarks-<version>.zip on the Desktop, ready for CurseForge.
#
# Only the .toc and the files the .toc loads go into the zip, so .git, this script,
# CHANGELOG.md and anything else in the folder can never end up in a release.
#
# Usage (from this folder):  powershell -ExecutionPolicy Bypass -File .\release.ps1

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$addon = 'PlayerMarks'
$toc = "$addon.toc"
$tocLines = Get-Content $toc

# Version from "## Version: x.y.z"
$version = ($tocLines | Select-String '^## Version:\s*(\S+)').Matches[0].Groups[1].Value
if (-not $version) { throw "No '## Version:' line in $toc" }

# Files to ship: the .toc + every file it lists (non-empty, non-comment lines)
$files = @($toc) + @($tocLines | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
$missing = $files | Where-Object { -not (Test-Path $_) }
if ($missing) { throw "Listed in $toc but missing: $($missing -join ', ')" }

# Warn about uncommitted changes and an already used version number
$dirty = git status --porcelain
if ($dirty) { Write-Warning "Uncommitted changes. Commit them first so the release matches the history:`n$dirty" }
$tag = "v$version"
$tagExists = git tag --list $tag
if ($tagExists) { Write-Warning "Tag $tag already exists: did you forget to bump '## Version' in $toc?" }

# Build the zip with forward-slash paths inside a top-level PlayerMarks/ folder
$dest = Join-Path ([Environment]::GetFolderPath('Desktop')) "$addon-$version.zip"
if (Test-Path $dest) { Remove-Item $dest }
$zip = [System.IO.Compression.ZipFile]::Open($dest, 'Create')
try {
    foreach ($f in $files) {
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Resolve-Path $f).Path, "$addon/$f")
    }
} finally { $zip.Dispose() }

# Tag the release in git when everything is committed
if (-not $dirty -and -not $tagExists) {
    git tag $tag
    Write-Host "Tagged commit as $tag"
}

Write-Host "`nBuilt $dest with $($files.Count) files:"
$files | ForEach-Object { Write-Host "  $addon/$_" }
