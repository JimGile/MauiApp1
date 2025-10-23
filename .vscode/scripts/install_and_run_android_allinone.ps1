<#
All-in-one helper to publish, sign, install and run MAUI Android app and capture logs.
Compatible with PowerShell 5.1.

Environment (set here as requested):
  $env:ANDROID_SDK_ROOT = 'C:\Android\Sdk'
  $env:ANDROID_JDK_ROOT = 'C:\Android\jdk'
  $env:ANDROID_AVD_NAME = 'Pixel_3a_API_33'

Usage: run this script from any PowerShell prompt. It will:
 - set the env vars above
 - start the AVD if not running
 - publish the MauiApp project found under the workspace (MauiApp1/MauiApp1.csproj)
 - sign the produced APK with debug keystore (creates one if missing)
 - install the APK on the emulator/device
 - launch the app via monkey
 - capture filtered logcat lines (monodroid/No assemblies/ALL entries/Abort) into a timestamped log under .vscode\scripts
#>

$ErrorActionPreference = 'Stop'

# User-requested environment values
$env:ANDROID_SDK_ROOT = 'C:\Android\Sdk'
$env:ANDROID_JDK_ROOT = 'C:\Android\jdk'
# also set JAVA_HOME for dotnet/android tooling
$env:JAVA_HOME = $env:ANDROID_JDK_ROOT
$env:ANDROID_AVD_NAME = 'Pixel_3a_API_33'

# Project location (adjust if your project is in a different path)
$workspaceRoot = 'C:\Data\Projects\MauiApp1'
$projectPath = Join-Path $workspaceRoot 'MauiApp1\MauiApp1.csproj'

# Scripts/log dir
$scriptsDir = Join-Path $workspaceRoot '.vscode\scripts'
if (-not (Test-Path $scriptsDir)) { New-Item -ItemType Directory -Path $scriptsDir | Out-Null }
$ts = Get-Date -Format 'yyyyMMddHHmmss'
$outLog = Join-Path $scriptsDir ("install_and_run_$ts.txt")

function Write-Log([string]$line) {
    $time = Get-Date -Format o
    "$time - $line" | Out-File -FilePath $outLog -Append -Encoding utf8
}

Write-Host "Starting install_and_run: log -> $outLog"
Write-Log "Starting install_and_run.ps1"
Write-Log "ANDROID_SDK_ROOT=$env:ANDROID_SDK_ROOT"
Write-Log "ANDROID_JDK_ROOT=$env:ANDROID_JDK_ROOT"
Write-Log "ANDROID_AVD_NAME=$env:ANDROID_AVD_NAME"

# Utility: find executable under SDK build-tools or PATH
function Find-Under-BuildTools([string]$exeName) {
    if (-not $env:ANDROID_SDK_ROOT -and -not $env:ANDROID_HOME) { return $null }
    $roots = @()
    if ($env:ANDROID_SDK_ROOT) { $roots += $env:ANDROID_SDK_ROOT }
    if ($env:ANDROID_HOME) { $roots += $env:ANDROID_HOME }
    $roots += 'C:\Android\Sdk'
    $roots += 'C:\Data\Software\dotnet\android-sdk'
    $roots = $roots | Where-Object { $_ -and (Test-Path $_) } | Get-Unique
    foreach ($r in $roots) {
        $bt = Join-Path $r 'build-tools'
        if (Test-Path $bt) {
            $dirs = Get-ChildItem -Directory $bt | Sort-Object Name -Descending
            foreach ($d in $dirs) {
                $cand = Join-Path $d.FullName $exeName
                if (Test-Path $cand) { return $cand }
            }
        }
    }
    # fallback: try PATH
    $cmd = Get-Command $exeName -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Path }
    return $null
}

# Find adb
$adbPath = $null
if ($env:ANDROID_SDK_ROOT) {
    $candidate = Join-Path $env:ANDROID_SDK_ROOT 'platform-tools\adb.exe'
    if (Test-Path $candidate) { $adbPath = $candidate }
}
if (-not $adbPath) {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { $adbPath = $cmd.Path }
}
if (-not $adbPath) { Write-Log "adb not found on PATH or ANDROID_SDK_ROOT/platform-tools"; Write-Host "adb not found; ensure platform-tools are installed or set ANDROID_SDK_ROOT"; exit 2 }
Write-Log "adbPath = $adbPath"

# Start emulator if no device listed
function Emulator-Running() {
    $out = & $adbPath devices 2>&1
    if ($out -match 'device$' -or $out -match 'emulator-') { return $true } else { return $false }
}

