#Requires -Version 7.4
<#
.SYNOPSIS
    The single control of Pragmelis/pragmelis-scripts: checks a pull request, a release or the whole history against
    the catalogue contract (contract/CATALOGUE.md).

.DESCRIPTION
    Read only, in every mode: the tool never commits, tags, publishes nor changes a setting.

    It catches the mistakes of those who write here (only Pragmelis does: no outside pull request is merged). A trap
    set on purpose is for the review before each merge, not for this tool.

      PullRequest  catalogues against the schema, SHA-256 recomputed from the bytes, published entries unchanged
                   against every published release of the folder, folder version raised, links derived, no
                   coordinate, LF line ends, ASCII scripts, root .gitattributes kept.
      Release      the assets of a release equal the catalogue at its tag.
      History      no coordinate nor client name in any file, path or commit message of the repository.

    Each finding names its rule (FR-0nn) and says in words what it refuses. A check that could not run says so: it never
    counts as passed. The exit code is 1 when there is a finding, 0 otherwise.

    The coordinate filter, the LF and ASCII rule and the SHA-256 come from the tool that built the first catalogue of
    Pragmelis. This copy is the reference for this repository.

.PARAMETER Mode
    PullRequest, Release or History.

.PARAMETER Root
    The clone to check. Every file is read from git objects at -HeadRef, never from the working tree.

.PARAMETER BaseRef
    The base of the pull request, required in mode PullRequest: a catalogue the request removes is read there.

.PARAMETER HeadRef
    The head of the pull request (default HEAD).

.EXAMPLE
    pwsh -File tools/Test-PragmelisScripts.ps1 -Mode PullRequest -Root . -BaseRef origin/main -HeadRef HEAD
#>
[CmdletBinding()]
param(
    [ValidateSet('PullRequest', 'Release', 'History')]
    [string]$Mode,
    # The clone of the repository, read through git objects only: the files of the head are never read from the disk.
    [string]$Root = '.',
    # Mode PullRequest: the base of the pull request.
    [string]$BaseRef,
    [string]$HeadRef = 'HEAD',
    # Mode Release: the tag of the release, <folder>/vX.Y.Z.
    [string]$Tag,
    # Mode Release: the repository on GitHub, read through gh.
    [string]$Repository = 'Pragmelis/pragmelis-scripts',
    # Mode History, on a workstation only: a list of client names, one per line, kept out of any repository.
    [string]$DenyListPath
)

$ErrorActionPreference = 'Stop'
$script:PgsUtf8 = [System.Text.UTF8Encoding]::new($false)
# Decoding that throws on invalid bytes: a file the filter cannot read as UTF-8 is refused, never read loosely.
$script:PgsStrictUtf8 = [System.Text.UTF8Encoding]::new($false, $true)

# ---------------------------------------------------------------------------------------------------------------------
# Common: findings, SHA-256, coordinates
# ---------------------------------------------------------------------------------------------------------------------

function New-PgsFinding {
    param([Parameter(Mandatory)] [string]$Rule, [Parameter(Mandatory)] [string]$Message)
    [pscustomobject]@{ Rule = $Rule; Message = $Message }
}

function Get-PgsSha256 {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]]$Bytes)
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}

# Lookarounds instead of \b: an underscore is a word character, so tenant_<guid> would slip through \b. A name preceded
# by {, }, $ or a dash is a template ('https://{0}-admin.sharepoint.com', '$tenant.onmicrosoft.com'), not a tenant. No end
# boundary: '.sharepoint.comx' or '.onmicrosoft.com_old' is refused too.
$script:PgsCoordinatePatterns = [ordered]@{
    'an identifier (GUID)'         = '(?i)(?<![0-9a-f])[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}(?![0-9a-f])'
    'a tenant name'                = '(?i)(?<![\w{}$-])[a-z0-9-]+(\.[a-z0-9-]+)*\.onmicrosoft\.(com|us|de|cn)'
    'the address of a real tenant' = '(?i)(?<![\w{}$-])[a-z0-9][a-z0-9-]*(\.[a-z0-9-]+)*\.sharepoint\.(com|us|de|cn)'
    'the id of an audit'           = '(?i)(?<![a-z0-9])sps-\d{8}-[0-9a-f]{6}(?![0-9a-f])'
    # A name glued behind a brace, a placeholder, an underscore or a lone dash ('{0}', '{', 'report_' or ' -' then a
    # name, then the suffix) would pass the two patterns above as a template. The placeholder is atomic: '$tenant' is
    # not given back, so '$tenant' followed by '.onmicrosoft.com' stays a template; a dash behind '}', ')' or a word
    # character is the dash of a template ('{0}-admin', '$($t)-admin', '$tenant-admin').
    'a tenant behind a placeholder' = '(?i)(?>\{[^{}\s]*\}|\$\{?\w+\}?|[{}$_]|(?<![})\w])-)[a-z0-9][a-z0-9-]*(\.[a-z0-9-]+)*\.(onmicrosoft|sharepoint)\.(com|us|de|cn)'
}

function Find-PgsCoordinate {
    # Every match of every pattern, with its kind.
    param([Parameter(Mandatory)] [AllowEmptyString()] [string]$Text)
    foreach ($kind in $script:PgsCoordinatePatterns.Keys) {
        foreach ($m in [regex]::Matches($Text, $script:PgsCoordinatePatterns[$kind])) {
            [pscustomobject]@{ Kind = $kind; Value = $m.Value; Line = ($Text.Substring(0, $m.Index) -split "`n").Count }
        }
    }
}

