#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Tests of tools/Test-PragmelisScripts.ps1, the single control script of Pragmelis/pragmelis-scripts
# Each rule has its refusal case and its message names the rule.

BeforeAll {
    $script:Tool = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools/Test-PragmelisScripts.ps1'
    . $script:Tool
    $script:Frozen = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'fixtures/coordinates-frozen.json') -Raw | ConvertFrom-Json
    $script:Utf8 = [System.Text.UTF8Encoding]::new($false)
    # Real-looking coordinates, built here so that this published file never carries one in clear (FR-016 runs on tests/
    # too, with the fictitious values of the corpus admitted).
    $script:RealSite = 'fabrikam' + '.sharepoint.com'
    $script:RealTenant = 'fabrikam' + '.onmicrosoft.com'
    $script:NearFictitiousSite = 'https://contoso7' + '.sharepoint.com'   # close to an admitted fictitious name, not admitted itself
    $script:RealGuid = '0f1e2d3c-4b5a-6978' + '-8796-a5b4c3d2e1f0'
    $script:RealAudit = 'sps-20261204' + '-0a1b2c'

    # Git repositories of test, shared by the modes that read a repository.
    $script:Depot = Split-Path -Parent $PSScriptRoot
    $script:NoHooks = Join-Path $TestDrive 'no-hooks'
    New-Item -ItemType Directory -Force -Path $script:NoHooks | Out-Null

    function Invoke-TestGit {
        param([string]$Repo)
        $out = git -C $Repo @args 2>&1
        if ($LASTEXITCODE) { throw "git $($args -join ' ') failed: $out" }
        $out
    }
    function Set-TestFile {
        param([string]$Repo, [string]$Path, [string]$Text)
        $full = Join-Path $Repo $Path
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $full) | Out-Null
        [IO.File]::WriteAllBytes($full, $script:Utf8.GetBytes($Text))
    }
    function Get-TestScript {
        param([string]$Version, [string]$Extra = '')
        "#Requires -Version 7.4`n# Fixture script of the tests of the control: it does nothing.`n`$SpsScriptVersion = '$Version'`nWrite-Output `$SpsScriptVersion`n$Extra"
    }
    # The catalogue of sharepoint/, from the example of the contract, links derived and SHA-256 computed.
    function Set-TestCatalog {
        param([string]$Repo, [string]$FolderVersion = '1.0.0', [string]$Version = '1.0.0', [string]$PublishedIn, [scriptblock]$Change)
        if (-not $PublishedIn) { $PublishedIn = $FolderVersion }
        $c = Get-Content -LiteralPath (Join-Path $script:Depot 'contract/example/catalog.json') -Raw | ConvertFrom-Json -AsHashtable
        $c.folderVersion = $FolderVersion
        $e = $c.scripts[0]
        $e.version = $Version; $e.publishedIn = $PublishedIn
        $tag = "sharepoint/v$PublishedIn"; $site = 'https://github.com/Pragmelis/pragmelis-scripts'
        $e.download = "$site/releases/download/$tag/Invoke-SpsVersionLimits.ps1"
        $e.release = "$site/releases/tag/$tag"
        $e.documentation = "$site/blob/$tag/sharepoint/README.md#invoke-spsversionlimits"
        $e.sha256 = Get-PgsSha256 -Bytes ([IO.File]::ReadAllBytes((Join-Path $Repo 'sharepoint/Invoke-SpsVersionLimits.ps1')))
        if ($Change) { & $Change $c }
        Set-TestFile $Repo 'sharepoint/catalog.json' ((($c | ConvertTo-Json -Depth 20) -replace "`r`n", "`n") + "`n")
    }
    function Set-TestFolder {
        param([string]$Repo, [string]$Version = '1.0.0', [string]$FolderVersion = $Version, [string]$Extra = '', [scriptblock]$Change)
        Set-TestFile $Repo 'sharepoint/Invoke-SpsVersionLimits.ps1' (Get-TestScript $Version $Extra)
        Set-TestCatalog $Repo -FolderVersion $FolderVersion -Version $Version -Change $Change
    }
    # A repository whose branch 'base' carries the common part and, unless -FirstPublication, the folder
    # sharepoint/ published as sharepoint/v1.0.0.
    function New-TestRepo {
        param([string]$Name, [switch]$FirstPublication)
        $repo = Join-Path $TestDrive $Name
        git init -q $repo
        foreach ($kv in @(@('user.name', 'Test'), @('user.email', 'test@example.invalid'), @('core.autocrlf', 'false'),
                @('core.hooksPath', $script:NoHooks), @('commit.gpgsign', 'false'), @('tag.gpgsign', 'false'))) {
            Invoke-TestGit $repo config $kv[0] $kv[1] | Out-Null
        }
        Set-TestFile $repo '.gitattributes' "* -text`n"
        Set-TestFile $repo 'README.md' "Test repository of the control.`n"
        foreach ($f in 'contract/catalog.schema.json', 'contract/CATALOGUE.md') {
            Set-TestFile $repo $f ($script:Utf8.GetString([IO.File]::ReadAllBytes((Join-Path $script:Depot $f))))
        }
        if (-not $FirstPublication) {
            Set-TestFile $repo 'sharepoint/README.md' "# sharepoint`n`n## Invoke-SpsVersionLimits`n"
            Set-TestFile $repo 'sharepoint/solution.schema.json' ($script:Utf8.GetString([IO.File]::ReadAllBytes((Join-Path $script:Depot 'sharepoint/solution.schema.json'))))
            Set-TestFolder $repo
        }
        Invoke-TestGit $repo add -A | Out-Null
        Invoke-TestGit $repo commit -q -m base | Out-Null
        Invoke-TestGit $repo branch base | Out-Null
        if (-not $FirstPublication) { Invoke-TestGit $repo tag sharepoint/v1.0.0 | Out-Null }
        $repo
    }
    # A file put in the index only: on Windows the disk cannot hold two paths equal but for case.
    function Add-TestIndexFile {
        param([string]$Repo, [string]$Path, [string]$Text)
        $blob = Join-Path $TestDrive "blob-$([guid]::NewGuid()).txt"
        [IO.File]::WriteAllBytes($blob, $script:Utf8.GetBytes("$Text`n"))   # exact bytes: a pipe to git would add a CR
        $sha = Invoke-TestGit $Repo hash-object -w --no-filters $blob
        Invoke-TestGit $Repo update-index --add --cacheinfo "100644,$sha,$Path" | Out-Null
    }
    # One pull request: the change of the head, committed, then the check, read only.
    function Invoke-TestCase {
        param([string]$Name, [scriptblock]$Head, [scriptblock]$Index, [switch]$FirstPublication)
        $repo = New-TestRepo $Name -FirstPublication:$FirstPublication
        & $Head $repo
        Invoke-TestGit $repo add -A | Out-Null
        if ($Index) { & $Index $repo }
        Invoke-TestGit $repo commit -q -m head | Out-Null
        Invoke-PgsPullRequestCheck -Root $repo -BaseRef base -HeadRef HEAD
    }
    $script:N = 0
}

