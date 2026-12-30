#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../src/CookieSplitter.psm1') -Force
}

Describe 'Get-CookieValue -Mode ChatGPT' {
    It 'extracts a single session-token cookie' {
        $content = 'other=1; __Secure-next-auth.session-token=AAAABBBB; theme=dark'
        Get-CookieValue -Content $content | Should -Be 'AAAABBBB'
    }

    It 'reassembles chunked session-token cookies in index order' {
        $content = '__Secure-next-auth.session-token.1=CCCC; ' +
                   '__Secure-next-auth.session-token.0=AAAA; ' +
                   '__Secure-next-auth.session-token.2=DDDD'
        Get-CookieValue -Content $content | Should -Be 'AAAACCCCDDDD'
    }

    It 'strips a leading cookie: header prefix' {
        $content = "cookie: __Secure-next-auth.session-token=AAAABBBB"
        Get-CookieValue -Content $content | Should -Be 'AAAABBBB'
    }

    It 'falls back to the bare token when no session cookie is present' {
        Get-CookieValue -Content "  `"AAAABBBB`"`n" | Should -Be 'AAAABBBB'
    }

    It 'throws when a chunk is missing instead of reassembling a corrupt token' {
        $content = '__Secure-next-auth.session-token.0=AAAA; ' +
                   '__Secure-next-auth.session-token.2=DDDD'
        { Get-CookieValue -Content $content } | Should -Throw '*缺少 .1*'
    }

    It 'throws on duplicated chunk indices' {
        $content = '__Secure-next-auth.session-token.0=AAAA; ' +
                   '__Secure-next-auth.session-token.0=BBBB; ' +
                   '__Secure-next-auth.session-token.1=CCCC'
        { Get-CookieValue -Content $content } | Should -Throw '*序號重複*'
    }

    It 'throws when unchunked and chunked cookies are mixed' {
        $content = '__Secure-next-auth.session-token=AAAA; ' +
                   '__Secure-next-auth.session-token.0=BBBB'
        { Get-CookieValue -Content $content } | Should -Throw '*未分段與分段*'
    }

    It 'throws on duplicated unchunked cookies' {
        $content = '__Secure-next-auth.session-token=AAAA; ' +
                   '__Secure-next-auth.session-token=BBBB'
        { Get-CookieValue -Content $content } | Should -Throw '*出現多次*'
    }

    It 'does not match a longer cookie name ending in the same suffix' {
        $content = 'x__Secure-next-auth.session-token=AAAA; theme=dark'
        { Get-CookieValue -Content $content } | Should -Throw
    }

    It 'throws on empty content' {
        { Get-CookieValue -Content '' } | Should -Throw
        { Get-CookieValue -Content "  `n " } | Should -Throw
    }
}

Describe 'Get-CookieValue -Mode Raw' {
    It 'keeps the value as-is apart from prefix and line breaks' {
        $content = "cookie: a=1; b=2`r`n"
        Get-CookieValue -Content $content -Mode Raw | Should -Be 'a=1; b=2'
    }
}

Describe 'Split-String' {
    It 'splits an even-length string into equal halves' {
        @(Split-String -Value 'AAAABBBB' -Parts 2) | Should -Be @('AAAA', 'BBBB')
    }

    It 'splits an odd-length string with the extra character first' {
        @(Split-String -Value 'AAAAB' -Parts 2) | Should -Be @('AAA', 'AB')
    }

    It 'returns the whole string for a single part' {
        @(Split-String -Value 'AAAABBBB' -Parts 1) | Should -Be @('AAAABBBB')
    }

    It 'round-trips: joining the segments restores the original' {
        $value = -join (1..1000 | ForEach-Object { [char](97 + ($_ % 26)) })
        $segments = @(Split-String -Value $value -Parts 3)
        ($segments -join '') | Should -Be $value
    }
}

