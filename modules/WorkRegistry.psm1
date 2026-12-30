# The work registry: a record of each .sandbox item's lifecycle, the holds that say someone uses it, and the commands
# that make, hold, release and complete items. The cleanup decides by what it records, as the work registry design sets
# out.

Set-StrictMode -Version Latest
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')

# The folder at the top of a .sandbox that holds its registry, and the folders in it.
$registryFolder = '.registry'
$recordFolder = 'items'
$holdFolder = 'holds'
$endFolder = 'ended'
$completionFolder = 'completed'

# The file at the top of an item, or of an entry folder, that keeps it for good, its first line saying what needs it.
# Beside a link, a file named for the link with this ending keeps the link.
$keepFile = '.keep'

# The folders at the top of a .sandbox whose entries are each an item of their own, unless a keep file at the folder's
# top keeps it whole. At the top of worktrees, a keep file keeps the folder's other entries, and each worktree keeps
# its own rule.
$entryFolders = 'tmp', 'logs', 'probes', 'clones', 'worktrees'

# The paths one stat reads on macOS, well within its command line's limit.
$statBatchSize = 256

# The folders at the top of a .sandbox that the tooling writes and reads again, each kept whole, with what writes it.
$toolingFolders = [ordered]@{
    tools    = 'Test-DocumentDiagram installs the Mermaid parser in it'
    gate     = 'Invoke-AffectedSet records the checks'' passes in it'
    upgrade  = 'Update-ProductRelease works in it'
    packages = 'Update-ProductRelease restores a candidate''s packages in it, and Install-CandidateTool installs a candidate''s tool'
}

# The folder at the top of a .sandbox a removal moves a thing into before removing it, which is no item.
$removingFolder = '.removing'

# How long a writer tries again where the system refuses a move or a delete, as while a virus scanner holds the file.
$retryWindow = [timespan]::FromSeconds(5)

# What the commands do between their steps: nothing. A test replaces them in the module's scope, to change the item or
# the registry in those moments.
$registrySteps = @{
    # Between a registry file's temporary write and its move to its own name.
    BeforeFileMove = { param([string] $Path) }
    # In New-WorkItem, between finding the path free and making the folder.
    BeforeFolder   = { param([string] $Path) }
    # In New-WorkItem, between making the folder and registering it.
    AfterFolder    = { param([string] $Path) }
    # In Enter-WorkItem, between reading the record and the identity and writing the hold.
    BeforeHold     = { param([string] $Path) }
    # In Enter-WorkItem, between writing the hold and checking the item again.
    AfterHold      = { param([string] $Path) }
    # In Move-FileIntoPlace, after the system refused a move and before it's tried again.
    AfterRefusedMove = { param([string] $Path) }
}

# Reads the place this process runs in: the machine ID every process there reads, and the host name. A test replaces it
# in the module's scope, to give a place with no machine ID.
$readPlace = { Read-SystemPlace }

# The status-change times a test pins, by an item top's full path, since nothing sets one back.
$pinnedStatusChange = [System.Collections.Generic.Dictionary[string, datetime]]::new([System.StringComparer]::Ordinal)

$jsonOptions = @{ Compress = $true; Depth = 5 }

# The type the native calls are defined on, once the first call needs it.
$nativeMethods = $null

# What a .sandbox holds and how the registry and the cleanup read it: the registry's folder, the keep file, the entry
# folders and the tooling's folders.
function Get-SandboxLayout {
    [pscustomobject]@{
        Registry       = $registryFolder
        Keep           = $keepFile
        EntryFolders   = $entryFolders
        ToolingFolders = $toolingFolders
        Removing       = $removingFolder
    }
}

# The native calls the registry reads identities and processes through, defined once in the process through the
# runtime's own emitter, which compiles nothing. A call's failure is named in the expression that reports it, before
# any command runs, since running a command sets the error the system keeps.
function Get-NativeMethod {
    if ($script:nativeMethods) { return $script:nativeMethods }

    $name = [System.Reflection.AssemblyName]::new("DevWorkflowsWorkRegistry$([guid]::NewGuid().ToString('N'))")
    $assembly = [System.Reflection.Emit.AssemblyBuilder]::DefineDynamicAssembly($name, [System.Reflection.Emit.AssemblyBuilderAccess]::Run)
    $type = $assembly.DefineDynamicModule($name.Name).DefineType('DevWorkflows.WorkRegistryNative', [System.Reflection.TypeAttributes]'Public, Class, Sealed, Abstract')
    $import = [System.Runtime.InteropServices.DllImportAttribute]
    $fields = [System.Reflection.FieldInfo[]] @($import.GetField('SetLastError'), $import.GetField('CharSet'), $import.GetField('EntryPoint'))
    $define = {
        param([string] $Library, [string] $Entry, [type] $Return, [type[]] $Parameters, [System.Runtime.InteropServices.CharSet] $CharSet)
        $method = $type.DefineMethod($Entry, [System.Reflection.MethodAttributes]'Public, Static, PinvokeImpl', $Return, $Parameters)
        $method.SetImplementationFlags([System.Reflection.MethodImplAttributes]::PreserveSig)
        $method.SetCustomAttribute([System.Reflection.Emit.CustomAttributeBuilder]::new($import.GetConstructor(@([string])), @($Library), $fields, [object[]] @($true, $CharSet, $Entry)))
    }

    if ($IsWindows) {
        $handle = [Microsoft.Win32.SafeHandles.SafeFileHandle]
        & $define 'kernel32.dll' 'CreateFileW' $handle @([string], [uint32], [uint32], [IntPtr], [uint32], [uint32], [IntPtr]) Unicode
        & $define 'kernel32.dll' 'GetFileInformationByHandleEx' ([bool]) @($handle, [int], [byte[]], [uint32]) Unicode
        & $define 'kernel32.dll' 'GetVolumeInformationByHandleW' ([bool]) @($handle, [IntPtr], [uint32], [IntPtr], [IntPtr], [IntPtr], [uint16[]], [uint32]) Unicode
        & $define 'kernel32.dll' 'OpenProcess' ([IntPtr]) @([uint32], [bool], [uint32]) Unicode
        & $define 'kernel32.dll' 'GetProcessTimes' ([bool]) @([IntPtr], [long[]], [long[]], [long[]], [long[]]) Unicode
        & $define 'kernel32.dll' 'GetExitCodeProcess' ([bool]) @([IntPtr], [int[]]) Unicode
        & $define 'kernel32.dll' 'CloseHandle' ([bool]) @([IntPtr]) Unicode
    }
    elseif ($IsLinux) {
        & $define 'libc.so.6' 'statx' ([int]) @([int], [string], [int], [uint32], [byte[]]) Ansi
        & $define 'libc.so.6' 'statfs' ([int]) @([string], [byte[]]) Ansi
    }

    $script:nativeMethods = $type.CreateType()
    $script:nativeMethods
}

# A path in full, without a trailing separator, each of its components spelled as its folder lists it, so two
# spellings of one item give one path, on a volume of either case rule. A component that doesn't exist as given, as on
# a case-sensitive volume where only another case does, ends the resolution: it and the rest stay as given. With
# -Links, each link and junction along it resolves to what it links to.
function Resolve-PathSpelling {
    param([Parameter(Mandatory)] [string] $Path, [switch] $Links, [int] $Depth = 0)

    if ($Depth -gt 40) {
        throw "Resolving the links along $Path took more than 40 steps, so they loop."
    }

    $full = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Path))
    $root = [System.IO.Path]::GetPathRoot($full)
    # A drive's letter is one volume in either case, and Windows lists it in capitals.
    $resolved = if ($IsWindows -and $root -match '^[a-z]:\\$') { $root.ToUpperInvariant() } else { $root }
    $parts = $full.Substring($root.Length).Split([System.IO.Path]::DirectorySeparatorChar, [System.StringSplitOptions]::RemoveEmptyEntries)
    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]0
    $options.MatchCasing = [System.IO.MatchCasing]::CaseInsensitive
    $options.MatchType = [System.IO.MatchType]::Simple

    for ($index = 0; $index -lt $parts.Count; $index++) {
        $part = $parts[$index]
        $given = [System.IO.Path]::Join($resolved, $part)

        if (-not ([System.IO.Directory]::Exists($given) -or [System.IO.File]::Exists($given) -or $null -ne [System.IO.FileInfo]::new($given).LinkTarget)) {
            foreach ($rest in $parts[$index..($parts.Count - 1)]) { $resolved = [System.IO.Path]::Join($resolved, $rest) }
            break
        }

        # A name with a wildcard in it is found among every entry, since a pattern can't escape it.
        $pattern = if ($part.IndexOfAny([char[]]'*?') -ge 0) { '*' } else { $part }
        $listed = [System.Collections.Generic.List[string]]::new()

        foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($resolved, $pattern, $options)) {
            $entryName = [System.IO.Path]::GetFileName($entry)
            if ([string]::Equals($entryName, $part, [System.StringComparison]::OrdinalIgnoreCase)) { $listed.Add($entryName) }
        }

        $spelled = if ($listed.Contains($part)) { $part } elseif ($listed.Count -eq 1) { $listed[0] } else { $part }
        $resolved = [System.IO.Path]::Join($resolved, $spelled)

        if ($Links) {
            $info = if ([System.IO.Directory]::Exists($resolved)) { [System.IO.DirectoryInfo]::new($resolved) } else { [System.IO.FileInfo]::new($resolved) }

            if ($null -ne $info.LinkTarget) {
                $target = $info.ResolveLinkTarget($true)
                if ($target) { $resolved = Resolve-PathSpelling -Path $target.FullName -Links -Depth ($Depth + 1) }
            }
        }
    }

    [System.IO.Path]::TrimEndingDirectorySeparator($resolved)
}