Describe 'Coordinate filter (FR-016)' {

    It 'refuses every string of the frozen list outside the fixtures: <_>' -ForEach @(
        (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'fixtures/coordinates-frozen.json') -Raw | ConvertFrom-Json).refused
    ) {
        @(Find-PgsCoordinate -Text $_).Count | Should -BeGreaterThan 0
    }

    It 'admits a template of an address or a tenant name: <_>' -ForEach @(
        (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'fixtures/coordinates-frozen.json') -Raw | ConvertFrom-Json).admitted
    ) {
        @(Find-PgsCoordinate -Text $_).Count | Should -Be 0
    }

    It 'refuses a name glued behind a placeholder: <_>' -ForEach @(
        ('{0}' + ('fabrikam' + '.sharepoint.com')), ('https://$tenant' + ('fabrikam' + '.sharepoint.com').Insert(0, '-x.')), ('{}' + ('fabrikam' + '.onmicrosoft.com'))
        ('{tenant}' + ('fabrikam' + '.sharepoint.com')), ('{' + ('fabrikam' + '.sharepoint.com')), ('see -' + ('fabrikam' + '.sharepoint.com'))
        ('https://$($t)' + ('fabrikam' + '.sharepoint.com')), ('report_' + ('fabrikam' + '.sharepoint.com')), ('export_' + ('fabrikam' + '.onmicrosoft.com'))
        ('fabrikam' + '.onmicrosoft.com_Sites.csv'), ('admin@fabrikam' + '.onmicrosoft.com_old'), ('fabrikam' + '.onmicrosoft.com2')
    ) {
        @(Find-PgsCoordinate -Text $_).Count | Should -BeGreaterThan 0
    }

    It 'admits a template written in PowerShell: <_>' -ForEach @(
        'https://$($tenant)-admin.sharepoint.com', '"$tenantName.onmicrosoft.com"', 'https://${tenant}-my.sharepoint.com', '{0}.sharepoint.com'
    ) {
        @(Find-PgsCoordinate -Text $_).Count | Should -Be 0
    }

    It 'masks a tenant found by two overlapping patterns, leaving no part of it (logs become public)' {
        $name = 'report_' + 'fabrikam' + '.mail.' + 'onmicrosoft.com'
        $finding = [pscustomobject]@{ Rule = 'FR-016'; Message = "the path sharepoint/$name.csv carries a tenant name." }
        $r = Protect-PgsResult ([pscustomobject]@{ Findings = @($finding); Notes = @("see $name") }) @()
        "$($r.Findings.Message) $($r.Notes)" | Should -Not -BeLike '*fabrikam*'
    }

    It 'names the kind of coordinate it found' {
        (Find-PgsCoordinate -Text "see https://$($script:RealSite)/sites/x")[0].Kind | Should -Be 'the address of a real tenant'
    }
}

Describe 'Published bytes (FR-016, FR-017)' {

    It 'passes a clean LF ASCII script' {
        $bytes = $script:Utf8.GetBytes("Write-Output 'ok'`n")
        @(Test-PgsPublishedFile -Path 'sharepoint/X.ps1' -Bytes $bytes -Ascii).Count | Should -Be 0
    }

    It 'refuses a carriage return, rule FR-017' {
        $f = @(Test-PgsPublishedFile -Path 'README.md' -Bytes $script:Utf8.GetBytes("a`r`nb`n"))
        $f.Rule | Should -Contain 'FR-017'
        ($f | Where-Object Rule -eq 'FR-017').Message | Should -BeLike '*README.md*carriage return*'
    }

    It 'refuses a byte outside ASCII in a script, rule FR-017' {
        $f = @(Test-PgsPublishedFile -Path 'sharepoint/X.ps1' -Bytes $script:Utf8.GetBytes("# $([char]0xE9)`n") -Ascii)
        $f.Rule | Should -Contain 'FR-017'
    }

    It 'admits a byte outside ASCII in a document (French text)' {
        @(Test-PgsPublishedFile -Path 'README.md' -Bytes $script:Utf8.GetBytes("V$([char]0xE9)rifier l'empreinte`n")).Count | Should -Be 0
    }

    It 'refuses a coordinate in a published file, rule FR-016, and names it' {
        $f = @(Test-PgsPublishedFile -Path 'sharepoint/README.md' -Bytes $script:Utf8.GetBytes("https://$($script:RealSite)`n"))
        $f.Rule | Should -Be 'FR-016'
        $f.Message | Should -BeLike '*sharepoint/README.md*line 1*'
        $f.Message | Should -Not -BeLike '*fabrikam*'
    }

    It 'admits the fictitious values of the corpus under tests/' {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'fixtures/coordinates-frozen.json'))
        @(Test-PgsPublishedFile -Path 'tests/fixtures/coordinates-frozen.json' -Bytes $bytes).Count | Should -Be 0
    }

    It 'refuses a value under tests/ that is not one of the fictitious ones: <_>' -ForEach @(
        'NearFictitiousSite', 'RealTenant', 'RealGuid', 'RealAudit'
    ) {
        $value = Get-Variable -Scope Script -Name $_ -ValueOnly
        $f = @(Test-PgsPublishedFile -Path 'tests/fixtures/x.json' -Bytes $script:Utf8.GetBytes("$value`n"))
        $f.Rule | Should -Be 'FR-016'
    }

    It 'refuses under tests/ a fictitious host chained to a real one' {
        $value = 'https://contoso.sharepoint.com.' + $script:RealSite
        $f = @(Test-PgsPublishedFile -Path 'tests/fixtures/x.json' -Bytes $script:Utf8.GetBytes("$value`n"))
        $f.Rule | Should -Contain 'FR-016'
    }

    It 'refuses a NUL byte (UTF-16 text would hide a coordinate from the filter), rule FR-017' {
        $bytes = [System.Text.Encoding]::Unicode.GetBytes("https://$($script:RealSite)`n")
        $f = @(Test-PgsPublishedFile -Path 'sharepoint/README.md' -Bytes $bytes)
        $f.Rule | Should -Be 'FR-017'
        $f.Message | Should -BeLike '*NUL*'
    }

    It 'refuses bytes that are not valid UTF-8, rule FR-017' {
        $f = @(Test-PgsPublishedFile -Path 'sharepoint/README.md' -Bytes ([byte[]](0x61, 0xC3, 0x28, 0x0A)))
        $f.Rule | Should -Be 'FR-017'
        $f.Message | Should -BeLike '*UTF-8*'
    }

    It 'refuses under tests/ a host made of fictitious labels that is not a value of the corpus: <_>' -ForEach @(
        ('c.c.mail' + '.onmicrosoft.com'), ('mail' + '.onmicrosoft.com'), ('https://mail' + '.sharepoint.com'), ('x-contoso-admin' + '.onmicrosoft.com')
    ) {
        $f = @(Test-PgsPublishedFile -Path 'tests/fixtures/x.json' -Bytes $script:Utf8.GetBytes("$_`n"))
        $f.Rule | Should -Contain 'FR-016'
    }

    It 'finds nothing in the files of this repository (the tree publishes no coordinate, scripts in ASCII)' {
        # The files git tracks, never .git itself: in the published repository the root of the tests is the clone.
        $root = Split-Path -Parent $PSScriptRoot
        $all = @(((git -C $root -c core.quotepath=false ls-files -z) -join '') -split [char]0 | Where-Object { $_ })
        $all.Count | Should -BeGreaterThan 10
        $found = foreach ($rel in $all) {
            Test-PgsPublishedFile -Path $rel -Bytes ([IO.File]::ReadAllBytes((Join-Path $root $rel))) -Ascii:($rel -match '\.ps[dm]?1$')
        }
        @($found | ForEach-Object { "$($_.Rule) $($_.Message)" }) | Should -BeNullOrEmpty
    }

    It 'refuses the fictitious values outside tests/' {
        $f = @(Test-PgsPublishedFile -Path 'sharepoint/README.md' -Bytes $script:Utf8.GetBytes("contoso.onmicrosoft.com`n"))
        $f.Rule | Should -Be 'FR-016'
    }
}