if (-not (Emulator-Running)) {
    Write-Log "No emulator/device found. Attempting to start AVD: $env:ANDROID_AVD_NAME"
    $emulatorExe = Join-Path $env:ANDROID_SDK_ROOT 'emulator\emulator.exe'
    if (-not (Test-Path $emulatorExe)) {
        Write-Log "emulator.exe not found at $emulatorExe"
        Write-Host "emulator.exe not found at $emulatorExe"; exit 3
    }
    Start-Process -FilePath $emulatorExe -ArgumentList '-avd', $env:ANDROID_AVD_NAME, '-netdelay', 'none', '-netspeed', 'full' -WindowStyle Hidden
    Write-Log "Started emulator process; waiting for device to become available"
    # wait up to 120s
    $ready = $false
    for ($i=0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 2
        if (Emulator-Running) { $ready = $true; break }
        Write-Log "Waiting for emulator... ($i)"
    }
    if (-not $ready) { Write-Log "Timed out waiting for emulator"; Write-Host "Timed out waiting for emulator"; exit 4 }
}
else {
    Write-Log "Emulator/device already present"
}

# Build/publish the project to produce a standalone APK
if (-not (Test-Path $projectPath)) {
    Write-Log "Project not found at $projectPath"; Write-Host "Project not found: $projectPath"; exit 5
}
Write-Log "Publishing project: $projectPath"
& dotnet publish $projectPath -f net9.0-android -c Debug -p:AndroidUseSharedRuntime=false -p:EmbedAssembliesIntoApk=true 2>&1 | ForEach-Object { $_ | Out-File -FilePath $outLog -Append }

$publishDir = Join-Path (Split-Path $projectPath -Parent) 'bin\Debug\net9.0-android\publish'
if (-not (Test-Path $publishDir)) { Write-Log "Publish dir missing: $publishDir"; Write-Host "Publish dir not found: $publishDir"; exit 6 }
$apk = Get-ChildItem -Path $publishDir -Filter '*.apk' -Recurse | Select-Object -First 1
if (-not $apk) { Write-Log "APK not found in publish dir: $publishDir"; Write-Host "APK not found"; exit 7 }
$apkPath = $apk.FullName
Write-Log "Found APK: $apkPath"

# Inspect APK entries before install to detect possible ZIP/local header issues
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    Write-Log "Inspecting APK entries for $apkPath"
    $zip = [System.IO.Compression.ZipFile]::OpenRead($apkPath)
    $entries = $zip.Entries | Select-Object Name, CompressedLength, Length, FullName
    $count = 0
    foreach ($e in $entries) {
        $count++
        "$($e.Name) | compressed=$($e.CompressedLength) | size=$($e.Length)" | Out-File -FilePath $outLog -Append -Encoding utf8
        if ($count -ge 200) { break }
    }
    $zip.Dispose()
} catch {
    Write-Log "APK inspection failed: $_"
    # Continue; the install step will likely show the same error but we capture it
}

# Locate RepackApkTool project and auto-build if necessary
$repackProjDir = Join-Path $scriptsDir 'RepackApkTool'
$repackProjCsproj = Join-Path $repackProjDir 'RepackApkTool.csproj'
$repackDll = Join-Path $repackProjDir 'bin\Release\net9.0\RepackApkTool.dll'
$repackExe = Join-Path $repackProjDir 'bin\Release\net9.0\RepackApkTool.exe'
$repackToolPath = $null
if (Test-Path $repackExe) { $repackToolPath = $repackExe }
elseif (Test-Path $repackDll) { $repackToolPath = $repackDll }
elseif (Test-Path $repackProjCsproj) {
    Write-Log "RepackApkTool project found at $repackProjCsproj but no built binary found. Attempting dotnet build (Release)..."
    try {
        $buildLog = Join-Path $scriptsDir ("repack_build_$ts.txt")
        & dotnet build $repackProjCsproj -c Release 2>&1 | ForEach-Object { $_ | Out-File -FilePath $buildLog -Append }
        Write-Log "Repack build output written to $buildLog"
        if (Test-Path $repackExe) { $repackToolPath = $repackExe }
        elseif (Test-Path $repackDll) { $repackToolPath = $repackDll }
        else { Write-Log "Repack build completed but no output found at expected locations" }
    } catch {
        Write-Log "Failed to build RepackApkTool: $_"
    }
} else {
    Write-Log "No RepackApkTool project found at expected location: $repackProjDir"
}
if ($repackToolPath) { Write-Log "Using RepackApkTool at: $repackToolPath" } else { Write-Log "RepackApkTool not available; the script will skip repack step if required" }

# Find apksigner
$apksigner = Find-Under-BuildTools 'apksigner.bat'
if (-not $apksigner) { $apksigner = Find-Under-BuildTools 'apksigner.exe' }
if (-not $apksigner) { $apksigner = Get-Command apksigner -ErrorAction SilentlyContinue; if ($apksigner) { $apksigner = $apksigner.Path } }
Write-Log "apksigner = $apksigner"