# The fictitious values of the test corpus, exactly: nothing else is admitted, even under tests/. Built by concatenation,
# so that this published file carries none of them in clear.
$script:PgsFictitious = @(
    @('1contoso', 'c', 'contoso', 'contoso-admin', 'contoso-my') | ForEach-Object { $_ + '.sharepoint.com' }
    'contoso' + '.sharepoint.us'
    @('-contoso', 'contoso', 'contoso.mail', 'x-contoso') | ForEach-Object { $_ + '.onmicrosoft.com' }
    '12345678' + '90ab4cde8f01234567890abc'
    'sps-20000101' + '-abcdef'
)

function Test-PgsFictitiousCoordinate {
    # True when the coordinate is one of the fictitious values of the corpus, admitted under tests/ only.
    param([Parameter(Mandatory)] $Coordinate)
    $v = $Coordinate.Value.ToLowerInvariant()
    if ($Coordinate.Kind -eq 'an identifier (GUID)') { $v = $v -replace '-', '' }
    $v -cin $script:PgsFictitious
}

function Test-PgsPublishedFile {
    # Findings for one file as published: LF line ends, ASCII for a script, no coordinate (fictitious ones admitted
    # under tests/ only, where the corpus of the control lives).
    param(
        [Parameter(Mandatory)] [string]$Path,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]]$Bytes,
        [switch]$Ascii
    )
    if ($Bytes -contains [byte]0) {
        New-PgsFinding -Rule 'FR-017' -Message "$Path has a NUL byte (UTF-16 or binary): published files are UTF-8 text, read by the filter as such."
        return
    }
    try { $text = $script:PgsStrictUtf8.GetString($Bytes) }
    catch {
        New-PgsFinding -Rule 'FR-017' -Message "$Path is not valid UTF-8: published files are UTF-8 text, read by the filter as such."
        return
    }
    if ($Bytes -contains [byte]13) {
        New-PgsFinding -Rule 'FR-017' -Message "$Path has a carriage return: published files keep LF line ends."
    }
    if ($Ascii -and @($Bytes | Where-Object { $_ -gt 127 } | Select-Object -First 1).Count) {
        New-PgsFinding -Rule 'FR-017' -Message "$Path has a byte outside ASCII: a script is published in ASCII, its bytes the same everywhere."
    }
    # tests/ is in the common part (no solution folder touches it): the corpus of the control lives there.
    $inTests = $Path -clike 'tests/*'
    foreach ($c in Find-PgsCoordinate -Text $text) {
        if ($inTests -and (Test-PgsFictitiousCoordinate -Coordinate $c)) { continue }
        # The value is never copied: the log of a check becomes public with the repository.
        New-PgsFinding -Rule 'FR-016' -Message "$Path carries $($c.Kind) on line $($c.Line): no tenant nor client in a published file."
    }
}

# ---------------------------------------------------------------------------------------------------------------------
# Catalogue: schema
# ---------------------------------------------------------------------------------------------------------------------

function Test-PgsJsonAgainst {
    # Findings of Test-Json for one document against one schema text, under one rule.
    param([string]$Json, [string]$SchemaText, [string]$SchemaName, [string]$Label)
    $errs = $null
    # Test-Json gives $true for a schema it cannot read, with the reason in its errors: success needs both.
    try { $ok = Test-Json -Json $Json -Schema $SchemaText -ErrorAction SilentlyContinue -ErrorVariable errs }
    catch { $ok = $false; $errs = @($_) }
    if ($ok -and -not $errs) { return }
    $details = @($errs | ForEach-Object { $_.Exception.Message } | Select-Object -Unique)
    if (-not $details.Count) { $details = @('no detail given by Test-Json') }
    foreach ($d in $details) { New-PgsFinding -Rule 'FR-013' -Message "$($Label): refused by $($SchemaName): $d" }
}

function Test-PgsCatalogSchema {
    # The catalogue against the common schema, then its solution objects, gathered as { scripts, gestures }, against the
    # solution schema of its folder (contract/CATALOGUE.md, section 3). A solution object without that schema is refused.
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string]$CatalogText,
        [Parameter(Mandatory)] [string]$SchemaText,
        [string]$SolutionSchemaText,
        [string]$Label = 'the catalogue'
    )
    try { $catalog = $CatalogText | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { New-PgsFinding -Rule 'FR-013' -Message "$Label is not JSON: $($_.Exception.Message)"; return }
    if ($catalog -isnot [System.Collections.IDictionary]) { New-PgsFinding -Rule 'FR-013' -Message "$Label is not a JSON object."; return }

    Test-PgsJsonAgainst -Json $CatalogText -SchemaText $SchemaText -SchemaName 'catalog.schema.json' -Label $Label

    $scripts = [System.Collections.Generic.List[object]]::new()
    $gestures = [System.Collections.Generic.List[object]]::new()
    foreach ($s in @($catalog['scripts'])) {
        if ($s -isnot [System.Collections.IDictionary]) { continue }
        if ($s.Contains('solution')) { $scripts.Add($s['solution']) }
        foreach ($g in @($s['gestures'])) {
            if ($g -is [System.Collections.IDictionary] -and $g.Contains('solution')) { $gestures.Add($g['solution']) }
        }
    }
    # What the schema cannot say: one entry per name and per file, case ignored (a clone on Windows ignores it).
    foreach ($field in 'name', 'file') {
        $values = @($catalog['scripts'] | Where-Object { $_ -is [System.Collections.IDictionary] } | ForEach-Object { [string]$_[$field] })
        foreach ($dup in @($values | Group-Object | Where-Object Count -gt 1)) {
            New-PgsFinding -Rule 'FR-013' -Message "$Label lists the $field '$($dup.Name)' more than once (case ignored)."
        }
    }
    if (-not ($scripts.Count + $gestures.Count)) { return }
    if (-not $SolutionSchemaText) {
        New-PgsFinding -Rule 'FR-013' -Message "$Label carries solution objects, but its folder has no solution.schema.json."
        return
    }
    $gathered = [ordered]@{ scripts = @($scripts); gestures = @($gestures) } | ConvertTo-Json -Depth 20
    Test-PgsJsonAgainst -Json $gathered -SchemaText $SolutionSchemaText -SchemaName 'solution.schema.json' -Label "the solution objects of $Label"
}

