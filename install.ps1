#Requires -Version 5.1
#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [ValidateSet('Install', 'Watch', 'Uninstall')]
    [string]$Mode = 'Install',

    [string]$TriggerEventId
)

$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$taskName = 'WindowsCameraLoginCatch-' + $identity.User.Value
$root = Join-Path $env:LOCALAPPDATA 'WindowsCameraLoginCatch'

function Get-BotToken([Security.SecureString]$Secret) {
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secret)
    try {
        $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer).Trim()
        if ($token -cnotmatch '\A[0-9]+:[A-Za-z0-9_-]+\z') {
            throw 'Nieprawidłowy format tokena bota. Skopiuj cały token z @BotFather.'
        }
        return $token
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
}

function Find-TelegramChatId([string]$Token) {
    try {
        $updates = Invoke-RestMethod -Uri "https://api.telegram.org/bot$Token/getUpdates" -UseBasicParsing `
            -TimeoutSec 15 -ErrorAction Stop -Verbose:$false -Debug:$false
    } catch {
        throw 'Nie udało się sprawdzić czatu w Telegramie. Sprawdź połączenie z Internetem i upewnij się, że wklejasz cały token nowego bota z @BotFather.'
    }
    if ($updates.ok -ne $true) {
        throw 'Telegram nie udostępnił wiadomości bota. Sprawdź token lub wpisz Chat ID ręcznie.'
    }

    $chatIds = @($updates.result | ForEach-Object { $_.message.chat } | Where-Object {
        $_.type -eq 'private' -and [string]$_.id -match '\A[1-9][0-9]*\z'
    } | ForEach-Object { [string]$_.id } | Select-Object -Unique)

    if ($chatIds.Count -eq 0) {
        throw 'Nie znaleziono prywatnego czatu. Otwórz swojego nowego bota w Telegramie, wyślij mu wiadomość i ponów instalację.'
    }
    if ($chatIds.Count -gt 1) {
        throw 'Bot ma więcej niż jeden prywatny czat. Użyj nowego bota tylko dla siebie lub wpisz Chat ID ręcznie.'
    }
    return $chatIds[0]
}

function Send-Telegram([string]$Token, [string]$ChatId, [string]$Message, [string]$PhotoPath) {
    Add-Type -AssemblyName System.Net.Http
    $client = [Net.Http.HttpClient]::new()
    $client.Timeout = [TimeSpan]::FromSeconds(15)
    $form = [Net.Http.MultipartFormDataContent]::new()
    try {
        $form.Add([Net.Http.StringContent]::new($ChatId), 'chat_id')
        $method = 'sendMessage'
        if ($PhotoPath) {
            $method = 'sendPhoto'
            $form.Add([Net.Http.StringContent]::new($Message), 'caption')
            $photo = [Net.Http.StreamContent]::new([IO.File]::OpenRead($PhotoPath))
            $photo.Headers.ContentType = [Net.Http.Headers.MediaTypeHeaderValue]::new('image/jpeg')
            $form.Add($photo, 'photo', 'kamera.jpg')
        } else {
            $form.Add([Net.Http.StringContent]::new($Message), 'text')
        }

        try {
            $response = $client.PostAsync("https://api.telegram.org/bot$Token/$method", $form).GetAwaiter().GetResult()
        } catch {
            throw 'Brak połączenia z Telegramem. Sprawdź dostęp do Internetu.'
        }

        try {
            if (-not $response.IsSuccessStatusCode) {
                throw "Telegram zwrócił HTTP $([int]$response.StatusCode). Sprawdź token i Chat ID oraz wyślij wiadomość do bota."
            }
            try {
                $result = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
            } catch {
                throw 'Telegram zwrócił nieczytelną odpowiedź.'
            }
            if ($result.ok -ne $true) {
                throw 'Telegram nie potwierdził wysłania wiadomości.'
            }
        } finally {
            $response.Dispose()
        }
    } finally {
        $form.Dispose()
        $client.Dispose()
    }
}

function Wait-CameraOperation($Operation, [Type]$ResultType) {
    $methods = [System.WindowsRuntimeSystemExtensions].GetMethods()
    if ($ResultType) {
        $adapter = $methods | Where-Object {
            $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
                $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
        } | Select-Object -First 1
        $adapter = $adapter.MakeGenericMethod($ResultType)
    } else {
        $adapter = $methods | Where-Object {
            $_.Name -eq 'AsTask' -and -not $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
                $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction'
        } | Select-Object -First 1
    }

    $operationTask = $adapter.Invoke($null, @($Operation))
    if (-not $operationTask.Wait(8000)) {
        throw 'Przekroczono czas oczekiwania na kamerę.'
    }
    if ($ResultType) {
        return ,$operationTask.Result
    }
}

function Take-WebcamPhoto([string]$OutputPath) {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    [void][Windows.Devices.Enumeration.DeviceInformation, Windows.Devices.Enumeration, ContentType = WindowsRuntime]
    [void][Windows.Devices.Enumeration.DeviceClass, Windows.Devices.Enumeration, ContentType = WindowsRuntime]
    [void][Windows.Media.Capture.MediaCapture, Windows.Media.Capture, ContentType = WindowsRuntime]
    [void][Windows.Media.Capture.MediaCaptureInitializationSettings, Windows.Media.Capture, ContentType = WindowsRuntime]
    [void][Windows.Media.Capture.StreamingCaptureMode, Windows.Media.Capture, ContentType = WindowsRuntime]
    [void][Windows.Media.MediaProperties.ImageEncodingProperties, Windows.Media.MediaProperties, ContentType = WindowsRuntime]
    [void][Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
    [void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    [void][Windows.Storage.CreationCollisionOption, Windows.Storage, ContentType = WindowsRuntime]

    $operation = [Windows.Devices.Enumeration.DeviceInformation]::FindAllAsync([Windows.Devices.Enumeration.DeviceClass]::VideoCapture)
    $devices = Wait-CameraOperation $operation ([Windows.Devices.Enumeration.DeviceInformationCollection])
    $camera = $devices | Where-Object { $_.IsEnabled } | Select-Object -First 1
    if (-not $camera) {
        throw 'Brak aktywnej kamery.'
    }

    $capture = [Windows.Media.Capture.MediaCapture]::new()
    try {
        $settings = [Windows.Media.Capture.MediaCaptureInitializationSettings]::new()
        $settings.VideoDeviceId = $camera.Id
        $settings.StreamingCaptureMode = [Windows.Media.Capture.StreamingCaptureMode]::Video
        Wait-CameraOperation ($capture.InitializeAsync($settings))
        Start-Sleep -Milliseconds 350

        $folder = Wait-CameraOperation ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync([IO.Path]::GetDirectoryName($OutputPath))) ([Windows.Storage.StorageFolder])
        $operation = $folder.CreateFileAsync([IO.Path]::GetFileName($OutputPath), [Windows.Storage.CreationCollisionOption]::ReplaceExisting)
        $file = Wait-CameraOperation $operation ([Windows.Storage.StorageFile])
        $encoding = [Windows.Media.MediaProperties.ImageEncodingProperties]::CreateJpeg()
        Wait-CameraOperation ($capture.CapturePhotoToStorageFileAsync($encoding, $file))
    } finally {
        $capture.Dispose()
    }
}

function Test-LockedConsoleSession {
    if (-not ('LoginCatch.ConsoleSession' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

namespace LoginCatch {
    public static class ConsoleSession {
        private const int WtsSessionInfoEx = 25;
        private const int WtsSessionStateLocked = 0;

        // Read only the prefix of WTSINFOEX_LEVEL1_W. Its LARGE_INTEGER fields
        // give the native structure eight-byte alignment.
        [StructLayout(LayoutKind.Explicit)]
        private struct SessionInfoLevel1 {
            [FieldOffset(0)] public uint SessionId;
            [FieldOffset(8)] public int SessionFlags;
            [FieldOffset(0)] private long nativeAlignment;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct SessionInfo {
            public uint Level;
            public SessionInfoLevel1 Data;
        }

        [DllImport("kernel32.dll")]
        private static extern uint WTSGetActiveConsoleSessionId();

        [DllImport("wtsapi32.dll", ExactSpelling = true)]
        private static extern bool WTSQuerySessionInformationW(IntPtr server, uint sessionId,
            int infoClass, out IntPtr buffer, out uint bytesReturned);

        [DllImport("wtsapi32.dll")]
        private static extern void WTSFreeMemory(IntPtr buffer);

        public static bool IsLocked() {
            uint sessionId;
            using (var process = Process.GetCurrentProcess()) {
                sessionId = (uint)process.SessionId;
            }
            if (sessionId != WTSGetActiveConsoleSessionId()) {
                return false;
            }

            IntPtr buffer;
            uint bytesReturned;
            if (!WTSQuerySessionInformationW(IntPtr.Zero, sessionId, WtsSessionInfoEx, out buffer, out bytesReturned)) {
                return false;
            }
            try {
                if (bytesReturned < Marshal.SizeOf(typeof(SessionInfo))) {
                    return false;
                }
                var info = (SessionInfo)Marshal.PtrToStructure(buffer, typeof(SessionInfo));
                return info.Level == 1 && info.Data.SessionId == sessionId && info.Data.SessionFlags == WtsSessionStateLocked;
            } finally {
                WTSFreeMemory(buffer);
            }
        }
    }
}
'@
    }
    return [LoginCatch.ConsoleSession]::IsLocked()
}

function New-LoginTaskXml([string]$UserSid, [string]$ScriptPath) {
    # The event subscription runs in Task Scheduler. The action does not read the Security log.
    # Windows Hello PIN failures can appear as STATUS_SMARTCARD_WRONG_PIN (0xC0000380).
    $subscription = @'
<QueryList>
  <Query Id="0" Path="Security">
    <Select Path="Security">*[System[EventID=4625] and EventData[
      (Data[@Name='LogonType']='2' or Data[@Name='LogonType']='7' or Data[@Name='LogonType']='11' or Data[@Name='LogonType']='13')
      and (Data[@Name='Status']='0xc000006a' or Data[@Name='SubStatus']='0xc000006a'
        or Data[@Name='Status']='0xC000006A' or Data[@Name='SubStatus']='0xC000006A'
        or Data[@Name='Status']='0xc0000380' or Data[@Name='SubStatus']='0xc0000380'
        or Data[@Name='Status']='0xC0000380' or Data[@Name='SubStatus']='0xC0000380')]]</Select>
    <Select Path="Security">*[System[EventID=4629] and EventData[
      Data[@Name='LogonType']='2' or Data[@Name='LogonType']='7' or Data[@Name='LogonType']='11' or Data[@Name='LogonType']='13']]</Select>
  </Query>
</QueryList>
'@
    # Older Windows builds report biometric mismatches in the Biometrics channel.
    $biometricLog = Get-WinEvent -ListLog 'Microsoft-Windows-Biometrics/Operational' -ErrorAction SilentlyContinue
    if ($biometricLog.IsEnabled) {
        $biometricQuery = @'
  <Query Id="1" Path="Microsoft-Windows-Biometrics/Operational">
    <Select Path="Microsoft-Windows-Biometrics/Operational">*[System[EventID=1002 or EventID=1005] and EventData[Data[@Name='SensorPool']='1']]</Select>
  </Query>
</QueryList>
'@
        $subscription = $subscription.Replace('</QueryList>', $biometricQuery)
    }
    $subscriptionXml = [Security.SecurityElement]::Escape($subscription)
    $arguments = [Security.SecurityElement]::Escape("-NoProfile -NonInteractive -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ScriptPath`" -Mode Watch -TriggerEventId `"`$(TriggerEventId)`"")
    $workingDirectory = [Security.SecurityElement]::Escape([IO.Path]::GetDirectoryName($ScriptPath))
    $executable = [Security.SecurityElement]::Escape((Join-Path $PSHOME 'powershell.exe'))

    return @"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Wysyła alert Telegram i zdjęcie z kamery po nieudanym logowaniu hasłem, PIN-em, odciskiem palca lub twarzą.</Description>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>$subscriptionXml</Subscription>
      <ValueQueries>
        <Value name="TriggerEventId">Event/System/EventID</Value>
      </ValueQueries>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="User">
      <UserId>$UserSid</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT2M</ExecutionTimeLimit>
  </Settings>
  <Actions Context="User">
    <Exec>
      <Command>$executable</Command>
      <Arguments>$arguments</Arguments>
      <WorkingDirectory>$workingDirectory</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"@
}

