# Double-click worker for SmartRail.bat.
# The first click creates a local .env password file, development certificates,
# and compiles the project. Passwords are never written into the repository.
# The keytool steps match scripts/generate-dev-certs.sh.
$ErrorActionPreference = 'Stop'
if (Get-Variable -Name PSNativeCommandUseErrorActionPreference -ErrorAction SilentlyContinue) {
    $PSNativeCommandUseErrorActionPreference = $false
}
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $Root
New-Item -ItemType Directory -Force -Path (Join-Path $Root 'logs') | Out-Null
$Log = Join-Path $Root 'logs\control-center.log'

function Write-Log([string]$Message) {
    Add-Content -Path $Log -Value $Message
}

function Fail([string]$Message) {
    Write-Log "ERROR: $Message"
    Write-Host ""
    Write-Host $Message
    exit 1
}

function Get-JavaMajor([string]$JavaExe) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $text = & $JavaExe -version 2>&1 | Out-String
    $ErrorActionPreference = $prev
    if ($text -match 'version "1\.(\d+)') { return [int]$Matches[1] }
    if ($text -match 'version "(\d+)') { return [int]$Matches[1] }
    return 0
}

function Find-Java {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:JAVA_HOME) { $candidates.Add((Join-Path $env:JAVA_HOME 'bin\java.exe')) }
    $patterns = @(
        "$env:ProgramFiles\Eclipse Adoptium\jdk-21*\bin\java.exe",
        "$env:ProgramFiles\Java\jdk-21*\bin\java.exe",
        "$env:ProgramFiles\Microsoft\jdk-21*\bin\java.exe",
        "$env:ProgramFiles\Amazon Corretto\jdk21*\bin\java.exe",
        "$env:ProgramFiles\Zulu\zulu-21*\bin\java.exe",
        "${env:ProgramFiles(x86)}\Eclipse Adoptium\jdk-21*\bin\java.exe",
        "${env:ProgramFiles(x86)}\Java\jdk-21*\bin\java.exe"
    )
    foreach ($pattern in $patterns) {
        Get-Item $pattern -ErrorAction SilentlyContinue | ForEach-Object { $candidates.Add($_.FullName) }
    }
    $cmd = Get-Command java -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }
    foreach ($candidate in $candidates) {
        if ((Test-Path $candidate) -and (Get-JavaMajor $candidate) -ge 21) {
            return $candidate
        }
    }
    return $null
}

function Import-EnvFile {
    Get-Content (Join-Path $Root '.env') | ForEach-Object {
        $line = $_.Trim().TrimEnd("`r")
        if ($line -eq '' -or $line.StartsWith('#')) { return }
        $parts = $line.Split('=', 2)
        if ($parts.Length -eq 2) {
            Set-Item -Path "Env:$($parts[0].Trim())" -Value $parts[1].Trim()
        }
    }
}

function Ensure-Env {
    $path = Join-Path $Root '.env'
    if (Test-Path $path) {
        Import-EnvFile
        if (-not $env:SMARTRAIL_KEYSTORE_PASSWORD -or -not $env:SMARTRAIL_TRUSTSTORE_PASSWORD) {
            Fail 'Set SMARTRAIL_KEYSTORE_PASSWORD and SMARTRAIL_TRUSTSTORE_PASSWORD in .env.'
        }
        return
    }
    if ((Test-Path 'certs\server-keystore.p12') -or (Test-Path 'certs\client-truststore.p12')) {
        Fail 'Certificates already exist, but .env is missing. Restore that file, or delete the certs folder and double-click SmartRail again.'
    }
    $pass = [guid]::NewGuid().ToString('N')
    @(
        "SMARTRAIL_KEYSTORE_PASSWORD=$pass"
        "SMARTRAIL_TRUSTSTORE_PASSWORD=$pass"
    ) | Set-Content -Path $path -Encoding ascii
    Import-EnvFile
}

function Invoke-Keytool([string]$Keytool, [string[]]$KeytoolArgs, [string]$ErrorMessage) {
    $output = & $Keytool @KeytoolArgs 2>&1
    $code = $LASTEXITCODE
    $output | Add-Content -Path $Log
    if ($code -ne 0) { Fail $ErrorMessage }
}