# ---------------------------------------------------------------------------------------------------------------------
# Releases and tags of a folder
# ---------------------------------------------------------------------------------------------------------------------

function ConvertTo-PgsFolderVersion {
    # The version of a tag <folder>/vX.Y.Z, or $null when the tag is not of that folder or not X.Y.Z.
    param([Parameter(Mandatory)] [string]$Tag, [Parameter(Mandatory)] [string]$Folder)
    $m = [regex]::Match($Tag, '^' + [regex]::Escape($Folder) + '/v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$')
    if (-not $m.Success) { return $null }
    [version]::new([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value)
}

function Get-PgsLatestFolderRelease {
    # The reading rule of the contract (section 4): among the releases of every page, those of the folder, neither draft
    # nor pre-release, the highest semantic version. $null when there is none.
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]]$Releases, [Parameter(Mandatory)] [string]$Folder)
    $best = $null; $bestVersion = $null
    foreach ($r in $Releases) {
        if ($r.draft -or $r.prerelease) { continue }
        $v = ConvertTo-PgsFolderVersion -Tag ([string]$r.tag_name) -Folder $Folder
        if ($null -ne $v -and ($null -eq $bestVersion -or $v -gt $bestVersion)) { $best = [string]$r.tag_name; $bestVersion = $v }
    }
    $best
}

# ---------------------------------------------------------------------------------------------------------------------
# Git, read only
# ---------------------------------------------------------------------------------------------------------------------

$script:PgsRepository = 'https://github.com/Pragmelis/pragmelis-scripts'

function Invoke-PgsProcess {
    # The bytes of the standard output of one command that only reads (git, gh); throws on a non-zero exit.
    param([Parameter(Mandatory)] [string]$File, [Parameter(Mandatory)] [string[]]$Arguments)
    $psi = [System.Diagnostics.ProcessStartInfo]::new($File)
    foreach ($a in $Arguments) { $psi.ArgumentList.Add($a) }
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $err = $p.StandardError.ReadToEndAsync()
    $ms = [IO.MemoryStream]::new()
    $p.StandardOutput.BaseStream.CopyTo($ms)
    $p.WaitForExit()
    if ($p.ExitCode) { throw "$File $($Arguments -join ' ') failed ($($p.ExitCode)): $($err.Result.Trim())" }
    , $ms.ToArray()
}

function Invoke-PgsGit {
    param([Parameter(Mandatory)] [string]$Root, [Parameter(Mandatory)] [string[]]$Arguments)
    , (Invoke-PgsProcess -File 'git' -Arguments (@('-C', $Root, '-c', 'core.quotepath=false') + $Arguments))
}

function Get-PgsTree {
    # The files of a commit: path -> { Mode, Sha }.
    param([Parameter(Mandatory)] [string]$Root, [Parameter(Mandatory)] [string]$Ref)
    $commit = $script:PgsUtf8.GetString((Invoke-PgsGit $Root @('rev-parse', '--verify', '--end-of-options', "$Ref^{commit}"))).Trim()
    # Ordinal keys: two paths equal but for case are two files, each checked (a clone on Windows would mix them).
    $tree = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    foreach ($line in $script:PgsUtf8.GetString((Invoke-PgsGit $Root @('ls-tree', '-r', '-z', '--full-tree', $commit))).Split([char]0)) {
        if (-not $line) { continue }
        $m = [regex]::Match($line, '^(\d+) (\w+) ([0-9a-f]+)\t(.+)$')
        if (-not $m.Success) { throw "unexpected line of git ls-tree: '$line'" }
        $tree[$m.Groups[4].Value] = [pscustomobject]@{ Mode = $m.Groups[1].Value; Sha = $m.Groups[3].Value }
    }
    [pscustomobject]@{ Commit = $commit; Files = $tree }
}

function Get-PgsBlob {
    param([Parameter(Mandatory)] [string]$Root, [Parameter(Mandatory)] [string]$Sha)
    , (Invoke-PgsGit $Root @('cat-file', 'blob', $Sha))
}

function Get-PgsFolderTag {
    # The tags <folder>/vX.Y.Z of the repository, highest version last.
    param([Parameter(Mandatory)] [string]$Root, [Parameter(Mandatory)] [string]$Folder)
    $names = $script:PgsUtf8.GetString((Invoke-PgsGit $Root @('tag', '--list', "$Folder/v*"))) -split "`n"
    @($names | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object {
            $v = ConvertTo-PgsFolderVersion -Tag $_ -Folder $Folder
            if ($null -ne $v) { [pscustomobject]@{ Tag = $_; Version = $v } }
        } | Sort-Object Version)
}

function ConvertTo-PgsCanonicalJson {
    # One text per value, keys sorted at every level: two entries are equal when their texts are.
    param($Value)
    function ConvertTo-PgsSorted($v) {
        if ($v -is [System.Collections.IDictionary]) {
            $o = [ordered]@{}
            foreach ($k in @($v.Keys | Sort-Object -CaseSensitive)) { $o[$k] = ConvertTo-PgsSorted $v[$k] }
            return $o
        }
        if ($v -is [System.Collections.IList]) { return , @($v | ForEach-Object { ConvertTo-PgsSorted $_ }) }
        $v
    }
    ConvertTo-PgsSorted $Value | ConvertTo-Json -Depth 30 -Compress
}