function Install-LoginWatch {
    Write-Host 'Alert dołącza zdjęcie z kamery i wysyła je na wskazany czat w Telegramie.'
    $secret = Read-Host 'Token bota z @BotFather' -AsSecureString
    try {
        $token = Get-BotToken $secret
        $chatId = (Read-Host 'Chat ID (naciśnij Enter, aby znaleźć prywatny czat)').Trim()
        if (-not $chatId) {
            $chatId = Find-TelegramChatId $token
        } elseif ($chatId -notmatch '\A-?[0-9]+\z') {
            throw 'Chat ID musi być liczbą. Identyfikatory grup mogą mieć znak minus.'
        }
        Send-Telegram $token $chatId "Windows Camera Login Catch ($env:COMPUTERNAME): wiadomość testowa."
        $encryptedToken = ConvertFrom-SecureString -SecureString $secret
    } finally {
        $secret.Dispose()
    }

    # Write the complete installation before switching the scheduled task to it.
    $installDir = Join-Path $root ([Guid]::NewGuid().ToString('N'))
    $installedScript = Join-Path $installDir 'install.ps1'
    try {
        New-Item -ItemType Directory -Path $installDir -Force | Out-Null
        Copy-Item -LiteralPath $PSCommandPath -Destination $installedScript
        @{ token = $encryptedToken; chat_id = $chatId } | ConvertTo-Json |
            Set-Content -LiteralPath (Join-Path $installDir 'config.json') -Encoding UTF8

        # Audit Logon subcategory GUID works on localized Windows.
        & auditpol.exe /set /subcategory:'{0cce9215-69ae-11d9-bed3-505054503030}' /failure:enable | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw 'Nie udało się włączyć audytu nieudanych logowań w Windows.'
        }
        $taskXml = New-LoginTaskXml $identity.User.Value $installedScript
        Register-ScheduledTask -TaskName $taskName -TaskPath '\' -Xml $taskXml -Force | Out-Null
    } catch {
        Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue
        throw
    }

    # Retire the previous configuration after the new task has been registered.
    Get-ChildItem -LiteralPath $root -Directory | Where-Object {
        $_.Name -match '\A[a-f0-9]{32}\z' -and $_.FullName -ne $installDir
    } | ForEach-Object {
        Remove-Item -LiteralPath (Join-Path $_.FullName 'config.json') -Force -ErrorAction SilentlyContinue
    }

    Write-Host 'Gotowe. Zadanie zostało zainstalowane, a wiadomość testowa wysłana na Telegram.'
}