# A path in full with each link along it resolved to what it links to, each component spelled as its folder lists it, so
# two spellings of one folder compare equal, exactly.
function Resolve-LinkPath {
    param([Parameter(Mandatory)] [string] $Path)

    Resolve-PathSpelling -Path $Path -Links
}

# The kind of system this process runs on, as an identity and a hold name it.
function Get-SystemKind {
    if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'macos' } else { 'linux' }
}

# The names Linux gives the file systems the registry meets, by the magic number statfs gives.
$linuxFileSystems = @{
    0xEF53 = 'ext4'; 0x01021997 = '9p'; 0x58465342 = 'xfs'; 0x9123683E = 'btrfs'; 0x01021994 = 'tmpfs'; 0x794C7630 = 'overlay'
    0x65735546 = 'fuse'; 0x6969 = 'nfs'; 0xFF534D42 = 'cifs'; 0x2FC12FC1 = 'zfs'; 0x4D44 = 'vfat'
}

# The identity of each path's top, read without following a link, as the kind of system this process runs on reads it,
# on the file system it's on: its Kind, its FileSystem, named for the file system's type and ID, its Value, whether
# it's Confirmed, which holds only where a top made again at the path can't repeat it, and its StatusChanged time on
# Linux and macOS. One that can't be read gives a Problem instead.
#
# - On Windows: the volume's serial number and the top's 128-bit file ID, confirmed on NTFS and ReFS, whose file IDs a
#   folder made again never takes.
# - On Linux: the file system's ID, as statfs gives it, and the top's inode and birth time, as statx gives them,
#   confirmed where the file system records a birth time.
# - On macOS: the device, the inode and the birth time, as stat gives them, confirmed where a birth time is recorded.
function Get-ItemIdentity {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Path)

    $kind = Get-SystemKind

    if ($IsMacOS) {
        # One stat reads a batch of the paths, since a command line holds only so many.
        for ($start = 0; $start -lt $Path.Count; $start += $statBatchSize) {
            $batch = @($Path[$start..([Math]::Min($start + $statBatchSize, $Path.Count) - 1)])
            $read = Invoke-NativeCommand -Command 'stat' -Arguments (@('-f', '%d %i %B %c', '--') + $batch)
            $lines = @($read.Text -split "`n")

            for ($index = 0; $index -lt $batch.Count; $index++) {
                $fields = if ($read.Code -eq 0 -and $index -lt $lines.Count) { @($lines[$index].Trim() -split ' ') } else { @() }

                if ($fields.Count -ne 4) {
                    [pscustomobject]@{ Path = $batch[$index]; Kind = $kind; FileSystem = ''; Value = ''; Confirmed = $false; StatusChanged = $null; Problem = "stat couldn't read it: $($read.Text)" }
                    continue
                }

                $birth = [long] $fields[2]
                [pscustomobject]@{
                    Path          = $batch[$index]
                    Kind          = $kind
                    FileSystem    = "dev-$($fields[0])"
                    Value         = "$($fields[1]):$birth"
                    Confirmed     = $birth -gt 0
                    StatusChanged = Get-PinnedStatusChange -Path $batch[$index] -Time ([DateTimeOffset]::FromUnixTimeSeconds([long] $fields[3]).UtcDateTime)
                    Problem       = ''
                }
            }
        }

        return
    }

    $native = Get-NativeMethod
    # The file system of each folder that holds a top, read once, since statfs follows a link at the top.
    $fileSystems = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)

    foreach ($each in $Path) {
        try {
            if ($IsWindows) {
                $extended = if ($each.StartsWith('\\?\')) { $each } elseif ($each.StartsWith('\\')) { '\\?\UNC\' + $each.Substring(2) } else { '\\?\' + $each }
                # FILE_READ_ATTRIBUTES, every share mode, OPEN_EXISTING, and FILE_FLAG_BACKUP_SEMANTICS with
                # FILE_FLAG_OPEN_REPARSE_POINT, so a folder opens and a link opens as the link.
                $handle = $native::CreateFileW($extended, 0x80, 0x7, [IntPtr]::Zero, 3, 0x02000000 -bor 0x00200000, [IntPtr]::Zero)
                if ($handle.IsInvalid) { throw "it can't be opened: $([System.ComponentModel.Win32Exception]::new().Message)" }

                try {
                    # FileIdInfo: the volume's serial number and the 128-bit file ID.
                    $buffer = [byte[]]::new(24)
                    if (-not $native::GetFileInformationByHandleEx($handle, 18, $buffer, 24)) { throw "its file ID can't be read: $([System.ComponentModel.Win32Exception]::new().Message)" }
                    $name = [uint16[]]::new(64)
                    if (-not $native::GetVolumeInformationByHandleW($handle, [IntPtr]::Zero, 0, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero, $name, 64)) { throw "its file system can't be read: $([System.ComponentModel.Win32Exception]::new().Message)" }
                }
                finally {
                    $handle.Dispose()
                }

                $fileSystem = -join @($name | Where-Object { $_ -ne 0 } | ForEach-Object { [char] $_ })
                [pscustomobject]@{
                    Path          = $each
                    Kind          = $kind
                    FileSystem    = "$($fileSystem.ToLowerInvariant())-$([BitConverter]::ToUInt64($buffer, 0).ToString('x16'))"
                    Value         = [Convert]::ToHexString($buffer, 8, 16).ToLowerInvariant()
                    Confirmed     = $fileSystem -in 'NTFS', 'ReFS'
                    StatusChanged = $null
                    Problem       = ''
                }
            }
            else {
                $buffer = [byte[]]::new(256)
                # AT_FDCWD, AT_SYMLINK_NOFOLLOW, and STATX_BASIC_STATS with STATX_BTIME.
                if ($native::statx(-100, $each, 0x100, 0xFFF, $buffer) -ne 0) { throw "statx can't read it: $([System.ComponentModel.Win32Exception]::new().Message)" }
                $parent = [System.IO.Path]::GetDirectoryName($each)

                if (-not $fileSystems.ContainsKey($parent)) {
                    $system = [byte[]]::new(256)
                    if ($native::statfs($parent, $system) -ne 0) { throw "statfs can't read its file system: $([System.ComponentModel.Win32Exception]::new().Message)" }
                    $type = [BitConverter]::ToInt64($system, 0)
                    $typeName = if ($linuxFileSystems.ContainsKey([long] $type)) { $linuxFileSystems[[long] $type] } else { 'type' + $type.ToString('x') }
                    $fileSystems[$parent] = "$typeName-$([Convert]::ToHexString($system, 56, 8).ToLowerInvariant())"
                }

                $mask = [BitConverter]::ToUInt32($buffer, 0)
                $hasBirth = ($mask -band 0x800) -ne 0
                $birth = if ($hasBirth) { "$([BitConverter]::ToInt64($buffer, 80)).$([BitConverter]::ToUInt32($buffer, 88).ToString('D9'))" } else { '' }
                $changed = [DateTimeOffset]::FromUnixTimeSeconds([BitConverter]::ToInt64($buffer, 96)).UtcDateTime.AddTicks([long] ([BitConverter]::ToUInt32($buffer, 104) / 100))
                [pscustomobject]@{
                    Path          = $each
                    Kind          = $kind
                    FileSystem    = $fileSystems[$parent]
                    Value         = "$([BitConverter]::ToUInt64($buffer, 32)):$birth"
                    Confirmed     = $hasBirth
                    StatusChanged = Get-PinnedStatusChange -Path $each -Time $changed
                    Problem       = ''
                }
            }
        }
        catch {
            [pscustomobject]@{ Path = $each; Kind = $kind; FileSystem = ''; Value = ''; Confirmed = $false; StatusChanged = $null; Problem = "$($_.Exception.Message)" }
        }
    }
}

# A status-change time, or the one a test pinned for the path.
function Get-PinnedStatusChange {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [datetime] $Time)

    $pinned = [datetime]::MinValue
    if ($pinnedStatusChange.TryGetValue($Path, [ref] $pinned)) { $pinned } else { $Time }
}

# The name of the file a record's identity for a kind of system and a file system is in, beside the record.
function Get-IdentityFileName {
    param([Parameter(Mandatory)] [string] $Key, [Parameter(Mandatory)] [object] $Identity)

    "$Key.$($Identity.Kind)-$($Identity.FileSystem).json"
}

# The key a record is filed under: derived from the item's path in its .sandbox, as the file system spells it, so two
# items whose names differ in case alone have two keys.
function Get-WorkItemKey {
    param([Parameter(Mandatory)] [string] $Relative)

    [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Relative)), 0, 16).ToLowerInvariant()
}

# Text with the user's part of each URL in it left out, such as the token in https://user:token@host/. git prints some
# URLs without their scheme, so the part is found after the two slashes alone.
function Hide-UrlUserInfo {
    param([AllowEmptyString()] [string] $Text)

    $Text -replace '(?<=//)[^/@\s''"]+@', ''
}

# A time as the registry writes it: UTC, in the round-trip form.
function ConvertTo-RegistryTime {
    param([Parameter(Mandatory)] [datetime] $Time)

    $Time.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
}

# A time the registry wrote, or nothing where the text gives none.
function ConvertFrom-RegistryTime {
    param([AllowNull()] [object] $Text)

    $time = [datetime]::MinValue
    if ($Text -is [string] -and [datetime]::TryParseExact($Text, 'o', [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref] $time)) { $time.ToUniversalTime() }
}

# Runs a step that moves or deletes a registry file, trying again for a few seconds where the system refuses it, as
# while a virus scanner holds the file, then names the file and stops.
function Invoke-RegistryStep {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [scriptblock] $Step, [Parameter(Mandatory)] [string] $What)

    $deadline = [datetime]::UtcNow + $retryWindow

    while ($true) {
        try {
            return & $Step
        }
        catch [System.UnauthorizedAccessException], [System.IO.IOException] {
            $cause = $_.Exception
            if ($cause -is [System.IO.FileNotFoundException] -or $cause -is [System.IO.DirectoryNotFoundException] -or [datetime]::UtcNow -gt $deadline) {
                throw "The registry couldn't $What $Path`: $($cause.Message)"
            }

            Start-Sleep -Milliseconds 100
        }
    }
}

