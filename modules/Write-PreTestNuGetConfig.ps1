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
New-PreTestNuGetConfig describes through NuGet's own writer into the target. Credentials an environment variable gives
are left out of its reading, since the restore reads them from its environment. A failure is written to standard
error, and the script exits with 1.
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

    $environmentCredentials = @([Environment]::GetEnvironmentVariables().Keys | Where-Object { $_ -like 'NuGetPackageSourceCredentials_*' })

    foreach ($name in $environmentCredentials) {
        [Environment]::SetEnvironmentVariable($name, $null)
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

    foreach ($source in $kept) { $target.AddOrUpdate('packageSources', $source.AsSourceItem()) }
    foreach ($source in $audits) { $target.AddOrUpdate('auditSources', $source.AsSourceItem()) }

    # The credentials and the client certificates kept are those NuGet gives the sources kept and the audit sources.
    $certificates = @([ClientCertificateProvider]::new($settings).GetClientCertificates())

    foreach ($source in @($kept) + @($audits)) {
        $credential = $source.Credentials

        if ($credential) {
            $item = [CredentialsItem]::new($source.Name, $credential.Username, $credential.PasswordText, $credential.IsPasswordClearText,
                $credential.ValidAuthenticationTypesText)
            $target.AddOrUpdate('packageSourceCredentials', $item)
        }

        if (@($source.ClientCertificates).Where({ $_ }).Count -eq 0) { continue }

        foreach ($item in $certificates | Where-Object { $_.PackageSource -ceq $source.Name }) {
            # NuGet reads a certificate's file from the folder of the file that gives it, so it's written in full. Its
            # password reads decrypted, and NuGet encrypts it again where the item stores it encrypted.
            $copy = if ($item -is [FileClientCertItem]) {
                $given = [Settings]::ApplyEnvironmentTransform($item.FilePath)
                $file = [System.IO.Path]::GetFullPath($given, (Split-Path -Parent $item.ConfigPath))
                [FileClientCertItem]::new($item.PackageSource, $file, $item.Password, $item.IsPasswordIsClearText, $request.Target)
            }
            else {
                $item.Clone()
            }

            $target.AddOrUpdate('clientCertificates', $copy)
        }
    }

    # Every other section but the API keys, which a push reads and a restore never does, as NuGet merged it. NuGet reads
    # a fallback folder and a repository path from the folder of the file that gives it, so each is written in full.
    $read = 'packageSources', 'auditSources', 'disabledPackageSources', 'packageSourceCredentials', 'clientCertificates',
        'packageSourceMapping', 'apikeys'

    # NuGet reads no files as settings that hold no section.
    $sections = if ($settings -is [Settings]) { @($settings.GetAllSettingSections()) } else { @() }

    foreach ($name in $sections | Where-Object { $read -cnotcontains $_ }) {
        foreach ($item in $settings.GetSection($name).Items) {
            $isAdd = $item -is [AddItem]
            if ($isAdd -and $name -ceq 'config' -and $item.Key -ieq 'globalPackagesFolder') { continue }
            $isPath = $isAdd -and ($name -ceq 'fallbackPackageFolders' -or ($name -ceq 'config' -and $item.Key -ieq 'repositoryPath'))
            $copy = if ($isPath) { [AddItem]::new($item.Key, $item.GetValueAsPath(), $item.AdditionalAttributes) } else { $item.Clone() }
            $target.AddOrUpdate($name, $copy)
        }
    }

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