function Invoke-LoginAlert {
    if ($TriggerEventId -and $TriggerEventId -notin @('4625', '4629', '1002', '1005')) {
        return
    }
    if ($TriggerEventId -in @('4629', '1002', '1005') -and -not (Test-LockedConsoleSession)) {
        return
    }
    $config = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json
    $now = [DateTimeOffset]::Now
    $stampPath = Join-Path $root 'last-alert.txt'
    if (Test-Path -LiteralPath $stampPath) {
        $lastAlert = 0L
        if ([long]::TryParse((Get-Content -LiteralPath $stampPath -Raw), [ref]$lastAlert) -and
            ($now.ToUnixTimeSeconds() - $lastAlert) -lt 15) {
            return
        }
    }
    Set-Content -LiteralPath $stampPath -Value $now.ToUnixTimeSeconds() -Encoding ASCII

    $secret = ConvertTo-SecureString -String $config.token
    try {
        $token = Get-BotToken $secret
    } finally {
        $secret.Dispose()
    }
    $candidate = Join-Path $PSScriptRoot ('camera-' + [Guid]::NewGuid().ToString('N') + '.jpg')
    $message = "Nieudana próba logowania do Windows na $env:COMPUTERNAME. $($now.ToString('yyyy-MM-dd HH:mm:ss zzz'))."

    try {
        $photoPath = $null
        # Give the camera a second chance if Windows Hello was using it.
        for ($attempt = 1; $attempt -le 2; $attempt++) {
            try {
                Take-WebcamPhoto $candidate
                $photoPath = $candidate
                break
            } catch {
                if ($attempt -eq 1) { Start-Sleep -Milliseconds 600 }
            }
        }
        if (-not $photoPath) {
            $message += ' Kamera była niedostępna.'
        }
        Send-Telegram $token $config.chat_id $message $photoPath
        Add-Content -LiteralPath (Join-Path $root 'events.log') -Value "[$now] Wysłano alert. Zdjęcie: $([bool]$photoPath)." -Encoding UTF8
    } finally {
        Remove-Item -LiteralPath $candidate -Force -ErrorAction SilentlyContinue
    }
}

