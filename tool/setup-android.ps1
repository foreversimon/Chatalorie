[CmdletBinding()]
param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string]$ToolsRoot = 'E:\workspace\chatalorie-android',
    [string]$JdkPath,
    [ValidateRange(5554, 5682)][int]$EmulatorPort = 5562,
    [switch]$Dev,
    [switch]$NoImpeller,
    [switch]$SoftwareGpu
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ($NoImpeller -and -not $Dev) {
    throw '-NoImpeller requires -Dev.'
}

function Invoke-Checked([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed ($LASTEXITCODE): $Executable $($Arguments -join ' ')"
    }
}

function Get-CheckedArchive([string]$Url, [string]$Destination, [string]$Sha256) {
    if ($Sha256 -notmatch '^[0-9a-f]{64}$') { throw "Missing SHA-256 for $Url" }
    if ((Test-Path -LiteralPath $Destination) -and
        (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -eq $Sha256) { return }

    $partial = "$Destination.partial"
    $curl = (Get-Command curl.exe -CommandType Application -ErrorAction Stop).Source
    Write-Host "Downloading $([IO.Path]::GetFileName($Destination))"
    Write-Host 'curl shows percent, downloaded size, current speed, and time left.'
    $downloadArgs = @('--disable', '--fail', '--location', '--connect-timeout', '30',
        '--speed-time', '60', '--speed-limit', '1024', '--retry', '2',
        '--output', $partial)
    $resume = (Test-Path -LiteralPath $partial) -and (Get-Item -LiteralPath $partial).Length -gt 0
    if ($resume) {
        $downloadArgs += @('--continue-at', '-')
        Write-Host ('Resuming from {0:N1} MiB.' -f ((Get-Item -LiteralPath $partial).Length / 1MB))
    }
    & $curl @downloadArgs $Url
    $downloadExit = $LASTEXITCODE
    if ($downloadExit -ne 0 -and -not ($resume -and $downloadExit -in @(22, 33, 36))) {
        throw "Download stopped (curl exit $downloadExit). Rerun to resume: $partial"
    }
    Write-Host 'Verifying SHA-256...'
    if ($downloadExit -ne 0 -and -not (Test-Path -LiteralPath $partial)) {
        throw "Download stopped (curl exit $downloadExit): $Url"
    }
    if ((Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash -ne $Sha256) {
        if ($downloadExit -ne 0) {
            throw "Resume failed (curl exit $downloadExit). Partial file preserved: $partial"
        }
        $invalid = "$partial.invalid-$([guid]::NewGuid().ToString('N'))"
        Move-Item -LiteralPath $partial -Destination $invalid
        throw "SHA-256 mismatch. Rerun to download again. Invalid file: $invalid"
    }
    Move-Item -LiteralPath $partial -Destination $Destination -Force
}

function Install-ArchiveFolder([string]$Archive, [string]$Folder, [string]$Destination, [string]$Marker) {
    if (Test-Path -LiteralPath (Join-Path $Destination $Marker)) { return }
    if (Test-Path -LiteralPath $Destination) { throw "Incomplete SDK directory: $Destination" }
    $stagingPath = Join-Path $ToolsRoot ('extract-' + [guid]::NewGuid())
    Write-Host "Extracting $([IO.Path]::GetFileName($Archive))..."
    $ProgressPreference = 'Continue'
    Expand-Archive -LiteralPath $Archive -DestinationPath $stagingPath
    if ($Folder) {
        $source = Join-Path $stagingPath $Folder
    } else {
        $directories = @(Get-ChildItem -LiteralPath $stagingPath -Directory | Where-Object {
            Test-Path -LiteralPath (Join-Path $_.FullName $Marker) -PathType Leaf
        })
        if ($directories.Count -ne 1) { throw "Unexpected archive layout: $Archive" }
        $source = $directories[0].FullName
    }
    if (-not (Test-Path -LiteralPath (Join-Path $source $Marker))) { throw "Unexpected archive layout: $Archive" }
    $resolvedSource = (Resolve-Path -LiteralPath $source).Path
    $rootPrefix = $ToolsRoot.TrimEnd('\') + '\'
    $resolvedDestination = [IO.Path]::GetFullPath($Destination)
    if (-not $resolvedSource.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase) -or
        -not $resolvedDestination.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Refusing to move an SDK directory outside ToolsRoot.'
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Destination) -Force | Out-Null
    Move-Item -LiteralPath $resolvedSource -Destination $resolvedDestination
    Remove-Item -LiteralPath $stagingPath
}

function Test-FullJdk([string]$Path) {
    if (-not $Path) { return $false }
    foreach ($file in 'bin\java.exe', 'bin\javac.exe', 'bin\jlink.exe', 'jmods\java.base.jmod', 'release') {
        if (-not (Test-Path -LiteralPath (Join-Path $Path $file) -PathType Leaf)) { return $false }
    }
    $releaseInfo = Get-Content -LiteralPath (Join-Path $Path 'release') -Raw
    return ($releaseInfo -match '(?m)^JAVA_VERSION="(17|21)(?:[.+-][^"]*)?"\s*$')
}

function Read-Sha256([object]$Content) {
    if ($Content -is [byte[]]) {
        $reader = [IO.StreamReader]::new([IO.MemoryStream]::new($Content))
        try { $Content = $reader.ReadToEnd() } finally { $reader.Dispose() }
    }
    $hash = [regex]::Match([string]$Content, '(?im)^\s*(?:SHA-?256(?:\([^\r\n]*\))?\s*[:=]\s*)?([0-9a-f]{64})(?:[ \t]+[^<>\r\n]+)?[ \t]*\r?$')
    if ($hash.Success) { return $hash.Groups[1].Value }
}

function Get-PortableJdkRelease {
    $name = 'microsoft-jdk-21.0.13.1-windows-x64.zip'
    $url = "https://aka.ms/download-jdk/$name"
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri "$url.sha256sum.txt" -TimeoutSec 30
        $hash = Read-Sha256 $response.Content
        if ($hash) { return @{ Name = $name; Url = $url; Checksum = $hash } }
    } catch {
        Write-Host "Microsoft checksum request failed: $($_.Exception.Message)"
    }

    Write-Host 'Trying official Eclipse Adoptium metadata for Temurin 21 x64...'
    $assets = Invoke-RestMethod -Method Get -Uri 'https://api.adoptium.net/v3/assets/latest/21/hotspot?architecture=x64&image_type=jdk&os=windows&vendor=eclipse' -TimeoutSec 30
    foreach ($asset in $assets) {
        $package = $asset.binary.package
        if ($package.name -match '^OpenJDK21U-jdk_x64_windows_hotspot_[0-9._]+\.zip$' -and
            $package.link -match '^https://github\.com/adoptium/temurin21-binaries/releases/download/[^/]+/OpenJDK21U-jdk_x64_windows_hotspot_[0-9._]+\.zip$' -and
            $package.checksum -match '^[0-9a-f]{64}$') {
            return @{ Name = $package.name; Url = $package.link; Checksum = $package.checksum }
        }
    }
    throw 'Neither Microsoft nor Eclipse Adoptium provided a usable official JDK checksum.'
}

$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path
if (-not (Test-Path -LiteralPath (Join-Path $ProjectRoot 'tool\bootstrap.dart'))) {
    throw 'Pass the Chatalorie source directory as -ProjectRoot.'
}
function Get-NativeWindowsArchitecture {
    if ($env:PROCESSOR_ARCHITEW6432) { return $env:PROCESSOR_ARCHITEW6432 }
    if ($env:PROCESSOR_ARCHITECTURE) { return $env:PROCESSOR_ARCHITECTURE }
    return [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
}

$nativeArchitecture = Get-NativeWindowsArchitecture
if ($nativeArchitecture -notin @('AMD64', 'X64')) {
    throw "Detected Windows architecture '$nativeArchitecture'. This setup requires x64 Windows."
}
if ($EmulatorPort % 2 -ne 0) { throw 'Choose an even emulator port.' }

Get-Command git -CommandType Application -ErrorAction Stop | Out-Null
New-Item -ItemType Directory -Path $ToolsRoot -Force | Out-Null
$ToolsRoot = (Resolve-Path -LiteralPath $ToolsRoot).Path
$downloads = Join-Path $ToolsRoot 'downloads'
New-Item -ItemType Directory -Path $downloads -Force | Out-Null

if ($Dev) {
    foreach ($path in @(
        (Join-Path $ToolsRoot 'flutter\bin\flutter.bat'),
        (Join-Path $ToolsRoot 'android-sdk\platform-tools\adb.exe'),
        (Join-Path $ToolsRoot 'android-sdk\emulator\emulator.exe'),
        (Join-Path $ToolsRoot 'android-user\avd\Chatalorie_API_36.ini'),
        (Join-Path $ProjectRoot 'android\gradlew.bat')
    )) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Development environment is incomplete. Missing: $path. Run setup without -Dev first."
        }
    }
}

