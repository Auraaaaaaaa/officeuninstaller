#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [switch]$DryRun
)

$uninstallPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

# Matches "Microsoft 365 - en-us" or "Microsoft OneNote - en-us" with any regional suffix
$namePattern = '^(Microsoft 365|Microsoft OneNote)\s*-\s*[a-z]{2,3}(-[a-z0-9]{2,4}){1,2}$'

$targets = Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue |
    Where-Object {
        -not [string]::IsNullOrWhiteSpace($_.DisplayName) -and
        $_.DisplayName -match $namePattern -and
        -not [string]::IsNullOrWhiteSpace($_.UninstallString)
    }

if (-not $targets) {
    Write-Host "No matching Microsoft 365 or OneNote regional installations found." -ForegroundColor Yellow
    return
}

foreach ($app in $targets) {
    Write-Host "Found: $($app.DisplayName)" -ForegroundColor Cyan
    $rawCmd = $app.UninstallString.Trim()

    # Split executable path and existing arguments
    if ($rawCmd.StartsWith('"')) {
        $endQuoteIndex = $rawCmd.IndexOf('"', 1)
        $exePath = $rawCmd.Substring(1, $endQuoteIndex - 1)
        $argsString = $rawCmd.Substring($endQuoteIndex + 1).Trim()
    }
    else {
        $parts = $rawCmd -split '\s+', 2
        $exePath = $parts[0]
        $argsString = if ($parts.Count -gt 1) { $parts[1].Trim() } else { '' }
    }

    if (-not (Test-Path -LiteralPath $exePath)) {
        Write-Warning "Uninstaller not found at '$exePath' for $($app.DisplayName). Skipping."
        continue
    }

    if ($exePath -match '(OfficeC2RClient|OfficeClickToRun)\.exe$') {
        # Ensure uninstall action is present if missing
        if ($argsString -notmatch '\b(platform=|productstorematched=|culture=|uninstall\b)') {
            $argsString = "$argsString DisplayLevel=False forceappshutdown=True".Trim()
        }
        else {
            $argsString = ($argsString -replace '\bDisplayLevel=(True|False)\b', '').Trim()
            $argsString = ($argsString -replace '\bforceappshutdown=(True|False)\b', '').Trim()
            $argsString = "$argsString DisplayLevel=False forceappshutdown=True".Trim()
        }
    }
    elseif ($exePath -match '\bmsiexec(\.exe)?$') {
        # Switch install flag to uninstall and run unattended with visible progress
        if ($argsString -match '/I') {
            $argsString = $argsString -replace '/I', '/X'
        }
        $argsString = ($argsString -replace '(/qn|/qb|/qr|/passive|/quiet)\b', '').Trim()
        $argsString = "$argsString /passive /norestart".Trim()
    }

    $commandPreview = "`"$exePath`" $argsString".Trim()

    if ($DryRun) {
        Write-Host "[DryRun] Would execute: $commandPreview" -ForegroundColor Magenta
        continue
    }

    Write-Host "Executing: $commandPreview" -ForegroundColor Green

    try {
        if ([string]::IsNullOrWhiteSpace($argsString)) {
            $proc = Start-Process -FilePath $exePath -Wait -PassThru
        }
        else {
            $proc = Start-Process -FilePath $exePath -ArgumentList $argsString -Wait -PassThru
        }
        Write-Host "Finished $($app.DisplayName) with exit code: $($proc.ExitCode)" -ForegroundColor Cyan
    }
    catch {
        Write-Error "Failed to run uninstaller for $($app.DisplayName): $_"
    }
}