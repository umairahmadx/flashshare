param([string]$RepoRoot)

$ErrorActionPreference = 'Stop'

if (-not $RepoRoot) {
  $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}

$candidates = @(
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "${env:ProgramFiles}\Inno Setup 6\ISCC.exe"
)
$iscc = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

if (-not $iscc) {
  Write-Host 'Inno Setup not found; installing with Chocolatey...'
  choco install innosetup --no-progress -y
  $iscc = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

if (-not $iscc) {
  $found = Get-ChildItem "${env:ProgramFiles(x86)}", "${env:ProgramFiles}" -Filter ISCC.exe -Recurse -ErrorAction SilentlyContinue |
    Select-Object -First 1
  if ($found) { $iscc = $found.FullName }
}

if (-not $iscc) {
  throw 'Inno Setup compiler (ISCC.exe) not found'
}

$versionMatch = Select-String -Path (Join-Path $RepoRoot 'pubspec.yaml') -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)'
if (-not $versionMatch) { throw 'Could not read version from pubspec.yaml' }
$version = $versionMatch.Matches[0].Groups[1].Value

Write-Host "Building Windows installer v$version using $iscc"
Push-Location $RepoRoot
try {
  & $iscc "/DMyAppVersion=$version" 'windows\installer\flashshare.iss'
  if ($LASTEXITCODE -ne 0) { throw "ISCC.exe failed with exit code $LASTEXITCODE" }
} finally {
  Pop-Location
}
