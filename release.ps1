# Builds GrudgeNote-<version>.zip on the Desktop, ready for CurseForge.
#
# Only each .toc, the files it loads and the $AssetDirs folders (Media/) go into the zip,
# so .git, this script, CHANGELOG.md, docs, art, tools and anything else in the folder
# can never end up in a release.
#
# Extra addons shipped in the same zip live in bundled/<Name>/<Name>.toc and become
# top-level <Name>/ folders in the zip (e.g. the PlayerMarks migration helper).
#
# Usage (from this folder):  powershell -ExecutionPolicy Bypass -File .\release.ps1

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$addon = 'GrudgeNote'
$AssetDirs = @('Media')  # shipped as-is in every addon folder that has them

# Returns the .toc plus every file it lists (non-empty, non-comment lines), relative to $dir
function Get-AddonFiles([string]$dir, [string]$name) {
    $toc = Join-Path $dir "$name.toc"
    if (-not (Test-Path $toc)) { throw "Missing $toc" }
    $listed = @(Get-Content $toc | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
    $files = @("$name.toc") + $listed
    # Asset folders (textures etc.) are loaded by path, not listed in the toc
    foreach ($assetDir in $AssetDirs) {
        $full = Join-Path $dir $assetDir
        if (Test-Path $full) {
            $files += Get-ChildItem $full -File -Recurse | ForEach-Object { $_.FullName.Substring($dir.Length).TrimStart('\', '/') }
        }
    }
    $missing = $files | Where-Object { -not (Test-Path (Join-Path $dir $_)) }
    if ($missing) { throw "Listed in $toc but missing: $($missing -join ', ')" }
    return $files
}

# Every addon in the zip: the main one from this folder, then each bundled one
$addons = @([pscustomobject]@{ Name = $addon; Dir = $PSScriptRoot })
if (Test-Path 'bundled') {
    $addons += Get-ChildItem 'bundled' -Directory | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Dir = $_.FullName } }
}

# Version from the main addon's "## Version: x.y.z"
$version = (Get-Content "$addon.toc" | Select-String '^## Version:\s*(\S+)').Matches[0].Groups[1].Value
if (-not $version) { throw "No '## Version:' line in $addon.toc" }

# Warn about uncommitted changes and an already used version number
$dirty = git status --porcelain
if ($dirty) { Write-Warning "Uncommitted changes. Commit them first so the release matches the history:`n$dirty" }
$tag = "v$version"
$tagExists = git tag --list $tag
if ($tagExists) { Write-Warning "Tag $tag already exists: did you forget to bump '## Version' in $addon.toc?" }

# Build the zip with forward-slash paths, one top-level folder per addon
$dest = Join-Path ([Environment]::GetFolderPath('Desktop')) "$addon-$version.zip"
if (Test-Path $dest) { Remove-Item $dest }
$entries = @()
$zip = [System.IO.Compression.ZipFile]::Open($dest, 'Create')
try {
    foreach ($a in $addons) {
        foreach ($f in (Get-AddonFiles $a.Dir $a.Name)) {
            $entry = "$($a.Name)/$($f -replace '\\', '/')"
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $a.Dir $f), $entry)
            $entries += $entry
        }
    }
} finally { $zip.Dispose() }

# Tag the release in git when everything is committed
if (-not $dirty -and -not $tagExists) {
    git tag $tag
    Write-Host "Tagged commit as $tag"
}

Write-Host "`nBuilt $dest with $($entries.Count) files:"
$entries | ForEach-Object { Write-Host "  $_" }

if (git remote) {
    Write-Host "`nPush the release to GitHub:`n  git push origin main`n  git push origin $tag"
}