function Get-PgsScriptVersion {
    # The version a script declares: one top-level assignment of a literal string to $<Prefix>ScriptVersion.
    param([Parameter(Mandatory)] [string]$Text)
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$errors)
    if ($errors) { return $null }
    $found = @(foreach ($st in @($ast.EndBlock.Statements)) {
            if ($st -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $st.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
                $st.Left.VariablePath.UserPath -match '^\w*ScriptVersion$' -and
                $st.Right.Expression -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                $st.Right.Expression.Value
            }
        })
    if ($found.Count -eq 1) { $found[0] }
}

# ---------------------------------------------------------------------------------------------------------------------
# Mode PullRequest
# ---------------------------------------------------------------------------------------------------------------------

function Get-PgsChangeLevel {
    # 3 for a MAJOR, 2 for a MINOR, 1 for a PATCH, from one version to a higher one.
    param([version]$From, [version]$To)
    if ($To.Major -gt $From.Major) { 3 } elseif ($To.Minor -gt $From.Minor) { 2 } else { 1 }
}

function Test-PgsFolderCatalog {
    # The rules of one solution folder at the head: schema, entries, SHA-256, versions, links, immutability.
    param($Root, $Folder, $Head, $Findings, $Notes)
    $read = { param($path) if ($Head.Files.Contains($path)) { $script:PgsUtf8.GetString((Get-PgsBlob $Root $Head.Files[$path].Sha)) } }
    $text = & $read "$Folder/catalog.json"
    $schema = & $read 'contract/catalog.schema.json'
    if (-not $schema) {
        $Findings.Add((New-PgsFinding -Rule 'FR-013' -Message "contract/catalog.schema.json is missing: $Folder/catalog.json cannot be checked."))
        return
    }
    $solution = & $read "$Folder/solution.schema.json"
    $schemaFindings = @(Test-PgsCatalogSchema -CatalogText $text -SchemaText $schema -SolutionSchemaText $solution -Label "$Folder/catalog.json")
    foreach ($f in $schemaFindings) { $Findings.Add($f) }
    if ($schemaFindings.Count) { return }   # the rules below read the form the schema guarantees

    $catalog = $text | ConvertFrom-Json -AsHashtable
    if ($catalog.folder -cne $Folder) { $Findings.Add((New-PgsFinding -Rule 'FR-013' -Message "$Folder/catalog.json names the folder '$($catalog.folder)', not '$Folder'.")) }
    $entries = @($catalog.scripts)
    foreach ($path in @($Head.Files.Keys | Where-Object { $_ -clike "$Folder/*.ps1" })) {
        if ($path -cnotin @($entries | ForEach-Object { $_.file })) {
            $Findings.Add((New-PgsFinding -Rule 'FR-013' -Message "$path is a script of $Folder/ without entry in its catalogue."))
        }
    }

    foreach ($e in $entries) {
        $label = "$Folder/catalog.json, $($e.name) $($e.version)"
        if (-not $e.file.StartsWith("$Folder/", [StringComparison]::Ordinal) -or -not $Head.Files.Contains($e.file)) {
            $Findings.Add((New-PgsFinding -Rule 'FR-013' -Message "$($label): the file '$($e.file)' is not a file of $Folder/."))
            continue
        }
        $leaf = $e.file.Substring($e.file.LastIndexOf('/') + 1)
        if ([IO.Path]::GetFileNameWithoutExtension($leaf) -cne $e.name) {
            $Findings.Add((New-PgsFinding -Rule 'FR-013' -Message "$($label): the name is not the one of its file '$leaf'."))
        }
        $bytes = Get-PgsBlob $Root $Head.Files[$e.file].Sha
        $sha = Get-PgsSha256 -Bytes $bytes
        if ($sha -cne $e.sha256) {
            $Findings.Add((New-PgsFinding -Rule 'FR-012' -Message "$($label): sha256 '$($e.sha256)', but the bytes of $($e.file) give '$sha'."))
        }
        if ($e.file -like '*.ps1') {
            $declared = Get-PgsScriptVersion -Text $script:PgsUtf8.GetString($bytes)
            if ($declared -cne $e.version) {
                $Findings.Add((New-PgsFinding -Rule 'FR-005' -Message "$($label): the header of $($e.file) declares the version '$declared' (one top-level `$<Prefix>ScriptVersion), not $($e.version)."))
            }
        }
        $tag = "$Folder/v$($e.publishedIn)"
        foreach ($link in @(
                @{ Field = 'download'; Expected = "$script:PgsRepository/releases/download/$tag/$leaf"; Exact = $true }
                @{ Field = 'release'; Expected = "$script:PgsRepository/releases/tag/$tag"; Exact = $true }
                @{ Field = 'documentation'; Expected = "$script:PgsRepository/blob/$tag/$Folder/"; Exact = $false })) {
            $value = [string]$e[$link.Field]
            $ok = if ($link.Exact) { $value -ceq $link.Expected } else { $value.StartsWith($link.Expected, [StringComparison]::Ordinal) }
            if (-not $ok) {
                $Findings.Add((New-PgsFinding -Rule 'FR-008' -Message "$($label): $($link.Field) '$value' does not derive from publishedIn ($(if ($link.Exact) { 'expected' } else { 'expected to start with' }) '$($link.Expected)')."))
            }
        }
    }

    # Immutability and folder version, against every published tag of the folder (git only: a draft has no tag).
    $tags = @(Get-PgsFolderTag -Root $Root -Folder $Folder)
    if (-not $tags.Count) {
        $Notes.Add("immutability of $($Folder)/: no published release before, not verified (FR-019)")
        foreach ($e in $entries) {
            if ($e.publishedIn -cne $catalog.folderVersion) {
                $Findings.Add((New-PgsFinding -Rule 'FR-014' -Message "$Folder/catalog.json, $($e.name) $($e.version): publishedIn $($e.publishedIn), but no release published it; expected $($catalog.folderVersion)."))
            }
        }
        return
    }
    $published = @{}   # "name version" -> canonical text
    $highest = @{}     # name -> highest published version
    $latest = $tags[-1]
    $latestNames = @()
    $latestMajor = $null
    foreach ($t in $tags) {
        try { $old = $script:PgsUtf8.GetString((Invoke-PgsGit $Root @('cat-file', 'blob', "$($t.Tag):$Folder/catalog.json"))) | ConvertFrom-Json -AsHashtable }
        catch { $Notes.Add("immutability against $($t.Tag): its catalogue cannot be read, not verified (FR-019)"); continue }
        foreach ($o in @($old.scripts)) {
            $published["$($o.name) $($o.version)"] = ConvertTo-PgsCanonicalJson $o
            if (-not $highest.Contains($o.name) -or [version]$o.version -gt $highest[$o.name]) { $highest[$o.name] = [version]$o.version }
        }
        if ($t -eq $latest) { $latestNames = @($old.scripts | ForEach-Object { $_.name }); $latestMajor = ([string]$old.catalogVersion).Split('.')[0] }
    }
    $required = 1
    foreach ($e in $entries) {
        $key = "$($e.name) $($e.version)"
        if ($highest.Contains($e.name) -and [version]$e.version -lt $highest[$e.name]) {
            $Findings.Add((New-PgsFinding -Rule 'FR-014' -Message "$Folder/catalog.json, $($key): goes back under the published version $($highest[$e.name])."))
        }
        if ($published.Contains($key)) {
            if ((ConvertTo-PgsCanonicalJson $e) -cne $published[$key]) {
                $Findings.Add((New-PgsFinding -Rule 'FR-014' -Message "$Folder/catalog.json, $($key): a published entry changed; a change needs a new version of the script."))
            }
            if ($e.name -cnotin $latestNames) { $required = [Math]::Max($required, 2) }   # a script back in the folder
            continue
        }
        if ($e.publishedIn -cne $catalog.folderVersion) {
            $Findings.Add((New-PgsFinding -Rule 'FR-014' -Message "$Folder/catalog.json, $($key): a new version, publishedIn $($e.publishedIn), expected $($catalog.folderVersion)."))
        }
        $required = [Math]::Max($required, 2)
    }
    if (@($latestNames | Where-Object { $_ -cnotin @($entries | ForEach-Object { $_.name }) }).Count) { $required = 3 }
    if ($null -ne $latestMajor -and ([string]$catalog.catalogVersion).Split('.')[0] -ne $latestMajor) { $required = 3 }

    $atTag = Get-PgsTree -Root $Root -Ref $latest.Tag
    $mine = { param($tree) ($tree.Files.Keys | Where-Object { $_.StartsWith("$Folder/", [StringComparison]::Ordinal) } | Sort-Object -CaseSensitive | ForEach-Object { "$_ $($tree.Files[$_].Sha)" }) -join "`n" }
    $changed = (& $mine $Head) -cne (& $mine $atTag)
    $schemaPath = "$Folder/solution.schema.json"
    if (($Head.Files[$schemaPath].Sha) -cne ($atTag.Files[$schemaPath].Sha)) {
        $required = [Math]::Max($required, 2)
        $Notes.Add("$schemaPath changed since $($latest.Tag): a removal, a renaming or a changed meaning needs a MAJOR; read by the reviewer, not verified (FR-019)")
    }
    $fv = [version]$catalog.folderVersion
    if ($fv -lt $latest.Version) {
        $Findings.Add((New-PgsFinding -Rule 'FR-005' -Message "$Folder/catalog.json: folderVersion $fv goes back under the published $($latest.Tag)."))
    }
    elseif ($fv -eq $latest.Version) {
        if ($changed) { $Findings.Add((New-PgsFinding -Rule 'FR-005' -Message "$($Folder)/ changed since $($latest.Tag), but folderVersion stays $fv.")) }
    }
    elseif ((Get-PgsChangeLevel -From $latest.Version -To $fv) -lt $required) {
        $kind = @{ 1 = 'PATCH'; 2 = 'MINOR'; 3 = 'MAJOR' }
        $Findings.Add((New-PgsFinding -Rule 'FR-005' -Message "$Folder/catalog.json: from $($latest.Version) to $fv is a $($kind[(Get-PgsChangeLevel -From $latest.Version -To $fv)]); the change needs a $($kind[$required])."))
    }
}