Describe 'Catalogue schema (FR-002, FR-013)' {

    BeforeAll {
        $root = Split-Path -Parent $PSScriptRoot
        $script:Schema = Get-Content -LiteralPath (Join-Path $root 'contract/catalog.schema.json') -Raw
        $script:SolutionSchema = Get-Content -LiteralPath (Join-Path $root 'sharepoint/solution.schema.json') -Raw
        $script:ExampleText = Get-Content -LiteralPath (Join-Path $root 'contract/example/catalog.json') -Raw
        # A copy of the example, changed by a script block, back to JSON.
        $script:Mutate = {
            param([scriptblock]$Change)
            $c = $script:ExampleText | ConvertFrom-Json -AsHashtable
            & $Change $c
            $c | ConvertTo-Json -Depth 20
        }
        $script:Check = {
            param([string]$Text, [switch]$NoSolutionSchema)
            $p = @{ CatalogText = $Text; SchemaText = $script:Schema }
            if (-not $NoSolutionSchema) { $p.SolutionSchemaText = $script:SolutionSchema }
            @(Test-PgsCatalogSchema @p)
        }
    }

    It 'passes the example of the contract' {
        & $script:Check $script:ExampleText | Should -HaveCount 0
    }

    It 'refuses a catalogue that is not JSON' {
        (& $script:Check '{ not json').Rule | Should -Be 'FR-013'
    }

    It 'refuses an unknown key in <Where>' -ForEach @(
        @{ Where = 'the envelope'; Change = { param($c) $c.extra = 1 } }
        @{ Where = 'a script entry'; Change = { param($c) $c.scripts[0].extra = 1 } }
        @{ Where = 'the requirements'; Change = { param($c) $c.scripts[0].requirements.extra = 1 } }
        @{ Where = 'a gesture'; Change = { param($c) $c.scripts[0].gestures[0].extra = 1 } }
        @{ Where = 'the solution of a script'; Change = { param($c) $c.scripts[0].solution.extra = 1 } }
        @{ Where = 'the solution of a gesture'; Change = { param($c) $c.scripts[0].gestures[2].solution.extra = 1 } }
    ) {
        $f = & $script:Check (& $script:Mutate $Change)
        $f.Count | Should -BeGreaterThan 0
        $f.Rule | Should -Contain 'FR-013'
    }

    It 'refuses a missing required field: <Field>' -ForEach @(
        @{ Field = 'folderVersion'; Change = { param($c) $c.Remove('folderVersion') } }
        @{ Field = 'sha256'; Change = { param($c) $c.scripts[0].Remove('sha256') } }
        @{ Field = 'summary'; Change = { param($c) $c.scripts[0].Remove('summary') } }
        @{ Field = 'publishedIn'; Change = { param($c) $c.scripts[0].Remove('publishedIn') } }
        @{ Field = 'risk'; Change = { param($c) $c.scripts[0].gestures[0].Remove('risk') } }
        @{ Field = 'gdap'; Change = { param($c) $c.scripts[0].requirements.Remove('gdap') } }
    ) {
        (& $script:Check (& $script:Mutate $Change)).Rule | Should -Contain 'FR-013'
    }

    It 'refuses a value out of its form: <Case>' -ForEach @(
        @{ Case = 'connection other than Interactive'; Change = { param($c) $c.scripts[0].requirements.connection = 'Certificate' } }
        @{ Case = 'confirm other than Medium or High'; Change = { param($c) $c.scripts[0].gestures[0].confirm = 'Low' } }
        @{ Case = 'sha256 in capitals'; Change = { param($c) $c.scripts[0].sha256 = $c.scripts[0].sha256.ToUpperInvariant() } }
        @{ Case = 'version not semver'; Change = { param($c) $c.scripts[0].version = '1.0' } }
        @{ Case = 'catalogVersion not MAJOR.MINOR'; Change = { param($c) $c.catalogVersion = '1' } }
        @{ Case = 'empty summary'; Change = { param($c) $c.scripts[0].summary = '' } }
        @{ Case = 'link out of the repository'; Change = { param($c) $c.scripts[0].download = 'https://github.com/Pragmelis/pragmelis-scripts-x/releases/download/sharepoint/v1.0.0/x.ps1' } }
        @{ Case = 'link with ..'; Change = { param($c) $c.scripts[0].documentation = 'https://github.com/Pragmelis/pragmelis-scripts/blob/sharepoint/v1.0.0/../../evil/README.md' } }
        @{ Case = 'link with a query'; Change = { param($c) $c.scripts[0].download += '?x=1' } }
        @{ Case = 'link with an escape'; Change = { param($c) $c.scripts[0].release = 'https://github.com/Pragmelis/pragmelis-scripts/releases/tag/sharepoint%2Fv1.0.0' } }
        @{ Case = 'link to another page of the repository'; Change = { param($c) $c.scripts[0].release = 'https://github.com/Pragmelis/pragmelis-scripts/settings/x' } }
        @{ Case = 'lever out of the list'; Change = { param($c) $c.scripts[0].solution.levers = @('l4') } }
        @{ Case = 'lever twice'; Change = { param($c) $c.scripts[0].solution.levers = @('L4', 'L4') } }
        @{ Case = 'read twice'; Change = { param($c) $c.scripts[0].solution.reads += $c.scripts[0].solution.reads[0] } }
        @{ Case = 'scenario twice'; Change = { param($c) $c.scripts[0].gestures[2].solution.scenarios = @('Standard', 'Standard') } }
        @{ Case = 'gesture solution without scenarios'; Change = { param($c) $c.scripts[0].gestures[2].solution = @{} } }
        @{ Case = 'link with a segment .'; Change = { param($c) $c.scripts[0].documentation = 'https://github.com/Pragmelis/pragmelis-scripts/blob/sharepoint/v1.0.0/sharepoint/./README.md' } }
        @{ Case = 'name twice'; Change = { param($c) $c.scripts = @($c.scripts[0], $c.scripts[0]) } }
        @{ Case = 'file twice, case ignored'; Change = { param($c) $second = $c.scripts[0].Clone(); $second.name = 'Other'; $second.file = $second.file.ToLowerInvariant(); $c.scripts = @($c.scripts[0], $second) } }
    ) {
        (& $script:Check (& $script:Mutate $Change)).Rule | Should -Contain 'FR-013'
    }

    It 'refuses a trailing line feed in <Field> (a JavaScript reader would refuse it)' -ForEach @(
        @{ Field = 'catalogVersion'; Change = { param($c) $c.catalogVersion += "`n" } }
        @{ Field = 'folder'; Change = { param($c) $c.folder += "`n" } }
        @{ Field = 'folderVersion'; Change = { param($c) $c.folderVersion += "`n" } }
        @{ Field = 'name'; Change = { param($c) $c.scripts[0].name += "`n" } }
        @{ Field = 'file'; Change = { param($c) $c.scripts[0].file += "`n" } }
        @{ Field = 'version'; Change = { param($c) $c.scripts[0].version += "`n" } }
        @{ Field = 'publishedIn'; Change = { param($c) $c.scripts[0].publishedIn += "`n" } }
        @{ Field = 'sha256'; Change = { param($c) $c.scripts[0].sha256 += "`n" } }
        @{ Field = 'download'; Change = { param($c) $c.scripts[0].download += "`n" } }
        @{ Field = 'powershell'; Change = { param($c) $c.scripts[0].requirements.powershell += "`n" } }
        @{ Field = 'gesture name'; Change = { param($c) $c.scripts[0].gestures[0].name += "`n" } }
        @{ Field = 'formatVersion'; Change = { param($c) $c.scripts[0].solution.reads[0].formatVersion += "`n" } }
    ) {
        (& $script:Check (& $script:Mutate $Change)).Rule | Should -Contain 'FR-013'
    }

    It 'refuses a catalogue checked against a schema that cannot be read: <_>' -ForEach @('{ "type": "object", ', '[]', '{"type":"nonsense"}') {
        $f = @(Test-PgsCatalogSchema -CatalogText $script:ExampleText -SchemaText $_ -SolutionSchemaText $script:SolutionSchema)
        $f.Rule | Should -Contain 'FR-013'
    }

    It 'admits gdap null (GDAP is not enough)' {
        & $script:Check (& $script:Mutate { param($c) $c.scripts[0].requirements.gdap = $null }) | Should -HaveCount 0
    }

    It 'refuses a solution object without the solution schema of its folder' {
        $f = & $script:Check $script:ExampleText -NoSolutionSchema
        $f.Rule | Should -Be 'FR-013'
        $f.Message | Should -BeLike '*solution.schema.json*'
    }

    It 'admits a catalogue without solution objects and without solution schema' {
        $text = & $script:Mutate { param($c) $c.scripts[0].Remove('solution'); $c.scripts[0].gestures[2].Remove('solution') }
        & $script:Check $text -NoSolutionSchema | Should -HaveCount 0
    }
}