# Creates a registry file whole: writes it under a temporary name, then moves it to its own name without replacing what's
# there. Returns whether it was created, or $false where a file already has that name.
function New-RegistryFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [object] $Content)

    $folder = [System.IO.Path]::GetDirectoryName($Path)
    $null = [System.IO.Directory]::CreateDirectory($folder)
    $temporary = [System.IO.Path]::Join($folder, ".$([guid]::NewGuid().ToString('N')).tmp")
    [System.IO.File]::WriteAllText($temporary, (ConvertTo-Json -InputObject $Content @jsonOptions), [System.Text.UTF8Encoding]::new($false))

    try {
        & $registrySteps.BeforeFileMove $Path
        Invoke-RegistryStep -Path $Path -What 'write' -Step {
            if ([System.IO.File]::Exists($Path)) { return $false }

            try {
                [System.IO.File]::Move($temporary, $Path, $false)
                $true
            }
            catch [System.IO.IOException] {
                # Another writer's move won.
                if ([System.IO.File]::Exists($Path)) { return $false }
                throw
            }
        }
    }
    finally {
        if ([System.IO.File]::Exists($temporary)) { [System.IO.File]::Delete($temporary) }
    }
}

# Moves a file written beside its destination into place, replacing what's there, and removes it where it can't. A move
# the system refuses is tried again for the retry window, since Windows refuses to replace a file while any process
# holds it open, even one that shares it for deletion, as a reader or a virus scanner does. The failure names the
# destination, and the written file too where it can't be removed.
function Move-FileIntoPlace {
    param([Parameter(Mandatory)] [string] $Source, [Parameter(Mandatory)] [string] $Destination)

    $deadline = [datetime]::UtcNow + $retryWindow
    $failure = $null

    try {
        while ($true) {
            try {
                [System.IO.File]::Move($Source, $Destination, $true)
                return
            }
            catch [System.UnauthorizedAccessException], [System.IO.IOException] {
                $cause = $_.Exception
                if ($cause -is [System.IO.FileNotFoundException] -or $cause -is [System.IO.DirectoryNotFoundException] -or [datetime]::UtcNow -gt $deadline) {
                    $failure = "$Destination couldn't be replaced: $($cause.Message)"
                    break
                }

                & $registrySteps.AfterRefusedMove $Destination
                Start-Sleep -Milliseconds 100
            }
            catch {
                $failure = "$Destination couldn't be replaced: $($_.Exception.Message)"
                break
            }
        }
    }
    finally {
        if ([System.IO.File]::Exists($Source)) {
            try { [System.IO.File]::Delete($Source) }
            catch { $failure = "$failure $Source, written to replace it, stays: $(if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message })" }
        }
    }

    throw $failure
}

# Deletes a registry file or folder, trying again where the system refuses, and passing over one already gone.
function Remove-RegistryEntry {
    param([Parameter(Mandatory)] [string] $Path)

    Invoke-RegistryStep -Path $Path -What 'delete' -Step {
        if ([System.IO.Directory]::Exists($Path)) { [System.IO.Directory]::Delete($Path, $true) }
        elseif ([System.IO.File]::Exists($Path)) { [System.IO.File]::Delete($Path) }
    }
}

# A registry file's text, read letting others delete or rename it, so a reader never holds up a writer. Nothing where
# it's gone.
function Read-RegistryText {
    param([Parameter(Mandatory)] [string] $Path)

    try {
        $stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
    }
    catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        return
    }

    try {
        [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false)).ReadToEnd()
    }
    finally {
        $stream.Dispose()
    }
}

# The registry files given, parsed: each one's File, its Data as a hashtable, or its Problem where it can't be parsed.
# Their texts are parsed together, and one at a time only where that fails, as where one is damaged.
function Read-RegistryFile {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Path)

    $read = @(foreach ($each in $Path) {
            $text = Read-RegistryText -Path $each
            if ($null -ne $text) { [pscustomobject]@{ File = $each; Text = $text.Trim() } }
        })

    if ($read.Count -eq 0) { return }
    $parsed = $null

    if (@($read | Where-Object { -not $_.Text.StartsWith('{') -or -not $_.Text.EndsWith('}') }).Count -eq 0) {
        try {
            $parsed = @(ConvertFrom-Json -InputObject "[$(($read | ForEach-Object { $_.Text }) -join ',')]" -AsHashtable -DateKind String -NoEnumerate)[0]
            if (@($parsed).Count -ne $read.Count -or @($parsed | Where-Object { $_ -isnot [hashtable] }).Count) { $parsed = $null }
        }
        catch {
            $parsed = $null
        }
    }

    for ($index = 0; $index -lt $read.Count; $index++) {
        if ($parsed) {
            [pscustomobject]@{ File = $read[$index].File; Data = $parsed[$index]; Problem = '' }
            continue
        }

        try {
            $data = ConvertFrom-Json -InputObject $read[$index].Text -AsHashtable -DateKind String
            if ($data -isnot [hashtable]) { throw 'it holds no object' }
            [pscustomobject]@{ File = $read[$index].File; Data = $data; Problem = '' }
        }
        catch {
            [pscustomobject]@{ File = $read[$index].File; Data = $null; Problem = "it can't be parsed: $($_.Exception.Message)" }
        }
    }
}

# A value of a parsed registry file, or nothing where it lacks it.
function Get-RegistryValue {
    param([AllowNull()] [object] $Data, [Parameter(Mandatory)] [string] $Name)

    if ($Data -is [System.Collections.IDictionary] -and $Data.Contains($Name)) { $Data[$Name] }
}

# An empty entry of the registry, for one key.
function New-RegistryEntry {
    param([Parameter(Mandatory)] [string] $Key)

    [pscustomobject]@{
        Key         = $Key
        Record      = $null
        RecordFile  = ''
        Identities  = [System.Collections.Generic.List[object]]::new()
        Holds       = [System.Collections.Generic.List[object]]::new()
        Ends        = [System.Collections.Generic.List[object]]::new()
        Completions = [System.Collections.Generic.List[object]]::new()
    }
}

