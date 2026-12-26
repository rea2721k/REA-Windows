[CmdletBinding()]
param()

$ErrorActionPreference='Stop'

if(-not ('REA.ReparsePointNative' -as [type])){
    $nativeSource=@'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace REA {
    public static class ReparsePointNative {
        private const uint GENERIC_READ = 0x80000000;
        private const uint FILE_SHARE_READ = 0x00000001;
        private const uint FILE_SHARE_WRITE = 0x00000002;
        private const uint FILE_SHARE_DELETE = 0x00000004;
        private const uint OPEN_EXISTING = 3;
        private const uint FILE_FLAG_OPEN_REPARSE_POINT = 0x00200000;
        private const uint FILE_FLAG_BACKUP_SEMANTICS = 0x02000000;
        private const uint FSCTL_GET_REPARSE_POINT = 0x000900A8;

        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        private static extern SafeFileHandle CreateFile(
            string fileName, uint desiredAccess, uint shareMode,
            IntPtr securityAttributes, uint creationDisposition,
            uint flagsAndAttributes, IntPtr templateFile);

        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool DeviceIoControl(
            SafeFileHandle device, uint controlCode,
            IntPtr inBuffer, uint inBufferSize,
            byte[] outBuffer, uint outBufferSize,
            out uint bytesReturned, IntPtr overlapped);

        public static uint GetTag(string path) {
            using (SafeFileHandle handle = CreateFile(
                path, GENERIC_READ,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                IntPtr.Zero, OPEN_EXISTING,
                FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS,
                IntPtr.Zero)) {
                if (handle.IsInvalid)
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "CreateFile failed for reparse-point inspection.");
                byte[] buffer = new byte[16384];
                uint bytesReturned;
                bool ok = DeviceIoControl(handle, FSCTL_GET_REPARSE_POINT,
                    IntPtr.Zero, 0, buffer, (uint)buffer.Length,
                    out bytesReturned, IntPtr.Zero);
                if (!ok)
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "FSCTL_GET_REPARSE_POINT failed.");
                if (bytesReturned < 4)
                    throw new InvalidOperationException("Reparse-point response was shorter than the tag header.");
                return BitConverter.ToUInt32(buffer, 0);
            }
        }
    }
}
'@
    Add-Type -TypeDefinition $nativeSource -Language CSharp -ErrorAction Stop
}

function Get-REAReparseTagClassification {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][uint32]$Tag)
    # Use unsigned decimal constants: 0x80000017 is above Int32.MaxValue
    # and PowerShell can otherwise parse the uncast hex literal as signed.
    if($Tag -eq [uint32]2684354572){return 'SymbolicLink'}
    if($Tag -eq [uint32]2684354563){return 'MountPoint'}
    if($Tag -eq [uint32]2147483671){return 'WOF'}
    return 'Unknown'
}

function Get-REAReparseInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Path)

    $attributes=[IO.File]::GetAttributes($Path)
    $isReparse=(($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
    $isDirectory=(($attributes -band [IO.FileAttributes]::Directory) -ne 0)
    if(-not $isReparse){
        return [pscustomobject]@{
            Path=$Path
            IsReparsePoint=$false
            IsDirectory=[bool]$isDirectory
            Tag=[uint32]0
            TagHex='0x00000000'
            Classification='None'
            TreatAsFile=([bool](-not $isDirectory))
            FollowDestination=$false
        }
    }

    $tag=[uint32][REA.ReparsePointNative]::GetTag($Path)
    $classification=Get-REAReparseTagClassification -Tag $tag
    $treatAsFile=([bool]($classification -eq 'WOF' -and -not $isDirectory))
    [pscustomobject]@{
        Path=$Path
        IsReparsePoint=$true
        IsDirectory=[bool]$isDirectory
        Tag=$tag
        TagHex=('0x{0:X8}' -f $tag)
        Classification=$classification
        TreatAsFile=$treatAsFile
        FollowDestination=$false
    }
}
