#Requires -Version 7.4

<#
.SYNOPSIS
    Sends to the recycle bin of each site the old versions of files that an audit manifest lists, file by file.

.DESCRIPTION
    Sends to the recycle bin of each site the old versions of the files an audit manifest lists (format 1.2, lever L4).
    It runs on the tenant of the client, on Windows, signed in with a named account of that tenant that holds the role
    SharePoint Administrator, with the formal agreement of the client and under its operating rules for this kind of
    processing. A site this account does not administer is opened only if you agree: the account becomes its
    administrator while the script works there, can see its content meanwhile, then the right is taken back. The current
    version and the last published one always stay, and a file that holds more old versions than the audit counted is
    left whole. The versions can be restored while they are in the recycle bin; once it is emptied, the removal is
    irreversible. Run it first with -WhatIf: it removes nothing, gives no right, and its journal says what would go.

    Traduction francaise:
    Envoie a la corbeille de chaque site les anciennes versions des fichiers que liste un manifeste d'audit (format 1.2,
    levier L4). Il s'execute sur le tenant du client, sous Windows, avec un compte nominatif de ce tenant qui detient le
    role Administrateur SharePoint, avec l'accord formel du client et selon ses regles d'exploitation pour ce type de
    traitement. Un site que ce compte n'administre pas n'est ouvert que si vous l'acceptez : le compte en devient
    administrateur pendant que le script y travaille, peut alors en voir le contenu, puis le droit est retire. La
    version courante et la derniere version publiee restent toujours, et un fichier qui porte plus d'anciennes versions
    que l'audit n'en a compte est laisse entier. Les versions peuvent etre restaurees tant qu'elles sont dans la
    corbeille ; une fois celle-ci videe, le retrait est irreversible. Lancez-le d'abord avec -WhatIf : il ne retire rien,
    ne donne aucun droit, et son journal dit ce qui partirait.

    Execution plan:
      1. Refuse -WhatIf where nothing is simulated, before anything (Assert-SpsWhatIfMode).
      2. In the mode export, write the scope list of every library of the manifest, without signing in, and stop (Export-SpsScopeList).
      3. In the mode check, give a verdict per prerequisite, read no site, write nothing, and stop (Invoke-SpsCheckMode).
      4. Resolve the paths of the manifest and of the journal, and refuse to resume a run with other files than its own (Resolve-SpsRunPath, Assert-SpsSameRun).
      5. Read the manifest, its list of files and the scope list, refuse or leave aside what they cannot use (Read-SpsEntry), then show a right an earlier run may have left, and stop until you have checked it (Assert-SpsNoLeftAccess).
      6. Check the module and its version, sign in to the admin centre, read the role and the account (Open-SpsSession).
      7. Read which sites this account administers (Read-SpsAccessSet).
      8. In the run, which holds the steps 4 to 10, ask the right on the other sites, refused by default (Invoke-SpsRun, Request-SpsAccessConsent).
      9. Read every file of the sites already open, show the summary, then ask the removal, refused by default (Resolve-SpsRunConsent).
     10. Work site by site: give the right if agreed, read each batch of files again, remove, read again, take the right back (Invoke-SpsSiteSet).
     11. End the journal, in every case (Complete-SpsRun).

    Requirements: Windows; PowerShell 7.4 or later; the module Microsoft.Online.SharePoint.PowerShell in version
    16.0.27911.12000, the one this script was tried with (it is imported through Windows PowerShell). The script asks for
    that version: another one may be installed beside it, but not loaded in the same window.

    Execution step: 4. Run it after these actions of the audit, in this order: check the retention, whole sites,
    temporary files, duplicates. Large files, cold files and recycle bins come after it. Delete the old versions before
    archiving files: an archived file keeps all its versions. If your offer allows a new analysis of these sites, run a
    new audit in between: the volumes to archive will be up to date.

    What goes, for each file of the list: the versions that had reached, on the date of the audit, the age the list
    gives, and never one created after the version the audit saw as current. If there are more of them than the audit
    counted, none goes and the journal says so. A file deleted, under retention or no longer in the library where the
    audit saw it is left as it is, with its reason; one deleted between the request and the read after it is said so. The
    library is read just before the request, 20 files at a time: a file moved after this read may still lose its old
    versions, above all when Microsoft slows the script down. Move no file to a library you took out of the scope while the
    script runs. Run again on the same list, the script removes nothing more; but a version you restored from
    the recycle bin goes again, since the list still names its file. Take the line of this file out of the list first.

    The space is not freed by the script: the versions count in the storage of the tenant until the recycle bin of the
    site is emptied, by you or by Microsoft at the end of its delay. The script empties no recycle bin.

    The right on a site: the script asks it once, on the list of the sites shown, in a question of its own. -Confirm:$false
    never answers it. It is given to the account signed in only, one site at a time, and taken back as soon as the site
    is done, a failure or Ctrl+C included. The audit log of the tenant records both changes. A window closed by force, or a
    computer that stops, gives it no time to: the right then stays on that site, and nothing can say it on the screen.
    Before it gives a right, the script writes a trace in the profile of this Windows account
    (%LOCALAPPDATA%\Invoke-SpsOldVersions): the site, the address of the account, the date. It erases the trace once the
    site says the right is gone. While a trace is there, the next run under the same Windows account, on the same computer,
    shows it before it signs in, and stops until you say that you have checked the site by hand. The script never takes back
    the right of an earlier run, nor one you had before. The address of the account is never in the journal.

.PARAMETER ManifestPath
    The manifest of format 1.2 delivered by the portal (lever L4). Its list of files stays in the same folder.

.PARAMETER ScopePath
    The scope list: the file written by -ExportScopePath for this manifest, from which the client removed the libraries
    to leave untouched. A line that is not in the manifest, or a list written for another manifest, refuses the whole
    list before any sign-in.

.PARAMETER ExportScopePath
    The mode export: writes to this new file the scope list of every library of the manifest (CSV, separator ;, UTF-8),
    then stops. It does not sign in and writes nothing in the tenant. An apostrophe is added in a name of library where a
    spreadsheet would start a formula.

.PARAMETER LogPath
    The journal (one line of JSON per fact). By default, next to the manifest, named after the script and the time of
    the run. It is written as the run goes: what is on the disk is what was done, even if
    the window is closed.

.PARAMETER ResumeJournal
    The journal of a run that was cut: the run goes on in the same journal. Give the manifest and the list of files of
    that run, unchanged, and, if it had a scope list, the same -ScopePath: otherwise the script refuses to go on, as it
    does on the journal of a simulation. It goes neither with -LogPath nor with -WhatIf.

.PARAMETER CheckOnly
    The mode check: a verdict per prerequisite, sign-in and role included. It reads no site and writes nothing in the
    tenant nor on the disk. It ends in failure when a prerequisite is missing.

.EXAMPLE
    .\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifest.json -CheckOnly

.EXAMPLE
    .\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifest.json -ExportScopePath .\scope.csv

.EXAMPLE
    .\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifest.json -ScopePath .\scope.csv -WhatIf

.EXAMPLE
    .\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifest.json -ScopePath .\scope.csv

.EXAMPLE
    .\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifest.json -ResumeJournal .\Invoke-SpsOldVersions-20261216-090000.jsonl

.EXAMPLE
    .\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifest.json -ScopePath .\scope.csv -ResumeJournal .\Invoke-SpsOldVersions-20261216-090000.jsonl

.NOTES
    Version 1.0.0. Published by Pragmelis under the MIT licence. Its SHA-256 is given by the README of its folder in the
    public repository: compare it before running.
#>

# =====================================================================================================================
# Block 1: Parameters
# The parameters of the script, the constants of the run, the refusal of -WhatIf and the reading of a path.
# =====================================================================================================================

[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Run')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [Parameter(Mandatory, ParameterSetName = 'Check')]
    [Parameter(Mandatory, ParameterSetName = 'Export')]
    [string]$ManifestPath,
    [Parameter(ParameterSetName = 'Run')]
    [Parameter(ParameterSetName = 'Check')]
    [ValidateNotNullOrEmpty()] [string]$ScopePath,
    [Parameter(ParameterSetName = 'Run')] [ValidateNotNullOrEmpty()] [string]$ResumeJournal,
    [Parameter(ParameterSetName = 'Run')] [ValidateNotNullOrEmpty()] [string]$LogPath,
    [Parameter(Mandatory, ParameterSetName = 'Check')] [switch]$CheckOnly,
    [Parameter(Mandatory, ParameterSetName = 'Export')] [string]$ExportScopePath
)

$ErrorActionPreference = 'Stop'

$SpsScriptName = 'Invoke-SpsOldVersions'
$SpsScriptVersion = '1.0.0'
$SpsFormatVersion = '1.2'
$SpsLever = 'L4'
$SpsScenarios = 'Prudent', 'Standard', 'Aggressive'
$SpsListColumns = 'siteKey', 'driveId', 'itemId', 'path', 'name', 'modified', 'olderThanDays', 'removedVersions', 'removedBytes'
$SpsScopeColumns = 'siteKey', 'siteUrl', 'library', 'driveId', 'files', 'manifestFormat', 'manifestSha256'   # the scope list
$SpsStep = [ordered]@{
    number = 4
    text   = 'This script is step 4. Run it after these actions of the audit: check the retention, whole sites, temporary files, duplicates. Delete the old versions before archiving files. If your offer allows a new analysis of these sites, run a new audit in between: the volumes to archive will be up to date.'
}
$SpsGestures = , 'RecycleVersions'               # the gestures of the journal
$SpsModule = 'Microsoft.Online.SharePoint.PowerShell'
$SpsModuleVersion = '16.0.27911.12000'           # the version tried: the script reads a property Microsoft does not document
$SpsBatchSize = 20                               # files read, asked and read again together
$SpsRequestVersions = 100                        # versions sent in one request: Microsoft cuts a request that lasts
$SpsToleranceSeconds = 60                        # Graph gave the date of the list, SharePoint gives the date of a version
$SpsLeftWords = @{                                # why a file is left as it is, in the summary
    NotFound = 'deleted or moved'; NotRead = 'that could not be read'; NoVersionAtAudit = 'without a version of the time of the audit'
    MoreThanListed = 'that hold more old versions than the audit counted'
    LibraryNotConfirmed = 'no longer in the library of the list, or whose library could not be read'
}
$SpsTreatedStates = 'Removed', 'AlreadyDone', 'Simulated'      # any other state of a file leaves its site Partial
$SpsAccessReads = 30                             # reads, two seconds apart, until a site says the right is there, or gone
$SpsSharingViolation = -2147024864               # what Windows answers when another window holds a file

function Assert-SpsWhatIfMode {
    <#
    .SYNOPSIS
        Refuses -WhatIf where nothing is simulated: the modes that remove nothing, and a run that goes on in the journal of another.
    .NOTES
        Called by: main flow
        Calls: none
        Returns: nothing; throws on a refusal.
        Writes to the tenant: no
    #>
    param([string]$Mode, [string]$ResumeJournal)
    if (-not $WhatIfPreference) { return }
    if ($Mode -ne 'Run') { throw "-WhatIf goes with the run only: the mode $Mode removes no version. Run it again without -WhatIf. Nothing was done." }
    if ($ResumeJournal) { throw '-WhatIf does not go with -ResumeJournal: a simulation writes a journal of its own. Run it with one of the two. Nothing was done.' }
}

function Resolve-SpsDiskPath {
    <#
    .SYNOPSIS
        A path given to the script, made absolute from the location of the session, and refused off the disk.
    .NOTES
        Called by: Assert-SpsSameRun, Export-SpsScopeList, Read-SpsEntry, Resolve-SpsRunPath
        Calls: none
        Returns: the full path.
        Writes to the tenant: no
    #>
    param([string]$Name, [string]$Value)
    # A relative path is the one of the session, not of the process: .NET would start from the folder PowerShell was opened in.
    $provider = $null
    $drive = $null
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Value, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') { throw "-$Name $Value is not on the disk ($($provider.Name)): run the script from a folder of the disk. Nothing was done." }
    $full
}

# =====================================================================================================================
# Block 2: Checks
# The modes export and check, the manifest, its list and the scope list, then the module and the sign-in: everything is
# refused here, before any read of a site.
# =====================================================================================================================

function Export-SpsScopeList {
    <#
    .SYNOPSIS
        The mode export: writes every library of the manifest, with its number of files, to a new file, without signing in.
    .NOTES
        Called by: main flow
        Calls: ConvertTo-SpsSheetText, Read-SpsEntry, Resolve-SpsDiskPath
        Returns: nothing; throws on a refusal, before anything is written.
        Writes to the tenant: no
    #>
    param([string]$ManifestPath, [string]$OutPath)
    $out = Resolve-SpsDiskPath 'ExportScopePath' $OutPath
    if (Test-Path -LiteralPath $out) { throw "The file $out already exists: the scope list is written to a new file. Nothing was written." }
    $entry = Read-SpsEntry -ManifestPath $ManifestPath
    # A site left aside has no library here. The name is for the reader: it is not read back.
    $rows = @(foreach ($site in $entry.sites) {
            $files = @{}
            foreach ($f in $site.files) { $files[$f.driveId] = 1 + $files[$f.driveId] }
            foreach ($id in $site.libraries.Keys) {
                [pscustomobject][ordered]@{
                    siteKey = $site.siteKey; siteUrl = $site.url; library = ConvertTo-SpsSheetText $site.libraries[$id]; driveId = $id; files = [int]$files[$id]
                    manifestFormat = $SpsFormatVersion; manifestSha256 = $entry.manifestSha256
                }
            }
        })
    # Separator ; and a BOM: a spreadsheet opens it as it is. A field that holds a ; or a quote is quoted.
    $lines = @($SpsScopeColumns -join ';') + @($rows | ConvertTo-Csv -Delimiter ';' -UseQuotes AsNeeded | Select-Object -Skip 1)
    [IO.File]::WriteAllText($out, ($lines -join "`r`n") + "`r`n", [Text.UTF8Encoding]::new($true))
    Write-Host "Scope list: $out ($($rows.Count) libraries). Remove the lines of the libraries to leave untouched, change nothing else, then give it with -ScopePath."
}

function ConvertTo-SpsSheetText {
    <#
    .SYNOPSIS
        Puts a name on one line, with an apostrophe wherever a spreadsheet would start a formula: the name becomes a text.
    .NOTES
        Called by: Export-SpsScopeList
        Calls: none
        Returns: the name, as it is when it holds no line break, no null, and nothing a spreadsheet would compute.
        Writes to the tenant: no
    #>
    param([string]$Name)
    # Whoever owns a site chooses the name of its libraries, and the scope list is made to be opened in a spreadsheet,
    # which cuts the lines at the separator of its own settings: a cell may start inside the name. The portal has the same rule.
    $oneLine = $Name -creplace '\0', '' -creplace '[\r\n]+', ' '   # a null would hide the sign
    $oneLine -creplace '\A(?=[=+\-@\t])', "'" -creplace '([,;\t|])(?="*[=+\-@])', '$1'''
}

