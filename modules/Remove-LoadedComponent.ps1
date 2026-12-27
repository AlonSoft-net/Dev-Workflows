#Requires -Version 7.6

# Removes every module an earlier import loaded from this folder, before the manifest loads its components again. A
# forced import replaces the manifest's own components, and a component that imports another kept the instance the
# earlier import loaded, so its calls ran that instance's code and state. The manifest runs this script first among its
# components, in its own session state, so the import returns the manifest's module alone. The script defines no
# variable there, and removes the modules whatever the caller's WhatIf and Confirm preferences are. A plain import of a
# loaded manifest doesn't run it.
& {
    $folder = [System.IO.Path]::TrimEndingDirectorySeparator($PSScriptRoot) + [System.IO.Path]::DirectorySeparatorChar
    Get-Module -All | Where-Object { $_.Path -and $_.Path.StartsWith($folder, [System.StringComparison]::OrdinalIgnoreCase) } | Remove-Module -Force -WhatIf:$false -Confirm:$false
}