Describe 'Reading rule of the consumer (FR-006, contract section 4, SC-002)' {

    BeforeAll {
        $ex = Join-Path (Split-Path -Parent $PSScriptRoot) 'contract/example'
        $script:Pages = (Get-Content -LiteralPath (Join-Path $ex 'releases.json') -Raw | ConvertFrom-Json).pages
        $script:Releases = @($script:Pages | ForEach-Object { $_ })
    }

    It 'reads more than one page of releases' {
        $script:Pages.Count | Should -BeGreaterThan 1
        $script:Releases.Count | Should -BeGreaterThan 100
    }

    It 'needs page 2: page 1 alone does not give the release kept for sharepoint' {
        Get-PgsLatestFolderRelease -Releases @($script:Pages[0]) -Folder 'sharepoint' | Should -Not -Be 'sharepoint/v1.10.0'
    }

    It 'keeps for <Folder> the release <Tag>' -ForEach @(
        $e = (Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'contract/example/releases.expected.json') -Raw | ConvertFrom-Json).expected
        $e.PSObject.Properties | ForEach-Object { @{ Folder = $_.Name; Tag = $_.Value } }
    ) {
        Get-PgsLatestFolderRelease -Releases $script:Releases -Folder $Folder | Should -Be $Tag
    }

    It 'ignores a draft, a pre-release, another folder with the same prefix, and a tag that is not semver' {
        $r = @(
            [pscustomobject]@{ tag_name = 'sharepoint/v1.0.0'; draft = $false; prerelease = $false }
            [pscustomobject]@{ tag_name = 'sharepoint/v3.0.0'; draft = $true; prerelease = $false }
            [pscustomobject]@{ tag_name = 'sharepoint/v2.0.0'; draft = $false; prerelease = $true }
            [pscustomobject]@{ tag_name = 'sharepointx/v4.0.0'; draft = $false; prerelease = $false }
            [pscustomobject]@{ tag_name = 'sharepoint/v5.0'; draft = $false; prerelease = $false }
        )
        Get-PgsLatestFolderRelease -Releases $r -Folder 'sharepoint' | Should -Be 'sharepoint/v1.0.0'
    }
}

Describe 'SHA-256 (FR-012)' {

    It 'gives the lowercase hex of the bytes' {
        Get-PgsSha256 -Bytes $script:Utf8.GetBytes('abc') | Should -BeExactly 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
    }
}

