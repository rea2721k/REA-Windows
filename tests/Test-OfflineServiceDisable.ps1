[CmdletBinding()]
param()

$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT'){
    throw 'This offline SYSTEM hive test must run on Windows.'
}

$repoRoot=Split-Path -Parent $PSScriptRoot
$helperPath=Join-Path $repoRoot 'scripts\Set-REAOfflineServices.ps1'
if(-not (Test-Path -LiteralPath $helperPath -PathType Leaf)){
    throw "Offline service helper is missing: $helperPath"
}

$testRoot=Join-Path $env:RUNNER_TEMP ("rea-offline-service-test-{0}" -f $PID)
New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
$fixtureHive=Join-Path $testRoot 'SYSTEM.fixture'
$loadName="REA_FIXTURE_INIT_$PID"
$activeHiveName=$null
$loaded=$false
$baseKey=$null
$expectedServices=@('WbioSrvc','stisvc','irmon','flpydisk')

try {
    & reg.exe save 'HKLM\SYSTEM' $fixtureHive /y | Out-Null
    if($LASTEXITCODE -ne 0){throw "Could not save a copy of the runner SYSTEM hive (exit $LASTEXITCODE)."}
    if(-not (Test-Path -LiteralPath $fixtureHive -PathType Leaf)){throw 'SYSTEM hive fixture was not created.'}

    & reg.exe load "HKLM\$loadName" $fixtureHive | Out-Null
    if($LASTEXITCODE -ne 0){throw "Could not load the copied SYSTEM hive for fixture setup (exit $LASTEXITCODE)."}
    $loaded=$true
    $activeHiveName=$loadName

    $baseKey=[Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::LocalMachine,
        [Microsoft.Win32.RegistryView]::Default
    )
    $selectKey=$baseKey.OpenSubKey("$loadName\Select",$false)
    if(-not $selectKey){throw 'Copied SYSTEM hive has no Select key.'}
    $testControlSetNumbers=New-Object System.Collections.Generic.List[int]
    foreach($selectValueName in @('Default','Current','LastKnownGood')){
        $value=$selectKey.GetValue($selectValueName,$null)
        $number=0
        if($null -ne $value -and [int]::TryParse([string]$value,[ref]$number) -and $number -gt 0){
            if(-not $testControlSetNumbers.Contains($number)){$testControlSetNumbers.Add($number)}
        }
    }
    $selectKey.Close()
    if($testControlSetNumbers.Count -eq 0){
        throw 'Copied SYSTEM hive has no valid Default, Current, or LastKnownGood control set.'
    }
    $controlSetNames=New-Object System.Collections.Generic.List[string]
    foreach($number in $testControlSetNumbers){
        $controlSetNames.Add(('ControlSet{0:D3}' -f $number))
    }

    foreach($controlSetName in $controlSetNames){
        foreach($serviceName in $expectedServices){
            $serviceKey=$baseKey.CreateSubKey("$loadName\$controlSetName\Services\$serviceName")
            if(-not $serviceKey){throw "Could not create the test service key: $serviceName"}
            try {
                $serviceKey.SetValue('Start',[int]3,[Microsoft.Win32.RegistryValueKind]::DWord)
                $serviceKey.Flush()
            } finally {
                $serviceKey.Close()
            }
        }
    }
    $baseKey.Close()
    $baseKey=$null

    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    & reg.exe unload "HKLM\$loadName" | Out-Null
    if($LASTEXITCODE -ne 0){throw 'Could not unload the fixture SYSTEM hive after setup.'}
    $loaded=$false
    $activeHiveName=$null

    $result=& $helperPath -SystemHivePath $fixtureHive -ServiceNames $expectedServices
    if(-not $result -or -not $result.HiveUnloaded){
        throw 'Offline service helper did not return a verified, unloaded hive result.'
    }
    $expectedResultCount=$expectedServices.Count*$controlSetNames.Count
    if($result.Results.Count -ne $expectedResultCount){
        throw ("Offline service helper returned {0} service/control-set results; expected {1}." -f $result.Results.Count,$expectedResultCount)
    }
    if($result.ChangedServiceCount -ne $expectedResultCount){
        throw ("Offline service helper changed {0} service/control-set values; expected {1}." -f $result.ChangedServiceCount,$expectedResultCount)
    }
    foreach($controlSetName in $controlSetNames){
        if($result.ControlSets -notcontains $controlSetName){
            throw "Offline service helper omitted boot-selectable control set: $controlSetName"
        }
    }
    foreach($serviceResult in $result.Results){
        if($serviceResult.Status -ne 'Disabled' -or $serviceResult.PreviousStart -ne 3 -or $serviceResult.CurrentStart -ne 4){
            throw ("Unexpected service result for {0}: {1}" -f $serviceResult.ServiceName,($serviceResult | ConvertTo-Json -Compress))
        }
    }

    $verifyLoadName="REA_FIXTURE_VERIFY_$PID"
    & reg.exe load "HKLM\$verifyLoadName" $fixtureHive | Out-Null
    if($LASTEXITCODE -ne 0){throw 'Could not reload the edited fixture SYSTEM hive for verification.'}
    $loaded=$true
    $activeHiveName=$verifyLoadName
    $baseKey=[Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::LocalMachine,
        [Microsoft.Win32.RegistryView]::Default
    )
    foreach($controlSetName in $controlSetNames){
        foreach($serviceName in $expectedServices){
            $serviceKey=$baseKey.OpenSubKey("$verifyLoadName\$controlSetName\Services\$serviceName",$false)
            if(-not $serviceKey){throw "Test service key disappeared after update: $serviceName in $controlSetName"}
            try {
                $actualStart=[int]$serviceKey.GetValue('Start',-1)
                if($actualStart -ne 4){throw "Service '$serviceName' was not persisted as disabled in $controlSetName."}
            } finally {
                $serviceKey.Close()
            }
        }
    }
    $baseKey.Close()
    $baseKey=$null
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    & reg.exe unload "HKLM\$verifyLoadName" | Out-Null
    if($LASTEXITCODE -ne 0){throw 'Could not unload the verified fixture SYSTEM hive.'}
    $loaded=$false
    $activeHiveName=$null

    Write-Host 'Offline SYSTEM hive service-disable test passed.' -ForegroundColor Green
    Write-Host ('Verified: {0}' -f ($expectedServices -join ', '))
} finally {
    if($baseKey){
        try {$baseKey.Close()} catch {}
    }
    if($loaded){
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        & reg.exe unload "HKLM\$activeHiveName" | Out-Null
        if($LASTEXITCODE -ne 0){Write-Warning "Temporary SYSTEM hive $activeHiveName remained loaded after test cleanup."}
    }
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
