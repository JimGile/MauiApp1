# MAUI Android Scripts

This folder holds helper scripts used during Android publish / sign / install / run workflows for this MAUI project.

## Kept (recommended)

- `install_and_run_android_allinone.ps1` — primary, canonical pipeline: publishes the app, optionally repacks, zipaligns, signs, installs to emulator/device, launches, and captures logs. Use this as your single entrypoint.
- `RepackApkTool/` — a small .NET console tool that reliably recreates APKs ensuring native libs and `resources.arsc` are stored uncompressed. Preferred over the older PowerShell repack attempts.
- `inspect_apk_entries.ps1` — small utility to list APK entries and detect compressed native libs. Useful for troubleshooting.
- `parse_check.ps1` — quick script parse validator (keeps the repository safe when editing scripts).

Optional / Archive

- `repack_apk_fix.ps1` — earlier PowerShell repack attempt. Superseded by `RepackApkTool` but kept in `archive/` if you want the PS fallback.
- `repack_sign_install_and_capture.ps1`, `run_install_and_capture.ps1`, `run_install_publish.ps1`, `sign_install_launch.ps1` — one-off helper variants that duplicate functionality now consolidated in `install_and_run_android_allinone.ps1`. Move these to `archive/` or delete if you don't need history.
- `install_and_run_*.txt` — historical logs. Archive or delete as you prefer.
- `Notes.txt` — personal notes; archive or delete when no longer needed.

Recommended actions

1. Create an `archive/` folder and move redundant scripts there instead of deleting (safer):

    ```powershell
    New-Item -ItemType Directory -Path .\.vscode\scripts\archive -Force | Out-Null
    Move-Item -Path .\.vscode\scripts\repack_apk_fix.ps1 -Destination .\.vscode\scripts\archive -Force
    Move-Item -Path .\.vscode\scripts\repack_sign_install_and_capture.ps1 -Destination .\.vscode\scripts\archive -Force
    Move-Item -Path .\.vscode\scripts\run_install_and_capture.ps1 -Destination .\.vscode\scripts\archive -Force
    Move-Item -Path .\.vscode\scripts\run_install_publish.ps1 -Destination .\.vscode\scripts\archive -Force
    Move-Item -Path .\.vscode\scripts\sign_install_launch.ps1 -Destination .\.vscode\scripts\archive -Force
    Move-Item -Path .\.vscode\scripts\install_and_run_*.txt -Destination .\.vscode\scripts\archive -Force
    Move-Item -Path .\.vscode\scripts\Notes.txt -Destination .\.vscode\scripts\archive -Force
    ```

2. If you prefer permanent deletion, use `Remove-Item` with care (irreversible).

3. Keep this README as a quick reference to the intent of each file.

If you want, I can move the recommended files into `.vscode/scripts/archive` for you now.