function Invoke-SpsCheckMode {
    <#
    .SYNOPSIS
        The mode check: what the run needs, one verdict each. It signs in, reads no site, writes no file.
    .NOTES
        Called by: main flow
        Calls: Add-SpsVerdict, Get-SpsSiteToOpen, Get-SpsTrace, Import-SpsModule, New-SpsRun, Open-SpsTenant, Read-SpsEntry, Show-SpsEntryNote, Show-SpsTrace
        Returns: the verdicts; throws after them when one is missing.
        Writes to the tenant: no
    #>
    param([string]$ManifestPath, [string]$ScopePath)
    $SpsRun = New-SpsRun
    $verdicts = [System.Collections.Generic.List[object]]::new()
    $held = @{ entry = $null; open = @() }
    Add-SpsVerdict -Verdicts $verdicts -Name 'Entry' -Check {
        $held.entry = Read-SpsEntry -ManifestPath $ManifestPath -ScopePath $ScopePath
        $held.open = @(Get-SpsSiteToOpen -Entry $held.entry)
        Show-SpsEntryNote -Entry $held.entry
        "$($held.open.Count) of $(@($held.entry.sites).Count) sites to open, $(@($held.entry.discarded).Count) lines left aside."
    }
    Add-SpsVerdict -Verdicts $verdicts -Name 'AccessLeft' -Check {
        $traces = @(Get-SpsTrace -AdminUrl $held.entry.adminUrl)
        foreach ($trace in $traces) { Show-SpsTrace -Trace $trace -Sites $held.entry.sites }
        if ($traces) { throw 'Another run is working, or an earlier one may have left a right: see above. The run asks before it goes on.' }
        'No trace of a right left on this tenant by a run of this Windows account on this computer.'
    }
    Add-SpsVerdict -Verdicts $verdicts -Name 'Module' -Check { Import-SpsModule; "Version $($SpsRun.module)." }
    $ready = @($verdicts | Where-Object { $_.state -ne 'Ok' }).Count -eq 0
    if (-not $ready) { $verdicts.Add([pscustomobject]@{ name = 'SignIn'; state = 'NotChecked'; detail = 'Something above is missing: no sign-in.' }) }
    elseif (-not $held.open) { $verdicts.Add([pscustomobject]@{ name = 'SignIn'; state = 'NotChecked'; detail = 'No site to open: no sign-in.' }) }
    else {
        Add-SpsVerdict -Verdicts $verdicts -Name 'SignIn' -Check {
            Open-SpsTenant -AdminUrl $held.entry.adminUrl -TenantId $held.entry.tenantId
            "Signed in to $($held.entry.adminUrl) as a SharePoint Administrator."
        }
    }
    foreach ($v in $verdicts) { Write-Host "$($v.name): $($v.state). $($v.detail)" }
    $verdicts
    $missing = @($verdicts | Where-Object { $_.state -eq 'Missing' } | ForEach-Object { $_.name })
    if ($missing) { throw "Missing: $($missing -join ', '). Each verdict above says why. Nothing was done." }
}

function Add-SpsVerdict {
    <#
    .SYNOPSIS
        Runs one check and keeps its verdict: what it says, or the reason it fails.
    .NOTES
        Called by: Invoke-SpsCheckMode
        Calls: ConvertTo-SpsSafeText
        Returns: nothing; adds the verdict, Ok or Missing.
        Writes to the tenant: no
    #>
    param($Verdicts, [string]$Name, [scriptblock]$Check)
    $state = 'Ok'
    $detail = try { & $Check } catch { $state = 'Missing'; ConvertTo-SpsSafeText -Text $_.Exception.Message }
    $Verdicts.Add([pscustomobject]@{ name = $Name; state = $state; detail = [string]$detail })
}

function Resolve-SpsRunPath {
    <#
    .SYNOPSIS
        The paths of the manifest and of the journal: a new one beside the manifest, the one given, or the one resumed.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Assert-SpsSameRun, Resolve-SpsDiskPath
        Returns: the two paths; throws on a folder that is not there, or on a journal that cannot be resumed.
        Writes to the tenant: no
    #>
    param([string]$ManifestPath, [string]$ScopePath, [string]$ResumeJournal, [string]$LogPath)
    if ($ResumeJournal -and $LogPath) { throw '-LogPath does not go with -ResumeJournal: the run goes on in the journal resumed. Nothing was done.' }
    $manifest = Resolve-SpsDiskPath 'ManifestPath' $ManifestPath
    if ($ResumeJournal) {
        $log = Resolve-SpsDiskPath 'ResumeJournal' $ResumeJournal
        Assert-SpsSameRun -Log $log -ManifestPath $manifest -ScopePath $ScopePath
    } elseif ($LogPath) { $log = Resolve-SpsDiskPath 'LogPath' $LogPath }
    else { $log = Join-Path (Split-Path -Parent $manifest) ('{0}-{1}.jsonl' -f $SpsScriptName, (Get-Date -Format 'yyyyMMdd-HHmmss')) }
    $folder = Split-Path -Parent $log
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "The folder of the journal does not exist: $folder. Nothing was done." }
    [pscustomobject]@{ manifest = $manifest; log = $log }
}

function Assert-SpsSameRun {
    <#
    .SYNOPSIS
        Refuses to resume a run with another manifest, list of files or scope list than its own, or from a simulation.
    .NOTES
        Called by: Resolve-SpsRunPath
        Calls: Get-SpsFileSha, Read-SpsJournalHeader, Read-SpsManifest, Resolve-SpsDiskPath
        Returns: nothing; throws on a refusal, before the journal is opened.
        Writes to the tenant: no
    #>
    param([string]$Log, [string]$ManifestPath, [string]$ScopePath)
    $header = Read-SpsJournalHeader -Path $Log
    if ($header.simulation) { throw "The journal $Log is the one of a simulation: there is nothing to go on with. Start a run, without -ResumeJournal. Nothing was done." }
    if ($header.manifestSha256 -cne (Get-SpsFileSha $ManifestPath)) { throw "The journal $Log is the one of another manifest. Give the manifest of that run. Nothing was done." }
    # The client limits a run by lines taken out of the list, or by a scope list. Resumed with other files, the run would
    # work on what the client had left out.
    $newRun = 'To work on something else, start a new run, without -ResumeJournal. Nothing was done.'
    $list = Join-Path (Split-Path -Parent $ManifestPath) (Read-SpsManifest -Path $ManifestPath).list.file
    $scope = if ($ScopePath) { Resolve-SpsDiskPath 'ScopePath' $ScopePath }
    if ($header.listSha256 -cne (Get-SpsFileSha $list)) { throw "The list of files $list has changed since the run of the journal $Log. Put back the one of that run. $newRun" }
    $scopeSha = if ($scope) { Get-SpsFileSha $scope } else { '' }
    if ("$($header.scopeSha256)" -ceq $scopeSha) { return }
    $howToResume = if ($header.scopeSha256) { 'had a scope list: give the same file, unchanged, by -ScopePath' } else { 'had no scope list: resume it without -ScopePath' }
    throw "The run of the journal $Log $howToResume. $newRun"
}

function Get-SpsSiteToOpen {
    <#
    .SYNOPSIS
        The sites of the entry a run opens: those not left aside, and that no retention keeps. The check counts the same.
    .NOTES
        Called by: Invoke-SpsCheckMode, Invoke-SpsRun
        Calls: none
        Returns: the sites.
        Writes to the tenant: no
    #>
    param($Entry)
    $Entry.sites | Where-Object { -not $_.state -and $_.holdLibrary -ne 'Present' }
}

function Read-SpsEntry {
    <#
    .SYNOPSIS
        Reads the manifest, its list and the scope list, whole, before any sign-in.
    .NOTES
        Called by: Export-SpsScopeList, Invoke-SpsCheckMode, Invoke-SpsRun
        Calls: Add-SpsConcordance, Assert-SpsScopeWithinManifest, ConvertTo-SpsSite, Get-SpsAdminUrl, Get-SpsFileSha, Limit-SpsScope, Read-SpsList, Read-SpsManifest, Resolve-SpsDiskPath
        Returns: the entry: tenant, scenario, admin centre, prints, sites and their files, lines left aside, notes. Throws on a refusal.
        Writes to the tenant: no
    #>
    param([string]$ManifestPath, [string]$ScopePath)
    $path = Resolve-SpsDiskPath 'ManifestPath' $ManifestPath
    $manifest = Read-SpsManifest -Path $path
    $entry = [pscustomobject]@{
        tenantId = $manifest.tenantId; scenario = $manifest.scenario; adminUrl = $null
        manifestSha256 = Get-SpsFileSha $path; listSha256 = $null; scopeSha256 = $null; rows = 0
        sites = @(foreach ($s in $manifest.sites) { ConvertTo-SpsSite -Site $s })
        discarded = [System.Collections.Generic.List[object]]::new(); notes = [System.Collections.Generic.List[string]]::new()
    }
    $entry.adminUrl = Get-SpsAdminUrl -Sites @($entry.sites | Where-Object { $_.state -ne 'Discarded' })
    Read-SpsList -Entry $entry -Path (Join-Path (Split-Path -Parent $path) $manifest.list.file)
    Add-SpsConcordance -Entry $entry -List $manifest.list
    if ($ScopePath) {
        $scope = Assert-SpsScopeWithinManifest -Path (Resolve-SpsDiskPath 'ScopePath' $ScopePath) -Entry $entry
        $entry.scopeSha256 = $scope.sha256
        Limit-SpsScope -Entry $entry -Keys $scope.keys
    }
    foreach ($site in @($entry.sites | Where-Object { -not $_.state -and -not $_.files.Count })) {
        $site.state = 'NothingListed'
        if ($site.reason) { continue }
        $site.reason = 'No line of the list is kept for this site: it is not opened.'
        if ($site.unlistedRows) { $site.reason += " The audit left $($site.unlistedRows) lines of this site out of the list." }
    }
    $entry
}