function Invoke-PgsPullRequestCheck {
    # Every rule of a pull request. Returns { Findings, Notes }; read only: git objects, no write.
    param([Parameter(Mandatory)] [string]$Root, [Parameter(Mandatory)] [string]$BaseRef, [string]$HeadRef = 'HEAD')
    $findings = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    try {
        $head = Get-PgsTree -Root $Root -Ref $HeadRef
        $base = Get-PgsTree -Root $Root -Ref $BaseRef
        # Files: no coordinate in a path, then the bytes (LF, ASCII scripts, no coordinate).
        foreach ($path in $head.Files.Keys) {
            foreach ($f in @(Test-PgsText -Text $path -Where "the path $path" -Path $path)) { $f.Rule = 'FR-016'; $findings.Add($f) }
            $bytes = Get-PgsBlob $Root $head.Files[$path].Sha
            foreach ($f in @(Test-PgsPublishedFile -Path $path -Bytes $bytes -Ascii:($path -match '\.ps[dm]?1$'))) { $findings.Add($f) }
        }
        # The root .gitattributes keeps the single rule '* -text': another could convert the bytes of a clone.
        $attributes = if ($head.Files.Contains('.gitattributes')) { $script:PgsUtf8.GetString((Get-PgsBlob $Root $head.Files['.gitattributes'].Sha)) } else { '' }
        $rules = @($attributes -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
        if ($rules.Count -ne 1 -or $rules[0] -cne '* -text') {
            $findings.Add((New-PgsFinding -Rule 'FR-017' -Message ".gitattributes must hold the single rule '* -text': git could convert line ends, and a SHA-256 would no longer match."))
        }

        # Solution folders: a top-level folder with a catalog.json; each one is a line of section 8 of the contract.
        $folders = @($head.Files.Keys | Where-Object { $_ -match '^[^/]+/catalog\.json$' } | ForEach-Object { $_.Split('/')[0] })
        $sections = if ($head.Files.Contains('contract/CATALOGUE.md')) { $script:PgsUtf8.GetString((Get-PgsBlob $Root $head.Files['contract/CATALOGUE.md'].Sha)) } else { '' }
        foreach ($folder in $folders) {
            if ($sections -notmatch ('(?m)^\| `' + [regex]::Escape($folder) + '/` \|')) {
                $findings.Add((New-PgsFinding -Rule 'FR-015' -Message "$($folder)/ is not a folder of section 8 of contract/CATALOGUE.md: its line is added there first."))
            }
        }

        foreach ($gone in @($base.Files.Keys | Where-Object { $_ -match '^[^/]+/catalog\.json$' -and -not $head.Files.Contains($_) })) {
            $findings.Add((New-PgsFinding -Rule 'FR-014' -Message "$gone is removed: a solution folder keeps its catalogue (a script leaves it by a MAJOR of the folder)."))
        }
        foreach ($folder in $folders) { Test-PgsFolderCatalog -Root $Root -Folder $folder -Head $head -Findings $findings -Notes $notes }
    }
    catch {
        $findings.Add((New-PgsFinding -Rule 'FR-019' -Message "the check could not run, nothing is verified: $($_.Exception.Message)"))
    }
    Protect-PgsResult ([pscustomobject]@{ Findings = @($findings); Notes = @($notes) }) @()
}

# ---------------------------------------------------------------------------------------------------------------------
# Mode Release
# ---------------------------------------------------------------------------------------------------------------------

function Get-PgsRelease {
    param([string]$Tag, [string]$Repository)
    $script:PgsUtf8.GetString((Invoke-PgsProcess -File 'gh' -Arguments @('release', 'view', $Tag, '-R', $Repository, '--json', 'tagName,isDraft,isPrerelease,targetCommitish'))) | ConvertFrom-Json
}

function Save-PgsReleaseAsset {
    param([string]$Tag, [string]$Repository, [string]$Directory)
    Invoke-PgsProcess -File 'gh' -Arguments @('release', 'download', $Tag, '-R', $Repository, '--dir', $Directory) | Out-Null
}

function Invoke-PgsReleaseCheck {
    # The assets of a release (draft or published) against the catalogue at its tag: one asset per script, plus the
    # catalogue, byte for byte. Read only: the assets go to a temporary folder removed in any case.
    param([Parameter(Mandatory)] [string]$Root, [Parameter(Mandatory)] [string]$Tag, [string]$Repository = 'Pragmelis/pragmelis-scripts')
    $findings = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    $state = $null
    try {
        $folder = ([regex]::Match($Tag, '^([a-z][a-z0-9-]*)/v')).Groups[1].Value
        $version = if ($folder) { ConvertTo-PgsFolderVersion -Tag $Tag -Folder $folder }
        if ($null -eq $version) {
            $findings.Add((New-PgsFinding -Rule 'FR-022' -Message "the tag '$Tag' is not <folder>/vX.Y.Z."))
            throw [System.OperationCanceledException]::new()
        }
        $release = Get-PgsRelease -Tag $Tag -Repository $Repository
        $state = "release $($Tag): $(if ($release.isDraft) { 'draft' } else { 'published' })$(if ($release.isPrerelease) { ', pre-release' })"
        if ($release.isDraft) {
            # GitHub creates the tag at publication only: a draft names its commit.
            if ($release.targetCommitish -cnotmatch '^[0-9a-f]{40,64}$') { throw 'the draft does not target a full commit SHA: create it with --target <full sha>' }
            $ref = $release.targetCommitish
        }
        else { $ref = $script:PgsUtf8.GetString((Invoke-PgsGit $Root @('rev-parse', "$Tag^{commit}"))).Trim() }   # tags fetched just before
        $tree = Get-PgsTree -Root $Root -Ref $ref
        if (-not $tree.Files.Contains("$folder/catalog.json")) { throw "$folder/catalog.json is not at $Tag" }
        $catalogBytes = Get-PgsBlob $Root $tree.Files["$folder/catalog.json"].Sha
        $catalog = $script:PgsUtf8.GetString($catalogBytes) | ConvertFrom-Json -AsHashtable
        if ($catalog.folderVersion -cne "$version") {
            $findings.Add((New-PgsFinding -Rule 'FR-022' -Message "the catalogue at $Tag says folderVersion $($catalog.folderVersion), not $version."))
        }
        # Ordinal names: GitHub serves an asset under its exact name.
        $expected = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
        $expected['catalog.json'] = Get-PgsSha256 -Bytes $catalogBytes
        foreach ($e in @($catalog.scripts)) { $expected[$e.file.Substring($e.file.LastIndexOf('/') + 1)] = $e.sha256 }
        $dir = Join-Path ([IO.Path]::GetTempPath()) "pgs-release-$([guid]::NewGuid())"
        try {
            New-Item -ItemType Directory -Path $dir | Out-Null
            Save-PgsReleaseAsset -Tag $Tag -Repository $Repository -Directory $dir
            $got = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
            foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Force)) { $got[$f.Name] = Get-PgsSha256 -Bytes ([IO.File]::ReadAllBytes($f.FullName)) }
            foreach ($name in @($expected.Keys | Sort-Object)) {
                if (-not $got.ContainsKey($name)) { $findings.Add((New-PgsFinding -Rule 'FR-023' -Message "$($Tag): the asset $name is missing.")) }
                elseif ($got[$name] -cne $expected[$name]) { $findings.Add((New-PgsFinding -Rule 'FR-023' -Message "$($Tag): the asset $name has the SHA-256 $($got[$name]); the catalogue at the tag says $($expected[$name]).")) }
            }
            foreach ($name in @($got.Keys | Where-Object { -not $expected.ContainsKey($_) } | Sort-Object)) {
                $findings.Add((New-PgsFinding -Rule 'FR-023' -Message "$($Tag): the asset $name is not in the catalogue."))
            }
        }
        finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    catch [System.OperationCanceledException] { }   # the tag is refused: nothing else to read
    catch { $findings.Add((New-PgsFinding -Rule 'FR-019' -Message "the check could not run, nothing is verified: $($_.Exception.Message)")) }
    Protect-PgsResult ([pscustomobject]@{ Findings = @($findings); Notes = @($notes); State = $state }) @()
}

