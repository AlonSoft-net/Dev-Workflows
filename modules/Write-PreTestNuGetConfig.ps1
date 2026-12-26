#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Writes a pre-test's NuGet configuration through the NuGet.Configuration of the consumer's .NET SDK.

.DESCRIPTION
New-PreTestNuGetConfig runs it in a PowerShell of its own for each configuration it writes, since a process loads one
version of an assembly. It reads its request from standard input, as JSON:

- Sdk: the folder of the .NET SDK the consumer's folder selects, which holds NuGet.Configuration.dll.
- ConfigFile: the configuration files the consumer's restore reads, closest first.
- Source: the sources the consumer's restore takes, each by its location, which MSBuild may add beside them.
- Feed, Id: the candidate's feed, and the ids of the packages it holds.
- PackagesFolder: the pre-test's own global packages folder.
- Target: the file to write, which its caller created holding an empty configuration, its owner's alone.

It loads the consumer's settings from the files, reads them through NuGet's own readers, and writes the selection
New-PreTestNuGetConfig describes through NuGet's own writer into the target. Each value keeps the %NAME% references
the consumer wrote, and each credential is one the consumer's files give, so a secret the consumer keeps in its
environment stays there, for the restore to read. A failure is written to standard error, and the script exits with 1.
#>
using namespace NuGet.Configuration
using namespace System.Reflection.Metadata

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The target framework an assembly states, read from its metadata without loading it, or nothing where it states none.
function Get-TargetFramework {
    param([Parameter(Mandatory)] [string] $Path)

    $stream = [System.IO.File]::OpenRead($Path)

    try {
        $image = [System.Reflection.PortableExecutable.PEReader]::new($stream)
        $reader = [PEReaderExtensions]::GetMetadataReader($image)

        foreach ($handle in $reader.GetAssemblyDefinition().GetCustomAttributes()) {
            $attribute = $reader.GetCustomAttribute($handle)
            if ($attribute.Constructor.Kind -ne [HandleKind]::MemberReference) { continue }
            $constructor = $reader.GetMemberReference([MemberReferenceHandle] $attribute.Constructor)
            if ($constructor.Parent.Kind -ne [HandleKind]::TypeReference) { continue }
            $type = $reader.GetTypeReference([TypeReferenceHandle] $constructor.Parent)
            if ($reader.GetString($type.Name) -cne 'TargetFrameworkAttribute') { continue }

            # A custom attribute's value starts with its prolog, and its one argument is a serialized string.
            $value = $reader.GetBlobReader($attribute.Value)
            $null = $value.ReadUInt16()
            return $value.ReadSerializedString()
        }
    }
    finally {
        $stream.Dispose()
    }
}