if ($JdkPath -and -not (Test-FullJdk $JdkPath)) {
    throw "Use a complete JDK 17 or 21 with jlink and jmods. Invalid JdkPath: $JdkPath"
}
if (-not $JdkPath) {
    $portableJdk = Join-Path $ToolsRoot 'jdk-21'
    $localJdks = @($env:JAVA_HOME, $portableJdk, 'C:\Program Files\Android\Android Studio\jbr')
    foreach ($directory in 'C:\Program Files\Java', 'C:\Program Files\Microsoft', 'C:\Program Files\Eclipse Adoptium', (Join-Path $env:USERPROFILE '.jdks')) {
        if (Test-Path -LiteralPath $directory -PathType Container) {
            $localJdks += @(Get-ChildItem -LiteralPath $directory -Directory -Filter 'jdk*' | Select-Object -ExpandProperty FullName)
        }
    }
    $JdkPath = $localJdks | Where-Object { Test-FullJdk $_ } | Select-Object -First 1
    if (-not $JdkPath) {
        Write-Host 'No complete JDK found. Looking up an official portable JDK 21 download...'
        $jdkRelease = Get-PortableJdkRelease
        $jdkZip = Join-Path $downloads $jdkRelease.Name
        Get-CheckedArchive $jdkRelease.Url $jdkZip $jdkRelease.Checksum
        Install-ArchiveFolder $jdkZip '' $portableJdk 'bin\jlink.exe'
        $JdkPath = $portableJdk
        if (-not (Test-FullJdk $JdkPath)) { throw "Incomplete portable JDK: $JdkPath" }
    }
}
$JdkPath = (Resolve-Path -LiteralPath $JdkPath).Path
Write-Host "Using full JDK: $JdkPath"
Invoke-Checked (Join-Path $JdkPath 'bin\jlink.exe') @('--version')