Describe 'Mode PullRequest (FR-005, FR-008, FR-012 to FR-020)' {

    It 'refuses <Case>, rule <Rule>, and names the rule' -ForEach @(
        @{ Case = 'refus-FR-012 a SHA-256 that is not the one of the bytes'; Rule = 'FR-012'; Head = { param($r) Set-TestFolder $r '1.1.0' -Change { param($c) $c.scripts[0].sha256 = '0' * 64 } } }
        @{ Case = 'refus-FR-013 an unknown key'; Rule = 'FR-013'; Head = { param($r) Set-TestFolder $r '1.1.0' -Change { param($c) $c.scripts[0].extra = 1 } } }
        @{ Case = 'refus-FR-013 a link out of the repository'; Rule = 'FR-013'; Head = { param($r) Set-TestFolder $r '1.1.0' -Change { param($c) $c.scripts[0].download = 'https://example.invalid/x.ps1' } } }
        @{ Case = 'refus-FR-013 a file out of its folder'; Rule = 'FR-013'; Head = { param($r) Set-TestFolder $r '1.1.0' -Change { param($c) $c.scripts[0].file = 'other/Invoke-SpsVersionLimits.ps1' } } }
        @{ Case = 'refus-FR-013 a script without entry'; Rule = 'FR-013'; Head = { param($r) Set-TestFolder $r '1.1.0'; Set-TestFile $r 'sharepoint/Invoke-SpsExtra.ps1' (Get-TestScript '1.0.0') } }
        @{ Case = 'refus-FR-014 published bytes changed'; Rule = 'FR-014'; Head = { param($r) Set-TestFile $r 'sharepoint/Invoke-SpsVersionLimits.ps1' (Get-TestScript '1.0.0' '# changed'); Set-TestCatalog $r -FolderVersion '1.0.1' -PublishedIn '1.0.0' } }
        @{ Case = 'refus-FR-014 published risk changed'; Rule = 'FR-014'; Head = { param($r) Set-TestCatalog $r -FolderVersion '1.0.1' -PublishedIn '1.0.0' -Change { param($c) $c.scripts[0].gestures[0].risk = 'Autre texte.' } } }
        @{ Case = 'refus-FR-014 published gdap changed'; Rule = 'FR-014'; Head = { param($r) Set-TestCatalog $r -FolderVersion '1.0.1' -PublishedIn '1.0.0' -Change { param($c) $c.scripts[0].requirements.gdap = $null } } }
        @{ Case = 'refus-FR-014 a version that goes back'; Rule = 'FR-014'; Head = { param($r) Set-TestFolder $r '0.9.0' -FolderVersion '1.1.0' } }
        @{ Case = 'refus-FR-014 a new entry not published in this folder version'; Rule = 'FR-014'; Head = { param($r) Set-TestFile $r 'sharepoint/Invoke-SpsVersionLimits.ps1' (Get-TestScript '1.1.0'); Set-TestCatalog $r -FolderVersion '1.1.0' -Version '1.1.0' -PublishedIn '1.0.5' } }
        @{ Case = 'refus-FR-005 a folder version not raised'; Rule = 'FR-005'; Head = { param($r) Set-TestFolder $r '1.1.0' -FolderVersion '1.0.0' } }
        @{ Case = 'refus-FR-005 a patch for a raised script'; Rule = 'FR-005'; Head = { param($r) Set-TestFolder $r '1.1.0' -FolderVersion '1.0.1' } }
        @{ Case = 'refus-FR-005 a header that is not the catalogue version'; Rule = 'FR-005'; Head = { param($r) Set-TestFile $r 'sharepoint/Invoke-SpsVersionLimits.ps1' (Get-TestScript '1.1.1'); Set-TestCatalog $r -FolderVersion '1.1.0' -Version '1.1.0' } }
        @{ Case = 'refus-FR-008 a link not derived from publishedIn'; Rule = 'FR-008'; Head = { param($r) Set-TestFolder $r '1.1.0' -Change { param($c) $c.scripts[0].release = 'https://github.com/Pragmelis/pragmelis-scripts/releases/tag/sharepoint/v1.0.0' } } }
        @{ Case = 'refus-FR-014 a catalogue removed'; Rule = 'FR-014'; Head = { param($r) Remove-Item -LiteralPath (Join-Path $r 'sharepoint/catalog.json') } }
        @{ Case = 'refus-FR-017 a root .gitattributes with another line'; Rule = 'FR-017'; Head = { param($r) Set-TestFile $r '.gitattributes' "* -text`n*.ps1 text eol=crlf`n" } }
        @{ Case = 'refus-FR-005 a solution schema changed in a PATCH'; Rule = 'FR-005'; Head = { param($r) Set-TestFile $r 'sharepoint/solution.schema.json' ((Get-Content -LiteralPath (Join-Path $r 'sharepoint/solution.schema.json') -Raw) -replace '"L1", ', ''); Set-TestCatalog $r -FolderVersion '1.0.1' -PublishedIn '1.0.0' } }
        @{ Case = 'refus-FR-015 a folder not in section 8 of the contract'; Rule = 'FR-015'; Head = { param($r) Set-TestFile $r 'other/catalog.json' "{}`n" } }
        @{ Case = 'refus-FR-016 a coordinate in a script'; Rule = 'FR-016'; Head = { param($r) Set-TestFolder $r '1.1.0' -Extra "# https://$($script:RealSite)" } }
        @{ Case = 'refus-FR-016 a coordinate in the catalogue'; Rule = 'FR-016'; Head = { param($r) Set-TestFolder $r '1.1.0' -Change { param($c) $c.scripts[0].summary = "Voir $($script:RealTenant)." } } }
        @{ Case = 'refus-FR-016 a coordinate in a README'; Rule = 'FR-016'; Head = { param($r) Set-TestFolder $r '1.1.0'; Set-TestFile $r 'sharepoint/README.md' "See $($script:RealGuid).`n" } }
        @{ Case = 'refus-FR-017 a carriage return'; Rule = 'FR-017'; Head = { param($r) Set-TestFolder $r '1.1.0'; Set-TestFile $r 'sharepoint/README.md' "a`r`nb`n" } }
        @{ Case = 'refus-FR-017 a byte outside ASCII in a script'; Rule = 'FR-017'; Head = { param($r) Set-TestFolder $r '1.1.0' -Extra "# $([char]0xE9)" } }
        @{ Case = 'refus-FR-017 a .gitattributes without * -text'; Rule = 'FR-017'; Head = { param($r) Set-TestFile $r '.gitattributes' "* text`n" } }
    ) {
        $script:N++
        $result = Invoke-TestCase "case$($script:N)" $Head $Index
        $result.Findings.Rule | Should -Contain $Rule
        ($result.Findings | Where-Object Rule -eq $Rule | Select-Object -First 1).Message | Should -Not -BeNullOrEmpty
    }

    It 'passes <Case>' -ForEach @(
        @{ Case = 'valide-minor (a script raised, MINOR)'; Head = { param($r) Set-TestFolder $r '1.1.0' } }
        @{ Case = 'valide-patch (documentation only, PATCH)'; Head = { param($r) Set-TestFile $r 'sharepoint/README.md' "# sharepoint`n`nMore.`n"; Set-TestCatalog $r -FolderVersion '1.0.1' -PublishedIn '1.0.0' } }
        @{ Case = 'valide-common (root only)'; Head = { param($r) Set-TestFile $r 'README.md' "Changed.`n" } }
    ) {
        $script:N++
        $result = Invoke-TestCase "case$($script:N)" $Head
        $result.Findings | Should -HaveCount 0
    }

    It 'passes valide-premiere-publication and says the immutability was not verified (FR-019)' {
        $result = Invoke-TestCase 'first' -FirstPublication {
            param($r)
            Set-TestFile $r 'sharepoint/README.md' "# sharepoint`n"
            Set-TestFile $r 'sharepoint/solution.schema.json' ($script:Utf8.GetString([IO.File]::ReadAllBytes((Join-Path $script:Depot 'sharepoint/solution.schema.json'))))
            Set-TestFolder $r
        }
        $result.Findings | Should -HaveCount 0
        $result.Notes | Should -Contain 'immutability of sharepoint/: no published release before, not verified (FR-019)'
    }

    It 'refuses a published version that comes back after a higher one, rule FR-014' {
        $repo = New-TestRepo 'pr-back'
        Set-TestFolder $repo '1.1.0'
        Invoke-TestGit $repo add -A | Out-Null; Invoke-TestGit $repo commit -q -m v110 | Out-Null
        Invoke-TestGit $repo tag sharepoint/v1.1.0 | Out-Null; Invoke-TestGit $repo branch -f base | Out-Null
        Set-TestFile $repo 'sharepoint/Invoke-SpsVersionLimits.ps1' (Get-TestScript '1.0.0')
        Set-TestCatalog $repo -FolderVersion '1.1.1' -Version '1.0.0' -PublishedIn '1.0.0'
        Invoke-TestGit $repo add -A | Out-Null; Invoke-TestGit $repo commit -q -m head | Out-Null
        (Invoke-PgsPullRequestCheck -Root $repo -BaseRef base -HeadRef HEAD).Findings.Rule | Should -Contain 'FR-014'
    }

    It 'needs a base: without one the command line refuses to run (no silent fall back on the head)' {
        $repo = New-TestRepo 'pr-nobase'
        pwsh -NoProfile -File $script:Tool -Mode PullRequest -Root $repo -HeadRef HEAD | Out-Null
        $LASTEXITCODE | Should -Not -Be 0
    }

    It 'refuses a coordinate in a path, and never copies a coordinate into a message (CI logs become public)' {
        $repo = New-TestRepo 'pr-pathcoord'
        Set-TestFolder $repo '1.1.0'; Set-TestFile $repo ('sharepoint/' + $script:RealTenant + '.md') "See $($script:RealSite).`n"
        Invoke-TestGit $repo add -A | Out-Null; Invoke-TestGit $repo commit -q -m head | Out-Null
        $f = @((Invoke-PgsPullRequestCheck -Root $repo -BaseRef base -HeadRef HEAD).Findings | Where-Object Rule -eq 'FR-016')
        $f.Count | Should -Be 2
        ($f.Message -join ' ') | Should -Not -BeLike '*fabrikam*'
        ($f.Message -join ' ') | Should -BeLike '*line 1*'
    }

    It 'never copies a coordinate carried by <Case>' -ForEach @(
        @{ Case = 'a link of the catalogue'; Head = { param($r) Set-TestFolder $r '1.1.0' -Change { param($c) $c.scripts[0].documentation = 'https://github.com/Pragmelis/pragmelis-scripts/blob/' + $script:RealTenant + '/x' } } }
        @{ Case = 'a top-level folder'; Head = { param($r) Set-TestFile $r "$($script:RealTenant)/catalog.json" "{}`n" } }
        @{ Case = 'a script without entry'; Head = { param($r) Set-TestFile $r "sharepoint/Get-$($script:RealTenant).ps1" "# x`n" } }
    ) {
        $repo = New-TestRepo "pr-mask-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        Set-TestFolder $repo '1.1.0'
        if ($Head) { & $Head $repo }
        Invoke-TestGit $repo add -A | Out-Null
        if ($Index) { & $Index $repo }
        Invoke-TestGit $repo commit -q -m head | Out-Null
        $r = Invoke-PgsPullRequestCheck -Root $repo -BaseRef base -HeadRef HEAD
        @($r.Findings).Count | Should -BeGreaterThan 0
        (@($r.Findings.Message) + @($r.Notes)) -join ' ' | Should -Not -BeLike '*fabrikam*'
    }

    It 'refuses a check that could not run (unknown base), rule FR-019' {
        $repo = New-TestRepo 'nobase'
        $result = Invoke-PgsPullRequestCheck -Root $repo -BaseRef 'no-such-ref' -HeadRef HEAD
        $result.Findings.Rule | Should -Contain 'FR-019'
    }

    It 'writes nothing in the repository (FR-020)' {
        $repo = New-TestRepo 'readonly'
        Set-TestFolder $repo '1.1.0'
        Invoke-TestGit $repo add -A | Out-Null
        Invoke-TestGit $repo commit -q -m head | Out-Null
        $before = (Invoke-TestGit $repo for-each-ref) + (Invoke-TestGit $repo status --porcelain --ignored) + (Invoke-TestGit $repo stash list)
        Invoke-PgsPullRequestCheck -Root $repo -BaseRef base -HeadRef HEAD | Out-Null
        $after = (Invoke-TestGit $repo for-each-ref) + (Invoke-TestGit $repo status --porcelain --ignored) + (Invoke-TestGit $repo stash list)
        ($after -join "`n") | Should -BeExactly ($before -join "`n")
    }

    It 'exits 1 on a finding and 0 on a valid request, from the command line (FR-018)' {
        $bad = New-TestRepo 'cli-bad'
        Set-TestFolder $bad '1.1.0' -Change { param($c) $c.scripts[0].sha256 = '0' * 64 }
        Invoke-TestGit $bad add -A | Out-Null; Invoke-TestGit $bad commit -q -m head | Out-Null
        $good = New-TestRepo 'cli-good'
        Set-TestFolder $good '1.1.0'
        Invoke-TestGit $good add -A | Out-Null; Invoke-TestGit $good commit -q -m head | Out-Null
        $out = pwsh -NoProfile -File $script:Tool -Mode PullRequest -Root $bad -BaseRef base -HeadRef HEAD
        $LASTEXITCODE | Should -Be 1
        ($out -join "`n") | Should -BeLike '*FR-012*'
        pwsh -NoProfile -File $script:Tool -Mode PullRequest -Root $good -BaseRef base -HeadRef HEAD | Out-Null
        $LASTEXITCODE | Should -Be 0
    }
}