function Read-SpsManifest {
    <#
    .SYNOPSIS
        Reads the manifest and refuses it for a format, a script, a lever or a field it cannot use.
    .NOTES
        Called by: Assert-SpsSameRun, Read-SpsEntry
        Calls: Assert-SpsManifestList, Test-SpsGuid
        Returns: the manifest, as a dictionary; throws on a refusal.
        Writes to the tenant: no
    #>
    param([string]$Path)
    $m = try { [IO.File]::ReadAllText($Path) | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { throw "Manifest refused: it cannot be read as JSON ($($_.Exception.Message))." }
    if ($m -isnot [System.Collections.IDictionary]) { throw 'Manifest refused: it is not a JSON object.' }
    # The format first: a manifest of the other script is refused for what it is.
    $format = $m['formatVersion']
    if ($format -isnot [string] -or $format -cne $SpsFormatVersion) { throw "Manifest refused: formatVersion '$format' is not read by this script, which reads format $SpsFormatVersion only." }
    if ($m['script'] -isnot [System.Collections.IDictionary]) { throw 'Manifest refused: script is missing.' }
    if ($m['script']['name'] -cne $SpsScriptName) { throw "Manifest refused: it is made for the script '$($m['script']['name'])', this one is $SpsScriptName." }
    if ($m['lever'] -cne $SpsLever) { throw "Manifest refused: lever '$($m['lever'])' is not $SpsLever, the lever of this script." }
    if (-not (Test-SpsGuid $m['tenantId'])) { throw 'Manifest refused: tenantId is missing or is not a GUID.' }
    if ($m['scenario'] -isnot [string] -or $m['scenario'] -cnotin $SpsScenarios) { throw "Manifest refused: scenario '$($m['scenario'])' is not Prudent, Standard or Aggressive." }
    Assert-SpsManifestList -List $m['list']
    if ($m['sites'] -isnot [System.Collections.IList]) { throw 'Manifest refused: sites is missing or is not a list.' }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($s in $m['sites']) {
        $key = if ($s -is [System.Collections.IDictionary]) { $s['siteKey'] }
        if (-not (Test-SpsGuid $key)) { throw "Manifest refused: a site has no siteKey, or a siteKey that is not a GUID ('$key')." }
        if (-not $seen.Add($key)) { throw "Manifest refused: siteKey $key is given twice." }
    }
    $m
}

function Assert-SpsManifestList {
    <#
    .SYNOPSIS
        Refuses a manifest whose list { file, sha256, rows } is missing or malformed, or is not beside it.
    .NOTES
        Called by: Read-SpsManifest
        Calls: Test-SpsCount
        Returns: nothing; throws on a refusal.
        Writes to the tenant: no
    #>
    param($List)
    $isWhole = $List -is [System.Collections.IDictionary] -and "$($List['sha256'])" -match '^[0-9a-fA-F]{64}$' -and (Test-SpsCount $List['rows'])
    if (-not $isWhole) { throw 'Manifest refused: list { file, sha256, rows } is missing or malformed.' }
    # A plain name: the list is read beside the manifest and nowhere else.
    if ("$($List['file'])" -notmatch '^[\w-][\w .-]*$') { throw "Manifest refused: the file of the list, '$($List['file'])', is not the plain name of a file beside the manifest." }
}

function Test-SpsGuid {
    <#
    .SYNOPSIS
        Tells whether a value is a GUID written as a string.
    .NOTES
        Called by: Read-SpsJournalHeader, Read-SpsManifest
        Calls: none
        Returns: $true or $false.
        Writes to the tenant: no
    #>
    param($Value)
    $Value -is [string] -and $Value -match '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$'
}

function Test-SpsCount {
    <#
    .SYNOPSIS
        Tells whether a value of the manifest is a whole number, zero or more.
    .NOTES
        Called by: Assert-SpsManifestList, Get-SpsSiteFault
        Calls: none
        Returns: $true or $false.
        Writes to the tenant: no
    #>
    param($Value)
    ($Value -is [int] -or $Value -is [long]) -and $Value -ge 0
}

function Get-SpsFileSha {
    <#
    .SYNOPSIS
        The SHA-256 of a file, in small letters: it binds the scope list and the journal to the manifest.
    .NOTES
        Called by: Add-SpsHeaderLine, Assert-SpsSameRun, Assert-SpsScopeWithinManifest, Read-SpsEntry, Read-SpsList
        Calls: none
        Returns: the fingerprint; throws on a file that is not there, or that another program holds.
        Writes to the tenant: no
    #>
    param([string]$Path)
    # Every caller reads it before the sign-in or before the first site: nothing is done yet.
    try { (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant() }
    catch { throw "The file $Path cannot be read ($($_.Exception.Message)). If another program has it open, close it there. Nothing was done." }
}

function ConvertTo-SpsSite {
    <#
    .SYNOPSIS
        A site of the manifest as the script works on it. One it cannot use is left aside alone, with its reason.
    .NOTES
        Called by: Read-SpsEntry
        Calls: Get-SpsSiteFault
        Returns: the site, without its files yet.
        Writes to the tenant: no
    #>
    param($Site)
    $fault = Get-SpsSiteFault -Site $Site
    $libraries = [ordered]@{}
    if (-not $fault) { foreach ($l in $Site['libraries']) { $libraries[[string]$l['driveId']] = [string]$l['name'] } }
    $unlisted = $Site['unlisted']
    [pscustomobject]@{
        siteKey = $Site['siteKey']; url = [string]$Site['url']; referenceDate = $Site['referenceDate']; holdLibrary = $Site['holdLibrary']
        libraries = $libraries; listed = $Site['listed']; unlistedRows = $(if ($unlisted -is [System.Collections.IDictionary]) { [long]$unlisted['rows'] } else { 0 })
        access = 'Unknown'; accessMessage = $null; state = $(if ($fault) { 'Discarded' }); reason = $fault
        files = [System.Collections.Generic.List[object]]::new(); rows = 0; bytes = [long]0
    }
}

function Get-SpsSiteFault {
    <#
    .SYNOPSIS
        Checks one site of the manifest: its address, its gesture, its date of reference, its retention, its libraries.
    .NOTES
        Called by: ConvertTo-SpsSite
        Calls: Get-SpsAddressFault, Test-SpsCount, Test-SpsDate
        Returns: the reason the site is left aside, or $null.
        Writes to the tenant: no
    #>
    param($Site)
    $fault = Get-SpsAddressFault -Url $Site['url']
    if ($fault) { return $fault }
    if ($Site['gesture'] -cne 'Files') { return "gesture '$($Site['gesture'])' is not Files, the only one of this script." }
    if (-not (Test-SpsDate $Site['referenceDate'] '^\d{4}-\d\d-\d\d$')) { return "referenceDate '$($Site['referenceDate'])' is missing or is not a day." }
    # A value not known could be the name of a retention: the site is not opened on a guess.
    if ($null -ne $Site['holdLibrary'] -and $Site['holdLibrary'] -cnotin 'Present', 'Absent') { return "holdLibrary '$($Site['holdLibrary'])' is not Present, Absent or null." }
    $listed = $Site['listed']
    $isCounted = $listed -is [System.Collections.IDictionary] -and (Test-SpsCount $listed['rows']) -and (Test-SpsCount $listed['bytes'])
    if (-not $isCounted) { return 'listed { rows, bytes } is missing or malformed.' }
    $libraries = $Site['libraries']
    if ($libraries -isnot [System.Collections.IList]) { return 'libraries is missing or is not a list.' }
    if ($listed['rows'] -and -not $libraries.Count) { return "libraries is empty although $($listed['rows']) lines are listed." }
    foreach ($l in $libraries) {
        if ($l -isnot [System.Collections.IDictionary] -or [string]::IsNullOrWhiteSpace($l['driveId'])) { return 'a library has no driveId.' }
    }
    $null
}

function Get-SpsAddressFault {
    <#
    .SYNOPSIS
        Checks that an address is the one of a site of SharePoint Online, and not of a OneDrive.
    .NOTES
        Called by: Get-SpsSiteFault, Read-SpsTrace
        Calls: none
        Returns: the reason of the refusal, or $null.
        Writes to the tenant: no
    #>
    param($Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return 'url is missing: the site cannot be reached.' }
    if ("$Url" -notmatch '^https://[a-z0-9-]+\.sharepoint\.com(/[^?#\s]*)?$') { return "url '$Url' is not an address of SharePoint Online." }
    if ("$Url" -match '^https://[a-z0-9-]+-my\.sharepoint\.com') { return "url '$Url' is the address of a OneDrive: this script opens none." }
    $null
}

function Get-SpsAdminUrl {
    <#
    .SYNOPSIS
        The admin centre of the sites. Sites of several hosts are refused: one sign-in is for one tenant.
    .NOTES
        Called by: Get-SpsTrace, Read-SpsEntry
        Calls: none
        Returns: the address, or nothing without a site; throws on several hosts.
        Writes to the tenant: no
    #>
    param($Sites)
    $hosts = @($Sites | ForEach-Object { ($_.url -replace '^https://', '' -replace '/.*$', '').ToLowerInvariant() } | Select-Object -Unique)
    if ($hosts.Count -gt 1) { throw "Manifest refused: its sites are on several hosts ($($hosts -join ', ')). Nothing was done." }
    if ($hosts) { 'https://{0}-admin.sharepoint.com' -f ($hosts[0] -replace '\.sharepoint\.com$', '') }
}

function Test-SpsDate {
    <#
    .SYNOPSIS
        Tells whether a value is a text of the form expected and a date that exists.
    .NOTES
        Called by: Get-SpsRowFault, Get-SpsSiteFault
        Calls: none
        Returns: $true or $false.
        Writes to the tenant: no
    #>
    param($Value, [string]$Form)
    $date = [datetime]::MinValue
    $Value -is [string] -and $Value -cmatch $Form -and [datetime]::TryParse($Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$date)
}

function Read-SpsCsv {
    <#
    .SYNOPSIS
        Reads a list with a header, as the portal writes it or as a spreadsheet saves it again: ; or , a BOM or not, its
        columns in any order.
    .NOTES
        Called by: Assert-SpsScopeWithinManifest, Read-SpsList
        Calls: none
        Returns: the lines; throws when it cannot be read or lacks a column.
        Writes to the tenant: no
    #>
    param([string]$Path, [string]$Name, [string[]]$Columns)
    $text = try { [IO.File]::ReadAllText($Path) } catch { throw "$Name refused: it cannot be read ($($_.Exception.Message)). Nothing was done." }
    $lines = @($text -split "`r?`n" | Where-Object { $_ })
    $header = if ($lines) { $lines[0] } else { '' }
    $delimiter = if ($header.Contains(';')) { ';' } else { ',' }
    $found = @($header -split $delimiter | ForEach-Object { $_.Trim().Trim('"') })
    $missing = @($Columns | Where-Object { $_ -notin $found })
    if ($missing) { throw "$Name refused: its header lacks $($missing -join ', '). If a spreadsheet saved it, take the original list again and import it as data, with the separator of its first line, then remove the lines (see Invoke-SpsOldVersions.md). Nothing was done." }
    $lines | ConvertFrom-Csv -Delimiter $delimiter
}

function Read-SpsList {
    <#
    .SYNOPSIS
        Reads the list and gives each line to its site. A line it cannot use is left aside alone, with its reason.
    .NOTES
        Called by: Read-SpsEntry
        Calls: ConvertTo-SpsFileId, Get-SpsFileSha, Get-SpsRowFault, Read-SpsCsv
        Returns: nothing; the sites of the entry carry their files.
        Writes to the tenant: no
    #>
    param($Entry, [string]$Path)
    $sites = @{}
    foreach ($s in $Entry.sites) { $sites[$s.siteKey] = $s }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $line = 1
    foreach ($row in Read-SpsCsv -Path $Path -Name "The list $Path" -Columns $SpsListColumns) {
        $line++
        $site = $sites["$($row.siteKey)"]
        if ($site) {
            $site.rows++
            if ($row.removedBytes -match '^\d{1,18}$') { $site.bytes += [long]$row.removedBytes }
            # Left aside with its site, which says why.
            if ($site.state -eq 'Discarded') { continue }
        }
        $fault = Get-SpsRowFault -Row $row -Site $site
        if (-not $fault -and -not $seen.Add("$($site.siteKey) $($row.itemId)")) { $fault = 'the same file is listed twice: its first line counts.' }
        if ($fault) {
            $Entry.discarded.Add([pscustomobject]@{ line = $line; siteKey = "$($row.siteKey)"; path = "$($row.path)/$($row.name)"; reason = $fault })
            continue
        }
        $site.files.Add([pscustomobject]@{
                fileId = ConvertTo-SpsFileId -ItemId $row.itemId; driveId = $row.driveId; path = "$($row.path)".TrimEnd('/') + "/$($row.name)"; modified = $row.modified
                olderThanDays = [int]$row.olderThanDays; removedVersions = [int]$row.removedVersions; removedBytes = [long]$row.removedBytes
            })
    }
    $Entry.rows = $line - 1
    $Entry.listSha256 = Get-SpsFileSha $Path
}

function Get-SpsRowFault {
    <#
    .SYNOPSIS
        Checks one line of the list: a number or a date the choice of the versions needs is never guessed.
    .NOTES
        Called by: Read-SpsList
        Calls: Test-SpsDate
        Returns: the reason the line is left aside, or $null.
        Writes to the tenant: no
    #>
    param($Row, $Site)
    if (-not $Site) { return "the site '$($Row.siteKey)' is not in the manifest." }
    if (-not $Site.libraries.Contains("$($Row.driveId)")) { return "the library '$($Row.driveId)' is not one of its site in the manifest." }
    if ($Row.itemId -cnotmatch '^01[A-Z2-7]{32}$') { return "itemId '$($Row.itemId)' is not the identifier of a file." }
    if (-not (Test-SpsDate $Row.modified '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$')) { return "modified '$($Row.modified)' is missing or is not a date in UTC." }
    # Empty when the audit has no age for the family of the file: the age of another one would be a guess.
    if ($Row.olderThanDays -notmatch '^[1-9]\d{0,4}$') { return "olderThanDays '$($Row.olderThanDays)' is missing or is not a number of days." }
    if ($Row.removedVersions -notmatch '^[1-9]\d{0,8}$') { return "removedVersions '$($Row.removedVersions)' is missing or is not a number of versions." }
    if ($Row.removedBytes -notmatch '^\d{1,18}$') { return "removedBytes '$($Row.removedBytes)' is missing or is not a number of bytes." }
    $null
}

function Add-SpsConcordance {
    <#
    .SYNOPSIS
        Says where the list is not what the portal wrote. Never a refusal: the client may take lines out.
    .NOTES
        Called by: Read-SpsEntry
        Calls: none
        Returns: nothing; adds the notes to the entry.
        Writes to the tenant: no
    #>
    param($Entry, $List)
    if ($Entry.listSha256 -ne $List['sha256']) { $Entry.notes.Add('The list is not the file the portal wrote: its SHA-256 is another one. The lines it holds now are used.') }
    if ($Entry.rows -ne $List['rows']) { $Entry.notes.Add("The list holds $($Entry.rows) lines, the portal wrote $($List['rows']).") }
    foreach ($site in @($Entry.sites | Where-Object { $_.state -ne 'Discarded' })) {
        if ($site.rows -ne $site.listed['rows']) { $Entry.notes.Add("$($site.url): $($site.rows) lines in the list, the portal counted $($site.listed['rows']).") }
        elseif ($site.bytes -ne $site.listed['bytes']) { $Entry.notes.Add("$($site.url): the bytes of its lines make $($site.bytes), the portal counted $($site.listed['bytes']).") }
    }
}

function Assert-SpsScopeWithinManifest {
    <#
    .SYNOPSIS
        The guard of the scope list: every line must be a library of the manifest given, or the whole list is refused.
    .NOTES
        Called by: Read-SpsEntry
        Calls: Get-SpsFileSha, Read-SpsCsv
        Returns: the libraries kept and the fingerprint of the list; throws on a refusal, naming each line.
        Writes to the tenant: no
    #>
    param([string]$Path, $Entry)
    $urls = @{}
    foreach ($s in $Entry.sites) { foreach ($id in $s.libraries.Keys) { $urls["$($s.siteKey) $id"] = $s.url.TrimEnd('/') } }
    $keys = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $faults = [System.Collections.Generic.List[string]]::new()
    $line = 1
    foreach ($row in Read-SpsCsv -Path $Path -Name 'Scope list' -Columns $SpsScopeColumns) {
        $line++
        $key = "$($row.siteKey) $($row.driveId)"
        if ("$($row.manifestSha256)" -ne $Entry.manifestSha256 -or "$($row.manifestFormat)" -cne $SpsFormatVersion) { $faults.Add("line ${line}: it comes from another manifest") }
        elseif (-not $urls.ContainsKey($key)) { $faults.Add("line ${line}: the library '$($row.driveId)' of the site '$($row.siteKey)' is not in the manifest") }
        elseif ("$($row.siteUrl)".TrimEnd('/') -ne $urls[$key]) { $faults.Add("line ${line}: '$($row.siteUrl)' is not the address of its site in the manifest") }
        else { $null = $keys.Add($key) }
    }
    if ($faults.Count) { throw "Scope list refused, before any sign-in: $($faults -join '; '). Export the list again, and only remove lines. If your spreadsheet showed each line in a single cell, import the exported list as data, separator ;, then remove the lines (see Invoke-SpsOldVersions.md). Nothing was done." }
    if (-not $keys.Count) { throw 'Scope list refused: it has no line of library. Nothing was done.' }
    [pscustomobject]@{ keys = $keys; sha256 = Get-SpsFileSha $Path }
}

function Limit-SpsScope {
    <#
    .SYNOPSIS
        Keeps the files of the libraries of the scope list only.
    .NOTES
        Called by: Read-SpsEntry
        Calls: none
        Returns: nothing; a site left without a file says it is out of the scope.
        Writes to the tenant: no
    #>
    param($Entry, $Keys)
    foreach ($site in $Entry.sites) {
        $had = $site.files.Count
        $kept = @($site.files | Where-Object { $Keys.Contains("$($site.siteKey) $($_.driveId)") })
        $site.files = [System.Collections.Generic.List[object]]::new()
        foreach ($f in $kept) { $site.files.Add($f) }
        if ($had -and -not $kept -and -not $site.state) { $site.reason = 'Outside the scope list of the client: it is not opened.' }
    }
}

function Show-SpsEntryNote {
    <#
    .SYNOPSIS
        Shows what the list says otherwise than the portal, the sites left aside, and how many lines were.
    .NOTES
        Called by: Invoke-SpsCheckMode, Invoke-SpsRun
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Entry)
    foreach ($n in $Entry.notes) { Write-Host "Note: $n" }
    foreach ($s in @($Entry.sites | Where-Object { $_.state })) { Write-Host "Site left aside: $($s.siteKey) $($s.url): $($s.reason)" }
    if (-not $Entry.discarded.Count) { return }
    Write-Host "Lines of the list left aside: $($Entry.discarded.Count). The first ones:"
    foreach ($d in @($Entry.discarded | Select-Object -First 10)) { Write-Host "  line $($d.line): $($d.reason)" }
}
function Assert-SpsNoLeftAccess {
    <#
    .SYNOPSIS
        Shows each right an earlier run may have left, and stops until the client says the site was checked by hand. The
        script takes nothing back: it cannot tell the right it gave before a cut from one the client gave since.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Add-SpsJournalLine, Close-SpsTrace, Get-SpsTrace, Read-SpsCheckedAnswer, Show-SpsTrace
        Returns: nothing; throws on any answer but yes. A simulation only shows them.
        Writes to the tenant: no
    #>
    param($Entry)
    # The one a run at work holds comes first: no question is asked while it works.
    foreach ($trace in @(Get-SpsTrace -AdminUrl $Entry.adminUrl | Sort-Object -Property isHeld -Descending)) {
        Show-SpsTrace -Trace $trace -Sites $Entry.sites
        if ($WhatIfPreference) { continue }
        if ($trace.isHeld) { throw 'Stopped: another run is working. Nothing was done.' }
        $answer = Read-SpsCheckedAnswer
        $said = if ($answer -eq 0) { 'Checked' } elseif ($answer -eq 1) { 'NotYet' } else { 'NotAsked' }
        # Its name only: its folder may name a person.
        $journal = if ($trace.journal) { Split-Path -Leaf $trace.journal }
        Add-SpsJournalLine -Kind 'LeftAccess' -Data ([ordered]@{ url = $trace.url; askedOn = $trace.askedOn; journal = $journal; answer = $said })
        if ($said -ne 'Checked') { throw 'Stopped: check the site above, then run the script again in a PowerShell window. Nothing was done.' }
        Close-SpsTrace -Path $trace.path
    }
}

function Show-SpsTrace {
    <#
    .SYNOPSIS
        Shows what a trace says of a right, and what the client has to do by hand.
    .NOTES
        Called by: Assert-SpsNoLeftAccess, Invoke-SpsCheckMode
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Trace, $Sites)
    if ($Trace.isHeld) {
        Write-Host "[WARNING] Another run is working on $(if ($Trace.url) { $Trace.url } else { 'a site' }) now, on this computer. Wait for its end. If none is, close the PowerShell windows the script ran in."
        return
    }
    $path = 'SharePoint admin center, Active sites, the site, Membership, Site admins.'
    if (-not $Trace.url) {
        Write-Host "[WARNING] The script does not know whether an earlier run left a right: $($Trace.path) cannot be read."
        Write-Host "Check each site by hand: $path The sites of this manifest, if that run worked from it:"
        foreach ($site in $Sites) { Write-Host "  $($site.url)" }
        Write-Host 'Remove from their admins the account of that run, unless you gave it that right yourself. This script will not remove it.'
        return
    }
    Write-Host '[WARNING] An earlier run stopped while it was working on a site. Its account may still administer it:'
    Write-Host "  Site:          $($Trace.url)"
    Write-Host "  Account:       $($Trace.account)"
    Write-Host "  Asked for on:  $($Trace.askedOn)"
    Write-Host "  Journal:       $($Trace.journal)"
    Write-Host "Check it by hand: $path"
    Write-Host "Remove $($Trace.account) from the admins of this site, unless you gave it that right yourself. This script will not remove it."
}

function Read-SpsCheckedAnswer {
    <#
    .SYNOPSIS
        Asks whether the site shown was checked by hand, Not yet being proposed. No parameter of the script answers.
    .NOTES
        Called by: Assert-SpsNoLeftAccess
        Calls: none
        Returns: 0 for yes, 1 for not yet, -1 when there is no window to ask in.
        Writes to the tenant: no
    #>
    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
        [System.Management.Automation.Host.ChoiceDescription]::new('&Yes, go on', 'You looked at its admins. The script forgets that right, and goes on.')
        [System.Management.Automation.Host.ChoiceDescription]::new('&Not yet, stop here', 'Nothing is done. The next run asks again.')
    )
    try { $Host.UI.PromptForChoice('A right an earlier run may have left', 'Have you checked what is shown above?', $choices, 1) } catch { -1 }
}

function Open-SpsSession {
    <#
    .SYNOPSIS
        Loads the module, then signs in.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Import-SpsModule, Open-SpsTenant
        Returns: nothing; the session, the version of the module and the print of the account are in the run.
        Writes to the tenant: no
    #>
    param([string]$AdminUrl, [string]$TenantId)
    Import-SpsModule
    Open-SpsTenant -AdminUrl $AdminUrl -TenantId $TenantId
}

