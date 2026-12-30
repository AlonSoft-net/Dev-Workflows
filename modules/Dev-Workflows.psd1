# The Dev-Workflows module: the functions the checks, the release's packages and the release command share, and the
# commands a session runs while it works. Each component module imports the components it calls. Each comes after the
# components it imports, so it takes the instance the manifest loaded, and every module shares one state of each. An
# import first removes the modules an earlier one loaded from this folder, through the script it lists first, so a
# forced import loads each anew.
@{
    ModuleVersion = '1.0.0'
    GUID = '95dcfa3b-0893-4fb3-85e4-19a119889f27'
    Description = 'The functions Dev-Workflows'' checks and commands share, and the commands a session runs.'
    PowerShellVersion = '7.6'
    NestedModules = @(
        'Remove-LoadedComponent.ps1'
        'Versions.psm1'
        'GitHub.psm1'
        'Destinations.psm1'
        'ProjectFile.psm1'
        'Documents.psm1'
        'Releases.psm1'
        'Packages.psm1'
        'Reach.psm1'
        'Rulesets.psm1'
        'Checks.psm1'
        'WorkRegistry.psm1'
        'Watch.psm1'
        'Machine.psm1'
        'AffectedSet.psm1'
        'Integration.psm1'
        'Cleanup.psm1'
        'Upgrade.psm1'
        'ReleasePass.psm1'
    )
    FunctionsToExport = @(
        'Test-VersionRule', 'Compare-Version', 'Invoke-NativeCommand', 'Invoke-GitHubApi', 'Get-ReleaseVersion', 'Get-HighestVersion',
        'Get-ChangelogEntry', 'Get-ChangelogVersion', 'Find-GateRun', 'Get-RunArtifact', 'Save-RunArtifact',
        'Read-GateRecord', 'Get-ReleaseAttachment', 'Test-ReleaseEnvironment', 'Invoke-ProjectCommand',
        'Get-PackageInventory', 'Get-PublicationOrder', 'Test-DuplicatePush', 'Test-FeedVersion', 'Compare-DestinationPackage',
        'Compare-DestinationSet', 'Test-PackagePlacement', 'Read-NpmDistTag', 'Test-NpmDistTagSupport', 'New-DigestFile',
        'Get-NuGetServiceResource', 'Get-NuGetPublishResource',
        'Test-DigestFile', 'Get-ReleaseCheckInput', 'Get-ReleaseWorkflowText', 'Test-ReleaseWorkflow', 'Test-ProjectReleaseWorkflow', 'Get-ReleaseStep', 'Set-ChangelogDate', 'Get-CandidateStep',
        'Invoke-GitCommand', 'New-CheckResult', 'Write-CheckResult', 'Start-VisibleRun',
        'Invoke-HeavyRun', 'Get-AffectedSet', 'Invoke-AffectedSet', 'Add-ReviewRecord',
        'Start-IntegrationBranch', 'Complete-Landing', 'Remove-Leftover', 'Set-ReleasePin',
        'New-WorkItem', 'Enter-WorkItem', 'Exit-WorkItem', 'Complete-WorkItem', 'Get-WorkItem',
        'Test-Machine', 'Test-CIWatcher', 'ConvertTo-PublishingDestination', 'Resolve-ListedDestination', 'Get-DefaultPublishing',
        'ConvertFrom-RegistryCredentialInput', 'Resolve-RegistryCredential', 'New-CredentialFile', 'Get-NpmCredentialLine',
        'ConvertFrom-ProjectFile', 'Assert-CurrentProjectFile', 'Read-ProjectFile', 'Read-CheckoutProjectFile', 'Read-PublishingConfiguration', 'Read-ReachPart', 'Test-BranchPattern',
        'Find-ReachBase', 'Find-LandingBase',
        'Find-EarlierCheck', 'Test-InfrastructureFailure', 'Get-ChangedFile', 'Get-ReachedPart',
        'Get-RulesetDefinition', 'Format-RulesetSummary', 'Compare-Ruleset', 'Test-PullRequestToDev',
        'Test-DocumentLink', 'Test-DocumentDiagram', 'Test-DocumentStandard', 'Convert-RecordForm', 'Measure-WorkTime', 'Get-TipVersion', 'Test-TipPackage',
        'Test-LineVersion',
        'New-GateRecord', 'Test-GateRecord', 'Get-ComparisonBuildSetting', 'Get-PackageFingerprint',
        'Test-PackageFingerprint',
        'Get-PackageDecision', 'Test-PackageDecision', 'Read-PackageDecision', 'Test-ReleaseManifest', 'Read-ReleaseManifest',
        'Read-BaselineManifest', 'Test-ReleaseBaseline', 'Read-RecordedBaseline', 'New-CandidateFeed',
        'Update-ProductRelease', 'Test-PackageResolution', 'Write-PackageVersionFile', 'Set-PackageJsonVersion',
        'Remove-CarriedForwardPackage', 'New-ReleaseManifest', 'Install-CandidateTool', 'Invoke-PreTest',
        'Watch-Work', 'New-PeerWait', 'Complete-PeerWait'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