Describe 'Mode Release (FR-022, FR-023)' {

    BeforeAll {
        # The assets of a release as the catalogue of its tag says, then changed by a script block.
        function Set-TestAssets {
            param([string]$Repo, [string]$Tag, [string]$Directory, [scriptblock]$Change, [string]$Folder = $Tag.Split('/')[0])
            $folder = $Folder
            $tree = Get-PgsTree -Root $Repo -Ref $Tag
            [IO.File]::WriteAllBytes((Join-Path $Directory 'catalog.json'), (Get-PgsBlob $Repo $tree.Files["$folder/catalog.json"].Sha))
            $catalog = Get-Content -LiteralPath (Join-Path $Directory 'catalog.json') -Raw | ConvertFrom-Json
            foreach ($e in $catalog.scripts) {
                $leaf = Split-Path -Leaf $e.file
                $bytes = Get-PgsBlob $Repo $tree.Files[$e.file].Sha
                [IO.File]::WriteAllBytes((Join-Path $Directory $leaf), $bytes)
            }
            if ($Change) { & $Change $Directory }
        }
        function Invoke-TestRelease {
            param([string]$Name, [string]$Tag = 'sharepoint/v1.0.0', [scriptblock]$Change, [bool]$Draft = $true, [switch]$DropTag)
            $repo = New-TestRepo $Name
            $script:SavedTo = $null
            $target = Invoke-TestGit $repo rev-parse "$Tag^{commit}"
            Mock Get-PgsRelease { [pscustomobject]@{ tagName = $Tag; isDraft = $Draft; isPrerelease = $false; targetCommitish = $target } }
            Mock Save-PgsReleaseAsset { $script:SavedTo = $Directory; Set-TestAssets -Repo $repo -Tag $target -Folder 'sharepoint' -Directory $Directory -Change $Change }
            if ($DropTag) { Invoke-TestGit $repo tag -d $Tag | Out-Null }
            Invoke-PgsReleaseCheck -Root $repo -Tag $Tag
        }
    }

    It 'passes assets equal to the catalogue of the tag, says the state of the release, and removes its folder' {
        $r = Invoke-TestRelease 'rel-ok'
        $r.Findings | Should -HaveCount 0
        $r.State | Should -BeLike '*draft*'
        $script:SavedTo | Should -BeLike '*pgs-release-*'
        Test-Path -LiteralPath $script:SavedTo | Should -BeFalse
    }

    It 'refuses <Case>, rule <Rule>' -ForEach @(
        @{ Case = 'an asset replaced'; Rule = 'FR-023'; Like = '*Invoke-SpsVersionLimits.ps1*'; Change = { param($d) [IO.File]::WriteAllText((Join-Path $d 'Invoke-SpsVersionLimits.ps1'), "other`n") } }
        @{ Case = 'an asset missing'; Rule = 'FR-023'; Like = '*catalog.json*'; Change = { param($d) Remove-Item -LiteralPath (Join-Path $d 'catalog.json') } }
        @{ Case = 'an asset named in another case'; Rule = 'FR-023'; Like = '*Invoke-SpsVersionLimits.ps1*'; Change = { param($d) Rename-Item -LiteralPath (Join-Path $d 'Invoke-SpsVersionLimits.ps1') -NewName 'invoke-spsversionlimits.ps1' } }
        @{ Case = 'an asset too many'; Rule = 'FR-023'; Like = '*extra.txt*'; Change = { param($d) [IO.File]::WriteAllText((Join-Path $d 'extra.txt'), "x`n") } }
    ) {
        $r = Invoke-TestRelease "rel-$($Case.Replace(' ', '-'))" -Change $Change
        $r.Findings.Rule | Should -Contain $Rule
        ($r.Findings | Where-Object Rule -eq $Rule).Message | Should -BeLike $Like
    }

    It 'passes a published release with an annotated tag' {
        $repo = New-TestRepo 'rel-published'
        Invoke-TestGit $repo tag -d sharepoint/v1.0.0 | Out-Null
        Invoke-TestGit $repo tag -a sharepoint/v1.0.0 -m 'sharepoint 1.0.0' | Out-Null
        $tagSha = Invoke-TestGit $repo rev-parse sharepoint/v1.0.0
        $commit = Invoke-TestGit $repo rev-parse 'sharepoint/v1.0.0^{commit}'
        Mock Get-PgsRelease { [pscustomobject]@{ tagName = 'sharepoint/v1.0.0'; isDraft = $false; isPrerelease = $false; targetCommitish = 'master' } }
        Mock Save-PgsReleaseAsset { Set-TestAssets -Repo $repo -Tag $commit -Folder 'sharepoint' -Directory $Directory }
        $r = Invoke-PgsReleaseCheck -Root $repo -Tag 'sharepoint/v1.0.0'
        $r.Findings | Should -HaveCount 0
        $r.State | Should -BeLike '*published*'
    }

    It 'checks a draft, whose tag does not exist yet, at the commit it targets' {
        $r = Invoke-TestRelease 'rel-draft-notag' -DropTag
        $r.Findings | Should -HaveCount 0
    }

    It 'refuses a draft that targets a branch and not a commit, rule FR-019' {
        $repo = New-TestRepo 'rel-draft-branch'
        Mock Get-PgsRelease { [pscustomobject]@{ tagName = 'sharepoint/v1.0.0'; isDraft = $true; isPrerelease = $false; targetCommitish = 'master' } }
        (Invoke-PgsReleaseCheck -Root $repo -Tag 'sharepoint/v1.0.0').Findings.Rule | Should -Be @('FR-019')
    }

    It 'never copies the target of a draft into a message' {
        $repo = New-TestRepo 'rel-draft-named'
        Mock Get-PgsRelease { [pscustomobject]@{ tagName = 'sharepoint/v1.0.0'; isDraft = $true; isPrerelease = $false; targetCommitish = "for-$($script:RealTenant)" } }
        (Invoke-PgsReleaseCheck -Root $repo -Tag 'sharepoint/v1.0.0').Findings.Message -join ' ' | Should -Not -BeLike '*fabrikam*'
    }

    It 'refuses a tag out of the form <folder>/vX.Y.Z, rule FR-022' {
        $repo = New-TestRepo 'rel-badtag'
        (Invoke-PgsReleaseCheck -Root $repo -Tag 'sharepoint-v1.0.0').Findings.Rule | Should -Contain 'FR-022'
    }

    It 'refuses a tag whose catalogue says another folder version, rule FR-022' {
        $repo = New-TestRepo 'rel-badversion'
        Invoke-TestGit $repo tag sharepoint/v1.1.0 | Out-Null
        $sha = Invoke-TestGit $repo rev-parse HEAD
        Mock Get-PgsRelease { [pscustomobject]@{ tagName = 'sharepoint/v1.1.0'; isDraft = $false; isPrerelease = $false; targetCommitish = 'master' } }
        Mock Save-PgsReleaseAsset { Set-TestAssets -Repo $repo -Tag 'sharepoint/v1.1.0' -Directory $Directory }
        $r = Invoke-PgsReleaseCheck -Root $repo -Tag 'sharepoint/v1.1.0'
        @($r.Findings | Where-Object Rule -eq 'FR-022').Message | Should -BeLike '*folderVersion*'
        $r.State | Should -BeLike '*published*'
    }
}

