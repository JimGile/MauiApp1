param(
  [string]$ApkPath = "C:\\Data\\Projects\\MauiApp1\\MauiApp1\\bin\\Debug\\net9.0-android\\publish\\com.companyname.mauiapp1-Signed.apk",
  [string]$OutFile = "C:\\Data\\Projects\\MauiApp1\\.vscode\\scripts\\inspect_apk_entries_output.txt"
)

Add-Type -AssemblyName System.IO.Compression.FileSystem
if (-not (Test-Path $ApkPath)) {
  Write-Output "APK not found: $ApkPath" | Out-File -FilePath $OutFile -Encoding utf8
  exit 2
}

try {
  $z = [System.IO.Compression.ZipFile]::OpenRead($ApkPath)
  $entries = $z.Entries | Where-Object { $_.FullName -like 'lib/x86_64/*' } | ForEach-Object {
    [PSCustomObject]@{
      Name = $_.FullName
      Compressed = $_.CompressedLength
      Uncompressed = $_.Length
      CompressionMethod = if ($_.CompressedLength -eq $_.Length) { 'STORED' } else { 'DEFLATED' }
    }
  }
  $z.Dispose()
  $sb = New-Object System.Text.StringBuilder
  $sb.AppendLine("APK: $ApkPath") | Out-Null
  if ($entries.Count -eq 0) { $sb.AppendLine("No lib/x86_64 entries found") | Out-Null }
  else {
    $entries | ForEach-Object { $sb.AppendLine("$($_.Name) | compressed=$($_.Compressed) uncompressed=$($_.Uncompressed) method=$($_.CompressionMethod)") | Out-Null }
  }
  $sb.ToString() | Out-File -FilePath $OutFile -Encoding utf8
} catch {
  Write-Output "Error inspecting APK: $_" | Out-File -FilePath $OutFile -Encoding utf8
  exit 3
}