Describe 'Format-SecretName' {
    It 'substitutes the 1-based index into the template' {
        Format-SecretName -Template 'CHATGPT_WEB_COOKIE_{0}' -Index 2 |
            Should -Be 'CHATGPT_WEB_COOKIE_2'
    }

    It 'rejects templates Wrangler would never accept as a secret name' {
        { Format-SecretName -Template 'MY-SECRET_{0}' -Index 1 } | Should -Throw
        { Format-SecretName -Template 'MY_SECRET_{1}' -Index 1 } | Should -Throw
        { Format-SecretName -Template 'MY_{0}_{0}' -Index 1 } | Should -Throw
        { Format-SecretName -Template '1MY_SECRET_{0}' -Index 1 } | Should -Throw
    }

    It 'accepts a template without {0} for the first segment only' {
        Format-SecretName -Template 'MY_SECRET' -Index 1 | Should -Be 'MY_SECRET'
        { Format-SecretName -Template 'MY_SECRET' -Index 2 } | Should -Throw
    }
}

Describe 'ConvertTo-SecretBulkJson' {
    It 'builds a wrangler secret bulk JSON payload' {
        $json = ConvertTo-SecretBulkJson -Segments @('AAAA', 'BBBB') `
            -SecretNameTemplate 'CHATGPT_WEB_COOKIE_{0}'
        $parsed = $json | ConvertFrom-Json
        $parsed.CHATGPT_WEB_COOKIE_1 | Should -Be 'AAAA'
        $parsed.CHATGPT_WEB_COOKIE_2 | Should -Be 'BBBB'
    }

    It 'escapes values so they survive JSON round-tripping' {
        $json = ConvertTo-SecretBulkJson -Segments @('a"b\c;d=e') `
            -SecretNameTemplate 'ONLY_{0}'
        ($json | ConvertFrom-Json).ONLY_1 | Should -Be 'a"b\c;d=e'
    }
}

Describe 'Get-FilteredCookie' {
    It 'keeps only pairs matching a name prefix (Muse hatch cookies)' {
        $content = 'theme=dark; __Host-hatch_a=1; datr=x; hatch_b=2; wd=100'
        Get-FilteredCookie -Content $content -Prefix @('__Host-hatch_', 'hatch_') |
            Should -Be '__Host-hatch_a=1; hatch_b=2'
    }

    It 'keeps only exact cookie names (Claude sessionKey)' {
        $content = 'sessionKey=sk-ant-123; sessionKeyExtra=no; lastActiveOrg=org-1; theme=dark'
        Get-FilteredCookie -Content $content -Name @('sessionKey', 'lastActiveOrg') |
            Should -Be 'sessionKey=sk-ant-123; lastActiveOrg=org-1'
    }

    It 'throws when nothing matches' {
        { Get-FilteredCookie -Content 'a=1; b=2' -Prefix @('hatch_') } | Should -Throw
    }
}

Describe 'Resolve-CookieInput' {
    It 'filters Muse input down to hatch cookies for value and file' {
        $r = Resolve-CookieInput -ProfileName Muse `
            -Content 'cookie: theme=dark; __Host-hatch_a=1; hatch_b=2'
        $r.Value | Should -Be '__Host-hatch_a=1; hatch_b=2'
        $r.FileContent | Should -Be $r.Value
        $r.Profile.SecretNameTemplate | Should -Be 'MUSE_WEB_COOKIE_{0}'
    }

    It 'extracts the ChatGPT token and keeps only the token for the file' {
        $content = 'other=1; __Secure-next-auth.session-token=AAAABBBB'
        $r = Resolve-CookieInput -ProfileName ChatGPT -Content $content
        $r.Value | Should -Be 'AAAABBBB'
        $r.FileContent | Should -Be 'AAAABBBB'
    }

    It 'filters Claude input down to sessionKey / lastActiveOrg' {
        $r = Resolve-CookieInput -ProfileName Claude `
            -Content 'activitySessionId=x; sessionKey=sk-ant-123; lastActiveOrg=org-1'
        $r.Value | Should -Be 'sessionKey=sk-ant-123; lastActiveOrg=org-1'
        $r.Profile.SecretNameTemplate | Should -Be 'CLAUDE_WEB_COOKIE_{0}'
        $r.Profile.FolderName | Should -Be 'claude_cookies'
    }
}

