# Pre-test NuGet configuration design

It carries out [the decision](../../DECISIONS.md#the-pre-test-configuration-is-built-through-nugets-own-implementation)
that NuGet's own implementation builds the pre-test configuration, and it's written for whoever builds it in
`1.0.0-rc.7`, as [its decision](../../DECISIONS.md#the-pre-tests-nuget-configuration-is-built-as-its-design-sets-out-in-100-rc7) sets out.

A pre-test restores a consumer against a candidate's feed with a NuGet configuration file of its own, as
[Consumers](../accepted/package-versions-design.md#consumers) sets out. `New-PreTestNuGetConfig`, in
`modules/Upgrade.psm1`, writes it for `Update-ProductRelease` and `Install-CandidateTool`, through
`Write-PreTestNuGetConfig.ps1` beside it. The settings a restore reads follow NuGet's rules for merging configuration
files: each section's `<clear />`, an item's identity by key and by case, a relative path read from its file's folder,
a disabled source, and which of two sources of one name the restore takes. A reading of those rules other than
NuGet's own differs from the restore's wherever it misses one.

This design has NuGet read the consumer's configuration, through `NuGet.Configuration`, the implementation the restore
itself reads. The command keeps what it decides: which sources the file keeps, the candidate's feed and its mapping,
the package folder, and the file's access. It serves every consumer a producer pre-tests, and the producer, whose
pre-test then restores as the consumer's own restore does.

## Concepts

- **The consumer's settings** are the configuration NuGet reads for a restore: the files the restore graph names for a
  project or a solution, merged as NuGet merges them. `NuGet.Configuration`'s `Settings` holds them, loaded from those
  files through `Settings.LoadSettingsGivenConfigPaths`.
- **The SDK's NuGet** is the `NuGet.Configuration` assembly of the .NET SDK the consumer's folder selects, the one its
  `global.json` pins or the newest installed. It ships in that SDK's folder, beside `dotnet.dll`.
- **The selection** is what the command keeps of the consumer's settings: the rules
  [The pre-test's NuGet configuration keeps the consumer's credentials](../../DECISIONS.md#the-pre-tests-nuget-configuration-keeps-the-consumers-credentials)
  sets, unchanged. Only the reading of the settings moves to NuGet.
- **The pre-test configuration** is the file the command writes, as now, holding the selection, the candidate's feed,
  its mapping and the pre-test's package folder.

## Behavior and constraints

### Reading through NuGet

1. **The command finds the SDK's NuGet** through `dotnet --version` and `dotnet --list-sdks`, run in the consumer's
   folder, as `Get-NuGetConfigFile` already runs `dotnet nuget config paths` there.
2. **It loads the assembly in a PowerShell of its own,** one process for each configuration it writes. A process can
   load one version of an assembly, and two consumers can pin SDKs whose NuGet differs. The process ends when the file
   is written, so the producer's session never holds the assembly.
3. **The process loads the consumer's settings** from the files the restore graph names, through
   `Settings.LoadSettingsGivenConfigPaths`, in the order the graph gives them.
4. **It reads each part through NuGet's own readers:**

| Part | NuGet's reader |
| --- | --- |
| Package sources, each enabled or disabled, with its credentials and client certificates | `PackageSourceProvider.LoadPackageSources` |
| Audit sources | `PackageSourceProvider.LoadAuditSources` |
| The mapping of packages to sources | `Settings.GetSection`, since `PackageSourceMapping` gives a caller no patterns |
| Every other section, such as `config`, `fallbackPackageFolders` and `trustedSigners` | `Settings.GetAllSettingSections`, each fallback folder and repository path through `GetValueAsPath` |

NuGet resolves each relative path from the folder of the file that gives it, decides which of two sources of one name
the restore takes, matches a credential to its source, and applies each `<clear />`. The command reads the result and
repeats none of those rules but two:

- NuGet's item gives a client certificate's file as it's written, so the command reads it from the folder of the file
  that gives it.
- A section can give one key at two protocol versions, so the command copies the item NuGet read: the first of the
  source's key, protocol version and location, an item that gives no protocol version being at version 2, as NuGet
  reads it.

It keeps every section but `apikeys`, since a push reads the keys and a restore never does.

**Each value keeps the `%NAME%` references the consumer wrote.** NuGet expands a reference each time it reads a
value, so a copy of an item would hold what the producer's environment gives, a secret included. The process reads
what NuGet decides with the environment's values: which sources have credentials and certificates, and the folder of
a local source, a certificate's file, a fallback folder and a repository path, each written in full, since the file
sits in another folder. It then copies the items while each environment variable holds its own reference, so each
value reads as the consumer wrote it. The restore expands each reference from its own environment.

**The credentials an environment variable gives stay out of the file.** NuGet gives a source the credentials of
`NuGetPackageSourceCredentials_<source>` too. The file holds the credentials the consumer's files give, and the restore
reads the variables from its own environment. Of what the environment gives, the file holds the folders NuGet
resolves alone.

### Writing the file

**The command writes the pre-test configuration from what NuGet read,** through the same `Settings` API, into a file
it creates first, its owner's alone, through `New-CredentialFile`, as now:

- **The selection** keeps the enabled sources the mapping names, and every enabled source where the settings name no
  audit source; the enabled audit sources; and the credentials and client certificates of the sources it keeps. It
  leaves out every other source, a disabled one and the line that disables it included.
- **The candidate's feed** joins as `dev-workflows-candidate`, mapped to each package the feed holds by its exact id,
  and each of those ids leaves any other source's mapping.
- **A consumer that maps no package** keeps every source its restore takes, each mapped to every package, the sources
  MSBuild adds included, as now.
- **The package folder** is the pre-test's own, in `globalPackagesFolder`, in place of any the consumer gives, as
  [request 32's decision](../../DECISIONS.md#a-pre-tests-nuget-configuration-names-the-pre-tests-own-package-folder)
  sets out.

**The file keeps the access the command set.** NuGet's save writes over the file it was given, on Windows and on
Linux, so the access the command set first stays. After NuGet saves, the command reads the file's access list on
Windows, or its mode elsewhere, and where anyone but its owner can read it, removes the file and fails.

### What stays as it is

- `Get-NuGetConfigFile`, which lists the files through NuGet's own `dotnet nuget config paths`.
- The restore graph's reading, which names each project's files and sources, and the refusal of a solution whose
  projects read different files.
- The file's place in the consumer's `.sandbox`, and the decision that it stays for the consumer's own restore.

## Failure cases

- **An SDK the consumer's folder selects that `dotnet --list-sdks` doesn't list there** fails the command, naming the
  version `dotnet --version` gives and the folder. The command finds the SDK's folder through that list.
- **An SDK whose NuGet doesn't load on the tooling's .NET** fails the command, naming the SDK, its assembly's target
  framework and the runtime PowerShell runs on. `NuGet.Configuration` targets .NET 8 in the .NET 10 SDK and .NET 10 in
  the .NET 11 SDK, and PowerShell 7.6 runs on .NET 10, so every SDK the projects pin today loads. An SDK whose NuGet
  targets a later .NET needs the PowerShell that runs on it, as the tooling's floor then says.
- **A configuration NuGet refuses to read** fails the command with NuGet's own message and the file it names: malformed
  XML, a `<clear />` among the credentials, which NuGet reads as a source's credentials, or a store certificate the
  machine doesn't hold. The consumer's restore would fail on it too.
- **A file whose access lets another user read it** after NuGet saves fails the command, which removes the file.
- **The process that reads the settings failing** fails the command with what the process wrote. Nothing of the
  consumer's changes.

## Examples

A consumer's repository gives `nuget.config` with a private source and its credentials, and its user's
`%AppData%\NuGet\NuGet.Config` gives nuget.org and a disabled source:

- NuGet's reader gives three sources, one disabled, and the private source's credentials.
- The selection keeps nuget.org and the private source with its credentials, and leaves out the disabled source and
  its line.
- The file adds `dev-workflows-candidate`, mapping each of the candidate's ids to it, and the pre-test's package
  folder.

The file the command writes for this case today and the file it writes through NuGet hold the same sources,
credentials, mappings and settings.

## Compatibility and migration

- **Nothing changes for a consumer whose configuration both readings read alike.** Where they differ, the file now
  holds what the restore reads: of two sources of one name, the one at the higher protocol version, and a setting
  whose key two files give in different cases, under each key. A configuration NuGet refuses fails the pre-test, as it
  fails the consumer's restore.
- **The command needs the consumer's SDK installed,** as its restores already do.

## Turned down

- **A .NET tool Dev-Workflows ships** that references `NuGet.Configuration` as a package. It would read the
  configuration through a NuGet that may differ from the consumer's SDK's, and adds a build, a package and a release to
  a project that ships none.
- **`dotnet nuget config get all`,** which prints the merged settings as text. A probe with the .NET 11 SDK showed it
  prints a source's credentials element without the user name or the password, and its text isn't a format to read
  back.
- **Loading the assembly in the producer's session,** which fails for the second consumer whose SDK's NuGet differs.
- **Writing the file's text by the command alone, from NuGet's settings.** NuGet's writer serializes each item as
  NuGet reads it back, encrypted passwords and certificate attributes included, where the command's text would be
  another reading of NuGet's format. NuGet's save keeps the access the command set, so nothing needs it.

## Verification

- **Every case of the command's configuration today passes unchanged,** run against NuGet's reading: clears, case,
  relative paths, disabled sources, audit sources, mappings, credentials and certificates.
- **Each difference the reviews found between the two readings** gets a case that fails on the commit before this
  change and passes after it.
- **The access check** has a case on Windows and on Linux, and a probe on each platform shows NuGet's save keeps the
  access the command set, under the `NuGet.Configuration` of the .NET 10 and the .NET 11 SDK.
- **A value that refers to the environment** keeps its reference, and a credential the environment alone gives stays
  out, under two SDKs, in a case that fails on the commit before the references were kept.
- **Two consumers that pin different SDKs** are pre-tested in one session, each loading its own SDK's NuGet.
- **A pre-test of a consumer with a private source** restores with the file, in the trial, as it does today.

## Related decisions

- [The pre-test's NuGet configuration is built as its design sets out, in `1.0.0-rc.7`](../../DECISIONS.md#the-pre-tests-nuget-configuration-is-built-as-its-design-sets-out-in-100-rc7)
- [The pre-test configuration is built through NuGet's own implementation](../../DECISIONS.md#the-pre-test-configuration-is-built-through-nugets-own-implementation)
- [NuGet's own implementation builds the pre-test configuration from `1.1.0`](../../DECISIONS.md#nugets-own-implementation-builds-the-pre-test-configuration-from-110)
- [The pre-test's NuGet configuration keeps the consumer's credentials](../../DECISIONS.md#the-pre-tests-nuget-configuration-keeps-the-consumers-credentials)
- [A pre-test's NuGet configuration names the pre-test's own package folder](../../DECISIONS.md#a-pre-tests-nuget-configuration-names-the-pre-tests-own-package-folder)
- [A pre-test restores the feed's own files](../../DECISIONS.md#a-pre-test-restores-the-feeds-own-files)
- [A project's commands run in a PowerShell of their own](../../DECISIONS.md#a-projects-commands-run-in-a-powershell-of-their-own)