# ---------------------------------------------------------------------------------------------------------------------
# Mode History
# ---------------------------------------------------------------------------------------------------------------------

function Read-PgsDenyList {
    # The names of the list, with their line number; nothing and a finding when the list lives in any repository
    # (git resolves links and junctions), or holds no name.
    param([string]$Path, $Findings)
    $dir = Split-Path -Parent ([IO.Path]::GetFullPath($Path))
    $inside = try { 'true' -cin @($script:PgsUtf8.GetString((Invoke-PgsProcess -File 'git' -Arguments @('-C', $dir, 'rev-parse', '--is-inside-work-tree', '--is-inside-git-dir'))) -split '\s+') } catch { $false }
    if ($inside) {
        $Findings.Add((New-PgsFinding -Rule 'FR-030' -Message 'the deny list lies inside a repository: refused before reading it; keep it out of any repository.'))
        return
    }
    $n = 0
    $names = @(foreach ($line in @(Get-Content -LiteralPath $Path -Encoding utf8)) {
        $n++
        if ($line.Trim() -and -not $line.Trim().StartsWith('#')) { [pscustomobject]@{ Line = $n; Pattern = '(?i)(?<![\p{L}\p{N}])' + [regex]::Escape($line.Trim()) + '(?![\p{L}\p{N}])' } }
    })
    if (-not $names.Count) { $Findings.Add((New-PgsFinding -Rule 'FR-019' -Message 'the deny list holds no name: client names are not verified.')) }
    $names
}