function Ensure-Certs([string]$JavaExe) {
    if ((Test-Path 'certs\server-keystore.p12') -and (Test-Path 'certs\client-truststore.p12') -and (Test-Path 'certs\untrusted-keystore.p12')) {
        return
    }
    $keytool = Join-Path (Split-Path $JavaExe) 'keytool.exe'
    if (-not (Test-Path $keytool)) {
        Fail 'keytool was not found next to Java. Install a JDK 21, then double-click SmartRail again.'
    }
    $names = New-Object System.Collections.Generic.List[string]
    $names.Add('localhost')
    try {
        Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object { $_.IPAddress -ne '127.0.0.1' -and $_.IPAddress -notlike '169.254*' } |
            ForEach-Object { $names.Add($_.IPAddress) }
    } catch {
        Write-Log 'Could not list local addresses. Certificates will use localhost only.'
    }
    $sanParts = foreach ($name in $names) {
        if ($name -match '^\d+\.\d+\.\d+\.\d+$' -or $name -match ':') { "ip:$name" } else { "dns:$name" }
    }
    $san = ($sanParts | Select-Object -Unique) -join ','
    New-Item -ItemType Directory -Force -Path 'certs' | Out-Null
    Write-Host 'Creating development certificates...'
    Write-Log "Creating development certificates (SAN=$san)"
    Invoke-Keytool $keytool @(
        '-genkeypair', '-alias', 'server', '-keyalg', 'RSA', '-keysize', '2048', '-validity', '365',
        '-dname', 'CN=SmartRail Dev, O=SmartRail, C=LK', '-ext', "SAN=$san", '-storetype', 'PKCS12',
        '-keystore', 'certs\server-keystore.p12',
        '-storepass', $env:SMARTRAIL_KEYSTORE_PASSWORD, '-keypass', $env:SMARTRAIL_KEYSTORE_PASSWORD
    ) 'Could not create certificates. Details are in logs\control-center.log.'
    Invoke-Keytool $keytool @(
        '-exportcert', '-alias', 'server', '-keystore', 'certs\server-keystore.p12',
        '-storepass', $env:SMARTRAIL_KEYSTORE_PASSWORD, '-file', 'certs\server.cer'
    ) 'Could not export the server certificate. Details are in logs\control-center.log.'
    Invoke-Keytool $keytool @(
        '-importcert', '-alias', 'server', '-file', 'certs\server.cer', '-storetype', 'PKCS12',
        '-keystore', 'certs\client-truststore.p12', '-storepass', $env:SMARTRAIL_TRUSTSTORE_PASSWORD, '-noprompt'
    ) 'Could not create the truststore. Details are in logs\control-center.log.'
    Remove-Item -Force 'certs\server.cer' -ErrorAction SilentlyContinue
    Invoke-Keytool $keytool @(
        '-genkeypair', '-alias', 'untrusted', '-keyalg', 'RSA', '-keysize', '2048', '-validity', '365',
        '-dname', 'CN=Untrusted Rogue CA, O=Rogue, C=LK', '-storetype', 'PKCS12',
        '-keystore', 'certs\untrusted-keystore.p12',
        '-storepass', $env:SMARTRAIL_KEYSTORE_PASSWORD, '-keypass', $env:SMARTRAIL_KEYSTORE_PASSWORD
    ) 'Could not create the untrusted keystore. Details are in logs\control-center.log.'
}

function Find-Maven {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:MAVEN_HOME) { $candidates.Add((Join-Path $env:MAVEN_HOME 'bin\mvn.cmd')) }
    $cmd = Get-Command mvn -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }
    foreach ($pattern in @(
        "$env:ProgramFiles\Apache\maven\bin\mvn.cmd",
        "$env:USERPROFILE\scoop\apps\maven\current\bin\mvn.cmd"
    )) {
        Get-Item $pattern -ErrorAction SilentlyContinue | ForEach-Object { $candidates.Add($_.FullName) }
    }
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    return $null
}

function Ensure-Build {
    if ((Test-Path 'target\classes\com\smartrail\app\ControlCenterApp.class') -and (Test-Path 'target\dependency')) {
        return
    }
    $mvn = Find-Maven
    if (-not $mvn) {
        Fail 'Maven was not found. Install JDK 21 and Maven 3.9, then double-click SmartRail again. The first launch compiles the project.'
    }
    Write-Host 'Compiling SmartRail. The first launch can take a few minutes and needs the internet.'
    Write-Log 'Compiling SmartRail'
    $output = & $mvn -q -DskipTests compile dependency:copy-dependencies '-DincludeScope=runtime' '-DoutputDirectory=target/dependency' 2>&1
    $code = $LASTEXITCODE
    $output | Add-Content -Path $Log
    if ($code -ne 0) {
        Fail 'The build failed. Details are in logs\control-center.log.'
    }
}

function Test-PortListening([int]$Port) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $lines = netstat -ano -p tcp | Select-String -Pattern ":$Port\s+.*LISTENING"
    $ErrorActionPreference = $prev
    return [bool]$lines
}

$java = Find-Java
if (-not $java) {
    Fail 'Java 21 was not found. Install a JDK 21, then double-click SmartRail again.'
}

$running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^java' -and $_.CommandLine -like '*com.smartrail.app.ControlCenterApp*' }
if ($running) {
    Write-Host 'SmartRail is already open.'
    exit 0
}

Ensure-Env
Ensure-Certs $java

$port = 5000
$prop = Select-String -Path 'config\smartrail.properties' -Pattern '^nio\.tcp\.port=' | Select-Object -First 1
if ($prop) {
    $parsed = $prop.Line.Split('=', 2)[1].Trim()
    if ($parsed -match '^\d+$') { $port = [int]$parsed }
}
$javaArgs = New-Object System.Collections.Generic.List[string]
if (Test-PortListening $port) {
    $free = $null
    for ($candidate = $port + 1; $candidate -le ($port + 40); $candidate++) {
        if (-not (Test-PortListening $candidate)) { $free = $candidate; break }
    }
    if (-not $free) {
        Fail "Port $port is in use and no nearby free port was found."
    }
    $javaArgs.Add("-Dnio.tcp.port=$free")
    Write-Host "Port $port is in use. Opening on port $free."
} else {
    Write-Host 'Opening the Control Center.'
}

Write-Log "----- $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -----"
Ensure-Build

$javaw = Join-Path (Split-Path $java) 'javaw.exe'
if (-not (Test-Path $javaw)) { $javaw = $java }
$javaArgs.Add('-cp')
$javaArgs.Add('target/classes;target/dependency/*')
$javaArgs.Add('com.smartrail.app.ControlCenterApp')
Start-Process -FilePath $javaw -WorkingDirectory $Root -ArgumentList $javaArgs
exit 0