function Import-SpsModule {
    <#
    .SYNOPSIS
        Loads the module in the Windows PowerShell session it needs, and refuses a version that was not tried.
    .NOTES
        Called by: Invoke-SpsCheckMode, Open-SpsSession
        Calls: Assert-SpsModuleVersion
        Returns: nothing; the session and the version of the module are in the run.
        Writes to the tenant: no
    #>
    if (-not $IsWindows) { throw "This script runs on Windows only: the module $SpsModule needs it." }
    # The import is local: -WhatIf and a strong confirmation are for the gestures, not for it.
    try {
        & {
            $WhatIfPreference = $false
            $ConfirmPreference = 'None'
            Import-Module -Name Microsoft.Online.SharePoint.PowerShell -RequiredVersion $SpsModuleVersion -UseWindowsPowerShell -Scope Global -DisableNameChecking -WarningAction SilentlyContinue -ErrorAction Stop
        }
    } catch {
        # A computer never set refuses every script in Windows PowerShell, through which the module is loaded. A new window:
        # the Windows PowerShell of this one is started already, and never reads what is set after.
        $blocked = "If the message says that scripts are disabled, open a new PowerShell 7 window, type this there first: `$env:PSExecutionPolicyPreference = 'RemoteSigned' (it lasts as long as that window); or once for the account, in Windows PowerShell: Set-ExecutionPolicy -Scope CurrentUser RemoteSigned. A policy set by the organisation is changed by its administrator."
        $absent = "If the module is not there, in Windows PowerShell: Install-Module $SpsModule -RequiredVersion $SpsModuleVersion -Scope CurrentUser. It may stay beside another version."
        throw "The module $SpsModule cannot be loaded: $($_.Exception.Message) $blocked $absent Then run the script again in a new window. No sign-in was made."
    }
    $SpsRun.session = Get-PSSession -Name WinPSCompatSession
    $SpsRun.module = [string](Invoke-Command -Session $SpsRun.session -ScriptBlock { [string](Get-Module -Name Microsoft.Online.SharePoint.PowerShell).Version })
    Assert-SpsModuleVersion -Version $SpsRun.module
}

function Open-SpsTenant {
    <#
    .SYNOPSIS
        Signs in to the admin centre, the token asked of the tenant of the manifest only, then reads the role and the account.
    .NOTES
        Called by: Invoke-SpsCheckMode, Open-SpsSession
        Calls: ConvertTo-SpsSafeText, Get-SpsAccountPrint, Install-SpsSessionAccess, Install-SpsSessionCore, Install-SpsSessionReader, Read-SpsAccount
        Returns: nothing; throws when the sign-in fails, or without the role.
        Writes to the tenant: no
    #>
    param([string]$AdminUrl, [string]$TenantId)
    $need = "Sign in as a person who is SharePoint Administrator of the tenant $TenantId, then run the script again. Nothing was done."
    try { Connect-SPOService -Url $AdminUrl -ModernAuth $true -AuthenticationUrl "https://login.microsoftonline.com/$TenantId/oauth2/authorize" -ErrorAction Stop }
    catch { throw "The sign-in to $AdminUrl failed ($(ConvertTo-SpsSafeText -Text $_.Exception.Message)). $need" }
    Install-SpsSessionCore
    Install-SpsSessionReader
    Install-SpsSessionAccess
    # A read that needs the role and reads no site. The token of another tenant gets the same refusal.
    try { $null = Get-SPOTenant -ErrorAction Stop }
    catch { throw "The settings of the tenant were refused ($(ConvertTo-SpsSafeText -Text $_.Exception.Message)): this account is not SharePoint Administrator, or the manifest is not of this tenant. $need" }
    $SpsRun.login = Read-SpsAccount
    $SpsRun.account = Get-SpsAccountPrint -Login $SpsRun.login
}

function Assert-SpsModuleVersion {
    <#
    .SYNOPSIS
        Refuses a window where another version of the module is loaded than the one asked for, alone or beside it, before any
        sign-in.
    .NOTES
        Called by: Import-SpsModule
        Calls: none
        Returns: nothing; throws on another version.
        Writes to the tenant: no
    #>
    param([string]$Version)
    if ($Version -ceq $SpsModuleVersion) { return }
    $seen = if ($Version) { "version $Version" } else { 'a version that could not be read' }
    throw "The module $SpsModule is loaded in this window in $seen. This script was tried with version $SpsModuleVersion only. Open a new PowerShell window, then run the script again there. No sign-in was made."
}

function Get-SpsAgeLimit {
    <#
    .SYNOPSIS
        The limit of age of a line: the date of reference of the audit at 0 h UTC, less the days.
    .NOTES
        Called by: Get-SpsBatchChoice
        Calls: ConvertTo-SpsSecond
        Returns: a number of whole seconds.
        Writes to the tenant: no
    #>
    param([string]$ReferenceDate, [int]$Days)
    (ConvertTo-SpsSecond -Date "${ReferenceDate}T00:00:00Z") - 86400L * $Days
}

function ConvertTo-SpsSecond {
    <#
    .SYNOPSIS
        A date in whole seconds, the fraction dropped: the list carries no finer date.
    .NOTES
        Called by: Get-SpsAgeLimit, Get-SpsBatchChoice, Select-SpsVersion
        Calls: none
        Returns: a number of whole seconds.
        Writes to the tenant: no
    #>
    param([string]$Date, [long]$Ticks)
    if ($Date) { $Ticks = [DateTimeOffset]::Parse($Date, [Globalization.CultureInfo]::InvariantCulture).UtcTicks }
    [long](($Ticks - $Ticks % 10000000) / 10000000)
}

function ConvertTo-SpsFileId {
    <#
    .SYNOPSIS
        The identifier SharePoint gives to a file, read in the one the list carries.
    .NOTES
        Called by: Read-SpsList
        Calls: none
        Returns: a GUID in a string; throws on a text that is no identifier.
        Writes to the tenant: no
    #>
    param([string]$ItemId)
    if ($ItemId -cnotmatch '^01[A-Z2-7]{32}$') { throw "'$ItemId' is not the identifier of a file." }
    # Base 32 after the two first characters: four bytes of the library, then the sixteen of the file.
    $bytes = [System.Collections.Generic.List[byte]]::new()
    $bits = 0
    $value = 0
    foreach ($c in $ItemId.Substring(2).ToCharArray()) {
        $value = (($value -shl 5) -bor 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.IndexOf($c)) -band 0xFFF
        $bits += 5
        if ($bits -ge 8) {
            $bits -= 8
            $bytes.Add([byte](($value -shr $bits) -band 0xFF))
        }
    }
    [string][guid]::new([byte[]]$bytes.GetRange(4, 16))
}

# =====================================================================================================================
# Block 3: Reading
# What runs in the session of the module, the read of a batch of files, and the choice of the versions.
# =====================================================================================================================

function Install-SpsSessionCore {
    <#
    .SYNOPSIS
        Puts in the session of the module the functions that send a request and give back its answer as a text: the
        objects of Microsoft lose their types when they leave that session.
    .NOTES
        Called by: Open-SpsTenant
        Calls: Install-SpsSessionAnswer
        Returns: nothing.
        Writes to the tenant: no
    #>
    Invoke-Command -Session $SpsRun.session -ScriptBlock {
        $global:SpsSessionCount = @{ requests = 0; throttled = 0 }

        # The connection Connect-SPOService opened: two properties Microsoft does not document.
        function global:Get-SpsSessionContext {
            $flags = [Reflection.BindingFlags]'Static,Instance,Public,NonPublic'
            $type = [Microsoft.Online.SharePoint.PowerShell.SPOService]
            $service = $type.GetProperty('CurrentService', $flags).GetValue($null, $null)
            if ($null -eq $service) { throw 'The module holds no connection.' }
            $type.GetProperty('Context', $flags).GetValue($service, $null)
        }

        function global:Get-SpsSessionWeb {
            param([string]$Site)
            $context = Get-SpsSessionContext
            [Microsoft.Online.SharePoint.TenantAdministration.Tenant]::new($context).GetSiteByUrl($Site).RootWeb
        }

        # Builds a request, sends it, and builds it again after the wait Microsoft asks for: a throttled request did nothing.
        function global:Invoke-SpsSessionBatch {
            param([scriptblock]$Build)
            for ($attempt = 1; ; $attempt++) {
                $context = Get-SpsSessionContext
                $null = & $Build
                $global:SpsSessionCount.requests++
                try { $context.ExecuteQuery(); return }
                catch {
                    $response = Get-SpsSessionResponse $_.Exception
                    $isThrottled = $response -and [int]$response.StatusCode -in 429, 503
                    if (-not $isThrottled -or $attempt -ge 6) { throw }
                    $after = 0
                    $isGiven = [int]::TryParse([string]$response.Headers['Retry-After'], [ref]$after)
                    if (-not $isGiven -or $after -lt 1) { $after = 30 }
                    $global:SpsSessionCount.throttled++
                    Start-Sleep -Seconds ([Math]::Min($after, 300))
                }
            }
        }
    }
    Install-SpsSessionAnswer
}

function Install-SpsSessionAnswer {
    <#
    .SYNOPSIS
        Puts in the session of the module the functions that turn a result, or a failure, into a text.
    .NOTES
        Called by: Install-SpsSessionCore
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    Invoke-Command -Session $SpsRun.session -ScriptBlock {
        function global:Get-SpsSessionResponse {
            param($Exception)
            for ($e = $Exception; $e; $e = $e.InnerException) { if ($e -is [Net.WebException] -and $e.Response) { return $e.Response } }
        }

        # What a failure means: NotFound is of one file; Denied and Other may be, the site is asked; the others stop the run.
        function global:Get-SpsSessionFailure {
            param($Exception)
            $response = Get-SpsSessionResponse $Exception
            # A connection lost shows anywhere in the chain of the causes, rarely as the last one.
            $isCut = $false
            for ($e = $Exception; ; $e = $e.InnerException) {
                if ($e.GetType().Name -in 'WebException', 'IOException', 'SocketException', 'TimeoutException') { $isCut = $true }
                if (-not $e.InnerException) { break }
            }
            $type = $e.GetType().Name
            $server = $e.PSObject.Properties['ServerErrorTypeName']
            if ($server -and $server.Value) { $type = "$type / $($server.Value)" }
            # The name of an account never leaves the session.
            $message = "${type}: $($e.Message)" -replace '[^\s"|<>]+@[^\s''"|<>,;]+', '<account>'
            $kind = if ($response -and [int]$response.StatusCode -in 429, 503) { 'Throttled' }
            elseif (($response -and [int]$response.StatusCode -in 401, 403) -or $message -match '\((401|403)\)') { 'SignIn' }
            elseif ($message -match 'UnauthorizedAccess|E_ACCESSDENIED|Access is denied|unauthorized operation') { 'Denied' }
            elseif ($isCut) { 'Broken' }
            elseif ($message -match 'FileNotFoundException|File Not Found') { 'NotFound' }
            else { 'Other' }
            @{ kind = $kind; message = $message }
        }

        function global:Invoke-SpsSessionAnswer {
            param([scriptblock]$Body)
            $ErrorActionPreference = 'Stop'
            $answer = @{ ok = $true; value = $null; kind = $null; message = $null }
            try { $answer.value = & $Body }
            catch {
                $failure = Get-SpsSessionFailure $_.Exception
                $answer.ok = $false
                $answer.kind = $failure.kind
                $answer.message = $failure.message
            }
            $answer.requests = $global:SpsSessionCount.requests
            $answer.throttled = $global:SpsSessionCount.throttled
            $answer | ConvertTo-Json -Depth 6 -Compress
        }
    }
}

function Install-SpsSessionReader {
    <#
    .SYNOPSIS
        Puts in the session of the module the function that reads files, their library and their past versions in one request.
    .NOTES
        Called by: Open-SpsTenant
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    Invoke-Command -Session $SpsRun.session -ScriptBlock {
        function global:Read-SpsSessionFile {
            param([string]$Site, [string[]]$Id)
            $web = Get-SpsSessionWeb $Site
            $read = [System.Collections.Generic.List[object]]::new()
            Invoke-SpsSessionBatch {
                $read.Clear()
                foreach ($i in $Id) {
                    $file = $web.GetFileById([guid]$i)
                    $history = $file.Versions
                    $library = $file.ListItemAllFields.ParentList
                    $context.Load($file)
                    $context.Load($history)
                    $context.Load($library)
                    $read.Add(@{ id = $i; file = $file; history = $history; library = $library })
                }
            }
            # Dates leave as ticks: a date in a text would change its time zone on the way.
            $files = @(foreach ($r in $read) {
                    $versions = @(foreach ($v in $r.history) { @{ id = [int]$v.ID; label = [string]$v.VersionLabel; createdTicks = [long]$v.Created.Ticks; isCurrent = [bool]$v.IsCurrentVersion } })
                    @{ id = $r.id; library = [string]$r.library.Id; label = [string]$r.file.UIVersionLabel; modifiedTicks = [long]$r.file.TimeLastModified.Ticks; versions = $versions }
                })
            @{ files = $files }
        }
    }
}

function Install-SpsSessionAccess {
    <#
    .SYNOPSIS
        Puts in the session of the module the functions that read the account signed in, and whether it administers a site.
    .NOTES
        Called by: Open-SpsTenant
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    Invoke-Command -Session $SpsRun.session -ScriptBlock {
        # The right is given and taken back with the name kept here, never with one read from a file.
        function global:Read-SpsSessionAccount {
            $held = @{}
            Invoke-SpsSessionBatch {
                $held.user = $context.Web.CurrentUser
                $context.Load($held.user)
            }
            $login = ([string]$held.user.LoginName -split '\|')[-1]
            if ($login -notmatch '^[^@\s\p{C}]+@[^@\s\p{C}]+$') { throw 'The name of the account signed in could not be read.' }
            $global:SpsSessionLogin = $login
            $login
        }

        # A site that refuses the account answers with a failure of its own. A failure of the sign-in, 401 or 403, is not that
        # answer: taken for it, a right still there would be read as gone.
        function global:Test-SpsSessionAdministrator {
            param([string]$Site)
            $held = @{}
            try {
                $web = Get-SpsSessionWeb $Site
                Invoke-SpsSessionBatch {
                    $held.user = $web.CurrentUser
                    $context.Load($held.user)
                }
                [bool]$held.user.IsSiteAdmin
            } catch {
                $failure = Get-SpsSessionFailure $_.Exception
                if ($failure.kind -ne 'Denied') { throw }
                $false
            }
        }
    }
}

function Read-SpsAccount {
    <#
    .SYNOPSIS
        Reads the address of the account signed in, and keeps it in the session of the module too.
    .NOTES
        Called by: Open-SpsTenant
        Calls: ConvertFrom-SpsAnswer
        Returns: the address, for the screen and the trace of a right only; throws when it cannot be read: no right could be given.
        Writes to the tenant: no
    #>
    $answer = ConvertFrom-SpsAnswer -Text (Invoke-Command -Session $SpsRun.session -ScriptBlock { Invoke-SpsSessionAnswer { Read-SpsSessionAccount } })
    if (-not $answer.ok) { throw $answer.message }
    $answer.value
}

function Get-SpsAccountPrint {
    <#
    .SYNOPSIS
        The print of an account, the only thing the journal says of it: enough to know the same account again.
    .NOTES
        Called by: Open-SpsTenant
        Calls: none
        Returns: the SHA-256 of its address in small letters.
        Writes to the tenant: no
    #>
    param([string]$Login)
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Login.ToLowerInvariant()))).ToLowerInvariant()
}

function Read-SpsSiteAccess {
    <#
    .SYNOPSIS
        Asks a site whether the account signed in administers it, by a right of its own or by a group.
    .NOTES
        Called by: Assert-SpsSiteAnswer, Invoke-SpsSite, Read-SpsAccessSet, Wait-SpsSiteAccess
        Calls: none
        Returns: the state (AlreadyThere, Missing or Unknown) and the message of a failure. It never throws on an answer.
        Writes to the tenant: no
    #>
    param([string]$Site)
    $text = Invoke-Command -Session $SpsRun.session -ArgumentList $Site -ScriptBlock {
        param($Site)
        Invoke-SpsSessionAnswer { Test-SpsSessionAdministrator $Site }
    }
    $answer = $text | ConvertFrom-Json
    $SpsRun.requests = $answer.requests
    $SpsRun.throttled = $answer.throttled
    $state = if (-not $answer.ok) { 'Unknown' } elseif ($answer.value) { 'AlreadyThere' } else { 'Missing' }
    [pscustomobject]@{ state = $state; message = $answer.message }
}