function Test-PgsText {
    # Findings for one text: coordinates (fictitious ones admitted under tests/ only), names of the list by their line.
    # Protect-PgsResult masks whatever a place name carries.
    param([string]$Text, [string]$Where, [string]$Path, $Names)
    $Names = @($Names | Where-Object { $_.Pattern })
    foreach ($c in Find-PgsCoordinate -Text $Text) {
        if ($Path -clike 'tests/*' -and (Test-PgsFictitiousCoordinate -Coordinate $c)) { continue }
        New-PgsFinding -Rule 'FR-030' -Message "$Where carries $($c.Kind)."
    }
    foreach ($name in $Names) {
        if ([regex]::IsMatch($Text, $name.Pattern)) { New-PgsFinding -Rule 'FR-030' -Message "$Where carries the name of line $($name.Line) of the deny list." }
    }
}

function Invoke-PgsHistoryCheck {
    # Every file, path and commit message of the clone (made with --mirror). What GitHub serves besides (pull request
    # texts and comments) is read by hand before the repository goes public.
    param([Parameter(Mandatory)] [string]$Root, [string]$DenyListPath)
    $findings = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    try {
        $names = @()
        if ($DenyListPath) { $names = @(Read-PgsDenyList -Path $DenyListPath -Findings $findings) }
        else { $notes.Add('client names: no deny list given, not verified (FR-019)') }
        if ($script:PgsUtf8.GetString((Invoke-PgsGit $Root @('rev-parse', '--is-shallow-repository'))).Trim() -ceq 'true') { throw 'the clone is shallow: part of the history is missing; clone with --mirror' }
        # Every name of every tree in the store, NUL-separated (a name may hold any byte): renamed, deleted, shared, or
        # under a tree only a tag reaches. A blob gives only one of its paths.
        $all = @($script:PgsUtf8.GetString((Invoke-PgsGit $Root @('cat-file', '--batch-all-objects', '--batch-check=%(objectname) %(objecttype)'))) -split "`n")
        foreach ($tree in @($all | Where-Object { $_ -match ' tree$' } | ForEach-Object { $_.Split(' ')[0] })) {
            foreach ($entry in @($script:PgsUtf8.GetString((Invoke-PgsGit $Root @('ls-tree', '-z', '--name-only', $tree))) -split [char]0 | Where-Object { $_ })) {
                foreach ($f in @(Test-PgsText -Text $entry -Where "a name in tree $($tree.Substring(0, 12))" -Names $names)) { $findings.Add($f) }
            }
        }
        $objects = $script:PgsUtf8.GetString((Invoke-PgsGit $Root @('rev-list', '--all', '--objects', '--filter=object:type=blob', '--filter-provided-objects'))) -split "`n"
        foreach ($line in $objects) {
            if ($line -notmatch '^([0-9a-f]{40,64})(?: (.*))?$') { continue }
            $sha = $Matches[1]; $path = "$($Matches[2])"
            $bytes = Get-PgsBlob $Root $sha
            $text = $script:PgsUtf8.GetString($bytes)
            $binary = $bytes -contains [byte]0
            if (-not $binary) { try { $null = $script:PgsStrictUtf8.GetString($bytes) } catch { $binary = $true } }
            if ($binary) {
                $text += "`n" + [Text.Encoding]::Unicode.GetString($bytes) + "`n" + [Text.Encoding]::BigEndianUnicode.GetString($bytes)
                $notes.Add("$(if ($path) { $path } else { 'a blob reached by a tag' }) ($($sha.Substring(0, 12))) is not UTF-8 text: read as UTF-16 only, a compressed or binary content is not verified (FR-019)")
            }
            if (@(Test-PgsText -Text $text -Where 'x' -Path $path -Names $names).Count) {
                $commit = ($script:PgsUtf8.GetString((Invoke-PgsGit $Root @('log', '--all', '--reverse', '--format=%h', '--find-object', $sha))) -split "`n")[0]
                $where = if ($path) { "$path in commit $commit" } else { "a blob reached by a tag ($($sha.Substring(0, 12)))" }
                foreach ($f in @(Test-PgsText -Text $text -Where $where -Path $path -Names $names)) { $findings.Add($f) }
            }
        }
        foreach ($record in ($script:PgsUtf8.GetString((Invoke-PgsGit $Root @('log', '--all', '-z', '--format=%h%x1f%an <%ae> %cn <%ce>%n%B'))) -split [char]0)) {
            $parts = $record.Trim("`n").Split([char]0x1f, 2)
            if ($parts.Count -eq 2) { foreach ($f in @(Test-PgsText -Text $parts[1] -Where "the message of commit $($parts[0]) (or its author and committer)" -Names $names)) { $findings.Add($f) } }
        }
    }
    catch { $findings.Add((New-PgsFinding -Rule 'FR-019' -Message "the check could not run, nothing is verified: $($_.Exception.Message)")) }
    Protect-PgsResult ([pscustomobject]@{ Findings = @($findings); Notes = @($notes) }) $names
}

