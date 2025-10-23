param(
    [string]$Path
)

try {
    $src = Get-Content -Raw -LiteralPath $Path
    [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$null, [ref]$null) | Out-Null
    Write-Host "PARSE_OK"
} catch {
    Write-Host "PARSE_ERROR:`n$($_.Exception.ToString())"
}
