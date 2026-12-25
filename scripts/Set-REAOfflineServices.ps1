[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateScript({Test-Path -LiteralPath $_ -PathType Leaf})]
    [string]$SystemHivePath,

    [Parameter(Mandatory=$true)]
    [ValidateSet('WbioSrvc','stisvc','irmon','flpydisk')]
    [string[]]$ServiceNames
)

$ErrorActionPreference='Stop'

if(-not (Test-Path -LiteralPath $SystemHivePath -PathType Leaf)){
    throw "Offline SYSTEM registry hive was not found: $SystemHivePath"
}
$regCommand=Get-Command 'reg.exe' -ErrorAction Stop
$regExe=$regCommand.Source
if([string]::IsNullOrWhiteSpace($regExe)){
    throw 'reg.exe could not be resolved.'
}

$hiveName="REA_OFFLINE_SYSTEM_${PID}_$([guid]::NewGuid().ToString('N').Substring(0,8))"
$hiveRoot="HKLM\$hiveName"
$loaded=$false
$baseKey=$null
$results=New-Object System.Collections.Generic.List[object]
$operationError=$null
$unloadError=$null

try {
    $loadOutput=@(& $regExe load $hiveRoot $SystemHivePath 2>&1)
    $loadExitCode=$LASTEXITCODE
    if($loadExitCode -ne 0){
        throw ("Could not load offline SYSTEM hive (exit {0}): {1}" -f $loadExitCode,(($loadOutput | Select-Object -First 3) -join ' '))
    }
    $loaded=$true

    $baseKey=[Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::LocalMachine,
        [Microsoft.Win32.RegistryView]::Default
    )
    $selectKey=$baseKey.OpenSubKey("$hiveName\Select",$false)
    if(-not $selectKey){
        throw 'Offline SYSTEM hive does not contain the Select key.'
    }

    $controlSetNumber=$selectKey.GetValue('Current',$null)
    if($null -eq $controlSetNumber -or [int]$controlSetNumber -le 0){
        $controlSetNumber=$selectKey.GetValue('Default',$null)
    }
    $selectKey.Close()

    if($null -eq $controlSetNumber -or [int]$controlSetNumber -le 0){
        throw 'Offline SYSTEM hive does not identify a valid active control set.'
    }
    $controlSetName='ControlSet{0:D3}' -f [int]$controlSetNumber
    $controlSetKey=$baseKey.OpenSubKey("$hiveName\$controlSetName",$false)
    if(-not $controlSetKey){
        throw "Offline SYSTEM hive control set is missing: $controlSetName"
    }
    $controlSetKey.Close()

    foreach($serviceName in ($ServiceNames | Sort-Object -Unique)){
        $keyPath="$hiveName\$controlSetName\Services\$serviceName"
        $serviceKey=$baseKey.OpenSubKey($keyPath,$true)

        if(-not $serviceKey){
            $results.Add([pscustomobject]@{
                ServiceName=$serviceName
                ControlSet=$controlSetName
                PreviousStart=$null
                CurrentStart=$null
                Status='NotPresent'
            })
            continue
        }

        try {
            $valueNames=@($serviceKey.GetValueNames())
            if($valueNames -notcontains 'Start'){
                $results.Add([pscustomobject]@{
                    ServiceName=$serviceName
                    ControlSet=$controlSetName
                    PreviousStart=$null
                    CurrentStart=$null
                    Status='StartValueMissing'
                })
                continue
            }

            $valueKind=$serviceKey.GetValueKind('Start')
            if($valueKind -ne [Microsoft.Win32.RegistryValueKind]::DWord){
                $results.Add([pscustomobject]@{
                    ServiceName=$serviceName
                    ControlSet=$controlSetName
                    PreviousStart=$null
                    CurrentStart=$null
                    Status="UnexpectedValueKind:$valueKind"
                })
                continue
            }

            $previousStart=[int]$serviceKey.GetValue('Start')
            if($previousStart -eq 4){
                $results.Add([pscustomobject]@{
                    ServiceName=$serviceName
                    ControlSet=$controlSetName
                    PreviousStart=$previousStart
                    CurrentStart=4
                    Status='AlreadyDisabled'
                })
                continue
            }

            $serviceKey.SetValue(
                'Start',
                [int]4,
                [Microsoft.Win32.RegistryValueKind]::DWord
            )
            $serviceKey.Flush()
            $currentStart=[int]$serviceKey.GetValue('Start')
            if($currentStart -ne 4){
                throw "Offline service startup verification failed for '$serviceName'."
            }

            $results.Add([pscustomobject]@{
                ServiceName=$serviceName
                ControlSet=$controlSetName
                PreviousStart=$previousStart
                CurrentStart=$currentStart
                Status='Disabled'
            })
        } finally {
            $serviceKey.Close()
        }
    }
} catch {
    $operationError=$_
} finally {
    if($baseKey){
        try {$baseKey.Close()} catch {}
        $baseKey=$null
    }
    if($loaded){
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        $unloadOutput=@(& $regExe unload $hiveRoot 2>&1)
        $unloadExitCode=$LASTEXITCODE
        if($unloadExitCode -ne 0){
            $unloadError="Could not unload offline SYSTEM hive '$hiveName' (exit $unloadExitCode): $(($unloadOutput | Select-Object -First 3) -join ' ')"
        }
    }
}

if($operationError){throw $operationError}
if($unloadError){throw $unloadError}

[pscustomobject]@{
    SystemHivePath=[IO.Path]::GetFullPath($SystemHivePath)
    ControlSet=if($results.Count -gt 0){$results[0].ControlSet}else{$null}
    RequestedServices=@($ServiceNames | Sort-Object -Unique)
    ChangedServiceCount=[int]@(@($results | Where-Object Status -eq 'Disabled').Count)
    Results=@($results.ToArray())
    HiveUnloaded=$true
}