# Determine minSdkVersion to pass to apksigner (apksigner may require explicit --min-sdk-version)
$minSdk = $null
$mergedManifest = Join-Path (Split-Path $projectPath -Parent) 'obj\Debug\net9.0-android\android\AndroidManifest.xml'
if (Test-Path $mergedManifest) {
    try {
        $mContent = Get-Content $mergedManifest -Raw
        if ($mContent -match 'android:minSdkVersion\s*=\s*"(\d+)"') { $minSdk = $matches[1] }
    } catch { Write-Log "Failed reading merged manifest: $_" }
}
if (-not $minSdk) {
    # Fallback to SupportedOSPlatformVersion in csproj or a reasonable default (24)
    $minSdk = '24'
}
Write-Log "Determined minSdkVersion = $minSdk"

# Ensure debug keystore
$keystore = Join-Path $env:USERPROFILE '.android\debug.keystore'
if (-not (Test-Path $keystore)) {
    $keytoolCmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($keytoolCmd) {
        Write-Log "Creating debug keystore at $keystore via keytool"
        & $keytoolCmd.Path -genkeypair -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -keystore $keystore -storepass android -keypass android -dname "CN=Android Debug,O=Android,C=US" 2>&1 | ForEach-Object { $_ | Out-File -FilePath $outLog -Append }
    } else {
        Write-Log "keytool not found; cannot create keystore automatically"
    }
} else {
    Write-Log "Keystore exists: $keystore"
}

# Attempt zipalign before signing (recommended step for alignment / resources)
$zipalign = Find-Under-BuildTools 'zipalign.exe'
if (-not $zipalign) { $zipalign = Find-Under-BuildTools 'zipalign' }
if (-not $zipalign) { $zc = Get-Command zipalign -ErrorAction SilentlyContinue; if ($zc) { $zipalign = $zc.Path } }
if ($zipalign) {
    Write-Log "Found zipalign: $zipalign -> aligning APK before signing"
    try {
        $apkName = [System.IO.Path]::GetFileNameWithoutExtension($apkPath)
        $alignedApk = Join-Path $scriptsDir ("$apkName-aligned.apk")
        Write-Log "Running zipalign -p 4 $apkPath -> $alignedApk"
        & $zipalign -p 4 $apkPath $alignedApk 2>&1 | ForEach-Object { $_ | Out-File -FilePath $outLog -Append }
        $zipExit = $LASTEXITCODE
        Write-Log "zipalign exit code: $zipExit"
        if ($zipExit -eq 0 -and (Test-Path $alignedApk)) {
            Write-Log "Zipalign succeeded, using aligned APK: $alignedApk"
            $apkPath = $alignedApk
        } else {
            Write-Log "Zipalign failed or did not produce aligned APK; continuing with original APK"
        }
    } catch {
        Write-Log "zipalign step failed: $_"
    }
} else {
    Write-Log "zipalign not found under build-tools or PATH; skipping zipalign"
}

# Sign APK
if ($apksigner) {
    Write-Log "Signing APK with apksigner: $apksigner (minSdk=$minSdk)"
    # Pass explicit --min-sdk-version because apksigner may fail to detect it for some publish outputs
    & $apksigner sign --min-sdk-version $minSdk --ks $keystore --ks-pass pass:android --key-pass pass:android $apkPath 2>&1 | ForEach-Object { $_ | Out-File -FilePath $outLog -Append }
    Write-Log "Signing complete"
} else {
    Write-Log "apksigner not found; skipping signing"
}