# Files a parsed registry file under its entry: a record, an identity beside it, a hold, an end or a completion. A
# record that can't be parsed, or lacks its path, its GUID or its time, goes to the damaged list and gives its key no
# record.
function Add-RegistryFile {
    param([Parameter(Mandatory)] [object] $Registry, [Parameter(Mandatory)] [object] $Parsed)

    $relative = [System.IO.Path]::GetRelativePath($Registry.Root, $Parsed.File).Replace('\', '/')
    $parts = $relative.Split('/')
    $entryOf = {
        param([string] $Key)
        if (-not $Registry.Entries.ContainsKey($Key)) { $Registry.Entries[$Key] = New-RegistryEntry -Key $Key }
        $Registry.Entries[$Key]
    }

    if ($parts[0] -ceq $recordFolder -and $parts.Count -eq 2) {
        $name = $parts[1].Substring(0, $parts[1].Length - '.json'.Length)
        $dot = $name.IndexOf('.')

        if ($dot -lt 0) {
            $entry = & $entryOf $name
            if ($Parsed.Problem -or -not (Get-RegistryValue $Parsed.Data 'guid') -or -not (Get-RegistryValue $Parsed.Data 'path') -or -not (ConvertFrom-RegistryTime (Get-RegistryValue $Parsed.Data 'registered'))) {
                $Registry.Damaged.Add([pscustomobject]@{ Key = $name; File = $Parsed.File; Problem = $(if ($Parsed.Problem) { $Parsed.Problem } else { 'it lacks its path, its GUID or its time' }) })
                return
            }
            $entry.Record = $Parsed.Data
            $entry.RecordFile = $Parsed.File
        }
        else {
            (& $entryOf $name.Substring(0, $dot)).Identities.Add([pscustomobject]@{ File = $Parsed.File; Name = $name.Substring($dot + 1); Data = $Parsed.Data; Problem = $Parsed.Problem })
        }
    }
    elseif ($parts.Count -eq 3 -and $parts[0] -cin $holdFolder, $endFolder, $completionFolder) {
        $entry = & $entryOf $parts[1]
        $listed = [pscustomobject]@{ File = $Parsed.File; Id = $parts[2].Substring(0, $parts[2].Length - '.json'.Length); Data = $Parsed.Data; Problem = $Parsed.Problem }
        switch -CaseSensitive ($parts[0]) {
            $holdFolder { $entry.Holds.Add($listed) }
            $endFolder { $entry.Ends.Add($listed) }
            $completionFolder { $entry.Completions.Add($listed) }
        }
    }
}

# What a .sandbox's registry holds, read once, or for one key alone: each item's Record by its key, with its
# Identities, Holds, Ends and Completions, each parsed, the records that can't be, and the temporary files an
# interrupted write left.
function Read-WorkRegistry {
    param([Parameter(Mandatory)] [string] $Sandbox, [string] $Key = '')

    $registry = [pscustomobject]@{
        Sandbox   = $Sandbox
        Root      = [System.IO.Path]::Join($Sandbox, $registryFolder)
        Entries   = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
        Damaged   = [System.Collections.Generic.List[object]]::new()
        Temporary = [System.Collections.Generic.List[string]]::new()
    }

    if (-not [System.IO.Directory]::Exists($registry.Root)) { return $registry }
    $files = [System.Collections.Generic.List[string]]::new()

    if ($Key) {
        $registry.Entries[$Key] = New-RegistryEntry -Key $Key
        $items = [System.IO.Path]::Join($registry.Root, $recordFolder)
        if ([System.IO.Directory]::Exists($items)) { foreach ($file in [System.IO.Directory]::GetFiles($items, "$Key*.json")) { $files.Add($file) } }

        foreach ($folder in $holdFolder, $endFolder, $completionFolder) {
            $inner = [System.IO.Path]::Join($registry.Root, $folder, $Key)
            if ([System.IO.Directory]::Exists($inner)) { foreach ($file in [System.IO.Directory]::GetFiles($inner, '*.json')) { $files.Add($file) } }
        }
    }
    else {
        $options = [System.IO.EnumerationOptions]::new()
        $options.RecurseSubdirectories = $true
        $options.AttributesToSkip = [System.IO.FileAttributes]0

        foreach ($file in [System.IO.Directory]::EnumerateFiles($registry.Root, '*', $options)) {
            if ($file.EndsWith('.json', [System.StringComparison]::Ordinal)) { $files.Add($file) }
            elseif ($file.EndsWith('.tmp', [System.StringComparison]::Ordinal)) { $registry.Temporary.Add($file) }
        }
    }

    foreach ($parsed in @(Read-RegistryFile -Path $files)) { Add-RegistryFile -Registry $registry -Parsed $parsed }
    $registry
}

# What the registry's identity for an item says against the identity this run reads: Matched, with the time this kind of
# system first read it; FirstRead, where none is recorded for this kind and file system; Replaced, where the one recorded
# on the same file system differs, so the item was made again; or Unconfirmed, where this kind of system can't confirm
# an identity there. An identity file that names another record's GUID is passed over.
function Compare-WorkItemIdentity {
    param([Parameter(Mandatory)] [object] $Entry, [Parameter(Mandatory)] [object] $Identity)

    $guid = Get-RegistryValue $Entry.Record 'guid'
    $name = "$($Identity.Kind)-$($Identity.FileSystem)"

    if (-not $Identity.Confirmed) {
        return [pscustomobject]@{ State = 'Unconfirmed'; Read = $null; Name = $name }
    }

    $recorded = @($Entry.Identities | Where-Object { $_.Name -ceq $name -and -not $_.Problem -and (Get-RegistryValue $_.Data 'guid') -ceq $guid } | Select-Object -First 1)

    if (-not $recorded) {
        return [pscustomobject]@{ State = 'FirstRead'; Read = $null; Name = $name }
    }

    $read = ConvertFrom-RegistryTime (Get-RegistryValue $recorded[0].Data 'read')
    $state = if ((Get-RegistryValue $recorded[0].Data 'identity') -ceq $Identity.Value -and $read) { 'Matched' } else { 'Replaced' }
    [pscustomobject]@{ State = $state; Read = $read; Name = $name }
}

# Registers an item: writes its record, unless another writer's is there already, and the identity this kind of system
# reads, where it can confirm one. The record takes the GUID given, as one its holds carry, or a new one. Returns the
# record that holds, the one written or the one found, and whether this call wrote it. Each file it writes is added to
# the list given.
function Add-WorkItemRecord {
    param(
        [Parameter(Mandatory)] [string] $Sandbox,
        [Parameter(Mandatory)] [string] $Relative,
        [Parameter(Mandatory)] [object] $Identity,
        [Parameter(Mandatory)] [ValidateSet('found', 'made')] [string] $Origin,
        [string] $Purpose = '',
        [string] $Session = '',
        [object] $Reference = $null,
        [string] $Guid = '',
        [datetime] $Time = [datetime]::UtcNow,
        [System.Collections.Generic.List[string]] $Written
    )

    $key = Get-WorkItemKey -Relative $Relative
    $file = [System.IO.Path]::Join($Sandbox, $registryFolder, $recordFolder, "$key.json")
    $record = [ordered]@{
        path       = $Relative
        guid       = if ($Guid) { $Guid } else { [guid]::NewGuid().ToString() }
        registered = ConvertTo-RegistryTime $Time
        origin     = $Origin
        purpose    = $Purpose
        session    = $Session
        reference  = $Reference
    }
    $created = New-RegistryFile -Path $file -Content $record

    if ($created) {
        if ($null -ne $Written) { $Written.Add($file) }
        $held = $record
    }
    else {
        # Another writer registered the path first, and its record holds.
        $found = @(Read-RegistryFile -Path $file)
        if (-not $found -or $found[0].Problem) { throw "The registry's record $file can't be read as its item is registered: $(if ($found) { $found[0].Problem } else { 'it went as it was read' })" }
        $held = $found[0].Data
    }

    if ($Identity.Confirmed -and $created) {
        $null = Add-WorkItemIdentity -Sandbox $Sandbox -Key $key -Guid $record.guid -Identity $Identity -Time $Time -Written $Written
    }

    [pscustomobject]@{ Key = $key; Record = $held; File = $file; Created = $created }
}

# Records the identity this kind of system reads for an item on its file system, once, naming the record's GUID. Returns
# whether it wrote it.
function Add-WorkItemIdentity {
    param(
        [Parameter(Mandatory)] [string] $Sandbox,
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [string] $Guid,
        [Parameter(Mandatory)] [object] $Identity,
        [datetime] $Time = [datetime]::UtcNow,
        [System.Collections.Generic.List[string]] $Written
    )

    $file = [System.IO.Path]::Join($Sandbox, $registryFolder, $recordFolder, (Get-IdentityFileName -Key $Key -Identity $Identity))
    $created = New-RegistryFile -Path $file -Content ([ordered]@{ guid = $Guid; kind = $Identity.Kind; fileSystem = $Identity.FileSystem; identity = $Identity.Value; read = ConvertTo-RegistryTime $Time })
    if ($created -and $null -ne $Written) { $Written.Add($file) }
    $created
}

# Deletes an item's record with everything filed under its key: its identities, its holds, its ends and its
# completions, the record first, so a reader that finds none takes the item for new. It deletes only a file last
# written before the time given, the run's start, so a hold another writer made as the item was removed stays for the
# next run, and a folder only once it's empty. The cleanup alone calls it, under its one-run lock, as it removes the
# item.
function Remove-WorkItemRecord {
    param([Parameter(Mandatory)] [string] $Sandbox, [Parameter(Mandatory)] [string] $Key, [Parameter(Mandatory)] [datetime] $Before)

    $root = [System.IO.Path]::Join($Sandbox, $registryFolder)
    $items = [System.IO.Path]::Join($root, $recordFolder)
    $remove = {
        param([string] $File)
        if ([System.IO.File]::GetLastWriteTimeUtc($File) -lt $Before) { Remove-RegistryEntry -Path $File }
    }

    $record = [System.IO.Path]::Join($items, "$Key.json")
    if ([System.IO.File]::Exists($record)) { & $remove $record }
    if ([System.IO.Directory]::Exists($items)) { foreach ($identity in [System.IO.Directory]::GetFiles($items, "$Key.*.json")) { & $remove $identity } }

    foreach ($folder in $holdFolder, $endFolder, $completionFolder) {
        $inner = [System.IO.Path]::Join($root, $folder, $Key)
        if (-not [System.IO.Directory]::Exists($inner)) { continue }
        foreach ($file in [System.IO.Directory]::GetFiles($inner)) { & $remove $file }
        if ([System.IO.Directory]::GetFileSystemEntries($inner).Count -eq 0) { Remove-RegistryEntry -Path $inner }
    }
}

# The GUID a record registered afresh takes where its key has none that can be read, as where it was lost or damaged:
# the one the newest hold that can be parsed names, so that hold, and every other of the record it replaces, stays in
# force. Nothing where no hold names one.
function Get-CarriedGuid {
    param([AllowNull()] [object] $Entry)

    if (-not $Entry -or $Entry.Record) { return '' }
    $newest = $null
    $carried = ''

    foreach ($hold in $Entry.Holds) {
        $guid = Get-RegistryValue $hold.Data 'guid'
        if ($hold.Problem -or -not $guid) { continue }
        $taken = ConvertFrom-RegistryTime (Get-RegistryValue $hold.Data 'taken')
        if (-not $carried -or ($taken -and (-not $newest -or $taken -gt $newest))) { $carried = "$guid"; $newest = $taken }
    }

    $carried
}

# Deletes the record an item is registered afresh in place of, as it's found damaged, lost or an earlier item's, and the
# identities beside it that name no GUID the item keeps. The record goes only where it's still the one judged: one that
# can't be read where the GUID given is empty, or one that names the GUID given, so a record another writer made since
# stays. An identity stays where it names the GUID carried, or that of a record another writer made since. What the
# replaced record's holds, ends and completions name is passed over by its GUID, and the cleanup removes them later.
function Remove-StaleWorkItemRecord {
    param([Parameter(Mandatory)] [string] $Sandbox, [Parameter(Mandatory)] [string] $Key, [string] $Guid = '', [string] $Carried = '')

    $items = [System.IO.Path]::Join($Sandbox, $registryFolder, $recordFolder)
    if (-not [System.IO.Directory]::Exists($items)) { return }
    $kept = [System.Collections.Generic.List[string]]::new()
    if ($Carried) { $kept.Add($Carried) }
    $record = @(Read-RegistryFile -Path ([System.IO.Path]::Join($items, "$Key.json")))

    if ($record) {
        $recordGuid = "$(Get-RegistryValue $record[0].Data 'guid')"
        $isRecord = -not $record[0].Problem -and $recordGuid -and (Get-RegistryValue $record[0].Data 'path') -and (ConvertFrom-RegistryTime (Get-RegistryValue $record[0].Data 'registered'))

        if (($isRecord -and $Guid -and $recordGuid -ceq $Guid) -or (-not $isRecord -and -not $Guid)) { Remove-RegistryEntry -Path $record[0].File }
        elseif ($isRecord) { $kept.Add($recordGuid) }
    }

    foreach ($identity in @(Read-RegistryFile -Path @([System.IO.Directory]::GetFiles($items, "$Key.*.json")))) {
        if ($identity.Problem -or $kept -cnotcontains "$(Get-RegistryValue $identity.Data 'guid')") { Remove-RegistryEntry -Path $identity.File }
    }
}

# Removes what a .sandbox's registry holds that no item needs, as the cleanup reads it once its items are judged and
# removed, under its one-run lock: everything filed under the key of an item that's gone, a damaged record whose item is
# gone, an identity, a hold, an end or a completion that names an earlier item's GUID, every end and completion older
# than its item's newest, and each temporary file an interrupted write left. It deletes only a file last written before
# the time given, the run's start, so a file another writer made as the run read stays for the next run.
function Clear-WorkRegistry {
    param(
        [Parameter(Mandatory)] [object] $Registry,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [System.Collections.Generic.HashSet[string]] $Relatives,
        [Parameter(Mandatory)] [datetime] $Before
    )

    $remove = {
        param([string] $File)
        if ([System.IO.File]::Exists($File) -and [System.IO.File]::GetLastWriteTimeUtc($File) -lt $Before) { Remove-RegistryEntry -Path $File }
    }
    $keys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($relative in $Relatives) { $null = $keys.Add((Get-WorkItemKey -Relative $relative)) }

    foreach ($file in $Registry.Temporary) { & $remove $file }
    foreach ($damaged in $Registry.Damaged) { if (-not $keys.Contains($damaged.Key)) { & $remove $damaged.File } }

    foreach ($entry in $Registry.Entries.Values) {
        $files = @($entry.Identities) + @($entry.Holds) + @($entry.Ends) + @($entry.Completions)

        if (-not $keys.Contains($entry.Key) -or ($entry.Record -and -not $Relatives.Contains("$(Get-RegistryValue $entry.Record 'path')"))) {
            if ($entry.RecordFile) { & $remove $entry.RecordFile }
            foreach ($each in $files) { & $remove $each.File }

            foreach ($folder in $holdFolder, $endFolder, $completionFolder) {
                $inner = [System.IO.Path]::Join($Registry.Root, $folder, $entry.Key)
                if ([System.IO.Directory]::Exists($inner) -and [System.IO.Directory]::GetFileSystemEntries($inner).Count -eq 0 -and [System.IO.Directory]::GetLastWriteTimeUtc($inner) -lt $Before) { Remove-RegistryEntry -Path $inner }
            }

            continue
        }

        if (-not $entry.Record) { continue }
        $guid = Get-RegistryValue $entry.Record 'guid'

        foreach ($each in $files) {
            if (-not $each.Problem -and (Get-RegistryValue $each.Data 'guid') -cne $guid) { & $remove $each.File }
        }

        foreach ($kind in @(@{ Listed = $entry.Ends; Field = 'ended' }, @{ Listed = $entry.Completions; Field = 'completed' })) {
            $newest = Get-NewestRegistryTime -Listed $kind.Listed -Guid $guid -Field $kind.Field
            $kept = $false

            foreach ($each in $kind.Listed) {
                if ($each.Problem -or (Get-RegistryValue $each.Data 'guid') -cne $guid) { continue }
                $time = ConvertFrom-RegistryTime (Get-RegistryValue $each.Data $kind.Field)
                if ($time -eq $newest -and -not $kept) { $kept = $true; continue }
                & $remove $each.File
            }
        }
    }
}

# Reads the place this process runs in from the system: the machine ID every process there reads, and the host name. The
# machine ID is Windows' MachineGuid, read from the registry's 64-bit view, Linux's /etc/machine-id, and macOS's
# platform UUID. An empty one, or one that reads uninitialized, is none.
function Read-SystemPlace {
    $machine = ''

    if ($IsWindows) {
        $view = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        try {
            $key = $view.OpenSubKey('SOFTWARE\Microsoft\Cryptography')
            if ($key) { $machine = "$($key.GetValue('MachineGuid'))"; $key.Dispose() }
        }
        finally {
            $view.Dispose()
        }
    }
    elseif ($IsLinux) {
        if ([System.IO.File]::Exists('/etc/machine-id')) { $machine = [System.IO.File]::ReadAllText('/etc/machine-id').Trim() }
    }
    else {
        $read = Invoke-NativeCommand -Command 'ioreg' -Arguments '-rd1', '-c', 'IOPlatformExpertDevice'
        if ($read.Code -eq 0 -and $read.Text -match '"IOPlatformUUID" = "(?<uuid>[^"]+)"') { $machine = $Matches['uuid'] }
    }

    if ($machine -ceq 'uninitialized') { $machine = '' }
    [pscustomobject]@{ Machine = $machine.ToLowerInvariant(); Host = [System.Net.Dns]::GetHostName() }
}

# A process's stamp, read so that setting the clock can't move it: its ID and start, and on Linux the kernel's boot ID
# and the process's PID namespace. Nothing where no process has the ID. Throws where the process can't be read.
#
# - On Windows the start is the process's creation time, as the system recorded it.
# - On Linux it's the start in clock ticks since boot, from /proc/<pid>/stat, with the boot ID and /proc/<pid>/ns/pid.
# - On macOS it's the start time ps gives, read in the C locale and UTC.
function Get-ProcessStamp {
    param([Parameter(Mandatory)] [int] $Id)

    if ($IsWindows) {
        $native = Get-NativeMethod
        # PROCESS_QUERY_LIMITED_INFORMATION.
        $handle = $native::OpenProcess(0x1000, $false, [uint32] $Id)

        if ($handle -eq [IntPtr]::Zero) {
            $code = [System.Runtime.InteropServices.Marshal]::GetLastPInvokeError()
            # ERROR_INVALID_PARAMETER: no process has the ID.
            if ($code -eq 87) { return }
            throw "process $Id can't be read: $([System.ComponentModel.Win32Exception]::new($code).Message)"
        }

        try {
            $created = [long[]]::new(1)
            $exitCode = [int[]]::new(1)
            if (-not $native::GetProcessTimes($handle, $created, [long[]]::new(1), [long[]]::new(1), [long[]]::new(1))) { throw "process $Id's start can't be read: $([System.ComponentModel.Win32Exception]::new().Message)" }
            if (-not $native::GetExitCodeProcess($handle, $exitCode)) { throw "process $Id's state can't be read: $([System.ComponentModel.Win32Exception]::new().Message)" }
        }
        finally {
            $null = $native::CloseHandle($handle)
        }

        # STILL_ACTIVE: a process whose handle another process still holds has ended once it has an exit code.
        if ($exitCode[0] -ne 259) { return }
        return [pscustomobject]@{ Id = $Id; Start = "$($created[0])"; Boot = ''; Namespace = '' }
    }

    if ($IsLinux) {
        $stat = "/proc/$Id/stat"
        $text = try { [System.IO.File]::ReadAllText($stat) } catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] { return }
        # The fields after the command's name, whose parentheses can hold any text; the start is the 22nd field.
        $fields = $text.Substring($text.LastIndexOf(')') + 2).Split(' ')
        if ($fields.Count -lt 20) { throw "process $Id's $stat gives no start: $text" }
        $namespace = [System.IO.FileInfo]::new("/proc/$Id/ns/pid").LinkTarget
        if (-not $namespace) { throw "process $Id's PID namespace can't be read from /proc/$Id/ns/pid" }
        return [pscustomobject]@{ Id = $Id; Start = $fields[19]; Boot = [System.IO.File]::ReadAllText('/proc/sys/kernel/random/boot_id').Trim(); Namespace = $namespace }
    }

    $call = Get-ProcessStartCall -Id $Id
    $read = Invoke-NativeCommand @call
    if ($read.Code -ne 0 -or -not $read.Text.Trim()) { return }
    [pscustomobject]@{ Id = $Id; Start = $read.Text.Trim(); Boot = ''; Namespace = '' }
}