try {
    if ($Mode -eq 'Watch') {
        Invoke-LoginAlert
        return
    }

    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Uruchom Windows PowerShell jako administrator na koncie, które ma odbierać alerty.'
    }

    $installLock = [Threading.Mutex]::new($false, "Global\$taskName")
    try {
        try {
            $hasLock = $installLock.WaitOne(0)
        } catch [Threading.AbandonedMutexException] {
            $hasLock = $true
        }
        if (-not $hasLock) {
            throw 'Instalator jest już uruchomiony dla tego konta.'
        }
        if ($Mode -eq 'Uninstall') {
            $task = Get-ScheduledTask -TaskPath '\' | Where-Object { $_.TaskName -eq $taskName }
            if ($task) {
                Stop-ScheduledTask -InputObject $task
                Unregister-ScheduledTask -InputObject $task -Confirm:$false
            }
            if (Test-Path -LiteralPath $root) {
                Remove-Item -LiteralPath $root -Recurse -Force
            }
            Write-Host 'Windows Camera Login Catch został odinstalowany.'
        } else {
            Install-LoginWatch
        }
    } finally {
        if ($hasLock) {
            $installLock.ReleaseMutex()
        }
        $installLock.Dispose()
    }
} catch {
    if ($Mode -eq 'Watch' -and (Test-Path -LiteralPath $root)) {
        Add-Content -LiteralPath (Join-Path $root 'events.log') -Value "[$(Get-Date)] Błąd: $($_.Exception.Message)" -Encoding UTF8 -ErrorAction SilentlyContinue
    }
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