function Read-SpsAccessSet {
    <#
    .SYNOPSIS
        Reads the access to each site of the list, before any question. A site under retention is not even read.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Read-SpsSiteAccess
        Returns: nothing; each site carries its access and the message of a failure.
        Writes to the tenant: no
    #>
    param($Sites)
    foreach ($site in $Sites) {
        if ($site.holdLibrary -eq 'Present') { continue }
        $read = Read-SpsSiteAccess -Site $site.url
        $site.access = $read.state
        $site.accessMessage = $read.message
    }
}

function Wait-SpsSiteAccess {
    <#
    .SYNOPSIS
        Waits until a site says the state expected: Microsoft takes a moment to spread a right.
    .NOTES
        Called by: Close-SpsSiteAccess, Invoke-SpsSiteWithAccess
        Calls: Read-SpsSiteAccess
        Returns: true once the site says it; false when it never does, or cannot be read.
        Writes to the tenant: no
    #>
    param([string]$Site, [string]$Expected)
    for ($read = 1; $read -le $SpsAccessReads; $read++) {
        if ((Read-SpsSiteAccess -Site $Site).state -eq $Expected) { return $true }
        if ($read -lt $SpsAccessReads) { Start-Sleep -Seconds 2 }
    }
    $false
}

function ConvertFrom-SpsAnswer {
    <#
    .SYNOPSIS
        Reads an answer of the session, counts its requests, and stops on a failure that cannot be of one file.
    .NOTES
        Called by: Read-SpsAccount, Read-SpsFile, Send-SpsVersionBatch
        Calls: none
        Returns: the answer; throws when Microsoft throttles to the end, refuses the sign-in or cannot be reached.
        Writes to the tenant: no
    #>
    param([string]$Text)
    $answer = $Text | ConvertFrom-Json
    $SpsRun.requests = $answer.requests
    $SpsRun.throttled = $answer.throttled
    if (-not $answer.ok -and $answer.kind -in 'Throttled', 'SignIn', 'Broken') { throw "$($answer.kind): $($answer.message)" }
    $answer
}

function Read-SpsFile {
    <#
    .SYNOPSIS
        Reads files of a site and their past versions in one request.
    .NOTES
        Called by: Read-SpsFileSet
        Calls: ConvertFrom-SpsAnswer
        Returns: the answer of the session.
        Writes to the tenant: no
    #>
    param([string]$Site, [string[]]$Id)
    $json = @{ site = $Site; ids = @($Id) } | ConvertTo-Json -Compress
    $text = Invoke-Command -Session $SpsRun.session -ArgumentList $json -ScriptBlock {
        param($Json)
        $asked = $Json | ConvertFrom-Json
        Invoke-SpsSessionAnswer { Read-SpsSessionFile -Site $asked.site -Id @($asked.ids) }
    }
    ConvertFrom-SpsAnswer -Text $text
}

function Assert-SpsSiteAnswer {
    <#
    .SYNOPSIS
        After a failure that may be of one file, asks the site whether it still answers this account. A loss the script does
        not know by its name is then not written as the refusal of each file.
    .NOTES
        Called by: Read-SpsFileSet, Send-SpsVersionBatch
        Calls: Read-SpsSiteAccess
        Returns: nothing; throws when the run must stop.
        Writes to the tenant: no
    #>
    param([string]$Site, $Answer)
    if ($Answer.ok -or $Answer.kind -eq 'NotFound') { return }
    if ((Read-SpsSiteAccess -Site $Site).state -eq 'AlreadyThere') { return }
    throw "The site $Site no longer answers this account ($($Answer.message)). The run stops here."
}

function Read-SpsFileSet {
    <#
    .SYNOPSIS
        Reads a batch of files; when one of them fails the request, reads them one by one to know which.
    .NOTES
        Called by: Complete-SpsRemoval, Get-SpsBatchChoice
        Calls: Assert-SpsSiteAnswer, Read-SpsFile
        Returns: a table by identifier; each value has File, or Kind and Message. Throws when the site no longer answers.
        Writes to the tenant: no
    #>
    param([string]$Site, [string[]]$Id)
    $set = @{}
    $answer = Read-SpsFile -Site $Site -Id $Id
    if ($answer.ok) {
        foreach ($f in $answer.value.files) { $set[$f.id] = @{ File = $f } }
        return $set
    }
    Assert-SpsSiteAnswer -Site $Site -Answer $answer
    foreach ($i in $Id) {
        $one = $answer
        if ($Id.Count -gt 1) {
            $one = Read-SpsFile -Site $Site -Id $i
            Assert-SpsSiteAnswer -Site $Site -Answer $one
        }
        $set[$i] = if ($one.ok) { @{ File = $one.value.files[0] } } else { @{ File = $null; Kind = $one.kind; Message = $one.message } }
    }
    $set
}

function Get-SpsBatchChoice {
    <#
    .SYNOPSIS
        Reads a batch of files of the list, then chooses the versions of each. A file that is no longer in the library of its line
        keeps them all: the client may have taken its new library out of the scope.
    .NOTES
        Called by: Invoke-SpsFileAgain, Invoke-SpsSiteRemoval, Read-SpsPlan
        Calls: ConvertTo-SpsSecond, Get-SpsAgeLimit, Get-SpsLibraryFault, Read-SpsFileSet, Select-SpsVersion
        Returns: an entry per file: its line and what is known of it. Only facts: Get-SpsFileOutcome says its state.
        Writes to the tenant: no
    #>
    param($Site, $Files)
    $set = Read-SpsFileSet -Site $Site.url -Id @($Files | ForEach-Object { $_.fileId })
    foreach ($line in $Files) {
        $read = $set[$line.fileId]
        $entry = @{
            line = $line; failure = $null; choice = $null; note = $null; chosen = @(); held = @(); gapSeconds = $null
            # chosen: the versions aimed at, once and for all; asked: those of the next request. left: those of chosen a read after
            # the request still finds, nothing while there was no such read. kept: those of left that stay on purpose.
            asked = @(); isSent = $false; isAlone = $false; refusal = $null; left = $null; kept = @(); removed = @(); lost = @()
        }
        $fault = if ($read.File) { Get-SpsLibraryFault -DriveId $line.driveId -Library $read.File.library }
        if ($fault) {
            $entry.choice = 'LibraryNotConfirmed'
            $entry.note = $fault
            $entry.held = @($read.File.versions)
        } elseif ($read.File) {
            $limit = Get-SpsAgeLimit -ReferenceDate $Site.referenceDate -Days $line.olderThanDays
            $choice = Select-SpsVersion -File $read.File -ListedSecond (ConvertTo-SpsSecond -Date $line.modified) -AgeLimitSecond $limit -Maximum $line.removedVersions
            $entry.choice = $choice.state
            $entry.note = $choice.message
            $entry.chosen = @($choice.versions)
            $entry.asked = $entry.chosen
            $entry.held = @($read.File.versions)
            $entry.gapSeconds = $choice.gapSeconds
        } else { $entry.failure = @{ kind = $read.Kind; message = $read.Message } }
        $entry
    }
}

function Get-SpsLibraryFault {
    <#
    .SYNOPSIS
        Compares the library a file is in now to the one of its line, where the audit saw it.
    .NOTES
        Called by: Get-SpsBatchChoice
        Calls: none
        Returns: the reason the file is left whole, or $null when both are read and are the same.
        Writes to the tenant: no
    #>
    param([string]$DriveId, [string]$Library)
    # A driveId of Graph is 'b!', then the identifiers of the site, of the web and of the list, sixteen bytes each, in base 64.
    if ($DriveId -cnotmatch '\Ab![A-Za-z0-9_-]{64}\z') { return 'The library of its line has an identifier that could not be read.' }
    $bytes = [Convert]::FromBase64String($DriveId.Substring(2).Replace('-', '+').Replace('_', '/'))
    $listed = [guid]::new([byte[]]$bytes[32..47])
    $now = [guid]::Empty
    if (-not [guid]::TryParse($Library, [ref]$now) -or $now -eq [guid]::Empty) { return 'The library it is in now could not be read.' }
    if ($now -ne $listed) { return 'It is no longer in the library where the audit saw it.' }
    $null
}

function Split-SpsFile {
    <#
    .SYNOPSIS
        Cuts the files of a site in batches, by their index: skipping the first ones again each time would take hours on a long list.
    .NOTES
        Called by: Invoke-SpsSiteRemoval, Read-SpsPlan
        Calls: none
        Returns: the batches, each a list.
        Writes to the tenant: no
    #>
    param($Files)
    $all = @($Files)
    for ($start = 0; $start -lt $all.Count; $start += $SpsBatchSize) {
        $end = [Math]::Min($start + $SpsBatchSize, $all.Count) - 1
        , @($all[$start..$end])
    }
}

function Read-SpsPlan {
    <#
    .SYNOPSIS
        Reads every file of the sites this account administers, before the first gesture, and counts what would go.
    .NOTES
        Called by: Resolve-SpsRunConsent
        Calls: Get-SpsBatchChoice, Get-SpsFileOutcome, Split-SpsFile
        Returns: the sites read, the files and the versions aimed at, the files left as they are and why.
        Writes to the tenant: no
    #>
    param($Sites)
    $plan = [pscustomobject]@{ sites = 0; files = 0; versions = 0; left = 0; why = [ordered]@{} }
    foreach ($site in @($Sites | Where-Object { $_.access -eq 'AlreadyThere' })) {
        $plan.sites++
        $done = 0
        foreach ($batch in Split-SpsFile -Files $site.files) {
            Write-Progress -Activity 'Reading the files of the list, nothing is changed' -Status "$($site.url): $done of $($site.files.Count)"
            foreach ($e in Get-SpsBatchChoice -Site $site -Files $batch) {
                if ($e.choice -eq 'Chosen') { $plan.files++; $plan.versions += @($e.chosen).Count }
                elseif ($e.choice -ne 'AlreadyDone') {
                    $plan.left++
                    $plan.why[(Get-SpsFileOutcome -Entry $e).state]++
                }
            }
            $done += $batch.Count
        }
    }
    Write-Progress -Activity 'Reading the files of the list, nothing is changed' -Completed
    $plan
}

function Select-SpsVersion {
    <#
    .SYNOPSIS
        Chooses the versions of a file that go: past ones at the audit, old enough then. All of them or none: a file that
        holds more than the audit counted is skipped, as a part of them would leave the next run no way to know the rest.
    .NOTES
        Called by: Get-SpsBatchChoice
        Calls: ConvertTo-SpsSecond, Get-SpsPublishedVersion
        Returns: the state (Chosen, AlreadyDone, MoreThanListed or NoVersionAtAudit), the versions, the gap of the dates in
                 seconds and a message.
        Writes to the tenant: no
    #>
    param($File, [long]$ListedSecond, [long]$AgeLimitSecond, [int]$Maximum)
    $past = @(foreach ($v in $File.versions) { [pscustomobject]@{ id = $v.id; label = $v.label; second = ConvertTo-SpsSecond -Ticks $v.createdTicks; isCurrent = $v.isCurrent } })
    # The version of today takes part in the search: it is the one of the audit when nobody saved the file since.
    $today = [pscustomobject]@{ id = [int]::MaxValue; label = $File.label; second = ConvertTo-SpsSecond -Ticks $File.modifiedTicks; isCurrent = $true }
    $thereAtAudit = @($past + $today | Where-Object { $_.second -le $ListedSecond + $SpsToleranceSeconds } | Sort-Object second, id)
    if (-not $thereAtAudit) { return [pscustomobject]@{ state = 'NoVersionAtAudit'; versions = @(); gapSeconds = $null; message = $null } }
    $currentAtAudit = $thereAtAudit[-1]

    $gap = [Math]::Abs($currentAtAudit.second - $ListedSecond)
    $oldEnough = @($thereAtAudit | Select-Object -SkipLast 1 | Where-Object { $_.second -le $AgeLimitSecond - $SpsToleranceSeconds })
    if ($oldEnough.Count -gt $Maximum) {
        $message = "It holds $($oldEnough.Count) versions old enough, the audit counted $Maximum of them: none was touched."
        return [pscustomobject]@{ state = 'MoreThanListed'; versions = @(); gapSeconds = $gap; message = $message }
    }
    # As of the audit: a version published since is not old enough to go.
    $published = @(Get-SpsPublishedVersion -Past @($thereAtAudit | Select-Object -SkipLast 1) -Current $currentAtAudit)
    $versions = @($oldEnough | Where-Object { $_.id -notin $published })
    [pscustomobject]@{ state = if ($versions) { 'Chosen' } else { 'AlreadyDone' }; versions = $versions; gapSeconds = $gap; message = $null }
}

function Get-SpsPublishedVersion {
    <#
    .SYNOPSIS
        The published version behind a current one that is a draft or waits for an approval: readers see it, and Microsoft
        refuses to remove it, which would stop the rest of the batch.
    .NOTES
        Called by: Select-SpsVersion
        Calls: none
        Returns: the identifiers of the versions to keep, or nothing.
        Writes to the tenant: no
    #>
    param($Past, $Current)
    $Past | Where-Object { $_.isCurrent } | ForEach-Object { $_.id }
    if ($Current.label -like '*.0') { return }
    $Past | Where-Object { $_.label -like '*.0' } | Sort-Object id | Select-Object -Last 1 | ForEach-Object { $_.id }
}

# =====================================================================================================================
# Block 4: Gestures
# The run, the access to a site, given and taken back, then the removal of the versions chosen, batch by batch, each read again.
# =====================================================================================================================

function Invoke-SpsRun {
    <#
    .SYNOPSIS
        The run: reads everything, shows what it will do, asks, works site by site. Its journal ends whatever happens.
    .NOTES
        Called by: main flow
        Calls: Add-SpsHeaderLine, Assert-SpsNoLeftAccess, Complete-SpsRun, ConvertTo-SpsSafeText, Get-SpsSiteToOpen, Invoke-SpsSiteSet, New-SpsRun, Open-SpsSession, Read-SpsAccessSet, Read-SpsEntry, Request-SpsAccessConsent, Resolve-SpsRunConsent, Resolve-SpsRunPath, Show-SpsEntryNote, Show-SpsResult
        Returns: nothing; throws when the run stops before its end.
        Writes to the tenant: yes (RecycleVersions, and the access agreed)
    #>
    param([string]$ManifestPath, [string]$ScopePath, [string]$ResumeJournal, [string]$LogPath, [switch]$Confirmed)
    $paths = Resolve-SpsRunPath -ManifestPath $ManifestPath -ScopePath $ScopePath -ResumeJournal $ResumeJournal -LogPath $LogPath
    $SpsRun = New-SpsRun -JournalPath $paths.log -Resumed:([bool]$ResumeJournal)
    try {
        $entry = Read-SpsEntry -ManifestPath $paths.manifest -ScopePath $ScopePath
        Add-SpsHeaderLine -Entry $entry -Resumed:([bool]$ResumeJournal)
        Show-SpsEntryNote -Entry $entry
        $open = @(Get-SpsSiteToOpen -Entry $entry)
        $agreed = @()
        Assert-SpsNoLeftAccess -Entry $entry
        if ($open) {
            Open-SpsSession -AdminUrl $entry.adminUrl -TenantId $entry.tenantId
            Read-SpsAccessSet -Sites $open
            $agreed = @(Request-SpsAccessConsent -Sites $open)
            Resolve-SpsRunConsent -Entry $entry -Sites $open -AgreedKeys $agreed -Confirmed:$Confirmed
        }
        $results = @(Invoke-SpsSiteSet -Sites $entry.sites -AgreedKeys $agreed)
        Show-SpsResult -Results $results
        $SpsRun.isFinished = $true
    } catch {
        $SpsRun.error = ConvertTo-SpsSafeText -Text $_.Exception.Message
        throw
    } finally { Complete-SpsRun }
}

