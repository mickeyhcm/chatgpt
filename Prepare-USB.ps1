# Run this beside the extracted ISO and SHA256SUMS on a Windows PC.
# This checks the media, then starts Rufus. It never formats or writes any disk itself.
[CmdletBinding()]
param([ValidatePattern('^[A-Za-z]$')][string]$Letter='F', [switch]$CheckOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$images = @(Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter 'Bigscreen-TV-*.iso')
if ($images.Count -ne 1) { throw 'Extract the GitHub artifact and put this script next to its single ISO.' }
$iso = $images[0]
$line = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SHA256SUMS') -Raw).Trim()
if ($line -notmatch '^([a-fA-F0-9]{64})  ([A-Za-z0-9._-]+\.iso)$' -or $Matches[2] -cne $iso.Name) { throw 'Unexpected checksum file or ISO name.' }
$expected = $Matches[1]
if ((Get-FileHash -LiteralPath $iso.FullName -Algorithm SHA256).Hash -ne $expected) { throw 'ISO checksum failed. Do not flash.' }
Write-Host "ISO SHA-256 verified. $expected"
if ($CheckOnly) { return }
$disk = Get-Partition -DriveLetter $Letter | Get-Disk
if (@($disk).Count -ne 1 -or $disk.BusType -ne 'USB' -or $disk.IsBoot -or $disk.IsSystem -or $disk.IsReadOnly -or $disk.IsOffline -or $disk.Size -lt $iso.Length) {
    throw 'Expected one writable, non-system USB disk with enough space. Check drive letters in Disk Management.'
}
if ($iso.FullName -notmatch '^[A-Za-z]:\\') { throw 'Extract to a local Windows drive.' }
$source = Get-Partition -DriveLetter $iso.FullName.Substring(0,1) | Get-Disk
if ($disk.Number -eq $source.Number) { throw 'Move the ISO off the USB drive before continuing.' }
$disk | Format-List Number,FriendlyName,SerialNumber,BusType,@{Name='GiB';Expression={[math]::Round($_.Size/1GB,1)}}
Write-Host "Rufus will open with the verified ISO. Match the USB above to drive $Letter in Rufus."
Write-Warning 'START erases the entire selected USB, including all its partitions. Back it up first. Choose DD Image mode if prompted.'
$folder = Join-Path $env:TEMP ('Bigscreen-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $folder | Out-Null
$exe = Join-Path $folder 'rufus-4.16p.exe'
Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/pbatard/rufus/releases/download/v4.16/rufus-4.16p.exe' -OutFile $exe
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash -ne '8351a56c134aa6dd26a930d702cc3fd57f11ef90b17e55a8de960d5a73d46cfc') { throw 'Unexpected Rufus file. Stopping.' }
$sig = Get-AuthenticodeSignature -LiteralPath $exe
if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Akeo Consulting') { throw 'Cannot verify the Rufus publisher. Stopping.' }
Start-Process -FilePath $exe -WorkingDirectory $folder -ArgumentList ('-i "' + $iso.FullName + '"')