Describe 'ChatGPT fallback guard' {
    It 'rejects a cookie header without a session-token' {
        $wrong = 'other=' + ('x' * 200) + '; theme=dark'
        { Get-CookieValue -Content $wrong } | Should -Throw
    }

    It 'rejects JSON and other structured content' {
        { Get-CookieValue -Content '{"token":"AAAABBBB"}' } | Should -Throw
    }

    It 'still accepts a bare token with base64 padding' {
        Get-CookieValue -Content 'AAAABBBB==' | Should -Be 'AAAABBBB=='
    }
}

Describe 'Get-StaleSecretName' {
    It 'finds segments beyond the current part count' {
        $existing = @('CHATGPT_WEB_COOKIE_1', 'CHATGPT_WEB_COOKIE_2',
                      'CHATGPT_WEB_COOKIE_3', 'OTHER_SECRET')
        @(Get-StaleSecretName -ExistingNames $existing `
            -SecretNameTemplate 'CHATGPT_WEB_COOKIE_{0}' -Parts 2) |
            Should -Be @('CHATGPT_WEB_COOKIE_3')
    }

    It 'returns nothing when there are no stale segments' {
        @(Get-StaleSecretName -ExistingNames @('A_1', 'A_2') `
            -SecretNameTemplate 'A_{0}' -Parts 2).Count | Should -Be 0
    }
}

Describe 'Segment size checks' {
    It 'accepts segments within the byte limit' {
        Test-SegmentSize -Segments @('AAAA', 'BBBB') -MaxBytes 5000 | Should -BeTrue
    }

    It 'rejects an over-limit segment and counts required parts' {
        $value = 'A' * 12000
        Test-SegmentSize -Segments @($value) -MaxBytes 5000 | Should -BeFalse
        Get-RequiredPartCount -Value $value -MaxBytes 5000 | Should -Be 3
    }

    It 'counts UTF-8 bytes, not characters' {
        # Each CJK character is 3 bytes in UTF-8.
        Test-SegmentSize -Segments @('中文中文') -MaxBytes 10 | Should -BeFalse
        Test-SegmentSize -Segments @('中文中文') -MaxBytes 12 | Should -BeTrue
    }
}

Describe 'ConvertTo-SecretBulkJson deletion' {
    It 'emits null for stale segments to delete' {
        $json = ConvertTo-SecretBulkJson -Segments @('AAAA', 'BBBB') `
            -SecretNameTemplate 'CHATGPT_WEB_COOKIE_{0}' `
            -DeleteNames @('CHATGPT_WEB_COOKIE_3')
        $parsed = $json | ConvertFrom-Json
        $parsed.CHATGPT_WEB_COOKIE_1 | Should -Be 'AAAA'
        $parsed.PSObject.Properties.Name | Should -Contain 'CHATGPT_WEB_COOKIE_3'
        $parsed.CHATGPT_WEB_COOKIE_3 | Should -BeNullOrEmpty
    }
}

Describe 'Get-StaleGeneratedFile' {
    BeforeEach {
        $script:dir = Join-Path $TestDrive 'muse_cookies'
        New-Item -ItemType Directory -Path $script:dir -Force | Out-Null
        foreach ($name in 'cookie_muse_20261228-190000.txt',
                          'cookie_muse_20261228-193500.txt',
                          'cookie_muse_backup.txt',
                          'cookie_muse_notes.txt',
                          'cookie_chatgpt_20261228-190000.txt') {
            New-Item -ItemType File -Path (Join-Path $script:dir $name) -Force | Out-Null
        }
    }

    It 'only matches the tool timestamped naming scheme' {
        $keep = Join-Path $script:dir 'cookie_muse_20261228-193500.txt'
        $stale = @(Get-StaleGeneratedFile -Folder $script:dir `
            -FilePrefix 'cookie_muse' -KeepPath $keep)
        $stale.Count | Should -Be 1
        $stale[0].Name | Should -Be 'cookie_muse_20261228-190000.txt'
    }

    It 'never returns user-named files' {
        $stale = @(Get-StaleGeneratedFile -Folder $script:dir `
            -FilePrefix 'cookie_muse')
        $stale.Name | Should -Not -Contain 'cookie_muse_backup.txt'
        $stale.Name | Should -Not -Contain 'cookie_muse_notes.txt'
    }

It 'keeps the new file when -KeepPath is a relative path' {
        $relativeKeep = '.\muse_cookies\cookie_muse_20261228-193500.txt'
        $stale = @(Get-StaleGeneratedFile -Folder $script:dir `
            -FilePrefix 'cookie_muse' -KeepPath $relativeKeep)
        $stale.Count | Should -Be 1
        $stale[0].Name | Should -Be 'cookie_muse_20261228-190000.txt'
    }

    It 'returns nothing for a missing folder' {
        @(Get-StaleGeneratedFile -Folder (Join-Path $TestDrive 'nope') `
            -FilePrefix 'cookie_muse').Count | Should -Be 0
    }
}