function Request-SpsAccessConsent {
    <#
    .SYNOPSIS
        Shows the sites this account cannot read, and asks whether it may become their administrator while the script works.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Read-SpsAccessAnswer
        Returns: the keys of the sites agreed; none by default, none in a simulation. No parameter of the script answers yes.
        Writes to the tenant: no
    #>
    param($Sites)
    $missing = @($Sites | Where-Object { $_.holdLibrary -ne 'Present' -and $_.access -eq 'Missing' })
    if (-not $missing -or $WhatIfPreference) { return }
    Write-Host "Sites this account does not administer: $($missing.Count). Without that right their files cannot be read."
    foreach ($site in $missing) { Write-Host "  $($site.url)" }
    Write-Host 'If you agree, the script makes this account administrator of one site at a time, works, and takes the right back.'
    Write-Host 'Meanwhile this account can see the content of the site. The audit log of the tenant records both changes.'
    Write-Host 'Do not close this window while it works: nothing could take the right back then. The next run under the same Windows account, on this computer, shows the site and asks you to check it by hand. Ctrl+C stops the script and takes the right back.'
    Write-Host 'You may also answer No, give the right yourself in the SharePoint admin center, and run the script again: it never takes back a right it did not give.'
    if ((Read-SpsAccessAnswer) -eq 0) { $missing | ForEach-Object { $_.siteKey } }
}

function Read-SpsAccessAnswer {
    <#
    .SYNOPSIS
        Asks the question of the access, No being proposed.
    .NOTES
        Called by: Request-SpsAccessConsent
        Calls: none
        Returns: 0 for yes, anything else for no; no when there is no window to ask in.
        Writes to the tenant: no
    #>
    # PromptForChoice and not ShouldContinue: ShouldContinue takes an empty answer as Yes.
    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
        [System.Management.Automation.Host.ChoiceDescription]::new('&Yes', 'Give the right, site by site, and take it back.')
        [System.Management.Automation.Host.ChoiceDescription]::new('&No', 'Leave these sites as they are: they are not verified.')
    )
    try { $Host.UI.PromptForChoice('Access to the sites', 'Make this account administrator of the sites above, one at a time?', $choices, 1) } catch { 1 }
}

function Resolve-SpsRunConsent {
    <#
    .SYNOPSIS
        Reads the files, shows the summary and asks the agreement to remove. Declined, every site is left as it is.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Add-SpsJournalLine, Read-SpsPlan, Read-SpsRunAnswer, Show-SpsSummary
        Returns: nothing; throws when the question cannot be asked.
        Writes to the tenant: no
    #>
    param($Entry, $Sites, [string[]]$AgreedKeys, [switch]$Confirmed)
    # A simulation reads each file once, when it says what would go.
    $plan = if ($WhatIfPreference) { $null } else { Read-SpsPlan -Sites $Sites }
    Show-SpsSummary -Entry $Entry -Sites $Sites -Plan $plan -AgreedKeys $AgreedKeys
    $consent = if ($WhatIfPreference) { 'Simulation' }
    elseif (-not $plan.versions -and -not $AgreedKeys) { 'NothingToRemove' }
    elseif ($Confirmed) { 'Parameter' }
    else {
        $answer = Read-SpsRunAnswer
        if ($answer -eq 0) { 'Yes' } elseif ($answer -eq 1) { 'No' } else { 'NotAsked' }
    }
    # Without that answer nothing is removed, even if a file changes before its turn.
    $SpsRun.isAgreed = $consent -in 'Yes', 'Parameter'
    Add-SpsJournalLine -Kind 'Summary' -Data ([ordered]@{ sites = @($Sites).Count; agreed = @($AgreedKeys); plan = $plan; consent = $consent })
    if ($consent -eq 'NotAsked') { throw 'The question could not be asked: there is no window. Run the script in a PowerShell window, or add -Confirm:$false after reading a simulation. Nothing was removed.' }
    if ($consent -ne 'No') { return }
    foreach ($site in $Sites) {
        $site.state = 'Declined'
        $site.reason = 'The removal was declined: nothing was done on this site.'
    }
}

function Read-SpsRunAnswer {
    <#
    .SYNOPSIS
        Asks the question of the removal, No being proposed.
    .NOTES
        Called by: Resolve-SpsRunConsent
        Calls: none
        Returns: 0 for yes, 1 for no, -1 when there is no window to ask in.
        Writes to the tenant: no
    #>
    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
        [System.Management.Automation.Host.ChoiceDescription]::new('&Yes', 'Send the versions of the summary to the recycle bin of their site.')
        [System.Management.Automation.Host.ChoiceDescription]::new('&No', 'Remove nothing.')
    )
    try { $Host.UI.PromptForChoice('Removal of the old versions', 'Send the versions above to the recycle bin of their site?', $choices, 1) } catch { -1 }
}

function Show-SpsSummary {
    <#
    .SYNOPSIS
        Shows what the run is about to do, before its question, and what the client must know to answer it.
    .NOTES
        Called by: Resolve-SpsRunConsent
        Calls: Show-SpsSiteSummary
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Entry, $Sites, $Plan, [string[]]$AgreedKeys)
    Write-Host $SpsStep.text
    Write-Host "Tenant $($Entry.tenantId), admin centre $($Entry.adminUrl), scenario $($Entry.scenario)."
    Write-Host "Account: the one you signed in with, $($SpsRun.account.Substring(0, 12)) in the journal. Its address is kept only in your Windows profile while a right is given, never in the journal."
    Write-Host "Date of the audit: $(@($Sites | ForEach-Object { $_.referenceDate } | Sort-Object -Unique) -join ', ')."
    Write-Host "Sites: $(@($Entry.sites).Count) in the manifest, $(@($Sites).Count) to open, $(@($AgreedKeys).Count) of them with the right you agreed to."
    Show-SpsSiteSummary -Sites $Sites -AgreedKeys $AgreedKeys
    $unlisted = ($Sites | Measure-Object -Property unlistedRows -Sum).Sum
    if ($unlisted) { Write-Host "An audit names 50 000 files at most: $unlisted files of these sites are not in the list, and stay as they are." }
    Write-Host "The script reads the versions by a part of the module of Microsoft that is not documented. It runs only with the version tried ($SpsModuleVersion): an update may stop it, without damage."
    if (-not $Plan) {
        Write-Host 'Simulation: every file this account can read is read, nothing is removed, no right is given.'
        return
    }
    Write-Host "Read: $($Plan.sites) sites. To remove: $($Plan.versions) versions of $($Plan.files) files. Left as they are: $($Plan.left) files."
    if ($Plan.left) {
        $why = foreach ($state in $Plan.why.Keys) { "$($Plan.why[$state]) $(if ($SpsLeftWords[$state]) { $SpsLeftWords[$state] } else { $state })" }
        Write-Host "  Why: $($why -join ', '). The removal leaves them too, and the journal then gives the reason of each."
    }
    Write-Host 'In each file, the current version, the last published one and every version created after the audit always stay.'
    if ($AgreedKeys) { Write-Host 'The files of the sites that need the right are read once it is given: their versions come on top.' }
    Write-Host 'The versions go to the recycle bin of each site: they can be restored from there. The space is freed once the bin is emptied, or after 93 days; the script does not empty it. After that, nothing brings them back.'
}

function Show-SpsSiteSummary {
    <#
    .SYNOPSIS
        Shows the sites not read yet, with the numbers of the audit, then those this account already administers.
    .NOTES
        Called by: Show-SpsSummary
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Sites, [string[]]$AgreedKeys)
    foreach ($site in @($Sites | Where-Object { $_.access -ne 'AlreadyThere' })) {
        $what = if ($site.siteKey -in $AgreedKeys) { 'read once the right is given' }
        elseif ($site.access -eq 'Missing') { 'not verified, this account does not administer it' }
        else { "not verified, it could not be read ($($site.accessMessage))" }
        Write-Host "  $($site.url): $what. The audit counted $(($site.files | Measure-Object -Property removedVersions -Sum).Sum) versions in $(@($site.files).Count) files."
    }
    $known = @($Sites | Where-Object { $_.access -eq 'AlreadyThere' })
    if (-not $known) { return }
    Write-Host "Sites this account already administers: $($known.Count). The script never takes that right back."
    foreach ($site in $known) { Write-Host "  $($site.url)" }
    # Nothing tells a right left by a lost run from an old one: only the client knows.
    Write-Host 'If a run was cut on another computer or under another Windows account, or on a site you did not check, one of these rights may be the one it gave. To check: SharePoint admin center, Active sites, the site, Membership, Site admins.'
}

function Invoke-SpsSiteSet {
    <#
    .SYNOPSIS
        Works on the sites, one after the other. Each has its line in the journal, those after a stop too.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Add-SpsJournalLine, Get-SpsSiteOutcome, Invoke-SpsSite
        Returns: the result of each site.
        Writes to the tenant: yes (RecycleVersions, and the access agreed)
    #>
    param($Sites, [string[]]$AgreedKeys)
    $written = 0
    try {
        foreach ($site in $Sites) {
            Invoke-SpsSite -Site $site -AgreedKeys $AgreedKeys
            $result = Get-SpsSiteOutcome -Site $site
            Add-SpsJournalLine -Kind 'Site' -Data $result
            $written++
            [pscustomobject]$result
        }
    } finally {
        foreach ($site in @($Sites | Select-Object -Skip $written)) { Add-SpsJournalLine -Kind 'Site' -Data (Get-SpsSiteOutcome -Site $site) }
    }
}

function Invoke-SpsSite {
    <#
    .SYNOPSIS
        Works on one site: with the right this account already has, with the one agreed, or not at all.
    .NOTES
        Called by: Invoke-SpsSiteSet
        Calls: Invoke-SpsSiteRemoval, Invoke-SpsSiteWithAccess, Read-SpsSiteAccess
        Returns: nothing; what happened is in the run, and Get-SpsSiteOutcome says the state of the site.
        Writes to the tenant: yes (RecycleVersions, and the access agreed)
    #>
    param($Site, [string[]]$AgreedKeys)
    # Left aside when the entry was read, declined by the client, or under retention: the site is not even read.
    if ($Site.state -or $Site.holdLibrary -eq 'Present') { return }
    $SpsRun.site = @{ key = $Site.siteKey; isOpened = $false; isEnded = $false; reason = $null; treated = 0; skipped = 0; removed = 0 }
    # Read again now: a right someone gave since the first read is not the one of the script, and stays.
    $access = Read-SpsSiteAccess -Site $Site.url
    $isAgreed = $Site.siteKey -in $AgreedKeys
    # The summary counted the files of the sites read then, and named the sites agreed: no other is opened.
    $isKnown = $isAgreed -or $Site.access -eq 'AlreadyThere'
    if ($access.state -eq 'Unknown') { $SpsRun.site.reason = $access.message }
    elseif ($access.state -eq 'AlreadyThere') {
        if ($isKnown) { Invoke-SpsSiteRemoval -Site $Site }
        else { $SpsRun.site.reason = 'The access to this site changed since the question: run the script again.' }
    } elseif ($isAgreed -and -not $WhatIfPreference) {
        $work = Invoke-SpsSiteWithAccess -Site $Site
        $SpsRun.site.reason = $work.reason
    } else { $SpsRun.site.reason = 'This account does not administer the site, and the right was not agreed.' }
    $SpsRun.site.isEnded = $true
}

function Invoke-SpsSiteWithAccess {
    <#
    .SYNOPSIS
        Writes in the journal that the right is asked for, gives it, works, and takes it back whatever happens.
    .NOTES
        Called by: Invoke-SpsSite
        Calls: Add-SpsAccessLine, Close-SpsSiteAccess, ConvertTo-SpsSafeText, Grant-SpsSiteAccess, Invoke-SpsSiteRemoval, Wait-SpsSiteAccess
        Returns: the result of the removal, or a site not verified.
        Writes to the tenant: yes (the access, and RecycleVersions)
    #>
    param($Site)
    $refusal = $null
    # On the disk before the right is asked for: a window closed runs no finally.
    Add-SpsAccessLine -Site $Site -State 'Open'
    try {
        try { Grant-SpsSiteAccess -Site $Site.url -Confirm:$false } catch { $refusal = ConvertTo-SpsSafeText -Text $_.Exception.Message }
        if (-not $refusal -and -not (Wait-SpsSiteAccess -Site $Site.url -Expected 'AlreadyThere')) { $refusal = 'The right was accepted, and the site never said so.' }
        if ($refusal) { [pscustomobject]@{ state = 'NotVerified'; reason = $refusal; aimed = 0; removed = 0; skipped = 0 } }
        else { Invoke-SpsSiteRemoval -Site $Site }
    } finally {
        Close-SpsSiteAccess -Site $Site
    }
}

function Grant-SpsSiteAccess {
    <#
    .SYNOPSIS
        Makes the account signed in administrator of one site. The only place of the script that gives a right.
    .NOTES
        Called by: Invoke-SpsSiteWithAccess
        Calls: none
        Returns: nothing; throws when Microsoft refuses.
        Writes to the tenant: yes (the access, given)
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([string]$Site)
    if ($PSCmdlet.ShouldProcess($Site, 'Make this account administrator of the site')) {
        Invoke-Command -Session $SpsRun.session -ArgumentList $Site -ErrorAction Stop -ScriptBlock {
            param($Site)
            Set-SPOUser -Site $Site -LoginName $global:SpsSessionLogin -IsSiteCollectionAdmin $true -ErrorAction Stop | Out-Null
        }
    }
}

function Revoke-SpsSiteAccess {
    <#
    .SYNOPSIS
        Takes back from the account signed in the right to administer one site. It asks nothing: it always may.
    .NOTES
        Called by: Close-SpsSiteAccess
        Calls: none
        Returns: nothing; throws when Microsoft refuses.
        Writes to the tenant: yes (the access, taken back)
    #>
    param([string]$Site)
    Invoke-Command -Session $SpsRun.session -ArgumentList $Site -ErrorAction Stop -ScriptBlock {
        param($Site)
        Set-SPOUser -Site $Site -LoginName $global:SpsSessionLogin -IsSiteCollectionAdmin $false -ErrorAction Stop | Out-Null
    }
}

function Close-SpsSiteAccess {
    <#
    .SYNOPSIS
        Takes the right back, in three tries, each read again on the site. After them the run stops and says what to do.
    .NOTES
        Called by: Invoke-SpsSiteWithAccess
        Calls: Add-SpsAccessLine, ConvertTo-SpsSafeText, Revoke-SpsSiteAccess, Wait-SpsSiteAccess
        Returns: nothing; throws when the right is still there: no other site is opened.
        Writes to the tenant: yes (the access, taken back)
    #>
    param($Site)
    $isBack = $false
    foreach ($try in 1..3) {
        try {
            Revoke-SpsSiteAccess -Site $Site.url
            $isBack = Wait-SpsSiteAccess -Site $Site.url -Expected 'Missing'
            $reason = 'The site still says this account administers it, or cannot be read.'
        } catch { $reason = ConvertTo-SpsSafeText -Text $_.Exception.Message }
        if ($isBack) { break }
        if ($try -lt 3) { Start-Sleep -Seconds 5 }
    }
    if ($isBack) { Add-SpsAccessLine -Site $Site -State 'TakenBack'; return }
    Write-Host "[WARNING] $($SpsRun.login) STILL ADMINISTERS $($Site.url)"
    Write-Host '[WARNING] Remove it by hand: SharePoint admin center, Active sites, this site, Membership, Site admins.'
    Write-Host '[WARNING] No other site is opened. The next run will ask whether you have checked this site.'
    Add-SpsAccessLine -Site $Site -State 'Left' -Reason $reason
    throw "This account still administers $($Site.url): $reason No other site is opened."
}

function Invoke-SpsSiteRemoval {
    <#
    .SYNOPSIS
        Removes the old versions of the files of one site, batch by batch; a simulation only says what would go.
    .NOTES
        Called by: Invoke-SpsSite, Invoke-SpsSiteWithAccess
        Calls: Add-SpsFileResult, Get-SpsBatchChoice, Invoke-SpsBatchRemoval, Split-SpsFile
        Returns: nothing; throws when the run must stop.
        Writes to the tenant: yes (RecycleVersions)
    #>
    param($Site)
    $SpsRun.site.isOpened = $true
    foreach ($batch in Split-SpsFile -Files $Site.files) {
        $entries = @(Get-SpsBatchChoice -Site $Site -Files $batch)
        # In every case: a run that stops here says what it knows of these files.
        try { Invoke-SpsBatchRemoval -Site $Site -Entries $entries } finally { Add-SpsFileResult -Site $Site -Entries $entries }
    }
}