function Protect-PgsResult {
    # Last guard before any output, whatever the rule or the error: no coordinate, no name of the list (the log of a
    # check becomes public with the repository).
    param($Result, $Names)
    $mask = {
        param([string]$m)
        # Longest values first, again until none is left: two patterns may overlap (a name behind an underscore, then the routing domain of the tenant).
        do { $found = @(Find-PgsCoordinate -Text $m | Sort-Object { $_.Value.Length } -Descending); foreach ($c in $found) { $m = $m.Replace($c.Value, "[$($c.Kind)]") } } while ($found.Count)
        foreach ($n in @($Names | Where-Object { $_.Pattern })) { $m = [regex]::Replace($m, $n.Pattern, "[name of line $($n.Line) of the deny list]") }
        $m
    }
    foreach ($f in @($Result.Findings)) { $f.Message = & $mask $f.Message }
    $Result.Notes = @(foreach ($n in @($Result.Notes)) { & $mask $n })
    $Result
}

function Write-PgsReport {
    param([Parameter(Mandatory)] $Result, [Parameter(Mandatory)] [string]$Title)
    "$Title"
    if ($Result.PSObject.Properties['State'] -and $Result.State) { "  $($Result.State)" }
    foreach ($f in $Result.Findings) { "  REFUSED [$($f.Rule)] $($f.Message)" }
    foreach ($n in $Result.Notes) { "  NOT VERIFIED $n" }
    if (-not @($Result.Findings).Count) { "  passed ($(@($Result.Notes).Count) not verified)" }
}

# Dot-sourced by the tests: functions only.
if ($MyInvocation.InvocationName -eq '.') { return }

switch ($Mode) {
    'PullRequest' {
        if (-not $BaseRef) { 'Mode PullRequest needs -BaseRef: a catalogue the request removes is read there.'; exit 2 }
        $result = Invoke-PgsPullRequestCheck -Root $Root -BaseRef $BaseRef -HeadRef $HeadRef
        Write-PgsReport -Result $result -Title "Pull request $BaseRef...$HeadRef"
        exit ([int][bool]@($result.Findings).Count)
    }
    'Release' {
        $result = Invoke-PgsReleaseCheck -Root $Root -Tag $Tag -Repository $Repository
        Write-PgsReport -Result $result -Title "Release $Tag of $Repository"
        exit ([int][bool]@($result.Findings).Count)
    }
    'History' {
        $result = Invoke-PgsHistoryCheck -Root $Root -DenyListPath $DenyListPath
        Write-PgsReport -Result $result -Title "History of $Root"
        exit ([int][bool]@($result.Findings).Count)
    }
    default {
        'Give -Mode PullRequest, Release or History.'
        exit 2
    }
}