Describe 'Mode History (FR-030)' {

    BeforeAll {
        $script:DenyList = Join-Path $TestDrive 'deny-list.txt'
        [IO.File]::WriteAllText($script:DenyList, "# names of clients, out of any repository`nNorthwind Traders`n")
        function New-TestHistory {
            param([string]$Name, [scriptblock]$Change, [string]$Message = 'change')
            $repo = New-TestRepo $Name
            if ($Change) { & $Change $repo }
            Invoke-TestGit $repo add -A | Out-Null
            Invoke-TestGit $repo commit -q --allow-empty -m $Message | Out-Null
            # The coordinate leaves the tree: only the history keeps it.
            Set-TestFile $repo 'README.md' "Test repository of the control.`n"
            Invoke-TestGit $repo add -A | Out-Null
            Invoke-TestGit $repo commit -q --allow-empty -m clean | Out-Null
            $repo
        }
        function Test-NoName { param($r) ($r.Findings.Message -join ' ') | Should -Not -BeLike '*orthwind*' }
    }

    It 'passes a clean history and says client names were not verified without a deny list' {
        $r = Invoke-PgsHistoryCheck -Root (New-TestHistory 'hist-clean')
        $r.Findings | Should -HaveCount 0
        $r.Notes | Should -Contain 'client names: no deny list given, not verified (FR-019)'
    }

    It 'refuses a coordinate in a file of an old commit, and names the commit' {
        $repo = New-TestHistory 'hist-file' { param($r) Set-TestFile $r 'README.md' "See $($script:RealSite).`n" }
        $r = Invoke-PgsHistoryCheck -Root $repo
        $r.Findings.Rule | Should -Contain 'FR-030'
        $sha = (Invoke-TestGit $repo rev-parse --short HEAD~1)
        ($r.Findings | Where-Object Rule -eq 'FR-030').Message | Should -BeLike "*README.md*$sha*"
    }

    It 'refuses a coordinate in a commit message only' {
        $repo = New-TestHistory 'hist-msg' -Message "fix for $($script:RealTenant)"
        $r = Invoke-PgsHistoryCheck -Root $repo
        ($r.Findings | Where-Object Rule -eq 'FR-030').Message | Should -BeLike '*message of commit*'
    }

    It 'refuses a name of the deny list in a message, names the commit and never copies the name' {
        $repo = New-TestHistory 'hist-deny' -Message 'tuning for northwind traders'
        $r = Invoke-PgsHistoryCheck -Root $repo -DenyListPath $script:DenyList
        $f = @($r.Findings | Where-Object Rule -eq 'FR-030')
        $f.Count | Should -BeGreaterThan 0
        ($f.Message -join ' ') | Should -Not -BeLike '*orthwind*'
        ($f.Message -join ' ') | Should -BeLike '*line 2 of the deny list*'
    }

    It 'refuses a deny list that lives in the tree of the repository, before reading it' {
        $repo = New-TestHistory 'hist-inside'
        $inside = Join-Path $repo 'names.txt'
        [IO.File]::WriteAllText($inside, "Northwind Traders`n")
        Mock Get-Content { throw 'read' } -ParameterFilter { $LiteralPath -eq $inside }
        $r = Invoke-PgsHistoryCheck -Root $repo -DenyListPath $inside
        @($r.Findings | Where-Object Rule -eq 'FR-030').Message | Should -Be @('the deny list lies inside a repository: refused before reading it; keep it out of any repository.')
    }

    It 'refuses a deny list that lives in another repository' {
        $other = New-TestRepo 'hist-other-repo'
        $list = Join-Path $other 'names.txt'
        [IO.File]::WriteAllText($list, "Northwind Traders`n")
        (Invoke-PgsHistoryCheck -Root (New-TestHistory 'hist-other') -DenyListPath $list).Findings.Rule | Should -Contain 'FR-030'
    }

    It 'refuses a deny list without any name, rule FR-019' {
        $list = Join-Path $TestDrive 'empty-list.txt'
        [IO.File]::WriteAllText($list, "# nothing yet`n`n")
        (Invoke-PgsHistoryCheck -Root (New-TestHistory 'hist-emptylist') -DenyListPath $list).Findings.Rule | Should -Contain 'FR-019'
    }

    It 'refuses a shallow clone, rule FR-019' {
        $repo = New-TestHistory 'hist-deep'
        $shallow = Join-Path $TestDrive 'hist-shallow'
        git clone -q --depth 1 ('file:///' + ($repo -replace '\\', '/')) $shallow 2>&1 | Out-Null
        (Invoke-PgsHistoryCheck -Root $shallow).Findings.Rule | Should -Contain 'FR-019'
    }

    It 'says the blobs it cannot read as text are not verified' {
        $repo = New-TestHistory 'hist-binary' { param($r) [IO.File]::WriteAllBytes((Join-Path $r 'export.bin'), [byte[]](0x1f, 0x8b, 0, 1, 2, 0xff)) }
        $r = Invoke-PgsHistoryCheck -Root $repo
        ($r.Notes -join ' ') | Should -BeLike '*export.bin*not verified*'
    }

    It 'refuses <Case>' -ForEach @(
        @{ Case = 'a coordinate in a path renamed since'; Change = { param($r) Set-TestFile $r ('exports/' + $script:RealTenant + '_Sites.csv') "clean`n"; Invoke-TestGit $r add -A | Out-Null; Invoke-TestGit $r commit -q -m add | Out-Null; Invoke-TestGit $r mv ('exports/' + $script:RealTenant + '_Sites.csv') 'exports/sites.csv' | Out-Null } }
        @{ Case = 'a coordinate in a path of a tree reached only by a tag'; Change = { param($r) Add-TestIndexFile $r ('only/' + $script:RealTenant + '.txt') 'unique 7f3a'; $t = Invoke-TestGit $r write-tree; Invoke-TestGit $r tag treetag $t | Out-Null; Invoke-TestGit $r rm -q --cached ('only/' + $script:RealTenant + '.txt') | Out-Null } }
        @{ Case = 'a coordinate in a name of a tree reached only by a tag, its blob shared'; Change = { param($r) Add-TestIndexFile $r ('kept/' + $script:RealTenant + '.md') 'Test repository of the control.'; $t = Invoke-TestGit $r write-tree; Invoke-TestGit $r tag sharedtree $t | Out-Null; Invoke-TestGit $r rm -q --cached ('kept/' + $script:RealTenant + '.md') | Out-Null } }
        @{ Case = 'a coordinate in a path after a newline'; Change = { param($r) $b = Join-Path $TestDrive "b-$([guid]::NewGuid())"; [IO.File]::WriteAllText($b, "Test repository of the control.`n"); $sha = Invoke-TestGit $r hash-object -w --no-filters $b; Invoke-TestGit $r -c core.protectNTFS=false update-index --add --cacheinfo "100644,$sha,x`n$($script:RealTenant).txt" | Out-Null; Invoke-TestGit $r commit -q -m nl | Out-Null } }   # a path pushed from Linux
        @{ Case = 'a coordinate in a path after a record separator'; Change = { param($r) $b = Join-Path $TestDrive "b-$([guid]::NewGuid())"; [IO.File]::WriteAllText($b, "Test repository of the control.`n"); $sha = Invoke-TestGit $r hash-object -w --no-filters $b; Invoke-TestGit $r -c core.protectNTFS=false update-index --add --cacheinfo "100644,$sha,x$([char]0x1e)$($script:RealTenant).txt" | Out-Null; Invoke-TestGit $r commit -q -m sep | Out-Null } }   # a path pushed from Linux
        @{ Case = 'a coordinate after a record separator in a commit message'; Change = { param($r) Invoke-TestGit $r commit -q --allow-empty -m "a$([char]0x1e)b for $($script:RealTenant)" | Out-Null } }
        @{ Case = 'a coordinate in the path of a clean file'; Change = { param($r) Set-TestFile $r ('exports/' + $script:RealTenant + '_Sites.csv') "clean`n" } }
        @{ Case = 'a coordinate in a blob reached only by a tag'; Change = { param($r) $b = Join-Path $TestDrive "blob-$([guid]::NewGuid())"; [IO.File]::WriteAllText($b, "See $($script:RealSite)`n"); $sha = Invoke-TestGit $r hash-object -w --no-filters $b; Invoke-TestGit $r tag blobtag $sha | Out-Null } }
        @{ Case = 'a coordinate in the address of an author'; Change = { param($r) Invoke-TestGit $r -c "user.email=admin@$($script:RealTenant)" commit -q --allow-empty -m author | Out-Null } }
        @{ Case = 'a coordinate in a file in UTF-16BE'; Change = { param($r) [IO.File]::WriteAllBytes((Join-Path $r 'notes.txt'), [Text.Encoding]::BigEndianUnicode.GetBytes("See $($script:RealSite)`n")) } }
    ) {
        (Invoke-PgsHistoryCheck -Root (New-TestHistory "hist-$([guid]::NewGuid().ToString('N').Substring(0, 8))" $Change)).Findings.Rule | Should -Contain 'FR-030'
    }

    It 'refuses a name of the deny list in a path, and never copies the name' {
        $repo = New-TestHistory 'hist-deny-path' { param($r) Set-TestFile $r 'clients/Northwind Traders/notes.md' "clean`n" }
        $r = Invoke-PgsHistoryCheck -Root $repo -DenyListPath $script:DenyList
        (@($r.Findings | Where-Object Rule -eq 'FR-030').Message -join '|') | Should -BeLike '*a name in tree *'
        Test-NoName $r
    }

    It 'admits the fictitious values of the corpus in a file under tests/ of an old commit' {
        $repo = New-TestHistory 'hist-fixture' { param($r) Set-TestFile $r 'tests/fixtures/x.json' ('contoso' + '.sharepoint.com' + "`n") }
        (Invoke-PgsHistoryCheck -Root $repo).Findings | Should -HaveCount 0
    }

}