function Invoke-SpsBatchRemoval {
    <#
    .SYNOPSIS
        Writes what it aims at, asks, reads again. The files of a refused batch are asked again one by one.
    .NOTES
        Called by: Invoke-SpsFileAgain, Invoke-SpsSiteRemoval
        Calls: Add-SpsJournalLine, Complete-SpsRemoval, ConvertTo-SpsFileEntry, Get-SpsFileOutcome, Invoke-SpsFileAgain, Send-SpsVersionBatch
        Returns: nothing; each entry carries what is known of its file.
        Writes to the tenant: yes (RecycleVersions)
    #>
    param($Site, $Entries)
    $chosen = @($Entries | Where-Object { $_.choice -eq 'Chosen' })
    if (-not $chosen -or $WhatIfPreference -or -not $SpsRun.isAgreed) { return }
    # On the disk before the request: a window closed in between leaves the files it aimed at.
    $intended = @{ state = 'Intended'; message = $null }
    Add-SpsJournalLine -Kind 'Intended' -Data ([ordered]@{ siteKey = $Site.siteKey; gesture = 'RecycleVersions'; files = @($chosen | ForEach-Object { ConvertTo-SpsFileEntry -Entry $_ -Outcome $intended -Versions $_.asked }) })
    $refusal = Send-SpsVersionBatch -Site $Site.url -Entries $chosen -Confirm:$false
    $sent = @($chosen | Where-Object { $_.isSent })
    if (-not $sent) { return }
    foreach ($e in $sent) { $e.refusal = $refusal }
    Complete-SpsRemoval -Site $Site -Entries $sent
    # Only a file whose own refusal is not known, or whose request never left: one left unknown is never asked again.
    foreach ($e in $chosen) {
        if ((Get-SpsFileOutcome -Entry $e).state -in 'BatchRefused', 'NotSent') { Invoke-SpsFileAgain -Site $Site -Entry $e }
    }
}

function Invoke-SpsFileAgain {
    <#
    .SYNOPSIS
        Reads a file of a refused batch again, and asks alone for what is left of it. Never for a version the batch did not aim
        at: in all, a file loses what the audit counted, not one more.
    .NOTES
        Called by: Invoke-SpsBatchRemoval
        Calls: Assert-SpsNothingLost, Get-SpsBatchChoice, Invoke-SpsBatchRemoval, Set-SpsFileSight
        Returns: nothing; the entry carries what is known now. Throws when a version not aimed at went meanwhile.
        Writes to the tenant: yes (RecycleVersions)
    #>
    param($Site, $Entry)
    $again = @(Get-SpsBatchChoice -Site $Site -Files @($Entry.line))[0]
    if ($again.failure) {
        $Entry.failure = $again.failure
        return
    }
    if ($Entry.isSent) { Set-SpsFileSight -Entry $Entry -Versions $again.held }
    else {
        # Nothing was asked for this file yet: what is gone of it went by another hand.
        $known = @($again.held) + @($Entry.chosen) | ForEach-Object { $_.id }
        $again.lost = @($Entry.held | Where-Object { $_.id -notin $known })
        foreach ($fact in @($again.Keys)) { $Entry[$fact] = $again[$fact] }
    }
    Assert-SpsNothingLost -Entries @($Entry)
    if ($Entry.isSent) {
        if ($again.choice -eq 'LibraryNotConfirmed') { $Entry.note = $again.note }
        $offered = @(if ($again.choice -eq 'Chosen') { $again.chosen | ForEach-Object { $_.id } })
        $Entry.asked = @($Entry.left | Where-Object { $_.id -in $offered })
        $Entry.kept = @($Entry.left | Where-Object { $_.id -notin $offered })
    }
    if ($Entry.asked) { Invoke-SpsBatchRemoval -Site $Site -Entries @($Entry) }
}

function Set-SpsFileSight {
    <#
    .SYNOPSIS
        Notes what a read after the request says of a file. The only place where the versions left, gone and lost are written:
        all three come from the versions read, none is supposed.
    .NOTES
        Called by: Complete-SpsRemoval, Invoke-SpsFileAgain
        Calls: none
        Returns: nothing; the entry carries it.
        Writes to the tenant: no
    #>
    param($Entry, $Versions)
    $aimed = @($Entry.chosen | ForEach-Object { $_.id })
    $present = @($Versions | ForEach-Object { $_.id })
    $Entry.left = @($Entry.chosen | Where-Object { $_.id -in $present })
    $Entry.removed = @($Entry.chosen | Where-Object { $_.id -notin $present })
    $Entry.lost = @($Entry.held | Where-Object { $_.id -notin $present -and $_.id -notin $aimed })
    # A version seen now and gone at the next read is lost too.
    $seen = @($Entry.held | ForEach-Object { $_.id })
    $Entry.held = @($Entry.held) + @($Versions | Where-Object { $_.id -notin $seen })
}

function Send-SpsVersionBatch {
    <#
    .SYNOPSIS
        Asks Microsoft to send the versions chosen to the recycle bin of the site, a limited number per request.
    .NOTES
        Called by: Invoke-SpsBatchRemoval
        Calls: Assert-SpsSiteAnswer, ConvertFrom-SpsAnswer
        Returns: the refusal of Microsoft, or nothing; throws when the run must stop. Each entry whose request leaves says so.
        Writes to the tenant: yes (RecycleVersions)
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([string]$Site, $Entries)
    if (-not $PSCmdlet.ShouldProcess($Site, "Send old versions of $(@($Entries).Count) files to the recycle bin")) { return 'Not confirmed.' }
    $aimed = @(foreach ($e in $Entries) { foreach ($v in $e.asked) { @{ entry = $e; file = $e.line.fileId; version = $v.id } } })
    for ($start = 0; $start -lt $aimed.Count; $start += $SpsRequestVersions) {
        $end = [Math]::Min($start + $SpsRequestVersions, $aimed.Count) - 1
        $part = @($aimed[$start..$end])
        $json = @{ site = $Site; versions = @($part | ForEach-Object { @{ file = $_.file; version = $_.version } }) } | ConvertTo-Json -Depth 5 -Compress
        # What was read before this request proves nothing after it.
        foreach ($entry in @($part | ForEach-Object { $_.entry })) {
            $entry.isSent = $true
            $entry.isAlone = @($Entries).Count -eq 1
            $entry.left = $null
        }
        $text = Invoke-Command -Session $SpsRun.session -ArgumentList $json -ScriptBlock {
            param($Json)
            $asked = $Json | ConvertFrom-Json
            Invoke-SpsSessionAnswer {
                $web = Get-SpsSessionWeb $asked.site
                Invoke-SpsSessionBatch {
                    $histories = @{}
                    foreach ($v in $asked.versions) {
                        if (-not $histories.ContainsKey($v.file)) { $histories[$v.file] = $web.GetFileById([guid]$v.file).Versions }
                        $histories[$v.file].RecycleByID([int]$v.version)
                    }
                }
            }
        }
        $answer = ConvertFrom-SpsAnswer -Text $text
        if ($answer.ok) { continue }
        # A refusal of another kind is told apart when the files are read again.
        if ($answer.kind -eq 'Denied') { Assert-SpsSiteAnswer -Site $Site -Answer $answer }
        return $answer.message
    }
}

function Complete-SpsRemoval {
    <#
    .SYNOPSIS
        Reads the files again after the request. Stops the run when a version this script did not aim at is gone.
    .NOTES
        Called by: Invoke-SpsBatchRemoval
        Calls: Assert-SpsNothingLost, Read-SpsFileSet, Set-SpsFileSight
        Returns: nothing; the entries carry what was read. One that could not be read keeps nothing in left.
        Writes to the tenant: no
    #>
    param($Site, $Entries)
    $set = Read-SpsFileSet -Site $Site.url -Id @($Entries | ForEach-Object { $_.line.fileId })
    foreach ($e in $Entries) {
        $read = $set[$e.line.fileId]
        if ($read.File) { Set-SpsFileSight -Entry $e -Versions $read.File.versions }
        else { $e.failure = @{ kind = $read.Kind; message = $read.Message } }
    }
    Assert-SpsNothingLost -Entries $Entries
}

function Assert-SpsNothingLost {
    <#
    .SYNOPSIS
        Stops the run when a version this script did not aim at is gone.
    .NOTES
        Called by: Complete-SpsRemoval, Invoke-SpsFileAgain
        Calls: none
        Returns: nothing; throws, naming each version.
        Writes to the tenant: no
    #>
    param($Entries)
    $lost = @($Entries | Where-Object { $_.lost })
    if (-not $lost) { return }
    $names = @($lost | ForEach-Object { "$($_.line.path) ($(@($_.lost | ForEach-Object { $_.label }) -join ', '))" }) -join '; '
    throw "A version this script did not aim at is gone: $names. The run stops here. The recycle bin of the site still holds it, unless it was emptied."
}

# =====================================================================================================================
# Block 5: Journal
# One line of JSON per fact, written on the disk as it happens: a run cut in the middle leaves every line before.
# =====================================================================================================================

function New-SpsRun {
    <#
    .SYNOPSIS
        Opens the journal and starts the counts of the run. A new journal must not exist; a journal resumed is only added to.
    .NOTES
        Called by: Invoke-SpsCheckMode, Invoke-SpsRun
        Calls: none
        Returns: the run: its journal, its session, its counts.
        Writes to the tenant: no
    #>
    param([string]$JournalPath, [switch]$Resumed)
    $run = @{
        journal = $null; path = $JournalPath; login = $null; account = $null; session = $null; module = $null; requests = 0; throttled = 0; removed = 0
        isAgreed = $false; isFinished = $false; site = @{ key = $null }; trace = $null
        whole = @{ files = 0; bytes = [long]0 }; gap = @{ files = 0; largestSeconds = 0 }; error = $null
    }
    # The check of the prerequisites writes no file.
    if (-not $JournalPath) { return $run }
    # CreateNew: the check and the creation are one act, no other run can slip between them.
    $mode = if ($Resumed) { [IO.FileMode]::Append } else { [IO.FileMode]::CreateNew }
    $run.journal = [IO.FileStream]::new($JournalPath, $mode, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    # The last line of a run cut in the middle may have no end: the next one starts on a line of its own.
    if ($Resumed) { $run.journal.Write([byte[]]@(10), 0, 1) }
    $run
}

function Add-SpsJournalLine {
    <#
    .SYNOPSIS
        Adds one line to the journal, and waits until it is on the disk.
    .NOTES
        Called by: Add-SpsAccessLine, Add-SpsFileResult, Add-SpsHeaderLine, Assert-SpsNoLeftAccess, Complete-SpsRun, Invoke-SpsBatchRemoval, Invoke-SpsSiteSet, Resolve-SpsRunConsent
        Calls: ConvertTo-SpsJournalText
        Returns: nothing.
        Writes to the tenant: no
    #>
    param([string]$Kind, $Data)
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-SpsJournalText -Kind $Kind -Data $Data))
    $SpsRun.journal.Write($bytes, 0, $bytes.Length)
    $SpsRun.journal.Flush($true)
}

function ConvertTo-SpsJournalText {
    <#
    .SYNOPSIS
        A line of the journal: its kind first, its time, its data, in ASCII. The folder of a Windows profile holds a name: it
        is taken out here, the only door to the journal, whatever the message and whoever wrote it.
    .NOTES
        Called by: Add-SpsJournalLine
        Calls: none
        Returns: the line, its end included.
        Writes to the tenant: no
    #>
    param([string]$Kind, $Data)
    $line = [ordered]@{ kind = $Kind; at = (Get-Date).ToUniversalTime().ToString('o') }
    foreach ($k in $Data.Keys) { $line[$k] = $Data[$k] }
    $text = $line | ConvertTo-Json -Depth 8 -Compress -EscapeHandling EscapeNonAscii
    foreach ($folder in $env:LOCALAPPDATA, $env:USERPROFILE) {
        if (-not $folder) { continue }
        # As the line writes it: each backslash is double there.
        $written = ($folder | ConvertTo-Json -EscapeHandling EscapeNonAscii).Trim('"')
        # Not the start of a longer name: that one is the profile of someone else, below.
        $text = $text -replace "$([regex]::Escape($written))(?![\w\-]|\.\w|\\u)", '<profile>'
    }
    # Any other way to write one: a short name, slashes, the profile of someone else.
    $text = $text -replace '[a-z]:((\\\\)+|/)Users((\\\\)+|/)([^\\/"''<>|:*?]|''(?=\w)|\\u[0-9a-f]{4})+', '<profile>'
    "$text`n"
}

function Add-SpsAccessLine {
    <#
    .SYNOPSIS
        Says the state of the right on a site: Open before it is asked for, TakenBack once read as gone, Left otherwise. The
        journal tells it; the trace in the profile is there as long as the right may be.
    .NOTES
        Called by: Close-SpsSiteAccess, Invoke-SpsSiteWithAccess
        Calls: Add-SpsJournalLine, Close-SpsTrace, Open-SpsTrace
        Returns: nothing; throws when Open cannot be written in both: no right is then given.
        Writes to the tenant: no
    #>
    param($Site, [string]$State, [string]$Reason)
    if ($State -eq 'TakenBack') {
        # Erased while this run still holds it: another window never sees it free.
        Close-SpsTrace -Path $SpsRun.trace.path
        $SpsRun.trace.stream.Dispose()
        $SpsRun.trace = $null
    }
    Add-SpsJournalLine -Kind 'Access' -Data ([ordered]@{ siteKey = $Site.siteKey; url = $Site.url; state = $State; account = $SpsRun.account; reason = $Reason })
    if ($State -eq 'Open') { Open-SpsTrace -Site $Site }
    if ($State -eq 'Left') { $SpsRun.trace.isSaid = $true }
}

function Get-SpsTraceFolder {
    <#
    .SYNOPSIS
        The folder of the traces, in the profile of this Windows account: it depends neither on the manifest nor on the journal.
    .NOTES
        Called by: Close-SpsTrace, Get-SpsTrace, Open-SpsTrace
        Calls: none
        Returns: its path; throws when the profile has none.
        Writes to the tenant: no
    #>
    if (-not $env:LOCALAPPDATA) { throw 'The script does not know whether an earlier run left a right on a site: the profile of this Windows account has no local folder (LOCALAPPDATA). Nothing was done.' }
    Join-Path $env:LOCALAPPDATA $SpsScriptName
}

function Open-SpsTrace {
    <#
    .SYNOPSIS
        Writes the trace of the right about to be asked for, one file, and holds it until the right is gone or the run ends.
        It alone holds the address of the account: the client needs it to look for the right by hand.
    .NOTES
        Called by: Add-SpsAccessLine
        Calls: Close-SpsTrace, Get-SpsTraceFolder
        Returns: nothing; the trace is in the run. Throws when it cannot be written.
        Writes to the tenant: no
    #>
    param($Site)
    $folder = Get-SpsTraceFolder
    $null = [IO.Directory]::CreateDirectory($folder)
    $path = Join-Path $folder "$([guid]::NewGuid()).json"
    $said = [ordered]@{ script = $SpsScriptName; url = $Site.url; account = $SpsRun.login; askedOn = "$((Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)) UTC"; journal = $SpsRun.path }
    # No other window may write in it: that is how it knows this run is at work. Windows frees it if the run is killed.
    $stream = [IO.FileStream]::new($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]'Read, Delete')
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $said))
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    } catch {
        # No right was asked for yet. A disk that refused the bytes refuses them again as the file closes.
        try { $stream.Dispose() } catch { $null = $_ }
        Close-SpsTrace -Path $path
        throw
    }
    $SpsRun.trace = @{ path = $path; url = $Site.url; stream = $stream; isSaid = $false }
}