# Install APK
Write-Log "Installing APK via adb: $apkPath"
# Use Start-Process with redirected output to avoid PowerShell converting adb stderr into a NativeCommandError
$adbStdout = Join-Path $scriptsDir ("adb_install_stdout_$ts.txt")
$adbStderr = Join-Path $scriptsDir ("adb_install_stderr_$ts.txt")
try {
    $proc = Start-Process -FilePath $adbPath -ArgumentList @('install','-r',$apkPath) -NoNewWindow -RedirectStandardOutput $adbStdout -RedirectStandardError $adbStderr -PassThru -Wait
    $installExit = $proc.ExitCode
} catch {
    Write-Log "Start-Process failed for adb install: $_"
    Write-Host "Failed to start adb install; see log: $outLog"; exit 9
}
# Read and log the captured stdout/stderr
try { Get-Content $adbStdout -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
try { Get-Content $adbStderr -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
Write-Log "adb install exit code: $installExit"
if ($installExit -ne 0) {
    # Check for Success text as some adb versions return 0 only on success but still write messages
    $installText = @()
    if (Test-Path $adbStdout) { $installText += Get-Content $adbStdout -ErrorAction SilentlyContinue }
    if (Test-Path $adbStderr) { $installText += Get-Content $adbStderr -ErrorAction SilentlyContinue }
    $installCombined = $installText -join "`n"
    if ($installCombined -match 'Success') {
        Write-Log "adb install reported Success despite non-zero exit code"
    } else {
        Write-Log "adb install failed; attempting fallback: push APK to device and run pm install"
        $tmpName = [System.IO.Path]::GetFileName($apkPath)
        $remoteTmp = "/data/local/tmp/$tmpName"
        # push
        $pushStdout = Join-Path $scriptsDir ("adb_push_stdout_$ts.txt")
        $pushStderr = Join-Path $scriptsDir ("adb_push_stderr_$ts.txt")
        try {
            $pProc = Start-Process -FilePath $adbPath -ArgumentList @('push',$apkPath,$remoteTmp) -NoNewWindow -RedirectStandardOutput $pushStdout -RedirectStandardError $pushStderr -PassThru -Wait
            $pushExit = $pProc.ExitCode
        } catch {
            Write-Log "Start-Process failed for adb push: $_"
            Write-Host "adb push failed to start; see log: $outLog"; exit 10
        }
        try { Get-Content $pushStdout -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
        try { Get-Content $pushStderr -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
        Write-Log "adb push exit code: $pushExit"
        if ($pushExit -ne 0) {
            Write-Log "adb push failed; aborting install"
            Write-Host "adb push failed; see log: $outLog"; exit 8
        }
        # pm install
        $pmStdout = Join-Path $scriptsDir ("adb_pm_stdout_$ts.txt")
        $pmStderr = Join-Path $scriptsDir ("adb_pm_stderr_$ts.txt")
        try {
            $pmProc = Start-Process -FilePath $adbPath -ArgumentList @('shell','pm','install','-r',$remoteTmp) -NoNewWindow -RedirectStandardOutput $pmStdout -RedirectStandardError $pmStderr -PassThru -Wait
            $pmExit = $pmProc.ExitCode
        } catch {
            Write-Log "Start-Process failed for pm install: $_"
            Write-Host "pm install failed to start; see log: $outLog"; exit 11
        }
        try { Get-Content $pmStdout -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
        try { Get-Content $pmStderr -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
        Write-Log "pm install exit code: $pmExit"
        # remove the temporary file from device
        Start-Process -FilePath $adbPath -ArgumentList @('shell','rm',$remoteTmp) -NoNewWindow -Wait | Out-Null
    }
} else {
    Write-Log "adb install completed with exit code 0"
}

# Launch app via monkey
$package = 'com.companyname.mauiapp1'
Write-Log "Launching app via monkey: $package"
$monStdout = Join-Path $scriptsDir ("adb_monkey_stdout_$ts.txt")
$monStderr = Join-Path $scriptsDir ("adb_monkey_stderr_$ts.txt")
try {
    $monArgs = @('shell','monkey','-p',$package,'-c','android.intent.category.LAUNCHER','1')
    $monProc = Start-Process -FilePath $adbPath -ArgumentList $monArgs -NoNewWindow -RedirectStandardOutput $monStdout -RedirectStandardError $monStderr -PassThru -Wait
    $monExit = $monProc.ExitCode
} catch {
    Write-Log "Start-Process failed for monkey: $_"
    Write-Host "Failed to run monkey; see log: $outLog"
}
try { Get-Content $monStdout -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
try { Get-Content $monStderr -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}
Write-Log "monkey exit code: $monExit"

# Capture filtered logcat
Write-Log "Capturing filtered logcat (monodroid, No assemblies, ALL entries, Abort)"
$logStdout = Join-Path $scriptsDir ("adb_logcat_stdout_$ts.txt")
$logStderr = Join-Path $scriptsDir ("adb_logcat_stderr_$ts.txt")
try {
    $logProc = Start-Process -FilePath $adbPath -ArgumentList @('logcat','-d') -NoNewWindow -RedirectStandardOutput $logStdout -RedirectStandardError $logStderr -PassThru -Wait
} catch {
    Write-Log "Start-Process failed for adb logcat: $_"
}
try {
    $lines = Get-Content $logStdout -ErrorAction SilentlyContinue
    $lines | Select-String -Pattern 'monodroid|No assemblies|ALL entries|Abort' -SimpleMatch | ForEach-Object { $_.ToString() | Out-File -FilePath $outLog -Append -Encoding utf8 }
} catch {
    Write-Log "Failed to read or filter logcat output: $_"
}
try { Get-Content $logStderr -ErrorAction SilentlyContinue | Out-File -FilePath $outLog -Append -Encoding utf8 } catch {}

Write-Log "install_and_run completed"
Write-Host "Done. Log written to: $outLog"