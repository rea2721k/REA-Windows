function Get-REAImageMetadata {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Leaf})][string]$ImagePath,
        [Parameter(Mandatory=$true)][ValidateRange(1,65535)][int]$Index
    )

    $dismCommand=Get-Command dism.exe -ErrorAction Stop
    $dismPath=[string]$dismCommand.Source
    if([string]::IsNullOrWhiteSpace($dismPath)){
        throw 'Could not resolve the full path to dism.exe.'
    }

    $arguments=@(
        '/English',
        '/Get-WimInfo',
        ("/WimFile:{0}" -f $ImagePath),
        ("/Index:{0}" -f $Index)
    )

    Write-Verbose ("Reading DISM metadata: index {0} from {1}" -f $Index,$ImagePath)
    $output=@(& $dismPath @arguments 2>&1)
    $exitCode=$LASTEXITCODE
    $rawOutput=($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine

    if($exitCode -ne 0){
        throw ("DISM /Get-WimInfo failed for image index {0} (exit {1}). Output:{2}{3}" -f $Index,$exitCode,[Environment]::NewLine,$rawOutput)
    }

    function Get-REAField {
        param([string]$Text,[string]$Field)
        $pattern='(?m)^\s*{0}\s*:\s*(?<Value>.*?)\s*$' -f [regex]::Escape($Field)
        $match=[regex]::Match($Text,$pattern)
        if($match.Success){return $match.Groups['Value'].Value.Trim()}
        return ''
    }

    $name=Get-REAField -Text $rawOutput -Field 'Name'
    $architecture=Get-REAField -Text $rawOutput -Field 'Architecture'
    $version=Get-REAField -Text $rawOutput -Field 'Version'
    $edition=Get-REAField -Text $rawOutput -Field 'Edition'
    $installation=Get-REAField -Text $rawOutput -Field 'Installation'
    $languages=Get-REAField -Text $rawOutput -Field 'Languages'

    if([string]::IsNullOrWhiteSpace($name) -or
       [string]::IsNullOrWhiteSpace($architecture) -or
       [string]::IsNullOrWhiteSpace($version)){
        throw ("DISM returned incomplete metadata for image index {0}. Name='{1}', Architecture='{2}', Version='{3}'. Full output:{4}{5}" -f $Index,$name,$architecture,$version,[Environment]::NewLine,$rawOutput)
    }

    [pscustomobject]@{
        ImageIndex=$Index
        ImageName=$name
        Architecture=$architecture
        Version=$version
        Edition=$edition
        Installation=$installation
        Languages=$languages
        RawOutput=$rawOutput
    }
}