Describe 'Wrangler delivery output protection' {
    BeforeEach {
        $script:originalPath = $env:PATH
        $script:fakeWranglerDir = Join-Path $TestDrive 'fake-wrangler'
        New-Item -ItemType Directory -Path $script:fakeWranglerDir -Force | Out-Null
        $env:PATH = $script:fakeWranglerDir + [IO.Path]::PathSeparator + $env:PATH
    }

    AfterEach {
        $env:PATH = $script:originalPath
    }

    It 'suppresses stdout and stderr on success' {
        $fake = Join-Path $script:fakeWranglerDir 'wrangler.cmd'
        @('@echo off', 'echo SYNTHETIC_STDOUT_MARKER', 'echo SYNTHETIC_STDERR_MARKER 1>&2', 'exit /b 0') |
            Set-Content -LiteralPath $fake -Encoding Ascii
        $result = @(Send-SecretsToWrangler -Json '{"TEST":"synthetic"}' -Worker 'test-worker' 2>&1)
        $result.Count | Should -Be 1
        ($result -join ' ') | Should -Not -Match 'SYNTHETIC_'
    }

    It 'returns only a safe error and exit code on failure' {
        $fake = Join-Path $script:fakeWranglerDir 'wrangler.cmd'
        @('@echo off', 'echo SYNTHETIC_STDOUT_MARKER', 'echo SYNTHETIC_STDERR_MARKER 1>&2', 'exit /b 7') |
            Set-Content -LiteralPath $fake -Encoding Ascii
        $caught = $null
        try {
            Send-SecretsToWrangler -Json '{"TEST":"synthetic"}' -Worker 'test-worker' | Out-Null
        }
        catch {
            $caught = $_.Exception.Message
        }
        $caught | Should -Match 'exit code 7'
        $caught | Should -Not -Match 'SYNTHETIC_'
    }
}

Describe 'Get-WranglerSyncPlan' {
    BeforeEach {
        $script:originalPath = $env:PATH
        $script:fakeWranglerDir = Join-Path $TestDrive 'fake-wrangler-plan'
        New-Item -ItemType Directory -Path $script:fakeWranglerDir -Force | Out-Null
        $env:PATH = $script:fakeWranglerDir + [IO.Path]::PathSeparator + $env:PATH
        $fake = Join-Path $script:fakeWranglerDir 'wrangler.cmd'
        @('@echo off',
          'if "%1"=="--version" (echo 4.97.0 & exit /b 0)',
          'if "%2"=="list" (echo [{"name":"ONLY_1"},{"name":"ONLY_2"},{"name":"ONLY_3"}] & exit /b 0)',
          'exit /b 0') |
            Set-Content -LiteralPath $fake -Encoding Ascii
    }

    AfterEach {
        $env:PATH = $script:originalPath
    }

    It 'names the stale segments a confirmed sync would delete' {
        $plan = Get-WranglerSyncPlan -Segments @('AAAA', 'BBBB') `
            -SecretNameTemplate 'ONLY_{0}' -Worker 'test-worker'
        $plan.UpdatedNames | Should -Be @('ONLY_1', 'ONLY_2')
        $plan.StaleNames | Should -Be @('ONLY_3')
        $plan.DeleteNames | Should -Be @('ONLY_3')
        $plan.StaleCheckFailed | Should -BeFalse
    }

    It 'rejects a bad Worker name before calling Wrangler' {
        { Get-WranglerSyncPlan -Segments @('AAAA') `
            -SecretNameTemplate 'ONLY_{0}' -Worker '-bad' } | Should -Throw
    }
}