try {
    $request = [Console]::In.ReadToEnd() | ConvertFrom-Json
    $assemblyPath = Join-Path $request.Sdk 'NuGet.Configuration.dll'

    try {
        $assembly = [System.Reflection.Assembly]::LoadFrom($assemblyPath)
        # Loading every type resolves the assemblies NuGet's types build on, which an earlier .NET may not hold.
        $null = $assembly.GetTypes()
    }
    catch {
        $framework = try { Get-TargetFramework -Path $assemblyPath } catch { $null }
        $targets = if ($framework) { "targets $framework, and " } else { '' }
        $runtime = [System.Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
        $loaded = "doesn't load on $runtime, which PowerShell runs on"
        throw "The NuGet.Configuration of the .NET SDK at $($request.Sdk) $targets$($loaded): $($_.Exception.Message)"
    }

    $files = [System.Collections.Generic.List[string]]::new()
    foreach ($path in @($request.ConfigFile | Where-Object { $_ -and [System.IO.File]::Exists($_) })) { $files.Add($path) }
    $settings = [Settings]::LoadSettingsGivenConfigPaths($files)
    $provider = [PackageSourceProvider]::new($settings)
    $enabled = @($provider.LoadPackageSources() | Where-Object IsEnabled)
    $audits = @($provider.LoadAuditSources() | Where-Object IsEnabled)
    $mappingSection = $settings.GetSection('packageSourceMapping')
    $mapped = @(if ($mappingSection) { $mappingSection.Items | Where-Object { $_ -is [PackageSourceMappingSourceItem] } })
    $mapping = [ordered]@{}

    if ($mapped.Count -eq 0) {
        # Mapping one source turns mapping on, so each source the consumer enables serves every package, as it did.
        $given = @($enabled | ForEach-Object { $_.Source.TrimEnd('/', '\') })
        # NuGet names a source MSBuild adds, such as through RestoreAdditionalProjectSources, by its location.
        $added = @($request.Source | Where-Object { $_ -and $given -notcontains $_.TrimEnd('/', '\') })
        foreach ($key in @($enabled | ForEach-Object Name) + $added) { $mapping[$key] = @('*') }
    }
    else {
        foreach ($item in $mapped) { $mapping[$item.Key] = @($item.Patterns | ForEach-Object Pattern) }
    }

    # An exact id mapped to another source too would let that source serve the package.
    foreach ($key in @($mapping.Keys)) {
        $patterns = @($mapping[$key] | Where-Object { $request.Id -notcontains $_ })
        if ($patterns.Count -eq 0) { $mapping.Remove($key) } else { $mapping[$key] = $patterns }
    }

    # The restore reads the enabled sources the mapping names, and NuGet Audit, on unless a project turns it off, reads
    # the enabled audit sources, or every enabled package source where the configuration enables none. Any other source
    # stays out, since its location can carry a token.
    $mappedKeys = @($mapping.Keys)
    $kept = @($enabled | Where-Object { $audits.Count -eq 0 -or $mappedKeys -contains $_.Name })
    $target = [Settings]::new((Split-Path -Parent $request.Target), (Split-Path -Leaf $request.Target))
    # Every section but these, and the API keys, which a push reads and a restore never does, is written as NuGet merged it.
    $read = 'packageSources', 'auditSources', 'disabledPackageSources', 'packageSourceCredentials', 'clientCertificates',
        'packageSourceMapping', 'apikeys'
    # NuGet reads no files as settings that hold no section.
    $sections = if ($settings -is [Settings]) { @($settings.GetAllSettingSections()) } else { @() }

    # What NuGet decides is read with the environment's values: which sources have credentials and certificates, a
    # local source's folder, a certificate's file, and a fallback folder's and a repository path's folder, each from the
    # folder of the file that gives it, so each is written in full.
    $resolved = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    $positions = [System.Collections.Generic.Dictionary[string, int]]::new([StringComparer]::Ordinal)
    $credentialed = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $certified = [System.Collections.Generic.List[object]]::new()
    $paths = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    $certificates = @([ClientCertificateProvider]::new($settings).GetClientCertificates())

    # Each source kept, beside the section it's written in.
    $placed = @($kept | ForEach-Object { , @('packageSources', $_) }) + @($audits | ForEach-Object { , @('auditSources', $_) })

    foreach ($entry in $placed) {
        $section, $source = $entry
        if ($source.IsLocal) {
            $resolved["$section`n$($source.Name)"] = $source.AsSourceItem()
        }
        else {
            # A section can give one key at two protocol versions, and the item kept is the one NuGet read: its key, its
            # protocol version, version 2 where it gives none, and its location.
            $items = @($settings.GetSection($section).Items)
            $chosen = @(for ($position = 0; $position -lt $items.Count; $position++) {
                $item = $items[$position]
                if ($item -isnot [SourceItem] -or $item.Key -cne $source.Name) { continue }
                $version = 0
                if (-not [int]::TryParse($item.ProtocolVersion, [ref] $version)) { $version = 2 }
                if ($version -eq $source.ProtocolVersion -and $item.GetValueAsPath() -ceq $source.Source) { $position }
            })
            if ($chosen.Count -ne 1) {
                $held = "its settings' $section hold $($chosen.Count) items of that key, protocol version and location"
                throw "NuGet reads the source $($source.Name) at $($source.Source), and $held."
            }
            $positions["$section`n$($source.Name)"] = $chosen[0]
        }

        if ($source.Credentials) { $null = $credentialed.Add($source.Name) }
        if (@($source.ClientCertificates).Where({ $_ }).Count -eq 0) { continue }

        foreach ($item in $certificates | Where-Object { $_.PackageSource -ceq $source.Name }) {
            # A file certificate's password reads decrypted, and NuGet encrypts it again where the item stores it so.
            if ($item -is [FileClientCertItem]) {
                $given = [Settings]::ApplyEnvironmentTransform($item.FilePath)
                $file = [System.IO.Path]::GetFullPath($given, (Split-Path -Parent $item.ConfigPath))
                $certified.Add([FileClientCertItem]::new($item.PackageSource, $file, $item.Password, $item.IsPasswordIsClearText,
                    $request.Target))
            }
            else {
                $certified.Add($item)
            }
        }
    }

    foreach ($name in 'fallbackPackageFolders', 'config' | Where-Object { $sections -ccontains $_ }) {
        foreach ($item in $settings.GetSection($name).Items | Where-Object { $_ -is [AddItem] }) {
            if ($name -ceq 'fallbackPackageFolders' -or $item.Key -ieq 'repositoryPath') {
                $paths["$name`n$($item.Key)"] = $item.GetValueAsPath()
            }
        }
    }

    # NuGet expands a %NAME% reference each time it reads a value. While each variable names itself, a value reads as
    # the consumer wrote it, so the file keeps each reference for the restore to expand from its own environment. The
    # items are copied in that time, which reads nothing beyond the settings already loaded.
    $written = [System.Collections.Generic.List[object]]::new()
    $environment = [Environment]::GetEnvironmentVariables()
    foreach ($name in @($environment.Keys)) { [Environment]::SetEnvironmentVariable($name, "%$name%") }

    try {
        foreach ($entry in $placed) {
            $section, $source = $entry
            $key = "$section`n$($source.Name)"

            if ($resolved.ContainsKey($key)) {
                $written.Add(@($section, $resolved[$key]))
                continue
            }

            $written.Add(@($section, @($settings.GetSection($section).Items)[$positions[$key]].Clone()))
        }

        $credentialSection = $settings.GetSection('packageSourceCredentials')

        foreach ($item in @(if ($credentialSection) { $credentialSection.Items }).Where({ $credentialed.Contains($_.ElementName) })) {
            $written.Add(@('packageSourceCredentials', $item.Clone()))
        }

        foreach ($item in $certified) {
            $written.Add(@('clientCertificates', $(if ($item -is [FileClientCertItem]) { $item } else { $item.Clone() })))
        }

        foreach ($name in $sections.Where({ $read -cnotcontains $_ })) {
            foreach ($item in $settings.GetSection($name).Items) {
                $isAdd = $item -is [AddItem]
                if ($isAdd -and $name -ceq 'config' -and $item.Key -ieq 'globalPackagesFolder') { continue }
                $path = if ($isAdd) { "$name`n$($item.Key)" }
                $copy = if ($path -and $paths.ContainsKey($path)) {
                    [AddItem]::new($item.Key, $paths[$path], $item.AdditionalAttributes)
                }
                else {
                    $item.Clone()
                }

                $written.Add(@($name, $copy))
            }
        }
    }
    finally {
        foreach ($entry in $environment.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
    }

    foreach ($entry in $written) { $target.AddOrUpdate($entry[0], $entry[1]) }

    $target.AddOrUpdate('packageSources', [SourceItem]::new('dev-workflows-candidate', $request.Feed))
    $mapping['dev-workflows-candidate'] = @($request.Id | Sort-Object)

    foreach ($key in $mapping.Keys) {
        $patterns = [PackagePatternItem[]] @($mapping[$key] | ForEach-Object { [PackagePatternItem]::new($_) })
        $target.AddOrUpdate('packageSourceMapping', [PackageSourceMappingSourceItem]::new($key, $patterns))
    }

    $target.AddOrUpdate('config', [AddItem]::new('globalPackagesFolder', $request.PackagesFolder))
    $target.SaveToDisk()
}
catch {
    # NuGet's failure reaches PowerShell wrapped in the call's, and its own message names the file it refused. A fault of
    # the script's own names its line.
    $failure = $_.Exception
    $message = if ($failure -is [System.Management.Automation.MethodInvocationException] -and $failure.InnerException) {
        $failure.InnerException.Message
    }
    elseif ($failure -is [System.Management.Automation.RuntimeException] -and $failure.WasThrownFromThrowStatement) {
        $failure.Message
    }
    else {
        "$($failure.Message) At line $($_.InvocationInfo.ScriptLineNumber) of $($_.InvocationInfo.ScriptName)."
    }
    [Console]::Error.WriteLine($message)
    exit 1
}