function Close-SpsTrace {
    <#
    .SYNOPSIS
        Ends a trace, which erases its file on this computer: the site says the right is gone, or the client checked it by hand.
    .NOTES
        Called by: Add-SpsAccessLine, Assert-SpsNoLeftAccess, Open-SpsTrace
        Calls: Get-SpsTraceFolder
        Returns: nothing; only says it when it cannot: the next run then asks about a right already settled.
        Writes to the tenant: no
    #>
    param([string]$Path)
    # In the folder of the traces only, whatever the path given: the journal, or a file of the client, cannot go this way.
    $file = Join-Path (Get-SpsTraceFolder) (Split-Path -Leaf $Path)
    if (-not (Test-Path -LiteralPath $file)) { return }
    # Windows erases the file when this handle closes.
    try { [IO.FileStream]::new($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete', 1, [IO.FileOptions]::DeleteOnClose).Dispose() }
    catch { Write-Host "[WARNING] The trace $file could not be erased ($($_.Exception.Message)). The right it speaks of is settled: delete this file by hand, or the next run asks about it again." }
}

function Get-SpsTrace {
    <#
    .SYNOPSIS
        Reads the traces of this Windows account: a right an earlier run may have left, or the one a run at work holds.
    .NOTES
        Called by: Assert-SpsNoLeftAccess, Invoke-SpsCheckMode
        Calls: Get-SpsAdminUrl, Get-SpsTraceFolder, Read-SpsTrace, Test-SpsTraceHeld
        Returns: each trace; one that cannot be read has no url. Those of another tenant are left out.
        Writes to the tenant: no
    #>
    param([string]$AdminUrl)
    $folder = Get-SpsTraceFolder
    if (-not (Test-Path -LiteralPath $folder)) { return }
    foreach ($file in Get-ChildItem -LiteralPath $folder -Filter '*.json' -File) {
        $isHeld = Test-SpsTraceHeld -Path $file.FullName
        $said = Read-SpsTrace -Path $file.FullName
        # Erased since the folder was read: that run took its right back.
        if (-not $said -and -not (Test-Path -LiteralPath $file.FullName)) { continue }
        if ($said -and $AdminUrl -and (Get-SpsAdminUrl -Sites @($said)) -ne $AdminUrl) { continue }
        [pscustomobject]@{ path = $file.FullName; isHeld = $isHeld; url = $said.url; account = $said.account; askedOn = $said.askedOn; journal = $said.journal }
    }
}

function Test-SpsTraceHeld {
    <#
    .SYNOPSIS
        Tells whether a run at work holds a trace: it lets no one else write in it.
    .NOTES
        Called by: Get-SpsTrace
        Calls: none
        Returns: $true or $false. Windows ends that hold with the run, even killed.
        Writes to the tenant: no
    #>
    param([string]$Path)
    try {
        [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]'ReadWrite, Delete').Dispose()
        $false
    } catch { $_.Exception.InnerException.HResult -eq $SpsSharingViolation }
}

function Read-SpsTrace {
    <#
    .SYNOPSIS
        Reads one trace, and believes it only when it names a site of SharePoint and an account.
    .NOTES
        Called by: Get-SpsTrace
        Calls: Get-SpsAddressFault
        Returns: what it says, for the screen only; nothing when it cannot be read.
        Writes to the tenant: no
    #>
    param([string]$Path)
    $said = try { Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable } catch { $null }
    if ($said -isnot [Collections.IDictionary] -or $said['script'] -cne $SpsScriptName) { return }
    $isSite = -not (Get-SpsAddressFault -Url $said['url'])
    $isAccount = "$($said['account'])" -match '^[^@\s\p{C}]+@[^@\s\p{C}]+$'
    if ($isSite -and $isAccount -and $said['askedOn']) { [pscustomobject]@{ url = [string]$said['url']; account = [string]$said['account']; askedOn = [string]$said['askedOn']; journal = [string]$said['journal'] } }
}

function Add-SpsHeaderLine {
    <#
    .SYNOPSIS
        Writes what binds this run to its script, its manifest and its lists, then the lines left aside.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Add-SpsJournalLine, Get-SpsFileSha
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Entry, [switch]$Resumed)
    Add-SpsJournalLine -Kind 'Header' -Data ([ordered]@{
            script = $SpsScriptName; version = $SpsScriptVersion; scriptSha256 = $(if ($PSCommandPath) { Get-SpsFileSha $PSCommandPath })
            manifestFormat = $SpsFormatVersion; manifestSha256 = $Entry.manifestSha256; listSha256 = $Entry.listSha256; scopeSha256 = $Entry.scopeSha256
            tenantId = $Entry.tenantId; adminUrl = $Entry.adminUrl; scenario = $Entry.scenario
            simulation = [bool]$WhatIfPreference; resumed = [bool]$Resumed; notes = @($Entry.notes)
        })
    if ($Entry.discarded.Count) { Add-SpsJournalLine -Kind 'Rows' -Data ([ordered]@{ rows = @($Entry.discarded) }) }
}

function Complete-SpsRun {
    <#
    .SYNOPSIS
        Writes the last line of the journal, closes it, and says where it is. Says a right that may still be there: a stop by
        the keyboard while it is taken back lets nothing else say it.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: Add-SpsJournalLine
        Returns: nothing.
        Writes to the tenant: no
    #>
    if (-not $SpsRun.isFinished -and -not $SpsRun.error) { $SpsRun.error = 'The run was stopped before its end.' }
    $trace = $SpsRun.trace
    try {
        Add-SpsJournalLine -Kind 'End' -Data ([ordered]@{
                module = $SpsRun.module; removed = $SpsRun.removed; whole = $SpsRun.whole; gap = $SpsRun.gap
                requests = $SpsRun.requests; throttled = $SpsRun.throttled; error = $SpsRun.error
            })
    } finally {
        # Before the journal, which a full disk can keep from closing. The file of the trace stays: the next run shows it.
        if ($trace) { $trace.stream.Dispose() }
        if ($trace -and -not $trace.isSaid) {
            Write-Host "[WARNING] $($SpsRun.login) MAY STILL ADMINISTER $($trace.url)"
            Write-Host '[WARNING] Check it by hand: SharePoint admin center, Active sites, this site, Membership, Site admins.'
            Write-Host '[WARNING] The next run will ask whether you have checked this site.'
        }
        $SpsRun.journal.Dispose()
    }
    Write-Host "Journal: $($SpsRun.path)"
}

function Show-SpsResult {
    <#
    .SYNOPSIS
        Shows how each site ended, then what was removed and what was left.
    .NOTES
        Called by: Invoke-SpsRun
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Results)
    foreach ($group in $Results | Group-Object -Property state) { Write-Host "Sites $($group.Name): $($group.Count)" }
    foreach ($r in @($Results | Where-Object { $_.state -notin 'Done', 'Simulated' })) { Write-Host "  $($r.siteKey): $($r.state). $($r.reason)" }
    Write-Host "Versions sent to the recycle bin: $($SpsRun.removed)."
    if ($SpsRun.whole.files) { Write-Host "Files left whole because they hold more old versions than the audit counted: $($SpsRun.whole.files), $($SpsRun.whole.bytes) bytes of the audit." }
}

function Read-SpsJournalHeader {
    <#
    .SYNOPSIS
        Reads the first line of a journal of this script: the tenant and the manifest it was made for.
    .NOTES
        Called by: Assert-SpsSameRun
        Calls: Read-SpsJournal, Test-SpsGuid
        Returns: the header; throws on a file that is no journal of this script.
        Writes to the tenant: no
    #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "The journal $Path does not exist. Nothing was done." }
    $header = @(Read-SpsJournal -Path $Path -Kind 'Header')[0]
    $isOurs = $header.script -ceq $SpsScriptName -and (Test-SpsGuid $header.tenantId)
    if (-not $isOurs) { throw "$Path is not a journal of this script, $SpsScriptName. Nothing was done." }
    $header
}

function Read-SpsJournal {
    <#
    .SYNOPSIS
        Reads the lines of a journal, the one being written included. A line cut in the middle is left aside.
    .NOTES
        Called by: Read-SpsJournalHeader
        Calls: none
        Returns: the lines, as objects.
        Writes to the tenant: no
    #>
    param([string]$Path, [string]$Kind)
    # Each line starts by its kind: a journal of a long run is not read whole to find a few lines.
    $start = if ($Kind) { '{"kind":"' + $Kind + '"' } else { '{' }
    foreach ($line in Get-Content -LiteralPath $Path) {
        if (-not $line.StartsWith($start)) { continue }
        try { $line | ConvertFrom-Json } catch { Write-Verbose 'A line of the journal is cut.' }
    }
}

function ConvertTo-SpsSafeText {
    <#
    .SYNOPSIS
        Takes the names of accounts out of a message before it reaches the screen or the journal.
    .NOTES
        Called by: Add-SpsVerdict, Close-SpsSiteAccess, Invoke-SpsRun, Invoke-SpsSiteWithAccess, Open-SpsTenant
        Calls: none
        Returns: the message.
        Writes to the tenant: no
    #>
    param([string]$Text)
    # A name may hold an apostrophe before its @.
    $Text -replace '[^\s"|<>]+@[^\s''"|<>,;]+', '<account>'
}

function ConvertTo-SpsFileEntry {
    <#
    .SYNOPSIS
        A file as the journal says it: its identifier, its path, its state, the versions aimed at and those gone.
    .NOTES
        Called by: Add-SpsFileResult, Invoke-SpsBatchRemoval
        Calls: none
        Returns: the entry, an ordered dictionary.
        Writes to the tenant: no
    #>
    param($Entry, $Outcome, $Versions = $Entry.chosen)
    [ordered]@{
        fileId   = $Entry.line.fileId
        path     = $Entry.line.path
        state    = $Outcome.state
        versions = @($Versions | ForEach-Object { $_.label })
        removed  = @($Entry.removed | ForEach-Object { $_.label })
        lost     = @($Entry.lost | ForEach-Object { $_.label })
        message  = $Outcome.message
    }
}

function Add-SpsFileResult {
    <#
    .SYNOPSIS
        Writes the result of a batch, and counts the versions gone and the files whose date is not the one of the list.
    .NOTES
        Called by: Invoke-SpsSiteRemoval
        Calls: Add-SpsJournalLine, ConvertTo-SpsFileEntry, Get-SpsFileOutcome
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Site, $Entries)
    $files = @(foreach ($e in $Entries) {
            $outcome = Get-SpsFileOutcome -Entry $e
            $SpsRun.removed += @($e.removed).Count
            $SpsRun.site.removed += @($e.removed).Count
            if ($outcome.state -in $SpsTreatedStates) { $SpsRun.site.treated++ } else { $SpsRun.site.skipped++ }
            if ($outcome.state -eq 'MoreThanListed') {
                $SpsRun.whole.files++
                $SpsRun.whole.bytes += [long]$e.line.removedBytes
            }
            if ($e.gapSeconds) {
                $SpsRun.gap.files++
                $SpsRun.gap.largestSeconds = [Math]::Max($SpsRun.gap.largestSeconds, $e.gapSeconds)
            }
            ConvertTo-SpsFileEntry -Entry $e -Outcome $outcome
        })
    Add-SpsJournalLine -Kind 'Files' -Data ([ordered]@{ siteKey = $Site.siteKey; files = $files })
}

function Get-SpsFileOutcome {
    <#
    .SYNOPSIS
        Says the state of a file from what is known of it. The only place where it is decided: without a proof, Unknown.
    .NOTES
        Called by: Add-SpsFileResult, Invoke-SpsBatchRemoval, Read-SpsPlan
        Calls: none
        Returns: the state and the message. Every case is in the data model of the script, and has its test.
        Writes to the tenant: no
    #>
    param($Entry)
    $isOpen = @($Entry.left | Where-Object { $_.id -notin @($Entry.kept | ForEach-Object { $_.id }) }).Count -gt 0
    # In this order: the first line that holds is the state.
    $state, $message = if ($Entry.failure.kind -eq 'NotFound') { 'NotFound', "$(if ($Entry.isSent) { 'The request was sent, then the file was no longer there when it was read again: what became of its versions is unknown. ' })$($Entry.failure.message)" }
    elseif ($Entry.isSent -and $null -eq $Entry.left) { 'Unknown', "The request was sent, and the file was not read after it. $($Entry.failure.message)".Trim() }
    elseif ($Entry.isSent -and -not $Entry.left.Count) { 'Removed', $null }
    elseif ($Entry.isSent -and $Entry.failure) { 'NotRead', $Entry.failure.message }
    elseif ($Entry.isSent -and -not $isOpen) { 'Kept', "Its batch was refused. Read again alone, what is left of it is no longer to remove: $(if ($Entry.note) { $Entry.note } else { 'readers see that version, or the file changed.' }) Run the script again to judge it as it is now." }
    elseif ($Entry.isSent -and -not $Entry.refusal) { 'NotRemoved', 'Microsoft accepted the request, the versions are still there.' }
    elseif ($Entry.isSent -and $Entry.isAlone) { 'Refused', $Entry.refusal }
    # The refusal may be the one of another file: this one has none of its own until it is asked again alone.
    elseif ($Entry.isSent) { 'BatchRefused', 'The batch of this file was refused, and the run stopped before the file was asked again alone.' }
    elseif ($Entry.failure) { 'NotRead', $Entry.failure.message }
    elseif ($Entry.choice -in 'AlreadyDone', 'MoreThanListed', 'NoVersionAtAudit', 'LibraryNotConfirmed') { $Entry.choice, $Entry.note }
    elseif ($Entry.choice -ne 'Chosen') { 'Unknown', 'Nothing proves what became of this file.' }
    elseif ($WhatIfPreference) { 'Simulated', $null }
    elseif (-not $SpsRun.isAgreed) { 'NotAgreed', 'This file changed since the summary, which had nothing to remove: no question was asked for it. Run the script again.' }
    else { 'NotSent', 'The run stopped before the request.' }
    [pscustomobject]@{ state = $state; message = $message }
}

function Get-SpsSiteOutcome {
    <#
    .SYNOPSIS
        Says the state of a site from what the run noted. The only place where it is decided: Done needs every file treated.
    .NOTES
        Called by: Invoke-SpsSiteSet
        Calls: none
        Returns: the line of the journal: key, state, reason, versions removed, files skipped.
        Writes to the tenant: no
    #>
    param($Site)
    $seen = $SpsRun.site
    $isHere = $seen.key -eq $Site.siteKey
    $isWhole = $isHere -and $seen.treated -eq @($Site.files).Count
    # In this order: the first line that holds is the state.
    $state, $reason = if ($Site.state) { $Site.state, $Site.reason }
    elseif ($Site.holdLibrary -eq 'Present') { 'UnderRetention', 'The audit saw a retention on this site: Microsoft keeps its versions.' }
    elseif (-not $isHere) { 'NotReached', 'The run stopped before this site.' }
    elseif (-not $seen.isEnded) { 'Stopped', 'The run stopped in this site: its files are in the lines Files. One that has only a line Intended may have been asked: its result is unknown. One that has neither was not touched.' }
    elseif (-not $seen.isOpened) { 'NotVerified', $seen.reason }
    elseif (-not $isWhole) { 'Partial', $null }
    elseif ($WhatIfPreference) { 'Simulated', $null }
    else { 'Done', $null }
    $counted = if ($isHere) { $seen } else { @{ removed = 0; skipped = 0 } }
    [ordered]@{ siteKey = $Site.siteKey; state = $state; reason = $reason; removed = $counted.removed; skipped = $counted.skipped }
}

# =====================================================================================================================
# Main flow
# One mode, chosen by its parameters.
# =====================================================================================================================

Assert-SpsWhatIfMode -Mode $PSCmdlet.ParameterSetName -ResumeJournal $ResumeJournal
if ($PSCmdlet.ParameterSetName -eq 'Export') {
    Export-SpsScopeList -ManifestPath $ManifestPath -OutPath $ExportScopePath
    return
}
if ($CheckOnly) {
    Invoke-SpsCheckMode -ManifestPath $ManifestPath -ScopePath $ScopePath
    return
}
# -Confirm:$false passes the question of the removal, never the one of the access nor the one of a right left.
$isConfirmed = $PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm']
Invoke-SpsRun -ManifestPath $ManifestPath -ScopePath $ScopePath -ResumeJournal $ResumeJournal -LogPath $LogPath -Confirmed:$isConfirmed