$androidSdk = Join-Path $ToolsRoot 'android-sdk'
$commandTools = Join-Path $androidSdk 'cmdline-tools\latest'
$flutterDir = Join-Path $ToolsRoot 'flutter'
$flutter = Join-Path $flutterDir 'bin\flutter.bat'
$sdkManager = Join-Path $commandTools 'bin\sdkmanager.bat'

if (-not (Test-Path -LiteralPath $flutter)) {
    Write-Host 'Fetching the Flutter stable release manifest...'
    $manifest = Invoke-RestMethod -Uri 'https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json' -TimeoutSec 30
    $release = $manifest.releases | Where-Object { $_.hash -eq $manifest.current_release.stable -and $_.archive -match '^stable/windows/flutter_windows_\d[^/]+\.zip$' -and (!$_.dart_sdk_arch -or $_.dart_sdk_arch -eq 'x64') } |
        Select-Object -First 1
    if (-not $release) { throw 'Could not find an x64 stable Flutter release.' }
    $flutterZip = Join-Path $downloads ([IO.Path]::GetFileName($release.archive))
    Get-CheckedArchive "https://storage.googleapis.com/flutter_infra_release/releases/$($release.archive)" $flutterZip $release.sha256
    Install-ArchiveFolder $flutterZip 'flutter' $flutterDir 'bin\flutter.bat'
}

if (-not $Dev -and -not (Test-Path -LiteralPath $sdkManager)) {
    $toolsZip = Join-Path $downloads 'commandlinetools-win-15859902_latest.zip'
    Get-CheckedArchive 'https://dl.google.com/android/repository/commandlinetools-win-15859902_latest.zip' $toolsZip '90ae805d20434428bffcb699c290860f19bb5f66a67e6b330067e3de801fb04a'
    Install-ArchiveFolder $toolsZip 'cmdline-tools' $commandTools 'bin\sdkmanager.bat'
}