Describe 'Base documentation and workflow of the repository (FR-029, FR-032)' {

    It 'carries the root files and the README of each folder' {
        foreach ($f in 'README.md', 'CONTRIBUTING.md', 'SECURITY.md', 'LICENSE', '.gitattributes', 'sharepoint/README.md') {
            Test-Path -LiteralPath (Join-Path $script:Depot $f) | Should -BeTrue -Because $f
        }
    }

    It 'tells to check the fingerprint before Unblock-File, never the reverse' {
        $readme = Get-Content -LiteralPath (Join-Path $script:Depot 'README.md') -Raw
        $hash = $readme.IndexOf('Get-FileHash')
        $hash | Should -BeGreaterThan -1
        $readme.IndexOf('Unblock-File') | Should -BeGreaterThan $hash
    }

    It 'runs the workflow on pull_request only, read only, without secret, actions pinned to a SHA' {
        $yml = Get-Content -LiteralPath (Join-Path $script:Depot '.github/workflows/check.yml') -Raw
        $yml | Should -Match '(?m)^on:\s*\n\s+pull_request:'
        $yml | Should -Not -Match 'pull_request_target'
        $yml | Should -Not -Match 'secrets\.'
        $yml | Should -Not -Match ':\s*write'
        $yml | Should -Match '(?m)^permissions:\s*\n\s+contents:\s*read\s*$'
        foreach ($u in [regex]::Matches($yml, '(?m)uses:\s*(\S+)')) { $u.Groups[1].Value | Should -Match '@[0-9a-f]{40}$' }
    }
}