# The call that reads a process's start time through ps, as macOS reads it: ps formats it through the locale and the
# time zone, so the call fixes both, the C locale and UTC, and every reader gives one start the same text.
function Get-ProcessStartCall {
    param([Parameter(Mandatory)] [int] $Id)

    @{ Command = 'env'; Arguments = @('LC_ALL=C', 'TZ=UTC0', 'ps', '-o', 'lstart=', '-p', "$Id") }
}

# The session a command runs for, and the process a hold it takes binds to: in Claude Code, the conversation's ID and
# the Claude Code host process; elsewhere, the calling PowerShell process, which is both.
function Get-WorkSession {
    $claudeProcess = 0

    if ($env:CLAUDE_CODE_SESSION_ID -and [int]::TryParse("$env:CLAUDE_PID", [ref] $claudeProcess)) {
        return [pscustomobject]@{ Id = $env:CLAUDE_CODE_SESSION_ID; ProcessId = $claudeProcess }
    }

    [pscustomobject]@{ Id = "process $PID on $([System.Net.Dns]::GetHostName())"; ProcessId = $PID }
}

# What binds a hold the calling session takes: its process and its place, or the end time given. Throws, naming why,
# where the place has no machine ID or the process can't be read and no end time is given.
function Get-HoldBinding {
    param([Nullable[datetime]] $Until)

    $session = Get-WorkSession

    if ($null -ne $Until) {
        $end = [datetime] $Until
        if ($end.ToUniversalTime() -le [datetime]::UtcNow) { throw "The hold's end time, $(ConvertTo-RegistryTime $end), has passed." }
        return [pscustomobject]@{ Session = $session.Id; Until = ConvertTo-RegistryTime $end; Process = $null; Place = $null }
    }

    $place = & $readPlace

    if (-not $place.Machine) {
        throw "This place has no machine ID, as most containers have none, so a hold here can't bind to a process; give -Until, the time the hold ends."
    }

    $stamp = try { Get-ProcessStamp -Id $session.ProcessId } catch { throw "The hold can't bind to its process, $($session.ProcessId), since $($_.Exception.Message); give -Until, the time the hold ends." }
    if (-not $stamp) { throw "The hold can't bind to its process, $($session.ProcessId), since no process here has that ID; give -Until, the time the hold ends." }
    [pscustomobject]@{ Session = $session.Id; Until = $null; Process = [ordered]@{ id = $stamp.Id; start = $stamp.Start; boot = $stamp.Boot; namespace = $stamp.Namespace }; Place = [ordered]@{ machine = $place.Machine; host = $place.Host } }
}

