# Build the Windows experiment

Use a disposable, trusted Windows x64 Flutter engine checkout with its own synced dependencies and a matching **Flutter 3.50.3** SDK for the app. A normal app SDK alone cannot build the DLLs. Use short paths without spaces, Python 3.10+ and the MSVC, Clang and Windows SDK toolchain required by the [Flutter engine setup guide](https://docs.flutter.dev/contribute/engine/setting-up-the-engine-development-environment).

1. Check out Flutter revision `95122026668d749d712dbdb069255e7385e5029f` in the engine development checkout. Sync its dependencies with gclient. Verify the nested checkout at `engine/src/flutter/third_party/angle` is at `a8d74ca3e5e9e4ffa241330ceedcbe302443e472`. Start with clean trees. The script checks the two HEADs, but cannot verify the provenance of existing objects.
2. Build the Windows x64 host release engine with desktop embeddings and the non-component Ninja link layout. See [reference GN settings](reference.gn). Use an environment in which Ninja can build flutter_windows.dll directly. The commands below assume a synced checkout and a working Windows build toolchain. Adjust the two paths.
3. From the lab source directory run the following in PowerShell.

```powershell
$root = 'C:\src\flutter'
$dest = 'C:\build\motion-engines'
$ninja = "$root\third_party\ninja\ninja.exe"
Push-Location "$root\engine\src"
try {
  python flutter/tools/gn --runtime-mode=release
  if ($LASTEXITCODE) { throw 'GN failed' }
  & $ninja -C out/host_release flutter_windows.dll
  if ($LASTEXITCODE) { throw 'Ninja failed' }
} finally { Pop-Location }
python engine/build.py "$root\engine\src\out\host_release" $dest $ninja
```

The [build script](build.py) uses the trusted Ninja graph to compile and link. It expects the Windows solink rule, clang-cl /Fo syntax and the link.exe wrapper used by the reference tree. Use a fresh destination outside the checkout. The script reads two files from Git, writes modified copies and objects under the destination, then relinks each DLL. This is a version-specific recipe. Different toolchains can change binary hashes.

| Variant | Windows FlutterWindowsEngine::OnVsync | ANGLE SwapChain11 |
| --- | --- | --- |
| A | unchanged | unchanged |
| B | remember the scheduled tick | unchanged |
| C | unchanged | set swapInterval to 1 before Present |
| D | remember the scheduled tick | set swapInterval to 1 before Present |

The phase experiment uses the previous scheduled tick as the next reference. If the computed tick would repeat or go backwards, it advances one period. The sync experiment changes the D3D11 presentation path globally within this experimental DLL. Both can affect latency. No internal frame tracing is enabled.

## Assemble a local kit

Build the app using the [root instructions](../README.md). Copy the full runner Release directory to a new private folder. Put A/flutter_windows.dll beside the EXE, replacing only the copy in the kit. Put the other three DLLs under engines/B, engines/C and engines/D. Copy both CMD files and the verified PresentMon console executable beside the EXE. Keep licenses with distributed builds. Never replace the SDK cache.

Open START MATRIX.cmd and check all twelve rows in Results. Confirm the expected and observed sync columns, GPU identity, refresh rate and ETW status. A and B normally report 0 on the reference path. C and D should report 1. Treat any discrepancy as a separate observation.
