@{
    # Interactive CLI: Write-Host is the user interface, not a logging
    # shortcut, so PSAvoidUsingWriteHost does not apply here.
    ExcludeRules = @(
        'PSAvoidUsingWriteHost'
    )
}