# What this run can observe of the holds bound to a process: its place, its own session's process's stamp, and why it
# can end none of them, where it can't read the process its own session's hold would bind to.
function Get-HoldObserver {
    $place = & $readPlace
    $session = Get-WorkSession
    $problem = ''
    $stamp = $null

    try {
        $stamp = Get-ProcessStamp -Id $session.ProcessId
        if (-not $stamp) { $problem = "this run can't find the process its session's hold would bind to, $($session.ProcessId)" }
    }
    catch {
        $problem = "this run can't read the process its session's hold would bind to: $($_.Exception.Message)"
    }

    [pscustomobject]@{ Place = $place; Stamp = $stamp; Problem = $problem }
}

# What a hold says now, as this run observes it: Held, where its process runs or its end is ahead; Ended, with the time
# it ended, where its end has passed or its process has ended in a process table this run observes; or Uncertain, with
# why, where it can't be read or judged.
function Test-WorkItemHold {
    param([Parameter(Mandatory)] [object] $Hold, [Parameter(Mandatory)] [object] $Observer, [datetime] $Now = [datetime]::UtcNow)

    $uncertain = { param([string] $Why) [pscustomobject]@{ State = 'Uncertain'; Ended = $null; Reason = "the hold $($Hold.Id) $Why" } }

    if ($Hold.Problem) { return & $uncertain $Hold.Problem }

    $session = Get-RegistryValue $Hold.Data 'session'
    $until = ConvertFrom-RegistryTime (Get-RegistryValue $Hold.Data 'until')

    if ($until) {
        if ($until -gt $Now) { return [pscustomobject]@{ State = 'Held'; Ended = $null; Reason = "$session holds it until $(ConvertTo-RegistryTime $until)" } }
        return [pscustomobject]@{ State = 'Ended'; Ended = $until; Reason = '' }
    }

    $process = Get-RegistryValue $Hold.Data 'process'
    $place = Get-RegistryValue $Hold.Data 'place'

    if (-not (Get-RegistryValue $process 'id') -or -not (Get-RegistryValue $process 'start') -or -not (Get-RegistryValue $place 'machine')) {
        return & $uncertain 'names neither an end time nor the process it binds to'
    }

    $id = [int] (Get-RegistryValue $process 'id')
    $shown = "process $id on $(Get-RegistryValue $place 'host')"

    if ((Get-RegistryValue $place 'machine') -cne $Observer.Place.Machine -or (Get-RegistryValue $place 'host') -cne $Observer.Place.Host) {
        return & $uncertain "binds to $shown, in another place, machine $(Get-RegistryValue $place 'machine'), whose processes this run can't read"
    }

    if ($Observer.Problem) { return & $uncertain "binds to $shown, and $($Observer.Problem)" }

    if ($IsLinux) {
        # No process outlives its kernel's boot.
        if ((Get-RegistryValue $process 'boot') -cne $Observer.Stamp.Boot) { return [pscustomobject]@{ State = 'Ended'; Ended = $Now; Reason = '' } }

        if ((Get-RegistryValue $process 'namespace') -cne $Observer.Stamp.Namespace) {
            return & $uncertain "binds to $shown in the PID namespace $(Get-RegistryValue $process 'namespace'), which this run, in $($Observer.Stamp.Namespace), can't observe"
        }
    }

    try {
        $stamp = Get-ProcessStamp -Id $id
    }
    catch {
        return & $uncertain "binds to $shown, which can't be read: $($_.Exception.Message)"
    }

    if ($stamp -and $stamp.Start -ceq "$(Get-RegistryValue $process 'start')") {
        return [pscustomobject]@{ State = 'Held'; Ended = $null; Reason = "$session holds it while $shown runs" }
    }

    [pscustomobject]@{ State = 'Ended'; Ended = $Now; Reason = '' }
}

# Ends a hold: writes its end, then deletes its file. Each file it writes is added to the list given.
function Stop-WorkItemHold {
    param(
        [Parameter(Mandatory)] [string] $Sandbox,
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [object] $Hold,
        [Parameter(Mandatory)] [datetime] $Ended,
        [Parameter(Mandatory)] [ValidateSet('holder', 'cleanup', 'maintainer')] [string] $By,
        [System.Collections.Generic.List[string]] $Written
    )

    $file = [System.IO.Path]::Join($Sandbox, $registryFolder, $endFolder, $Key, "$($Hold.Id).json")
    $content = [ordered]@{ guid = Get-RegistryValue $Hold.Data 'guid'; hold = $Hold.Id; session = Get-RegistryValue $Hold.Data 'session'; taken = Get-RegistryValue $Hold.Data 'taken'; ended = ConvertTo-RegistryTime $Ended; by = $By }
    if ((New-RegistryFile -Path $file -Content $content) -and $null -ne $Written) { $Written.Add($file) }
    Remove-RegistryEntry -Path $Hold.File
}

# The newest time among a key's ends or completions that name the record's GUID, read from the field given, or nothing.
function Get-NewestRegistryTime {
    param([AllowEmptyCollection()] [object[]] $Listed = @(), [Parameter(Mandatory)] [string] $Guid, [Parameter(Mandatory)] [string] $Field)

    $newest = $null

    foreach ($each in $Listed) {
        if ($each.Problem -or (Get-RegistryValue $each.Data 'guid') -cne $Guid) { continue }
        $time = ConvertFrom-RegistryTime (Get-RegistryValue $each.Data $Field)
        if ($time -and (-not $newest -or $time -gt $newest)) { $newest = $time }
    }

    $newest
}

# The .sandbox a path is in: the nearest folder named .sandbox along it, as the file system spells it, and the parts of
# the path inside it.
function Find-Sandbox {
    param([Parameter(Mandatory)] [string] $Path)

    $full = Resolve-PathSpelling -Path $Path
    $parts = $full.Split([System.IO.Path]::DirectorySeparatorChar)
    $at = [array]::LastIndexOf($parts, '.sandbox')
    if ($at -lt 0) { throw "$full is in no .sandbox, so it's no work item." }
    # A path's root keeps its separator, as C:\ does.
    $sandbox = [System.IO.Path]::GetFullPath([string]::Join([System.IO.Path]::DirectorySeparatorChar, $parts[0..$at]) + [System.IO.Path]::DirectorySeparatorChar)
    [pscustomobject]@{ Path = $full; Sandbox = [System.IO.Path]::TrimEndingDirectorySeparator($sandbox); Inner = @(if ($at + 1 -lt $parts.Count) { $parts[($at + 1)..($parts.Count - 1)] }) }
}

# Whether each entry of a folder at a .sandbox's top is an item of its own: it's one of the entry folders, and no keep
# file at its top keeps it whole. A keep file at the top of worktrees keeps the folder's other entries instead, so each
# of its entries stays an item of its own. The registry and the cleanup name an item by this one rule.
function Test-EntryFolder {
    param([Parameter(Mandatory)] [string] $Sandbox, [Parameter(Mandatory)] [string] $Name)

    $entryFolders -ccontains $Name -and ($Name -ceq 'worktrees' -or -not [System.IO.File]::Exists([System.IO.Path]::Join($Sandbox, $Name, $keepFile)))
}

# The .sandbox a path is in, and the item it names there: the entry at the .sandbox's top, or in one of its entry folders
# whose entries are items of their own, as Test-EntryFolder decides, as the file system spells it. Throws where the
# path is in no .sandbox, or names the .sandbox, an entry folder, a tooling folder or the registry.
function Find-SandboxItem {
    param([Parameter(Mandatory)] [string] $Path)

    $found = Find-Sandbox -Path $Path
    $inner = $found.Inner
    $sandbox = $found.Sandbox

    if ($inner.Count -eq 0) { throw "$($found.Path) is a .sandbox, which holds work items rather than being one." }
    if ($inner[0] -ceq $registryFolder -or $inner[0] -ceq $removingFolder) { throw "$($found.Path) is in the .sandbox's $($inner[0]) folder, which holds no work item." }
    if ($toolingFolders.Contains($inner[0])) { throw "$($found.Path) is in the tooling's $($inner[0]) folder, which the module keeps whole, so it holds no work item." }

    $depth = if (Test-EntryFolder -Sandbox $sandbox -Name $inner[0]) { 2 } else { 1 }

    if ($inner.Count -lt $depth) {
        throw "$($found.Path) is the .sandbox's entry folder $($inner[0]), each of whose entries is a work item of its own."
    }

    $relative = [string]::Join('/', $inner[0..($depth - 1)])
    $itemPath = $sandbox
    foreach ($part in $inner[0..($depth - 1)]) { $itemPath = [System.IO.Path]::Join($itemPath, $part) }
    [pscustomobject]@{ Sandbox = $sandbox; Relative = $relative; Path = $itemPath; Key = Get-WorkItemKey -Relative $relative }
}

