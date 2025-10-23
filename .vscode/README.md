# VS Code helper scripts for Android

This folder contains helper tasks and scripts used to build and run the Android MAUI project from VS Code.

install_and_run_android.ps1

- Builds the Android target, locates the APK, ensures `adb` is available, optionally starts an AVD,
- installs the APK and launches the app.
- By default the script will prefer a local JDK at `C:\Android\jdk` for the duration of the script only.
- This does not change system environment variables.
- You can override the JDK used by the script via the VS Code task input when running the `dotnet: run (Android)` task. When prompted for "Optional path to JDK..." enter a path like `C:\Android\jdk` or `C:\Program Files\Java\jdk-17`.

## How it works

- The VS Code task `dotnet: run (Android)` calls the script with an optional `-JdkPath` parameter.
- The script sets `JAVA_HOME` and prepends the JDK `bin` to `PATH` only for the running process, then runs `dotnet build` and the install/launch steps.

## Note

- If you want to make a JDK the system default instead, set `JAVA_HOME` in Windows system settings and add the JDK `bin` to your system PATH.