$env:JAVA_HOME = $JdkPath
$env:ANDROID_HOME = $androidSdk
$env:ANDROID_SDK_ROOT = $androidSdk
$env:ANDROID_USER_HOME = Join-Path $ToolsRoot 'android-user'
$env:ANDROID_AVD_HOME = Join-Path $env:ANDROID_USER_HOME 'avd'
$env:PUB_CACHE = Join-Path $ToolsRoot 'pub-cache'
$env:GRADLE_USER_HOME = Join-Path $ToolsRoot 'gradle-cache'
$env:GRADLE_OPTS = "$env:GRADLE_OPTS -Dorg.gradle.java.home=`"$JdkPath`""

$adb = Join-Path $androidSdk 'platform-tools\adb.exe'
$emulator = Join-Path $androidSdk 'emulator\emulator.exe'
$avdManager = Join-Path $commandTools 'bin\avdmanager.bat'
$env:Path = "$(Join-Path $flutterDir 'bin');$(Split-Path -Parent $adb);$(Join-Path $JdkPath 'bin');$env:Path"

$avdName = 'Chatalorie_API_36'
if (-not $Dev) {
    $gradleSource = Join-Path $flutterDir 'packages\flutter_tools\gradle\src\main\kotlin\FlutterExtension.kt'
    $apiLevel = 36
    $ndk = $null
    if (Test-Path -LiteralPath $gradleSource) {
        $gradleConfig = Get-Content -LiteralPath $gradleSource -Raw
        if ($gradleConfig -match 'compileSdkVersion(?:\s*:\s*Int)?\s*=\s*(\d+)') { $apiLevel = [int]$Matches[1] }
        if ($gradleConfig -match 'ndkVersion(?:\s*:\s*String)?\s*=\s*"([\d.]+)"') { $ndk = $Matches[1] }
    }

    Write-Host 'Review and accept the Android SDK licenses to proceed.'
    $sdkArgument = "--sdk_root=$androidSdk"
    Invoke-Checked $sdkManager @($sdkArgument, '--licenses')

    $image = 'system-images;android-36;google_apis;x86_64'
    $packages = @('platform-tools', 'emulator', "platforms;android-$apiLevel", 'build-tools;36.0.0', $image)
    if ($ndk) { $packages += "ndk;$ndk" }
    Write-Host 'Downloading Android SDK components and the emulator image...'
    Invoke-Checked $sdkManager (@($sdkArgument, '--install') + $packages)

    $avdList = & $emulator -list-avds
    if ($LASTEXITCODE -ne 0) { throw 'Could not list Android virtual devices.' }
    if ($avdName -notin $avdList) {
        'no' | & $avdManager create avd --name $avdName --package $image
        if ($LASTEXITCODE -ne 0) { throw "Could not create $avdName." }
    }

    Write-Host 'Checking emulator acceleration.'
    Invoke-Checked $emulator @('-accel-check')
}

Push-Location -LiteralPath $ProjectRoot
try {
    if (-not $Dev) {
        Invoke-Checked $flutter @('--version')
        Invoke-Checked (Join-Path $flutterDir 'bin\dart.bat') @('tool/bootstrap.dart')
        Invoke-Checked $flutter @('pub', 'get')
        Invoke-Checked $flutter @('analyze', '--no-fatal-infos', '--no-fatal-warnings')
        Invoke-Checked $flutter @('test')
        Invoke-Checked $flutter @('build', 'apk', '--debug')
    }

    Invoke-Checked $adb @('start-server')
    $serial = "emulator-$EmulatorPort"
    $available = & $adb devices
    if ($LASTEXITCODE -ne 0) { throw 'Could not query Android devices.' }
    if ($available -match "^$serial\s") {
        $currentAvd = & $adb -s $serial emu avd name
        if ($LASTEXITCODE -ne 0 -or $avdName -notin $currentAvd) {
            throw "$serial is already used by a different device. Try another -EmulatorPort."
        }
        if ($SoftwareGpu) {
            throw "Close $avdName and rerun to start it with software graphics."
        }
    } else {
        $emulatorArgs = @('-avd', $avdName, '-port', $EmulatorPort)
        if ($SoftwareGpu) {
            Write-Host 'Starting the Android emulator with software graphics and without Quick Boot.'
            $emulatorArgs += @('-gpu', 'software', '-no-snapshot')
        }
        Start-Process -FilePath $emulator -ArgumentList $emulatorArgs
    }

    $booted = $null
    $deadline = (Get-Date).AddMinutes(5)
    do {
        Start-Sleep -Seconds 3
        $device = & $adb devices
        if ($device -match "^$serial\s+device\s*$") {
            $booted = & $adb -s $serial shell getprop sys.boot_completed
            if ($booted -eq '1') { break }
        }
    } while ((Get-Date) -lt $deadline)
    if ($booted -ne '1') { throw "Android emulator did not finish booting: $serial" }

    if ($Dev) {
        Write-Host 'Starting interactive Flutter debug session. Press r to hot reload, R to hot restart, q to quit.'
        $flutterRunArgs = @('run', '--debug', '-d', $serial)
        if ($NoImpeller) {
            $flutterRunArgs += '--no-enable-impeller'
        }
        Invoke-Checked $flutter $flutterRunArgs
        return
    }

    Invoke-Checked $adb @('-s', $serial, 'install', '-r', (Join-Path $ProjectRoot 'build\app\outputs\flutter-apk\app-debug.apk'))
    Invoke-Checked $adb @('-s', $serial, 'shell', 'am', 'start', '-W', '-n', 'org.chatalorie.chatalorie/.MainActivity')
    Write-Host "Chatalorie installed and launch requested on $serial."
    Write-Host 'Open the offline example in the chat and confirm the entry to verify the journal.'
} finally {
    Pop-Location
}