# The registry's entry for an item and the identity this kind of system reads for it, with the record checked against
# it: Stale where the record is an earlier item's at the same path, and Problem saying why the record can't be used,
# where it's damaged or stale.
function Read-WorkItemRecord {
    param([Parameter(Mandatory)] [object] $Item)

    $identity = @(Get-ItemIdentity -Path $Item.Path)[0]
    if ($identity.Problem) { throw "The identity of $($Item.Path) can't be read: $($identity.Problem)" }
    $registry = Read-WorkRegistry -Sandbox $Item.Sandbox -Key $Item.Key
    $entry = if ($registry.Entries.ContainsKey($Item.Key)) { $registry.Entries[$Item.Key] } else { New-RegistryEntry -Key $Item.Key }
    $problem = ''
    $stale = $false

    if ($registry.Damaged.Count) {
        $problem = "its record $($registry.Damaged[0].File) $($registry.Damaged[0].Problem)"
    }
    elseif ($entry.Record -and (Compare-WorkItemIdentity -Entry $entry -Identity $identity).State -ceq 'Replaced') {
        $stale = $true
        $problem = "the registry's record of $($Item.Path) is an earlier item's, made at the same path"
    }

    [pscustomobject]@{ Entry = $entry; Identity = $identity; Stale = $stale; Problem = $problem }
}

# Holds an item for the calling session, in the order that rules out a race with a removal: reads its record and its
# identity, registering it where it's new, writes the hold naming the record's GUID, then checks that the item at the
# path still has that record and, where this kind of system confirms identities there, that identity. Where either
# changed, it deletes the hold and fails, naming why. A record that's lost, damaged or an earlier item's is replaced
# as the cleanup replaces it: the item is registered afresh, and where its record was lost or damaged, the new record
# takes the GUID its holds name, so they stay in force.
function Add-WorkItemHold {
    param([Parameter(Mandatory)] [object] $Item, [Parameter(Mandatory)] [object] $Binding, [ValidateSet('found', 'made')] [string] $Origin = 'found', [string] $Purpose = '', [object] $Reference = $null)

    $read = Read-WorkItemRecord -Item $Item
    $record = $read.Entry.Record

    if (-not $record -or $read.Stale) {
        $carried = Get-CarriedGuid -Entry $read.Entry
        Remove-StaleWorkItemRecord -Sandbox $Item.Sandbox -Key $Item.Key -Guid $(if ($record) { "$(Get-RegistryValue $record 'guid')" } else { '' }) -Carried $carried
        $record = (Add-WorkItemRecord -Sandbox $Item.Sandbox -Relative $Item.Relative -Identity $read.Identity -Origin $Origin -Purpose $Purpose -Session $Binding.Session -Reference $Reference -Guid $carried).Record
    }

    $guid = Get-RegistryValue $record 'guid'
    & $registrySteps.BeforeHold $Item.Path
    $id = [guid]::NewGuid().ToString('N')
    $file = [System.IO.Path]::Join($Item.Sandbox, $registryFolder, $holdFolder, $Item.Key, "$id.json")
    $null = New-RegistryFile -Path $file -Content ([ordered]@{ guid = $guid; session = $Binding.Session; taken = ConvertTo-RegistryTime ([datetime]::UtcNow); until = $Binding.Until; process = $Binding.Process; place = $Binding.Place })
    & $registrySteps.AfterHold $Item.Path

    $why = if (-not ([System.IO.Directory]::Exists($Item.Path) -or [System.IO.File]::Exists($Item.Path))) {
        "it's gone from $($Item.Path), as where a removal moved it aside"
    }
    else {
        try {
            $again = Read-WorkItemRecord -Item $Item
            if (-not $again.Entry.Record -or (Get-RegistryValue $again.Entry.Record 'guid') -cne $guid) { 'its record changed as it was held, as where the item was made again' }
            elseif ($read.Identity.Confirmed -and $again.Identity.Value -cne $read.Identity.Value) { 'its identity changed as it was held, so the item at the path was made again' }
            elseif ($again.Stale) { "its record is an earlier item's, made at the same path" }
        }
        catch {
            "its identity can't be read again: $($_.Exception.Message)"
        }
    }

    if ($why) {
        Remove-RegistryEntry -Path $file
        throw "$($Item.Relative) couldn't be held, since $why."
    }

    [pscustomobject]@{ Path = $Item.Path; Relative = $Item.Relative; Guid = $guid; Hold = $id; Session = $Binding.Session; Until = $Binding.Until; Process = $Binding.Process; Keep = '' }
}

# Ends the calling session's holds of an item: each end written, then the hold deleted. Returns each hold's ID.
function Stop-SessionHold {
    param([Parameter(Mandatory)] [object] $Item, [Parameter(Mandatory)] [string] $Session)

    $registry = Read-WorkRegistry -Sandbox $Item.Sandbox -Key $Item.Key
    if (-not $registry.Entries.ContainsKey($Item.Key)) { return }

    foreach ($hold in @($registry.Entries[$Item.Key].Holds | Where-Object { -not $_.Problem -and (Get-RegistryValue $_.Data 'session') -ceq $Session })) {
        Stop-WorkItemHold -Sandbox $Item.Sandbox -Key $Item.Key -Hold $hold -Ended ([datetime]::UtcNow) -By holder
        $hold.Id
    }
}

function New-WorkItem {
    <#
    .SYNOPSIS
    Makes a work item in a .sandbox, registers it with its purpose, and holds it for the calling session.

    .DESCRIPTION
    Makes the folder the path names, an entry at the top of a .sandbox or in one of its entry folders, tmp, logs,
    probes, clones or worktrees, and fails where the path exists. It registers the folder with its purpose, then holds
    it for the calling session, in that order, so a registration Remove-Leftover makes first is read and held rather
    than replaced. A record left by an earlier item at the path, as one deleted by hand, is replaced. Where a step fails
    once it made the folder, the folder goes with the failure, unless a hold of the item stands. A folder another made
    at the path as it ran stays, and the call fails.

    The hold binds to the calling session's process: in Claude Code, the host process CLAUDE_PID names, and elsewhere the
    calling PowerShell process. It ends when that process ends, however it ends, or when Exit-WorkItem or
    Complete-WorkItem releases it. -Until gives the hold an end time in place of a process, which a place with no
    machine ID requires, as does a hold that has to outlive a pwsh -Command. -Persistent writes the item's .keep file,
    its first line the purpose, in place of a hold, which keeps the item for good.

    -Clone clones a repository into the folder as a disposable reference copy, and its record lists every commit the
    clone's references hold once it's made. Remove-Leftover counts such a clone as holding no work of its own while
    every commit its references and their reflogs reach is one of those, and it holds no change, no file git doesn't
    ignore and no stash.

    .PARAMETER Path
    The item's folder: an entry at the top of a .sandbox, or in one of its entry folders.

    .PARAMETER Purpose
    Why the item exists, kept in its record.

    .PARAMETER Until
    The time the hold ends, in place of the calling session's process.

    .PARAMETER Persistent
    Writes the item's .keep file in place of a hold.

    .PARAMETER Clone
    A repository to clone into the folder as a disposable reference copy.

    .PARAMETER CloneArgument
    More arguments for git clone, such as '--depth', '1'.

    .OUTPUTS
    The item: its Path, its Relative path in its .sandbox, its record's Guid, and the Hold taken, with its Session, Until
    and Process, or the Keep file -Persistent wrote.

    .EXAMPLE
    New-WorkItem -Path .sandbox/probes/lock-race -Purpose 'the probe of the lock race'

    .EXAMPLE
    New-WorkItem -Path .sandbox/clones/aspnetcore -Purpose 'reading the hosting code' -Clone https://github.com/dotnet/aspnetcore -CloneArgument '--depth', '1'
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Purpose,
        [Nullable[datetime]] $Until,
        [switch] $Persistent,
        [string] $Clone = '',
        [string[]] $CloneArgument = @()
    )

    $full = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path))
    $item = Find-SandboxItem -Path $full

    if (-not [string]::Equals($item.Path, (Resolve-PathSpelling -Path $full), [System.StringComparison]::Ordinal)) {
        $keptWhole = if ($entryFolders -ccontains $item.Relative) { ", which its $keepFile file keeps whole" } else { '' }
        throw "$full is inside the work item $($item.Path)$keptWhole; give the item's own folder."
    }

    if ([System.IO.Directory]::Exists($item.Path) -or [System.IO.File]::Exists($item.Path)) {
        throw "$($item.Path) exists; hold it through Enter-WorkItem."
    }

    if ($Persistent -and $null -ne $Until) { throw 'A persistent item takes no hold, so -Until has no part in it.' }
    $session = Get-WorkSession
    $binding = if (-not $Persistent) { Get-HoldBinding -Until $Until }
    $reference = $null
    $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($item.Path))

    # Where a step after this call made the folder fails, the folder goes with the failure, unless a hold of the item
    # stands, as one another session took meanwhile. A folder another session made at the path stays.
    $made = $false

    try {
        & $registrySteps.BeforeFolder $item.Path
        # New-Item refuses a path that exists, as one another session made since it was found free. A clone goes into
        # the folder this call made, since git clones into an empty folder that exists.
        try { $null = New-Item -ItemType Directory -Path $item.Path -ErrorAction Stop }
        catch {
            if ([System.IO.Directory]::Exists($item.Path) -or [System.IO.File]::Exists($item.Path)) { throw "$($item.Path) was made by another as this call made it; hold it through Enter-WorkItem." }
            throw
        }
        $made = $true

        if ($Clone) {
            $cloned = Invoke-GitCommand -Path ([System.IO.Path]::GetDirectoryName($item.Path)) -Arguments (@('clone', '--quiet') + $CloneArgument + @('--', $Clone, $item.Path))
            if ($cloned.Code -ne 0) { throw "git couldn't clone $(Hide-UrlUserInfo -Text $Clone) into $($item.Path): $(Hide-UrlUserInfo -Text ($cloned.ErrorOutput -join ' ').Trim())" }
            $tips = Invoke-GitCommand -Path $item.Path -Arguments 'for-each-ref', '--format=%(objectname)'
            if ($tips.Code -ne 0) { throw "git couldn't read the references of the clone in $($item.Path): $(Hide-UrlUserInfo -Text ($tips.ErrorOutput -join ' ').Trim())" }
            $head = Invoke-GitCommand -Path $item.Path -Arguments 'rev-parse', '--verify', '--quiet', 'HEAD'
            $reference = [ordered]@{ remote = Hide-UrlUserInfo -Text $Clone; tips = @(@($tips.Text -split "`n") + @(if ($head.Code -eq 0) { $head.Text }) | Where-Object { $_ } | Sort-Object -Unique) }
        }

        & $registrySteps.AfterFolder $item.Path

        if ($Persistent) {
            $keep = [System.IO.Path]::Join($item.Path, $keepFile)
            [System.IO.File]::WriteAllText($keep, "$Purpose`n")
            $identity = @(Get-ItemIdentity -Path $item.Path)[0]
            if ($identity.Problem) { throw "The identity of $($item.Path) can't be read: $($identity.Problem)" }
            $registered = Add-WorkItemRecord -Sandbox $item.Sandbox -Relative $item.Relative -Identity $identity -Origin made -Purpose $Purpose -Session $session.Id -Reference $reference
            return [pscustomobject]@{ Path = $item.Path; Relative = $item.Relative; Guid = Get-RegistryValue $registered.Record 'guid'; Hold = ''; Session = $session.Id; Until = $null; Process = $null; Keep = $keep }
        }

        Add-WorkItemHold -Item $item -Binding $binding -Origin made -Purpose $Purpose -Reference $reference
    }
    catch {
        $failure = $_
        $holds = [System.IO.Path]::Join($item.Sandbox, $registryFolder, $holdFolder, $item.Key)
        $isHeld = [System.IO.Directory]::Exists($holds) -and [System.IO.Directory]::GetFiles($holds, '*.json').Count -gt 0

        if ($made -and -not $isHeld -and ([System.IO.Directory]::Exists($item.Path) -or [System.IO.File]::Exists($item.Path))) {
            try { Remove-Item -LiteralPath $item.Path -Recurse -Force -ErrorAction Stop }
            catch { throw "$($failure.Exception.Message) The folder it made, $($item.Path), couldn't be removed: $($_.Exception.Message)" }
        }

        throw $failure
    }
}

function Enter-WorkItem {
    <#
    .SYNOPSIS
    Holds an existing work item for the calling session, registering it first where it's new.

    .DESCRIPTION
    Holds the item the path is in: the entry at the top of a .sandbox, or in one of its entry folders, that holds it.
    It reads the item's record and its identity, registering it where it's new, writes its hold naming the record's
    GUID, then checks that the item at the path still has that record and, where the system confirms identities on its
    file system, that identity. Where either changed, as where Remove-Leftover moved the item aside or it was made
    again, it deletes its hold and fails, naming why. Several sessions can hold one item at once, each through its own
    hold. A record that's damaged, lost or an earlier item's is replaced, as Remove-Leftover replaces it, and where it
    was damaged or lost, the new record takes the GUID its holds name, so they stay in force.

    The hold binds to the calling session's process: in Claude Code, the host process CLAUDE_PID names, and elsewhere the
    calling PowerShell process. It ends when that process ends, however it ends, or when Exit-WorkItem or
    Complete-WorkItem releases it. -Until gives the hold an end time in place of a process, which a place with no
    machine ID requires, as does a hold that has to outlive a pwsh -Command.

    .PARAMETER Path
    The item, or any path inside it.

    .PARAMETER Until
    The time the hold ends, in place of the calling session's process.

    .OUTPUTS
    The hold: the item's Path, its Relative path, its record's Guid, the Hold's ID, its Session, and its Until or
    Process.

    .EXAMPLE
    Enter-WorkItem -Path .sandbox/clones/aspnetcore

    .EXAMPLE
    Enter-WorkItem -Path .sandbox/probes/lock-race -Until (Get-Date).AddHours(8)
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)] [string] $Path, [Nullable[datetime]] $Until)

    $item = Find-SandboxItem -Path ($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path))

    if (-not ([System.IO.Directory]::Exists($item.Path) -or [System.IO.File]::Exists($item.Path))) {
        throw "$($item.Path) doesn't exist; make it through New-WorkItem."
    }

    Add-WorkItemHold -Item $item -Binding (Get-HoldBinding -Until $Until)
}

function Exit-WorkItem {
    <#
    .SYNOPSIS
    Releases the calling session's hold of a work item, or ends the hold given.

    .DESCRIPTION
    Without -Hold, it ends each hold the calling session has of the item the path is in: it writes each one's end, then
    deletes the hold, and the item's window counts from then. It warns where the session holds none.

    With -Hold, it ends the hold that ID names instead, writing its end, as Remove-Leftover ends a hold whose process
    ended. It refuses a hold whose process it sees running, naming the process. Since that hold is another session's,
    a session runs it only on the maintainer's word, as for a hold whose place never comes back.

    .PARAMETER Path
    The item, or any path inside it; with -Hold, any path in the item's .sandbox.

    .PARAMETER Hold
    The ID of the hold to end, as Get-WorkItem gives it, matched exactly.

    .OUTPUTS
    The ID of each hold ended.

    .EXAMPLE
    Exit-WorkItem -Path .sandbox/clones/aspnetcore

    .EXAMPLE
    Exit-WorkItem -Path .sandbox -Hold 3f2b9c1d6e8a4f0b9c1d2e3f4a5b6c7d
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Path, [string] $Hold = '')

    $full = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)

    if (-not $Hold) {
        $item = Find-SandboxItem -Path $full
        $ended = @(Stop-SessionHold -Item $item -Session (Get-WorkSession).Id)
        if ($ended.Count -eq 0) { Write-Warning "The calling session holds none of $($item.Relative)." }
        return $ended
    }

    $sandbox = (Find-Sandbox -Path $full).Sandbox
    $holds = [System.IO.Path]::Join($sandbox, $registryFolder, $holdFolder)
    # The ID is matched exactly, never as a pattern.
    $file = @(if ([System.IO.Directory]::Exists($holds)) { [System.IO.Directory]::GetFiles($holds, '*.json', [System.IO.SearchOption]::AllDirectories) | Where-Object { [System.IO.Path]::GetFileName($_) -ceq "$Hold.json" } })
    if ($file.Count -ne 1) { throw "The registry of $sandbox holds no hold $Hold." }
    $key = [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($file[0]))
    $listed = @(Read-RegistryFile -Path $file[0])
    $named = [pscustomobject]@{ File = $file[0]; Id = $Hold; Data = $(if ($listed -and -not $listed[0].Problem) { $listed[0].Data } else { @{} }); Problem = '' }

    if ((Test-WorkItemHold -Hold $named -Observer (Get-HoldObserver)).State -ceq 'Held' -and -not (Get-RegistryValue $named.Data 'until')) {
        throw "The hold $Hold stays, since its process, $(Get-RegistryValue (Get-RegistryValue $named.Data 'process') 'id'), runs."
    }

    Stop-WorkItemHold -Sandbox $sandbox -Key $key -Hold $named -Ended ([datetime]::UtcNow) -By maintainer
    $Hold
}

function Complete-WorkItem {
    <#
    .SYNOPSIS
    Records a work item's work as completed, and releases the calling session's hold of it.

    .DESCRIPTION
    Writes a completion for the item the path is in, with the time and the calling session, then ends each hold the
    session has of it. The item's window counts from the latest of its completion and its holds' ends. Work completed,
    held again and completed again leaves two completions, and the newer one counts.

    .PARAMETER Path
    The item, or any path inside it.

    .OUTPUTS
    The completion: the item's Path, its Relative path, its record's Guid, the Completion's ID, and the holds Released.

    .EXAMPLE
    Complete-WorkItem -Path .sandbox/probes/lock-race
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)] [string] $Path)

    $item = Find-SandboxItem -Path ($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path))
    if (-not ([System.IO.Directory]::Exists($item.Path) -or [System.IO.File]::Exists($item.Path))) { throw "$($item.Path) doesn't exist, so its work can't be completed." }
    $read = Read-WorkItemRecord -Item $item
    if ($read.Problem) { throw "$($item.Relative)'s work can't be completed, since $($read.Problem); hold it through Enter-WorkItem first, which registers it afresh." }
    if (-not $read.Entry.Record) { throw "$($item.Relative) isn't registered, so its work can't be completed; hold it through Enter-WorkItem first." }
    $session = (Get-WorkSession).Id
    $guid = Get-RegistryValue $read.Entry.Record 'guid'
    $id = [guid]::NewGuid().ToString('N')
    $null = New-RegistryFile -Path ([System.IO.Path]::Join($item.Sandbox, $registryFolder, $completionFolder, $item.Key, "$id.json")) -Content ([ordered]@{ guid = $guid; session = $session; completed = ConvertTo-RegistryTime ([datetime]::UtcNow) })
    $released = @(Stop-SessionHold -Item $item -Session $session)
    [pscustomobject]@{ Path = $item.Path; Relative = $item.Relative; Guid = $guid; Completion = $id; Released = $released }
}

Export-ModuleMember -Function Get-SandboxLayout, Resolve-PathSpelling, Resolve-LinkPath, Get-SystemKind, Get-ItemIdentity, Get-WorkItemKey,
ConvertTo-RegistryTime, ConvertFrom-RegistryTime, Read-WorkRegistry, Compare-WorkItemIdentity, Add-WorkItemRecord, Add-WorkItemIdentity,
Remove-WorkItemRecord, Remove-StaleWorkItemRecord, Get-CarriedGuid, Remove-RegistryEntry, Get-RegistryValue, Get-HoldObserver, Test-WorkItemHold,
Stop-WorkItemHold, Move-FileIntoPlace, Get-NewestRegistryTime, Get-WorkSession, Get-ProcessStamp, Find-Sandbox, Test-EntryFolder, Hide-UrlUserInfo, Clear-WorkRegistry, New-WorkItem,
Enter-WorkItem, Exit-WorkItem, Complete-WorkItem
