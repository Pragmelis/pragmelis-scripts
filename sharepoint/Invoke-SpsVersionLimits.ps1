#Requires -Version 7.4

<#
.SYNOPSIS
    Sets the document libraries of the sites of an audit manifest to the automatic version limits of Microsoft, then
    queues Microsoft's jobs that trim their existing versions.

.DESCRIPTION
    Sets the document libraries of the sites of an audit manifest (format 1.1, lever L4) to the automatic version
    limits of Microsoft, then queues Microsoft's jobs that trim their existing versions. It runs on the tenant of the
    client, on Windows, signed in with a named account that holds the role SharePoint Administrator, with the formal
    agreement of the client and under its operating rules for this kind of processing. It reads every library first,
    then acts site by site, and reads each library again just before acting on it. The setting is reversible: the
    journal gives the command that puts it back, or says to note the setting when the read lacks it. The jobs are
    irreversible: the versions they delete skip the recycle bin and do not come back; versions under retention are not
    deleted. Run it first with -WhatIf: it reads, writes nothing, and its journal says what would be done.

    Traduction francaise:
    Regle les bibliotheques de documents des sites d'un manifeste d'audit (format 1.1, levier L4) sur les limites de
    versions automatiques de Microsoft, puis lance les taches de Microsoft qui reduisent leurs versions existantes. Il
    s'execute sur le tenant du client, sous Windows, avec un compte nominatif qui detient le role Administrateur
    SharePoint, avec l'accord formel du client et selon ses regles d'exploitation pour ce type de traitement. Il lit
    d'abord toutes les bibliotheques, puis agit site par site, et relit chaque bibliotheque juste avant d'agir. Le
    reglage est reversible : le journal donne la commande qui le remet, ou dit de noter le reglage quand la lecture ne
    le donne pas. Les taches sont irreversibles : les versions qu'elles suppriment ne passent pas par la corbeille et ne
    reviennent pas ; les versions sous retention ne sont pas supprimees. Lancez-le d'abord avec -WhatIf : il lit,
    n'ecrit rien, et son journal dit ce qui serait fait.

    Execution plan:
      1. Refuse -WhatIf outside the run mode, before anything (Assert-SpsWhatIfMode).
      2. In the mode export, write the scope list of every library of the manifest, without signing in, and stop (Export-SpsScopeList).
      3. In the mode check, give a verdict per prerequisite, read no library, write nothing, and stop (Invoke-SpsCheckMode).
      4. In the mode follow, read the progress of each job of a run journal, write nothing in the tenant, write the journal of follow, and stop (Invoke-SpsFollowMode).
      5. Resolve the paths of the manifest and of the journal, open the journal, then reserve its file, held to the end (Resolve-SpsRunPath, Get-SpsBlankJournal, Open-SpsJournalFile).
      6. Check the system, PowerShell, the policy of Windows PowerShell and the module (Test-SpsLocalPrerequisite, Assert-SpsVerdict).
      7. Read the manifest and the scope list, refuse what they cannot use, copy their header to the journal, refuse an exclusion that designates no library (Test-SpsManifestPrerequisite, Add-SpsManifestToJournal, Assert-SpsExclusionWithinManifest).
      8. Plan each site offline, within the scope list, and refuse a manifest of several hosts (Get-SpsRunPlan).
      9. Sign in to the admin centre, the token bound to the tenant of the manifest, and read the role (Test-SpsSessionPrerequisite).
     10. Read the setting of every library of every site, before any gesture (Read-SpsEverySite).
     11. Show the summary, then ask the global confirmation, refused by default (Get-SpsRunSummary, Show-SpsRunSummary, Confirm-SpsRun, Resolve-SpsConsent).
     12. Act site by site: read each library again, set it, queue its jobs (Invoke-SpsEverySiteGesture).
     13. Give each site its state and write the journal, in every case (Complete-SpsJournal, Save-SpsJournal).

    Requirements: Windows; PowerShell 7.4 or later; the module Microsoft.Online.SharePoint.PowerShell, with the commands
    Set-SPOListVersionPolicy and New-SPOListFileVersionBatchDeleteJob (it is imported through Windows PowerShell when
    its commands are missing).

    Execution step: 4. Run it after these actions of the audit, in this order: check the retention, whole sites,
    temporary files, duplicates. Large files, cold files and recycle bins come after it, once its jobs have ended.
    Delete the old versions before archiving files: an archived file keeps all its versions. If your offer allows a new
    analysis of these sites, run a new audit in between: the volumes to archive will be up to date.

    What the gestures are, for each site in automatic mode and each of its libraries in the manifest: the setting of
    the library to the automatic version limits, unless it already is (confirmation Medium); Microsoft's automatic trim
    job on the existing versions (confirmation High); at Standard and Aggressive, the job that deletes the versions
    older than the age of the profile for the scenario (confirmation High). Versions under a retention policy or an
    eDiscovery hold are not deleted: Microsoft gives them an expiration date. The jobs run at Microsoft; the script does
    not wait for them and says in its journal how to follow and stop each one.

    Before the first gesture, the script shows a summary (tenant, scenario, dates of analysis, what is kept and left
    out, the gestures by type) and asks a confirmation, refused by default; each job is then asked again (High).
    -Confirm:$false passes both: read the summary of a simulation first.

    The mode follow (-FollowJournal) reads the progress of each job a run queued, writes nothing in the tenant, shows
    each job with what Microsoft says of it and the command that stops it while it runs, and writes a dated journal of
    follow. Run it again to follow the jobs in time.

.PARAMETER ManifestPath
    The manifest of format 1.1 delivered by the portal (lever L4).

.PARAMETER ExcludeLibrary
    Libraries to leave untouched, by name, by driveId or by list id, each as a value of its own. A value that designates
    no library of the manifest is refused before any sign-in: a name typed wrong would leave nothing untouched.

.PARAMETER LogPath
    The journal (JSON). By default, next to the manifest, named after the script and the time of the run. In the mode
    follow, the journal of follow: by default, next to the followed journal. The file of the journal is created when
    the run starts, before any connection, and held open to its end: a file that exists already, or a path that cannot
    be created, is refused before anything is done, and no other run can write over the journal or remove it meanwhile.
    In the mode follow, the file is created after the sign-in, before the first job is read. If the file cannot be
    written at the end (a network drive cut meanwhile), the journal goes to a new file next to it, or else in the
    temporary folder of the account: the path the script shows last is the one to keep.

.PARAMETER ScopePath
    The scope list: the file written by -ExportScopePath for this manifest, from which the client removed the libraries
    to leave untouched. Only the libraries it keeps are read and acted on. A line that is not in the manifest, or a list
    written for another manifest, refuses the whole list before any sign-in.

.PARAMETER ExportScopePath
    The mode export: writes to this new file the scope list of every library of the manifest (CSV, separator ;, UTF-8),
    with the fingerprint of the manifest on each line, then stops. It does not sign in and writes nothing in the tenant.
    An apostrophe is added in a name of library where a spreadsheet would start a formula.

.PARAMETER FollowJournal
    The mode follow: the journal of a run of this script. Each job it queued is read at Microsoft, in reading only; a
    journal of a simulation, of another script or of another tenant than the sign-in is refused before any job is read.
    Microsoft gives only the latest job of a library: when it is not the one of the journal, the state is OtherJob.

.PARAMETER CheckOnly
    The mode check: a verdict per prerequisite, with what remedies it; it reads no library and writes nothing in the
    tenant nor on the disk. It ends in failure when a prerequisite is missing.

.EXAMPLE
    .\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifest.json -ExportScopePath .\scope.csv

.EXAMPLE
    .\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifest.json -ScopePath .\scope.csv -CheckOnly

.EXAMPLE
    .\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifest.json -ScopePath .\scope.csv -WhatIf

.EXAMPLE
    .\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifest.json -ExcludeLibrary 'Archives projet'

.EXAMPLE
    .\Invoke-SpsVersionLimits.ps1 -FollowJournal .\Invoke-SpsVersionLimits-20261211-090000.json

.NOTES
    Version 1.0.4. Published by Pragmelis under the MIT licence. Its SHA-256 is given by the README of its folder in the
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
    [Parameter(ParameterSetName = 'Run')] [string[]]$ExcludeLibrary = @(),
    [Parameter(ParameterSetName = 'Run')]
    [Parameter(ParameterSetName = 'Follow')] [string]$LogPath,
    [Parameter(Mandatory, ParameterSetName = 'Check')] [switch]$CheckOnly,
    [Parameter(Mandatory, ParameterSetName = 'Export')] [string]$ExportScopePath,
    [Parameter(Mandatory, ParameterSetName = 'Follow')] [string]$FollowJournal
)

$ErrorActionPreference = 'Stop'

$SpsScriptName = 'Invoke-SpsVersionLimits'
$SpsScriptVersion = '1.0.4'
$SpsFormatVersion = '1.1'
$SpsLever = 'L4'
$SpsMinimumAgeDays = 30          # Microsoft deletes no version younger than 30 days.
$SpsMaxAttempts = 6              # bounded retries on 429 and 503
$SpsScenarios = 'Prudent', 'Standard', 'Aggressive'
$SpsStep = [ordered]@{
    number = 4
    before = @('check the retention', 'whole sites', 'temporary files', 'duplicates')
    text   = 'This script is step 4. Run it after these actions of the audit: check the retention, whole sites, temporary files, duplicates. Wait for the end of its jobs before the next actions. Delete the old versions before archiving files. If your offer allows a new analysis of these sites, run a new audit in between: the volumes to archive will be up to date.'
}
$SpsGestures = 'Setting', 'AutomaticTrimJob', 'DeleteBeforeDaysJob'   # the gestures of the journal
$SpsCommands = 'Connect-SPOService', 'Get-SPOTenant', 'Get-SPOListVersionPolicy', 'Set-SPOListVersionPolicy', 'New-SPOListFileVersionBatchDeleteJob', 'Get-SPOListFileVersionBatchDeleteJobProgress'
# The states of a job that runs no more, as Microsoft names them (to confirm at the simulation): no stop command for them.
$SpsNoJobStates = 'NoRequestFound', 'NoTrimJobFound'   # Microsoft has no job for the library
$SpsFinishedStates = @('Completed', 'CompleteSuccess', 'Failed', 'Cancelled') + $SpsNoJobStates
# The mode Microsoft gives in BatchDeleteMode for the job of each gesture, as read on a tenant.
$SpsJobModes = @{ AutomaticTrimJob = 'AutomaticTrim'; DeleteBeforeDaysJob = 'DeleteOlderThanDays' }
$SpsClockMarginMinutes = 5       # the clock of the workstation may be that far from the one of Microsoft
$SpsScopeColumns = 'siteKey', 'siteUrl', 'library', 'listId', 'manifestFormat', 'manifestSha256'   # the scope list
$SpsOutsideScope = 'Outside the scope list of the client.'
$SpsOnWindows = $IsWindows       # read once: the check of the module tests its refusal on another platform

function Assert-SpsWhatIfMode {
    <#
    .SYNOPSIS
        Refuses -WhatIf outside the run mode: the other modes write nothing in the tenant already.
    .NOTES
        Called by: main flow
        Calls: none
        Returns: nothing; throws on a refusal.
        Writes to the tenant: no
    #>
    param([string]$Mode)
    if ($WhatIfPreference -and $Mode -ne 'Run') {
        throw "-WhatIf goes with the run mode only: the mode $Mode writes nothing in the tenant. Run it again without -WhatIf. Nothing was done."
    }
}

function Resolve-SpsDiskPath {
    <#
    .SYNOPSIS
        A path given to the script, made absolute from the location of the session, and refused off the disk.
    .NOTES
        Called by: Export-SpsScopeList, Invoke-SpsCheckMode, Invoke-SpsFollowMode, Read-SpsScopeFile, Resolve-SpsRunPath
        Calls: none
        Returns: the full path.
        Writes to the tenant: no
    #>
    param([string]$Name, [string]$Value)
    # A relative path is the session's (Set-Location), not the process's: .NET would resolve it from the folder the
    # process was started from, and the journal would not be next to the manifest.
    $provider = $null; $drive = $null
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Value, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') { throw "-$Name $Value is not a folder of the disk ($($provider.Name)): run the script from a folder of the disk. Nothing was done." }
    $full
}

# =====================================================================================================================
# Block 2: Checks
# The modes that stop before the run, the journal it reserves, then the manifest, the plan of each site, the module and
# the sign-in: everything is refused here, before any read of a library.
# =====================================================================================================================

function Export-SpsScopeList {
    <#
    .SYNOPSIS
        The mode export: writes the scope list of every library of the manifest to a new file, without signing in.
    .NOTES
        Called by: main flow
        Calls: Resolve-SpsDiskPath, Read-SpsManifest, Get-SpsFileSha, Get-SpsManifestLibrary, ConvertTo-SpsSheetText
        Returns: nothing; throws on a refusal, before anything is written.
        Writes to the tenant: no
    #>
    param([string]$ManifestPath, [string]$ScopePath)
    $manifestFull = Resolve-SpsDiskPath 'ManifestPath' $ManifestPath
    $out = Resolve-SpsDiskPath 'ExportScopePath' $ScopePath
    if (Test-Path -LiteralPath $out) { throw "The file $out already exists: the scope list is written to a new file. Nothing was written." }
    $manifest = Read-SpsManifest -Path $manifestFull
    $sha = Get-SpsFileSha $manifestFull
    $rows = @(Get-SpsManifestLibrary $manifest | ForEach-Object {
            [pscustomobject][ordered]@{
                siteKey = $_.siteKey; siteUrl = $_.siteUrl; library = ConvertTo-SpsSheetText $_.library; listId = $_.listId
                manifestFormat = $manifest.formatVersion; manifestSha256 = $sha
            } })
    # Separator ; and a BOM: Excel opens it as it is. A field that holds a ; or a quote is quoted.
    $lines = @($SpsScopeColumns -join ';') + @($rows | ConvertTo-Csv -Delimiter ';' -UseQuotes AsNeeded | Select-Object -Skip 1)
    try { [IO.File]::WriteAllText($out, ($lines -join "`r`n") + "`r`n", [Text.UTF8Encoding]::new($true)) }
    catch { throw "The scope list cannot be written to $out ($($_.Exception.Message)). Nothing was written." }
    Write-Information "Scope list: $out ($($rows.Count) libraries). Remove the lines of the libraries to leave untouched, change nothing else, then give it with -ScopePath." -InformationAction Continue
}

function ConvertTo-SpsSheetText {
    <#
    .SYNOPSIS
        Puts a name on one line, with an apostrophe wherever a spreadsheet would start a formula: the name becomes a text.
    .NOTES
        Called by: Export-SpsScopeList, Assert-SpsScopeWithinManifest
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
        The mode check: every prerequisite in its order, a verdict each; no library read, nothing written.
    .NOTES
        Called by: main flow
        Calls: Test-SpsLocalPrerequisite, Resolve-SpsDiskPath, Test-SpsManifestPrerequisite, Get-SpsBlankJournal, Get-SpsRunPlan, Add-SpsNotCheckedVerdict, Test-SpsSessionPrerequisite, Show-SpsVerdict
        Returns: the verdicts, on the pipeline; throws after them when one is missing.
        Writes to the tenant: no
    #>
    param([string]$ManifestPath, [string]$ScopePath)
    $verdicts = [System.Collections.Generic.List[object]]::new()
    Test-SpsLocalPrerequisite -Verdicts $verdicts
    $read = Test-SpsManifestPrerequisite -Path (Resolve-SpsDiskPath 'ManifestPath' $ManifestPath) -ScopePath $ScopePath -Verdicts $verdicts
    $manifest = if ($read) { $read.Manifest } else { $null }
    $moduleReady = @($verdicts | Where-Object { $_.name -in 'Module', 'Commands' -and $_.state -ne 'Ok' }).Count -eq 0
    $plan = if ($manifest) { Get-SpsRunPlan -Journal (Get-SpsBlankJournal) -Manifest $manifest -Scope $read.Scope } else { $null }
    if (-not $moduleReady) { Add-SpsNotCheckedVerdict $verdicts 'The module or its commands are missing.' }
    elseif (-not $manifest) { Add-SpsNotCheckedVerdict $verdicts 'The manifest is refused: its tenant and its admin centre are not known.' }
    # A scope list refused is refused before any connection, in this mode too.
    elseif ($ScopePath -and -not $read.Scope) { Add-SpsNotCheckedVerdict $verdicts 'The scope list is refused: no sign-in before it is put right.' }
    elseif (-not $plan.AdminUrl) { Add-SpsNotCheckedVerdict $verdicts 'No site of the manifest is to be acted on, or its sites name several hosts: nothing to sign in to.' }
    else { Test-SpsSessionPrerequisite -AdminUrl $plan.AdminUrl -TenantId $manifest.tenantId -Verdicts $verdicts }
    Show-SpsVerdict -Verdicts $verdicts
    $verdicts
    $missing = @($verdicts | Where-Object state -EQ 'Missing' | ForEach-Object name)
    if ($missing) { throw "Prerequisites missing: $($missing -join ', '). Each verdict above says what remedies it." }
}

function Invoke-SpsFollowMode {
    <#
    .SYNOPSIS
        The mode follow: reads the progress of each job a run journal queued, then writes the journal of follow.
    .NOTES
        Called by: main flow
        Calls: Resolve-SpsDiskPath, Test-SpsLocalPrerequisite, Assert-SpsVerdict, Read-SpsFollowedJournal, Test-SpsSessionPrerequisite, Open-SpsJournalFile, Read-SpsJobProgress, Show-SpsJobProgress, Save-SpsFollowJournal
        Returns: nothing; throws on a refusal.
        Writes to the tenant: no
    #>
    param([string]$JournalPath, [string]$LogPath)
    $path = Resolve-SpsDiskPath 'FollowJournal' $JournalPath
    $log = if ($LogPath) { Resolve-SpsDiskPath 'LogPath' $LogPath } else {
        Join-Path (Split-Path -Parent $path) ('{0}-follow-{1}.json' -f $SpsScriptName, (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    $folder = Split-Path -Parent $log
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "The folder of the journal does not exist: $folder. Nothing was read." }
    # Never over a file: the followed journal holds the commands that put the settings back.
    if (Test-Path -LiteralPath $log) { throw "The journal of follow exists already: $log. Give another -LogPath, or none. Nothing was read." }
    $verdicts = [System.Collections.Generic.List[object]]::new()
    Test-SpsLocalPrerequisite -Verdicts $verdicts
    Assert-SpsVerdict -Verdicts $verdicts
    # The journal is refused offline, before any sign-in; the sign-in then proves its tenant, as in the run.
    $followed = Read-SpsFollowedJournal -Path $path
    Test-SpsSessionPrerequisite -AdminUrl $followed.AdminUrl -TenantId $followed.TenantId -Verdicts $verdicts
    Assert-SpsVerdict -Verdicts $verdicts
    # Reserved after the refusals, which leave no journal of follow, and before the first job is read: held to the end.
    $file = Open-SpsJournalFile -Path $log -Outcome 'No job was read.'
    try {
        $jobs = @(foreach ($j in $followed.Jobs) { Read-SpsJobProgress -Job $j -EndedAt $followed.EndedAt })
        Show-SpsJobProgress -Jobs $jobs
        Save-SpsFollowJournal -Followed $followed -Jobs $jobs -Verdicts $verdicts -File $file -Path $log
    } finally { $file.Dispose() }
}

function Resolve-SpsRunPath {
    <#
    .SYNOPSIS
        The paths of the manifest and of the journal; a folder of the journal that does not exist is refused here.
    .NOTES
        Called by: main flow
        Calls: Resolve-SpsDiskPath
        Returns: an object with Manifest and Log, both full paths.
        Writes to the tenant: no
    #>
    param([string]$ManifestPath, [string]$LogPath)
    $manifest = Resolve-SpsDiskPath 'ManifestPath' $ManifestPath
    $log = if ($LogPath) { Resolve-SpsDiskPath 'LogPath' $LogPath } else { $null }
    if (-not $log) {
        $name = '{0}-{1}.json' -f $SpsScriptName, (Get-Date -Format 'yyyyMMdd-HHmmss')
        $log = Join-Path (Split-Path -Parent $manifest) $name
    }
    # Refused before any connection: the journal holds the way back and the commands that follow and stop the jobs, and
    # the administrator must find it where they asked for it.
    $folder = Split-Path -Parent $log
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "The folder of the journal does not exist: $folder. Nothing was done." }
    [pscustomobject]@{ Manifest = $manifest; Log = $log }
}

function Get-SpsBlankJournal {
    <#
    .SYNOPSIS
        The journal of the run, blank, with the fingerprint of this script.
    .NOTES
        Called by: Invoke-SpsCheckMode, main flow
        Calls: none
        Returns: the journal, an ordered dictionary.
        Writes to the tenant: no
    #>
    $sha = try { (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant() } catch { $null }
    [ordered]@{
        header    = [ordered]@{
            script    = [ordered]@{ name = $SpsScriptName; version = $SpsScriptVersion; sha256 = $sha }
            startedAt = (Get-Date).ToUniversalTime().ToString('o')
            mode      = if ($WhatIfPreference) { 'WhatIf' } else { 'Run' }
            step      = $SpsStep
            notes     = [System.Collections.Generic.List[string]]::new()
            prerequisites = [System.Collections.Generic.List[object]]::new()
        }
        sites     = [System.Collections.Generic.List[object]]::new()
        libraries = [System.Collections.Generic.List[object]]::new()
        summary   = [ordered]@{}
        footer    = [ordered]@{
            settingNote = 'The automatic setting applies to the future versions of a library; the jobs trim its existing versions.'
            follow      = 'Get-SPOListFileVersionBatchDeleteJobProgress -Site <url> -List ([guid]''<listId>'') reads the progress of a job (each job in jobs gives its own, ready to copy).'
            stop        = 'Remove-SPOListFileVersionBatchDeleteJob -Site <url> -List ([guid]''<listId>'') stops a job (each job in jobs gives its own, ready to copy). Versions already deleted do not come back: they skip the recycle bin.'
            retention   = 'Versions under a retention policy or an eDiscovery hold are not deleted: Microsoft gives them an expiration date instead.'
            jobs        = [System.Collections.Generic.List[object]]::new()
        }
    }
}

function Open-SpsJournalFile {
    <#
    .SYNOPSIS
        Reserves the journal before anything is done: creates its file, refused if it exists or cannot be created, and
        holds it open to the end, so that no other run writes over it or removes it meanwhile.
    .NOTES
        Called by: Invoke-SpsFollowMode, main flow
        Calls: none
        Returns: the file, open for writing, open for reading to the others.
        Writes to the tenant: no
    #>
    param([string]$Path, [string]$Outcome)
    # CreateNew: the check and the creation are one act of the file system, no run can slip between them. A name that
    # Windows refuses, or a path that ends on a folder, fails here, before the gestures, not after them.
    try { return [IO.FileStream]::new($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read) }
    catch {
        $exists = try { Test-Path -LiteralPath $Path } catch { $false }
        if ($exists) { throw "The journal exists already: $Path. Give another -LogPath, or none. $Outcome" }
        $reason = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
        throw "The journal cannot be created at $Path ($reason). Give another -LogPath. $Outcome"
    }
}

function Read-SpsFollowedJournal {
    <#
    .SYNOPSIS
        Reads the journal to follow and refuses, offline, what is not the journal of a run of this script with jobs.
    .NOTES
        Called by: Invoke-SpsFollowMode
        Calls: Get-SpsField, Test-SpsGuid, Assert-SpsFollowedJob, ConvertTo-SpsUtcDate, Get-SpsFileSha
        Returns: an object with Path, Sha, TenantId, AdminUrl, EndedAt (null when the journal lacks it) and Jobs.
        Writes to the tenant: no
    #>
    param([string]$Path)
    $journal = try { Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop } catch { $null }
    if ($journal -isnot [System.Collections.IDictionary]) { throw "Followed journal refused: it cannot be read as a journal ($Path). Nothing was read." }
    $header = Get-SpsField $journal 'header'
    if ((Get-SpsField (Get-SpsField $header 'script') 'name') -cne $SpsScriptName) { throw "Followed journal refused: it is the journal of another script. Nothing was read." }
    if ((Get-SpsField $header 'mode') -ceq 'WhatIf') { throw 'Followed journal refused: it is the journal of a simulation (-WhatIf), where no job was queued. Nothing was read.' }
    $tenantId = Get-SpsField $header 'tenantId'
    if (-not (Test-SpsGuid $tenantId)) { throw 'Followed journal refused: its header names no tenant (tenantId). Nothing was read.' }
    $queued = Get-SpsField (Get-SpsField $journal 'footer') 'jobs'
    if ($queued -isnot [System.Collections.IList] -or $queued.Count -eq 0) { throw 'Followed journal refused: no job was queued in this run, there is nothing to follow. Nothing was read.' }
    $urls = @{}
    foreach ($s in (Get-SpsField $journal 'sites')) { $urls["$(Get-SpsField $s 'siteKey')"] = Get-SpsField $s 'url' }
    $jobs = @(for ($i = 0; $i -lt $queued.Count; $i++) { Assert-SpsFollowedJob -Job $queued[$i] -Number ($i + 1) -Urls $urls })
    $hosts = @($jobs | ForEach-Object { ([uri]$_.url).Host.ToLowerInvariant() } | Sort-Object -Unique)
    if ($hosts.Count -gt 1) { throw "Followed journal refused: its jobs are on several hosts ($($hosts -join ', ')). Nothing was read." }
    $adminUrl = 'https://{0}-admin.sharepoint.com' -f ($hosts[0] -replace '\.sharepoint\.com$', '')
    [pscustomobject]@{ Path = $Path; Sha = Get-SpsFileSha $Path; TenantId = $tenantId; AdminUrl = $adminUrl; EndedAt = ConvertTo-SpsUtcDate (Get-SpsField $header 'endedAt'); Jobs = $jobs }
}

function Assert-SpsFollowedJob {
    <#
    .SYNOPSIS
        Checks one job of the followed journal: a site the journal lists, on SharePoint Online, and a list id.
    .NOTES
        Called by: Read-SpsFollowedJournal
        Calls: Get-SpsField, Test-SpsGuid, Test-SpsSiteAddress
        Returns: the job, with the address of its site.
        Writes to the tenant: no
    #>
    param($Job, [int]$Number, [hashtable]$Urls)
    $siteKey = "$(Get-SpsField $Job 'siteKey')"
    $listId = Get-SpsField $Job 'listId'
    $url = if ($siteKey) { $Urls[$siteKey] } else { $null }
    # The address is checked as the run checks it, by its host: the root site has no slash after it.
    $address = if ($url) { Test-SpsSiteAddress -Url "$url" } else { $null }
    $fault = if (-not $url) { "names the site '$siteKey', which the sites of the journal do not list" }
    elseif (-not (Test-SpsGuid $listId)) { 'has no listId that is a GUID' }
    elseif ($address) { "is refused: $address" }
    if ($fault) { throw "Followed journal refused: job $Number $fault. Nothing was read." }
    [ordered]@{ siteKey = $siteKey; url = "$url"; name = Get-SpsField $Job 'name'; listId = $listId; gesture = Get-SpsField $Job 'gesture' }
}

function ConvertTo-SpsUtcDate {
    <#
    .SYNOPSIS
        A date of a journal or of an answer of Microsoft, in UTC; a date without an offset is one in UTC.
    .NOTES
        Called by: Get-SpsOtherJobReason, Read-SpsFollowedJournal
        Calls: none
        Returns: the date, or $null for a value that is not a date.
        Writes to the tenant: no
    #>
    param($Value)
    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [DateTimeKind]::Unspecified) { return [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc) }
        return $Value.ToUniversalTime()
    }
    $date = [datetime]::MinValue
    $asUtc = [Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal'
    if ([datetime]::TryParse("$Value", [Globalization.CultureInfo]::InvariantCulture, $asUtc, [ref]$date)) { return $date }
    $null
}

function ConvertTo-SpsVerdict {
    <#
    .SYNOPSIS
        One verdict of a prerequisite: its name, Ok, Missing or NotChecked, what was seen, and what remedies it.
    .NOTES
        Called by: Test-SpsLocalPrerequisite, Test-SpsExecutionPolicy, Add-SpsModuleVerdict, Test-SpsManifestPrerequisite, Add-SpsNotCheckedVerdict, Test-SpsSessionPrerequisite
        Calls: none
        Returns: the verdict.
        Writes to the tenant: no
    #>
    param([string]$Name, [string]$State, [string]$Detail, [string]$Remedy)
    [pscustomobject][ordered]@{ name = $Name; state = $State; detail = $Detail; remedy = $Remedy }
}

function Add-SpsNotCheckedVerdict {
    <#
    .SYNOPSIS
        Adds the prerequisites of the sign-in as not checked, with the reason: one they depend on is missing.
    .NOTES
        Called by: Invoke-SpsCheckMode, main flow
        Calls: ConvertTo-SpsVerdict
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Verdicts, [string]$Reason)
    foreach ($n in 'SignIn', 'Tenant', 'Role') { $Verdicts.Add((ConvertTo-SpsVerdict -Name $n -State 'NotChecked' -Detail $Reason)) }
}

function Show-SpsVerdict {
    <#
    .SYNOPSIS
        Shows each verdict of the mode check as text, the remedy under a missing one, before the error that ends the mode.
    .NOTES
        Called by: Invoke-SpsCheckMode
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Verdicts)
    # The verdicts also go on the pipeline, for a script that reads them; the console would not show them when the mode
    # ends on its error, so they are written as text first.
    Write-Information 'Prerequisites (name: state. What was seen; the remedy under each one missing):' -InformationAction Continue
    foreach ($v in $Verdicts) {
        Write-Information ('  {0}: {1}. {2}' -f $v.name, $v.state, $v.detail) -InformationAction Continue
        if ($v.remedy) { Write-Information "    Remedy: $($v.remedy)" -InformationAction Continue }
    }
}

function Test-SpsLocalPrerequisite {
    <#
    .SYNOPSIS
        Checks, in their order, the system, PowerShell, the policy of Windows PowerShell, the module and its commands.
    .NOTES
        Called by: Invoke-SpsCheckMode, Invoke-SpsFollowMode, main flow
        Calls: ConvertTo-SpsVerdict, Test-SpsExecutionPolicy, Add-SpsModuleVerdict
        Returns: nothing; adds five verdicts.
        Writes to the tenant: no
    #>
    param($Verdicts)
    if ($SpsOnWindows) { $Verdicts.Add((ConvertTo-SpsVerdict -Name 'System' -State 'Ok' -Detail 'Windows.')) }
    else { $Verdicts.Add((ConvertTo-SpsVerdict -Name 'System' -State 'Missing' -Detail 'This script runs on Windows only: the module Microsoft.Online.SharePoint.PowerShell needs it.' -Remedy 'Run it on a Windows workstation.')) }
    # An older PowerShell refuses the script before its first line (#Requires): reaching here proves the version.
    $Verdicts.Add((ConvertTo-SpsVerdict -Name 'PowerShell' -State 'Ok' -Detail "PowerShell $($PSVersionTable.PSVersion)."))
    $policy = Test-SpsExecutionPolicy
    $Verdicts.Add($policy)
    Add-SpsModuleVerdict -Verdicts $Verdicts -PolicyBlocks ($policy.state -eq 'Missing')
}

function Test-SpsExecutionPolicy {
    <#
    .SYNOPSIS
        Asks Windows PowerShell its policy, when the module must be imported through it: Restricted blocks the module.
    .NOTES
        Called by: Test-SpsLocalPrerequisite
        Calls: ConvertTo-SpsVerdict
        Returns: the verdict ExecutionPolicy.
        Writes to the tenant: no
    #>
    $name = 'ExecutionPolicy'
    if (-not $SpsOnWindows) { return ConvertTo-SpsVerdict -Name $name -State 'NotChecked' -Detail 'Not on Windows.' }
    $absent = @($SpsCommands | Where-Object { -not (Get-Command -Name $_ -ErrorAction SilentlyContinue) })
    if (-not $absent) { return ConvertTo-SpsVerdict -Name $name -State 'Ok' -Detail 'The commands of the module are already loaded: the policy of Windows PowerShell is not used.' }
    $remedy = "In this window only: `$env:PSExecutionPolicyPreference = 'RemoteSigned', then run the script again; or once for the account, in Windows PowerShell: Set-ExecutionPolicy -Scope CurrentUser RemoteSigned. A policy set by the organisation is changed by its administrator."
    # The child process inherits the environment: a policy set for this window only is the one it reports.
    $policy = try { "$(& powershell.exe -NoProfile -NonInteractive -Command 'Get-ExecutionPolicy')".Trim() }
    catch { return ConvertTo-SpsVerdict -Name $name -State 'Missing' -Detail "Windows PowerShell cannot be asked its policy ($($_.Exception.Message))." -Remedy $remedy }
    if ($policy -in 'Restricted', 'Undefined', '') {
        return ConvertTo-SpsVerdict -Name $name -State 'Missing' -Detail "The policy of Windows PowerShell is '$policy': it blocks the module, which runs through Windows PowerShell." -Remedy $remedy
    }
    ConvertTo-SpsVerdict -Name $name -State 'Ok' -Detail "The policy of Windows PowerShell is $policy."
}

function Add-SpsModuleVerdict {
    <#
    .SYNOPSIS
        Imports the module when its commands are missing, and adds the verdicts Module and Commands.
    .NOTES
        Called by: Test-SpsLocalPrerequisite
        Calls: Assert-SpsModule, ConvertTo-SpsVerdict
        Returns: nothing; adds two verdicts.
        Writes to the tenant: no
    #>
    param($Verdicts, [bool]$PolicyBlocks)
    $module = 'Microsoft.Online.SharePoint.PowerShell'
    if (-not $SpsOnWindows -or $PolicyBlocks) {
        $why = if ($PolicyBlocks) { 'The policy of Windows PowerShell blocks the module.' } else { 'Not on Windows.' }
        foreach ($n in 'Module', 'Commands') { $Verdicts.Add((ConvertTo-SpsVerdict -Name $n -State 'NotChecked' -Detail $why)) }
        return
    }
    $failure = try { Assert-SpsModule; $null } catch { $_.Exception.Message }
    # Assert-SpsModule says which part failed: a module that loads without a command of the script, or one that does not load.
    $lacksCommands = $failure -like "*$module lacks *"
    if (-not $failure) {
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Module' -State 'Ok' -Detail "$module is loaded."))
        # Counted, not named: the journal names only commands the client may copy.
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Commands' -State 'Ok' -Detail "The $($SpsCommands.Count) commands of the module the script uses are there."))
    } elseif ($lacksCommands) {
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Module' -State 'Ok' -Detail "$module is loaded."))
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Commands' -State 'Missing' -Detail $failure -Remedy "Update-Module $module"))
    } else {
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Module' -State 'Missing' -Detail $failure -Remedy "Install-Module $module"))
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Commands' -State 'NotChecked' -Detail 'The module is not loaded.'))
    }
}

function Assert-SpsVerdict {
    <#
    .SYNOPSIS
        Stops the run on the first prerequisite missing, with what was seen and what remedies it.
    .NOTES
        Called by: Invoke-SpsFollowMode, main flow
        Calls: none
        Returns: nothing; throws when a prerequisite is missing.
        Writes to the tenant: no
    #>
    param($Verdicts)
    $missing = @($Verdicts | Where-Object state -EQ 'Missing') | Select-Object -First 1
    if (-not $missing) { return }
    $message = $missing.detail
    if ($missing.remedy -and -not $message.Contains($missing.remedy)) { $message = "$message $($missing.remedy)" }
    throw $message
}

function Test-SpsGuid {
    <#
    .SYNOPSIS
        Tells whether a value is a GUID written as a string.
    .NOTES
        Called by: Assert-SpsFollowedJob, Assert-SpsManifestHeader, Assert-SpsManifestSite, Read-SpsFollowedJournal
        Calls: none
        Returns: $true or $false.
        Writes to the tenant: no
    #>
    param($Value)
    $g = [guid]::Empty
    $Value -is [string] -and [guid]::TryParse($Value, [ref]$g)
}

function Get-SpsField {
    <#
    .SYNOPSIS
        A field of a JSON object read as a dictionary, or $null when it is absent.
    .NOTES
        Called by: Add-SpsManifestToJournal, Assert-SpsExclusionWithinManifest, Assert-SpsFollowedJob, Assert-SpsManifestHeader, Assert-SpsManifestSite, Get-SpsAnalysedRange, Get-SpsManifestLibrary, Get-SpsSitePlan, Read-SpsFollowedJournal, Read-SpsManifest, Resolve-SpsSiteLibrary, Test-SpsSiteAge
        Calls: none
        Returns: the value; a list is returned whole.
        Writes to the tenant: no
    #>
    param($Object, [string]$Name)
    if ($Object -isnot [System.Collections.IDictionary] -or -not $Object.Contains($Name)) { return $null }
    $value = $Object[$Name]
    # A list of one item must stay a list: PowerShell would unroll it on return.
    if ($value -is [System.Collections.IList]) { return , $value }
    $value
}

function Test-SpsManifestPrerequisite {
    <#
    .SYNOPSIS
        Reads the manifest, then the scope list against it, and adds the verdicts Manifest and Scope.
    .NOTES
        Called by: Invoke-SpsCheckMode, main flow
        Calls: Read-SpsManifest, ConvertTo-SpsVerdict, Get-SpsFileSha, Assert-SpsScopeWithinManifest
        Returns: an object with Manifest, Sha and Scope (null without a list, or when it is refused); $null when the
                 manifest is refused.
        Writes to the tenant: no
    #>
    param([string]$Path, [string]$ScopePath, $Verdicts)
    $manifest = try { Read-SpsManifest -Path $Path } catch { $refused = $_.Exception.Message; $null }
    if (-not $manifest) {
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Manifest' -State 'Missing' -Detail $refused -Remedy 'Use the manifest of format 1.1 the portal delivered with the audit, unchanged.'))
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Scope' -State 'NotChecked' -Detail 'The manifest is refused.'))
        return $null
    }
    $sha = Get-SpsFileSha $Path
    $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Manifest' -State 'Ok' -Detail "Format $($manifest.formatVersion), lever $($manifest.lever), tenant $($manifest.tenantId), $(@($manifest.sites).Count) sites."))
    $scope = $null
    if (-not $ScopePath) {
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Scope' -State 'Ok' -Detail 'No scope list: the whole manifest.'))
    } else {
        try {
            # The guard of the scope: a list of the client only restricts the manifest. Before any sign-in.
            $scope = Assert-SpsScopeWithinManifest -Path $ScopePath -Manifest $manifest -ManifestSha $sha
            $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Scope' -State 'Ok' -Detail "The scope list keeps $($scope.Keys.Count) of the $($scope.Total) libraries of the manifest, on $($scope.Sites.Count) sites."))
        } catch {
            $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Scope' -State 'Missing' -Detail $_.Exception.Message -Remedy 'Export the list again from this manifest (-ExportScopePath) and only remove lines from it.'))
        }
    }
    [pscustomobject]@{ Manifest = $manifest; Sha = $sha; Scope = $scope }
}

function Get-SpsFileSha {
    <#
    .SYNOPSIS
        The SHA-256 of the bytes of a file, in small letters: it binds the scope list and the journal to the manifest.
    .NOTES
        Called by: Assert-SpsScopeWithinManifest, Export-SpsScopeList, Read-SpsFollowedJournal, Save-SpsFollowJournal, Test-SpsManifestPrerequisite
        Calls: none
        Returns: the fingerprint.
        Writes to the tenant: no
    #>
    param([string]$Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-SpsManifestLibrary {
    <#
    .SYNOPSIS
        Every library of the manifest, in its order, with its site and its list id; a driveId unreadable is left out.
    .NOTES
        Called by: Export-SpsScopeList, Assert-SpsScopeWithinManifest
        Calls: Get-SpsField, ConvertFrom-SpsDriveId
        Returns: the libraries, each with siteKey, siteUrl, library and listId.
        Writes to the tenant: no
    #>
    param($Manifest)
    foreach ($s in $Manifest.sites) {
        $libraries = Get-SpsField $s 'libraries'
        if ($libraries -isnot [System.Collections.IList]) { continue }
        foreach ($l in $libraries) {
            # Left out, the site of an unreadable driveId is refused by its plan anyway.
            $ids = ConvertFrom-SpsDriveId (Get-SpsField $l 'driveId')
            if (-not $ids) { continue }
            [pscustomobject]@{ siteKey = $s.siteKey; siteUrl = "$(Get-SpsField $s 'url')"; library = "$(Get-SpsField $l 'name')"; listId = $ids.ListId.ToString() }
        }
    }
}

function Assert-SpsScopeWithinManifest {
    <#
    .SYNOPSIS
        The guard of the scope list: every line must be a library of the manifest given, or the whole list is refused.
    .NOTES
        Called by: Test-SpsManifestPrerequisite
        Calls: Read-SpsScopeFile, Get-SpsManifestLibrary, ConvertTo-SpsScopeUrl, Test-SpsScopeLine, ConvertTo-SpsSheetText, Get-SpsFileSha
        Returns: the scope: Keys (site and list id), Sites, Notes, Sha, Total; throws on a refusal, naming each line.
        Writes to the tenant: no
    #>
    param([string]$Path, $Manifest, [string]$ManifestSha)
    $file = Read-SpsScopeFile -Path $Path
    $known = @{}; $urls = @{}
    foreach ($l in Get-SpsManifestLibrary $Manifest) { $known["$($l.siteKey)|$($l.listId)".ToLowerInvariant()] = $l }
    foreach ($s in $Manifest.sites) { $urls[$s.siteKey.ToLowerInvariant()] = ConvertTo-SpsScopeUrl "$($s.url)" }
    $keys = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $sites = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $notes = [System.Collections.Generic.List[string]]::new()
    $faults = [System.Collections.Generic.List[string]]::new()
    $line = 1
    foreach ($row in $file.Rows) {
        $line++
        $why = Test-SpsScopeLine -Row $row -Known $known -Urls $urls -Format $Manifest.formatVersion -ManifestSha $ManifestSha
        if ($why) { $faults.Add("line ${line}: $why"); continue }
        $key = "$($row.siteKey)|$($row.listId)".ToLowerInvariant()
        $null = $sites.Add($row.siteKey)
        # A line given twice is one line. A name that differs is not refused: the library may have been renamed.
        # The same name whatever the export and the spreadsheet did to it: an apostrophe more or less, the spaces around it.
        $name = $known[$key].library
        $given, $expected = foreach ($n in $row.library, $name) { ((ConvertTo-SpsSheetText $n) -creplace "'", '').Trim() }
        $isRenamed = $given -cne $expected
        if ($keys.Add($key) -and $isRenamed) {
            $notes.Add("Scope list, line ${line}: library '$($row.library)' is named '$name' in the manifest; its list id is kept.")
        }
    }
    if (-not $file.Rows) { throw 'Scope list refused: it has no line of library. Nothing was done.' }
    if ($faults.Count) { throw "Scope list refused, before any sign-in: $($faults -join '; '). If your spreadsheet showed each line in a single cell, import the exported list as data, separator ;, then remove the lines (README). Nothing was done." }
    [pscustomobject]@{ Keys = $keys; Sites = $sites; Notes = $notes; Sha = Get-SpsFileSha $file.Path; Total = $known.Count }
}

function Read-SpsScopeFile {
    <#
    .SYNOPSIS
        Reads the scope list: its separator from its header, ; or , ; and refuses a header without a column.
    .NOTES
        Called by: Assert-SpsScopeWithinManifest
        Calls: Resolve-SpsDiskPath
        Returns: an object with Path and Rows; throws on a refusal.
        Writes to the tenant: no
    #>
    param([string]$Path)
    try {
        $full = Resolve-SpsDiskPath 'ScopePath' $Path
        $text = [IO.File]::ReadAllText($full)
    } catch { throw "Scope list refused: it cannot be read ($($_.Exception.Message)). Nothing was done." }
    $lines = @($text -split "`r?`n" | Where-Object { $_.Trim() })
    $header = if ($lines) { $lines[0].TrimStart([char]0xFEFF) } else { '' }
    # A list saved again by another tool may come back with commas.
    $delimiter = if ($header.Contains(';')) { ';' } else { ',' }
    $columns = @($header -split $delimiter | ForEach-Object { $_.Trim().Trim('"') })
    $missing = @($SpsScopeColumns | Where-Object { $_ -notin $columns })
    if ($missing) { throw "Scope list refused: its header lacks the column $($missing -join ', '). Export the list again from the manifest. If a spreadsheet saved it, import it as data, separator ;, then remove the lines (README). Nothing was done." }
    $rows = @(@($header) + @($lines | Select-Object -Skip 1) | ConvertFrom-Csv -Delimiter $delimiter)
    [pscustomobject]@{ Path = $full; Rows = $rows }
}

function Test-SpsScopeLine {
    <#
    .SYNOPSIS
        Checks one line of the scope list against the manifest given.
    .NOTES
        Called by: Assert-SpsScopeWithinManifest
        Calls: ConvertTo-SpsScopeUrl
        Returns: the reason the line is refused, or $null.
        Writes to the tenant: no
    #>
    param($Row, [hashtable]$Known, [hashtable]$Urls, [string]$Format, [string]$ManifestSha)
    if ("$($Row.manifestSha256)".Trim() -ne $ManifestSha) {
        return "manifestSha256 '$($Row.manifestSha256)' is not the fingerprint of the manifest given ($ManifestSha): the list comes from another manifest"
    }
    if ("$($Row.manifestFormat)".Trim() -cne $Format) { return "manifestFormat '$($Row.manifestFormat)' is not the format of the manifest ($Format)" }
    if ([string]::IsNullOrWhiteSpace($Row.siteKey)) { return 'siteKey is missing' }
    if ([string]::IsNullOrWhiteSpace($Row.listId)) { return 'listId is missing' }
    if (-not $Known.ContainsKey("$($Row.siteKey)|$($Row.listId)".ToLowerInvariant())) {
        return "the library of siteKey $($Row.siteKey) and listId $($Row.listId) is not in the manifest"
    }
    if ((ConvertTo-SpsScopeUrl "$($Row.siteUrl)") -ne $Urls[$Row.siteKey.ToLowerInvariant()]) {
        return "siteUrl '$($Row.siteUrl)' is not the address of the site $($Row.siteKey) in the manifest"
    }
    $null
}

function ConvertTo-SpsScopeUrl {
    <#
    .SYNOPSIS
        An address of a site as the scope list compares it: case and final slash ignored.
    .NOTES
        Called by: Assert-SpsScopeWithinManifest, Test-SpsScopeLine
        Calls: none
        Returns: the address, in small letters, without its final slash.
        Writes to the tenant: no
    #>
    param([string]$Url)
    $Url.Trim().TrimEnd('/').ToLowerInvariant()
}

function Read-SpsManifest {
    <#
    .SYNOPSIS
        Reads the whole manifest and refuses it, before any connection, for a format, a lever or a field it cannot use.
    .NOTES
        Called by: Export-SpsScopeList, Test-SpsManifestPrerequisite
        Calls: Get-SpsField, Assert-SpsManifestHeader, Assert-SpsManifestSite
        Returns: the manifest, as a dictionary.
        Writes to the tenant: no
    #>
    param([string]$Path)
    $m = try { Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { throw "Manifest refused: it cannot be read as JSON ($($_.Exception.Message))." }
    if ($m -isnot [System.Collections.IDictionary]) { throw 'Manifest refused: it is not a JSON object.' }

    # formatVersion first, whatever else the manifest holds: a manifest of another format is refused for its format.
    $format = Get-SpsField $m 'formatVersion'
    if ($format -isnot [string] -or $format -ne $SpsFormatVersion) {
        throw "Manifest refused: formatVersion '$format' is not read by this script, which reads format $SpsFormatVersion only."
    }
    $lever = Get-SpsField $m 'lever'
    if ($lever -isnot [string] -or $lever -cne $SpsLever) { throw "Manifest refused: lever '$lever' is not $SpsLever, the lever of this script." }
    Assert-SpsManifestHeader -Manifest $m
    Assert-SpsManifestSite -Manifest $m
    $m
}

function Assert-SpsManifestHeader {
    <#
    .SYNOPSIS
        Refuses a manifest whose script, tenant, date, scenario or sites not read are missing or malformed.
    .NOTES
        Called by: Read-SpsManifest
        Calls: Get-SpsField, Test-SpsGuid
        Returns: nothing; throws on a refusal.
        Writes to the tenant: no
    #>
    param($Manifest)
    $script = Get-SpsField $Manifest 'script'
    $scriptHasName = (Get-SpsField $script 'name') -is [string]
    $scriptHasVersion = (Get-SpsField $script 'version') -is [string]
    $scriptHasSha = "$(Get-SpsField $script 'sha256')" -match '^[0-9a-fA-F]{64}$'
    if (-not ($script -is [System.Collections.IDictionary] -and $scriptHasName -and $scriptHasVersion -and $scriptHasSha)) {
        throw 'Manifest refused: script { name, version, sha256 } is missing or malformed.'
    }
    if (-not (Test-SpsGuid (Get-SpsField $Manifest 'tenantId'))) { throw 'Manifest refused: tenantId is missing or is not a GUID.' }

    $generatedAt = Get-SpsField $Manifest 'generatedAt'
    $date = [datetime]::MinValue
    $isDate = $generatedAt -is [datetime]
    $isDateText = $generatedAt -is [string] -and [datetime]::TryParse($generatedAt, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$date)
    if (-not ($isDate -or $isDateText)) { throw 'Manifest refused: generatedAt is missing or is not a date.' }

    $scenario = Get-SpsField $Manifest 'scenario'
    if ($scenario -isnot [string] -or $scenario -cnotin $SpsScenarios) { throw "Manifest refused: scenario '$scenario' is not Prudent, Standard or Aggressive." }

    $notRead = Get-SpsField (Get-SpsField $Manifest 'excluded') 'notRead'
    $count = Get-SpsField $notRead 'count'
    $countIsNumber = $count -is [long] -or $count -is [int]
    $keysAreList = (Get-SpsField $notRead 'siteKeys') -is [System.Collections.IList]
    if (-not ($notRead -is [System.Collections.IDictionary] -and $countIsNumber -and $keysAreList)) {
        throw 'Manifest refused: excluded.notRead { count, siteKeys } is missing or malformed.'
    }
}

function Assert-SpsManifestSite {
    <#
    .SYNOPSIS
        Refuses a manifest without a list of sites, or with a site key missing, not a GUID or given twice.
    .NOTES
        Called by: Read-SpsManifest
        Calls: Get-SpsField, Test-SpsGuid
        Returns: nothing; throws on a refusal.
        Writes to the tenant: no
    #>
    param($Manifest)
    $sites = Get-SpsField $Manifest 'sites'
    if ($sites -isnot [System.Collections.IList]) { throw 'Manifest refused: sites is missing or is not a list.' }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($s in $sites) {
        $key = Get-SpsField $s 'siteKey'
        if (-not (Test-SpsGuid $key)) { throw "Manifest refused: a site has no siteKey, or a siteKey that is not a GUID ('$key')." }
        if (-not $seen.Add($key)) { throw "Manifest refused: siteKey $key is given twice." }
    }
}

function Add-SpsManifestToJournal {
    <#
    .SYNOPSIS
        Copies the header of the manifest to the journal, with the notes the client should read.
    .NOTES
        Called by: main flow
        Calls: Get-SpsField
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Journal, $Manifest, [string]$Sha, $Scope)
    $h = $Journal.header
    $h.formatVersion = $Manifest.formatVersion
    $h.lever = $Manifest.lever
    $h.scenario = $Manifest.scenario
    $h.tenantId = $Manifest.tenantId
    $h.generatedAt = if ($Manifest.generatedAt -is [datetime]) { $Manifest.generatedAt.ToUniversalTime().ToString('o') } else { $Manifest.generatedAt }
    $h.manifestScript = $Manifest.script
    $named = Get-SpsField $Manifest.script 'version'
    if ($named -ne $SpsScriptVersion) { $h.notes.Add("The manifest names version $named of the script; this is version $SpsScriptVersion.") }
    $notRead = Get-SpsField $Manifest.excluded 'notRead'
    $h.excludedNotRead = [ordered]@{ count = Get-SpsField $notRead 'count'; siteKeys = Get-SpsField $notRead 'siteKeys' }
    # A list of files in a manifest of this lever is not read: this script acts on whole libraries.
    if ($Manifest.Contains('list')) { $h.notes.Add('list ignored') }
    # The fingerprints bind the journal to the manifest and to the scope list it was run with.
    $h.manifestSha256 = $Sha
    if ($Scope) {
        $h.scopeSha256 = $Scope.Sha
        foreach ($n in $Scope.Notes) { $h.notes.Add($n) }
    }
}

function Assert-SpsExclusionWithinManifest {
    <#
    .SYNOPSIS
        Refuses an exclusion that designates no library of the manifest, before any sign-in.
    .NOTES
        Called by: main flow
        Calls: Get-SpsField, ConvertFrom-SpsDriveId, Test-SpsExcluded
        Returns: nothing; throws on a refusal, naming each value.
        Writes to the tenant: no
    #>
    param($Manifest, [string[]]$Exclude)
    # Every library the manifest names, those of a site refused or out of the scope list included: the client who names
    # one of them made no mistake.
    $libraries = @(foreach ($s in $Manifest.sites) {
            $listed = Get-SpsField $s 'libraries'
            if ($listed -isnot [System.Collections.IList]) { continue }
            foreach ($l in $listed) {
                $driveId = Get-SpsField $l 'driveId'
                $ids = ConvertFrom-SpsDriveId $driveId
                $listId = if ($ids) { $ids.ListId.ToString() } else { $null }
                [pscustomobject]@{ name = Get-SpsField $l 'name'; driveId = $driveId; listId = $listId }
            }
        })
    $unknown = @(foreach ($e in $Exclude) {
            if (-not $e) { continue }
            $found = $false
            foreach ($l in $libraries) { if (Test-SpsExcluded $l @($e)) { $found = $true; break } }
            if (-not $found) { "'$e'" }
        })
    # Refused, not noted: the library the client meant to leave untouched would get its jobs, which are irreversible.
    if ($unknown) { throw "-ExcludeLibrary refused, no library of the manifest has this name, driveId or list id: $($unknown -join '; '). Give each library as a value of its own, written as in the manifest. Nothing was done." }
}

function Get-SpsRunPlan {
    <#
    .SYNOPSIS
        Plans every site of the manifest, offline, and refuses them all when their addresses name several hosts.
    .NOTES
        Called by: Invoke-SpsCheckMode, main flow
        Calls: Get-SpsSitePlan, Select-SpsScopedLibrary
        Returns: an object with Plans (every site), Todo (the sites to read) and AdminUrl.
        Writes to the tenant: no
    #>
    param($Journal, $Manifest, $Scope)
    $plans = @(foreach ($s in $Manifest.sites) { Get-SpsSitePlan -Site $s -Scenario $Manifest.scenario })
    if ($Scope) { foreach ($p in $plans) { Select-SpsScopedLibrary -Journal $Journal -Plan $p -Scope $Scope } }
    # The remainder not listed, site by site, as the manifest gives it.
    $Journal.header.unlisted = @($plans | ForEach-Object { [ordered]@{ siteKey = $_.siteKey; unlisted = $_.unlisted } })
    $todo = @($plans | Where-Object { -not $_.state })
    $adminUrl = $null
    if ($todo) {
        # One manifest, one tenant, one host: a manifest whose sites name several hosts is not trusted, and no host is
        # chosen among them. OneDrive addresses are already refused, site by site.
        $hosts = @($todo | ForEach-Object { ([uri]$_.url).Host.ToLowerInvariant() } | Sort-Object -Unique)
        if ($hosts.Count -gt 1) {
            foreach ($p in $todo) {
                $p.state = 'Refused'; $p.reason = "The sites of the manifest are on several hosts ($($hosts -join ', ')): a manifest is for one tenant and one host. Nothing was done on any site."
            }
            $todo = @()
        } else {
            $adminUrl = 'https://{0}-admin.sharepoint.com' -f ($hosts[0] -replace '\.sharepoint\.com$', '')
            $Journal.header.adminUrl = $adminUrl
        }
    } elseif (-not @($plans | Where-Object { $_.automatic })) {
        $Journal.header.notes.Add("No site in automatic mode: nothing to do in version $SpsScriptVersion of this script.")
    }
    [pscustomobject]@{ Plans = $plans; Todo = $todo; AdminUrl = $adminUrl }
}

function Select-SpsScopedLibrary {
    <#
    .SYNOPSIS
        Keeps in the plan of a site only the libraries of the scope list, and says why the rest is left.
    .NOTES
        Called by: Get-SpsRunPlan
        Calls: Add-SpsLibraryEntry
        Returns: nothing; sets the libraries, or the state and reason, of the plan.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, $Scope)
    if (-not $Scope.Sites.Contains($Plan.siteKey)) { $Plan.state = 'Skipped'; $Plan.reason = $SpsOutsideScope; return }
    if ($Plan.state) { return }
    $kept = foreach ($l in $Plan.libraries) {
        if ($Scope.Keys.Contains("$($Plan.siteKey)|$($l.listId)")) { $l }
        else { Add-SpsLibraryEntry $Journal $Plan $l 'All' 'Skipped' $SpsOutsideScope }
    }
    $Plan.libraries = @($kept)
}

function Get-SpsSitePlan {
    <#
    .SYNOPSIS
        What the manifest asks for one site, or why the site is refused or has no gesture in this version. Offline.
    .NOTES
        Called by: Get-SpsRunPlan
        Calls: Get-SpsField, Test-SpsSiteAge, Test-SpsSiteAddress, Resolve-SpsSiteLibrary
        Returns: the plan of the site; its state is set when nothing is to be read on it.
        Writes to the tenant: no
    #>
    param($Site, [string]$Scenario)
    $plan = [ordered]@{
        siteKey = $Site.siteKey; url = Get-SpsField $Site 'url'; automatic = $false; state = $null; reason = $null
        listed = Get-SpsField $Site 'listed'; unlisted = Get-SpsField $Site 'unlisted'; ageDays = $null; libraries = @()
    }
    $versionsMode = Get-SpsField (Get-SpsField $Site 'profile') 'versionsMode'
    $mode = Get-SpsField $versionsMode 'mode'
    $gesture = Get-SpsField $Site 'gesture'
    if ($null -eq $versionsMode -or $mode -ceq 'ByAge') {
        $modeName = if ($mode) { $mode } else { 'no mode' }
        if ($gesture -ceq 'Library') { $plan.state = 'Refused'; $plan.reason = "gesture Library on a profile without the automatic mode ($modeName)." }
        else { $plan.state = 'NotInThisVersion'; $plan.reason = "No gesture in version $SpsScriptVersion of this script: the versions of this site are kept by age, file by file." }
        return $plan
    }
    if ($mode -cne 'Automatic') { $plan.state = 'Refused'; $plan.reason = "versionsMode.mode '$mode' is unknown."; return $plan }
    $plan.automatic = $true
    if ($gesture -cne 'Library') { $plan.state = 'Refused'; $plan.reason = "gesture '$gesture' on a profile in automatic mode: Library expected."; return $plan }

    $age = Test-SpsSiteAge -Site $Site -VersionsMode $versionsMode -Scenario $Scenario
    if ($age.Refused) { $plan.state = 'Refused'; $plan.reason = $age.Refused; return $plan }
    $plan.ageDays = $age.Days
    $refused = Test-SpsSiteAddress -Url $plan.url
    if ($refused) { $plan.state = 'Refused'; $plan.reason = $refused; return $plan }
    Resolve-SpsSiteLibrary -Site $Site -Plan $plan
    $plan
}

function Test-SpsSiteAge {
    <#
    .SYNOPSIS
        Checks the age of the versions to delete against the scenario and the profile of the site.
    .NOTES
        Called by: Get-SpsSitePlan
        Calls: Get-SpsField
        Returns: an object with Days (null at Prudent) and Refused (the reason, or null).
        Writes to the tenant: no
    #>
    param($Site, $VersionsMode, [string]$Scenario)
    $age = Get-SpsField $Site 'olderThanDays'
    if ($Scenario -eq 'Prudent') {
        if ($null -ne $age) { return @{ Refused = "olderThanDays must be null at Prudent (found $age)." } }
        return @{ Days = $null }
    }
    $key = $Scenario.ToLowerInvariant()
    $profileAge = Get-SpsField (Get-SpsField $VersionsMode 'autoAgeDays') $key
    if ($null -eq $age) { return @{ Refused = "olderThanDays is missing at $Scenario." } }
    if ($age -isnot [long] -and $age -isnot [int]) { return @{ Refused = "olderThanDays '$age' is not a number of days." } }
    if ($age -lt $SpsMinimumAgeDays) { return @{ Refused = "olderThanDays $age is under $SpsMinimumAgeDays days, the minimum age of Microsoft." } }
    if ($age -ne $profileAge) { return @{ Refused = "olderThanDays $age differs from versionsMode.autoAgeDays.$key ($profileAge) of the profile." } }
    # Microsoft's job deletes every version older than 2023-01-01 whatever the age: an age that reaches before that date
    # would delete versions younger than the age of the scenario. The day itself is refused too: Microsoft does not say
    # in which time zone it counts it, and a zone behind UTC would take some hours of versions with it.
    $reach = ([datetime]::UtcNow.Date - [datetime]::new(2023, 1, 1)).Days
    if ($age -ge $reach) {
        return @{ Refused = "olderThanDays $age reaches 2023-01-01 or before ($reach days today): Microsoft's job deletes every version older than 2023-01-01 whatever the age, so it could delete beyond the scenario. Nothing was done on the site." }
    }
    @{ Days = [int]$age }
}

function Test-SpsSiteAddress {
    <#
    .SYNOPSIS
        Checks that the address of a site is an address of SharePoint Online, and not of a OneDrive.
    .NOTES
        Called by: Assert-SpsFollowedJob, Get-SpsSitePlan
        Calls: none
        Returns: the reason of the refusal, or $null.
        Writes to the tenant: no
    #>
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return 'url is null: the site cannot be reached.' }
    $uri = $null
    $absolute = [uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$uri)
    $sharePoint = $absolute -and $uri.Scheme -eq 'https' -and $uri.Host -match '^[a-z0-9-]+\.sharepoint\.com$'
    if (-not $sharePoint) { return "url '$Url' is not an address of SharePoint Online." }
    if ($uri.Host -match '-my\.sharepoint\.com$') {
        return "url '$Url' is the address of a OneDrive: this version of the script sets no OneDrive. Nothing was done on it."
    }
    $null
}

function Resolve-SpsSiteLibrary {
    <#
    .SYNOPSIS
        Takes the list id of each library of the site from its driveId, and refuses the site for a library of another.
    .NOTES
        Called by: Get-SpsSitePlan
        Calls: Get-SpsField, ConvertFrom-SpsDriveId
        Returns: nothing; sets the libraries, or the state and reason, of the plan.
        Writes to the tenant: no
    #>
    param($Site, $Plan)
    $libraries = Get-SpsField $Site 'libraries'
    if ($libraries -isnot [System.Collections.IList] -or $libraries.Count -eq 0) {
        $Plan.state = 'Skipped'; $Plan.reason = 'Site in automatic mode with no library in the manifest: nothing to do.'; return
    }
    $resolved = [System.Collections.Generic.List[object]]::new()
    foreach ($l in $libraries) {
        $driveId = Get-SpsField $l 'driveId'
        $ids = ConvertFrom-SpsDriveId $driveId
        if (-not $ids) { $Plan.state = 'Refused'; $Plan.reason = "driveId '$driveId' is unreadable: no list id can be taken from it."; return }
        # The library is designated by its list id, never by its name: a library of another site would be another list.
        if ($ids.SiteId -ne [guid]$Site.siteKey) {
            $Plan.state = 'Refused'; $Plan.reason = "The site of driveId '$driveId' ($($ids.SiteId)) is not siteKey: the library belongs to another site."; return
        }
        $resolved.Add([pscustomobject]@{ name = Get-SpsField $l 'name'; driveId = $driveId; listId = $ids.ListId.ToString() })
    }
    $Plan.libraries = @($resolved)
}

function ConvertFrom-SpsDriveId {
    <#
    .SYNOPSIS
        Reads the site, web and list ids out of a driveId of Graph.
    .NOTES
        Called by: Assert-SpsExclusionWithinManifest, Get-SpsManifestLibrary, Resolve-SpsSiteLibrary
        Calls: none
        Returns: an object with SiteId, WebId and ListId, or $null for a driveId that cannot be read.
        Writes to the tenant: no
    #>
    param([string]$DriveId)
    # A driveId of Graph is 'b!' then the base64url of three GUIDs in their bytes (little-endian): site, web, list.
    if ($DriveId -notmatch '^b!([A-Za-z0-9_-]+)$') { return $null }
    $b64 = $Matches[1].Replace('-', '+').Replace('_', '/')
    $b64 += '=' * ((4 - $b64.Length % 4) % 4)
    $bytes = try { [Convert]::FromBase64String($b64) } catch { return $null }
    if ($bytes.Length -ne 48) { return $null }
    [pscustomobject]@{
        SiteId = [guid]::new([byte[]]$bytes[0..15])
        WebId  = [guid]::new([byte[]]$bytes[16..31])
        ListId = [guid]::new([byte[]]$bytes[32..47])
    }
}

function Test-SpsSessionPrerequisite {
    <#
    .SYNOPSIS
        Signs in, then reads the settings of the tenant, which needs the role and reads no site; adds three verdicts.
    .NOTES
        Called by: Invoke-SpsCheckMode, Invoke-SpsFollowMode, main flow
        Calls: Open-SpsTenantSession, ConvertTo-SpsVerdict, Invoke-SpsCall, Get-SPOTenant
        Returns: nothing; adds the verdicts SignIn, Tenant and Role.
        Writes to the tenant: no
    #>
    param([string]$AdminUrl, [string]$TenantId, $Verdicts)
    $remedy = "Sign in as a person who holds the role SharePoint Administrator of the tenant $TenantId of the manifest"
    $failure = try { Open-SpsTenantSession -AdminUrl $AdminUrl -TenantId $TenantId; $null } catch { $_.Exception.Message }
    if ($failure) {
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'SignIn' -State 'Missing' -Detail $failure -Remedy $remedy))
        foreach ($n in 'Tenant', 'Role') { $Verdicts.Add((ConvertTo-SpsVerdict -Name $n -State 'NotChecked' -Detail 'The sign-in failed.')) }
        return
    }
    $Verdicts.Add((ConvertTo-SpsVerdict -Name 'SignIn' -State 'Ok' -Detail "Signed in to $AdminUrl, the token asked of the tenant $TenantId."))
    $read = Invoke-SpsCall { Get-SPOTenant -ErrorAction Stop }
    if ($read.Ok) {
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Tenant' -State 'Ok' -Detail "The admin centre $AdminUrl accepted a token of the tenant $TenantId."))
        $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Role' -State 'Ok' -Detail 'The settings of the tenant were read: the account is SharePoint Administrator.'))
        return
    }
    # The admin centre answers the same refusal to an account without the role and to a token of another tenant.
    $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Tenant' -State 'NotChecked' -Detail 'Proven by the same read as the role, which was refused.'))
    $detail = if ($read.Unauthorized) { "The settings of the tenant were refused ($($read.Message)): the account is not SharePoint Administrator of the tenant $TenantId, or the manifest is not of this tenant." }
    else { "The settings of the tenant cannot be read ($($read.Message))." }
    $Verdicts.Add((ConvertTo-SpsVerdict -Name 'Role' -State 'Missing' -Detail $detail -Remedy 'An administrator of the tenant gives the role SharePoint Administrator to this named account; or use the manifest of this tenant.'))
}

function Assert-SpsModule {
    <#
    .SYNOPSIS
        Makes sure the commands of the module of SharePoint Online are there, importing the module when they are not.
    .NOTES
        Called by: Add-SpsModuleVerdict
        Calls: none
        Returns: nothing; throws when the module cannot provide them.
        Writes to the tenant: no
    #>
    # The doubles of the tests, or the module already loaded, provide the commands; otherwise the module is imported
    # through Windows PowerShell, where it runs.
    if (@($SpsCommands | Where-Object { -not (Get-Command -Name $_ -ErrorAction SilentlyContinue) }).Count -eq 0) { return }
    if (-not $SpsOnWindows) { throw 'This script runs on Windows only: the module Microsoft.Online.SharePoint.PowerShell needs it.' }
    # Import-Module has no -WhatIf nor -Confirm: the two preferences are set aside in a scope of their own, so that a
    # simulation still imports the module. The import goes to the global session state, as by default.
    try { & { $WhatIfPreference = $false; $ConfirmPreference = 'None'; Import-Module -Name Microsoft.Online.SharePoint.PowerShell -UseWindowsPowerShell -Scope Global -ErrorAction Stop -WarningAction SilentlyContinue } }
    catch { throw "The module Microsoft.Online.SharePoint.PowerShell cannot be loaded: $($_.Exception.Message). Install it (Install-Module Microsoft.Online.SharePoint.PowerShell) and run again." }
    $missing = @($SpsCommands | Where-Object { -not (Get-Command -Name $_ -ErrorAction SilentlyContinue) })
    if ($missing) { throw "The module Microsoft.Online.SharePoint.PowerShell lacks $($missing -join ', '): update it (Update-Module Microsoft.Online.SharePoint.PowerShell)." }
}

function Open-SpsTenantSession {
    <#
    .SYNOPSIS
        Signs in to the admin centre, interactively, as a person, the token asked of the tenant of the manifest only.
    .NOTES
        Called by: Test-SpsSessionPrerequisite
        Calls: Connect-SPOService
        Returns: nothing; throws when the sign-in fails.
        Writes to the tenant: no
    #>
    param([string]$AdminUrl, [string]$TenantId)
    # The admin centre of another tenant refuses a token of this one, so a manifest played on the wrong client stops at
    # the first read. A sign-in that fails (cancelled, refused, an account without the role, another tenant) stops the
    # run before any read, and says what the sign-in needs.
    try { Connect-SPOService -Url $AdminUrl -ModernAuth $true -AuthenticationUrl "https://login.microsoftonline.com/$TenantId/oauth2/authorize" -ErrorAction Stop }
    catch {
        throw "The sign-in to $AdminUrl failed ($($_.Exception.Message)). Sign in as a person who holds the role SharePoint Administrator of the tenant $TenantId of the manifest, then run the script again. Nothing was read or done."
    }
}

# =====================================================================================================================
# Block 3: Reading
# The setting of every library of every site is read before any gesture, so that no gesture is done when a read is
# refused.
# =====================================================================================================================

function Read-SpsEverySite {
    <#
    .SYNOPSIS
        Reads the setting of every library of every site to do, before any gesture.
    .NOTES
        Called by: main flow
        Calls: Read-SpsSiteSetting
        Returns: the sites to act on, each with its libraries read; none when a read is refused as unauthorized.
        Writes to the tenant: no
    #>
    param($Journal, $Plans, [string[]]$Exclude)
    $run = @{ ReadThrough = $false }
    $readings = [System.Collections.Generic.List[object]]::new()
    foreach ($p in $Plans) {
        $libraries = Read-SpsSiteSetting -Journal $Journal -Plan $p -Exclude $Exclude -Run $run
        if ($Journal.header.stopped) { break }
        if (-not $p.state) { $readings.Add([pscustomobject]@{ Plan = $p; Libraries = $libraries }) }
    }
    if (-not $Journal.header.stopped) { return , $readings.ToArray() }
    # A refused read stops the run before any gesture: no site is left half done.
    foreach ($p in @($Plans | Where-Object { -not $_.state })) {
        $p.state = 'Skipped'; $p.reason = 'Run stopped before the gestures: nothing was done on this site.'
    }
    , @()
}

function Read-SpsSiteSetting {
    <#
    .SYNOPSIS
        Reads the setting of each library of one site, the libraries excluded by the client left aside.
    .NOTES
        Called by: Read-SpsEverySite
        Calls: Test-SpsExcluded, Add-SpsLibraryEntry, Read-SpsLibrarySetting, Resolve-SpsStoppedSite
        Returns: the libraries read; sets the state of the site when it is refused, and the stop of the run.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, [string[]]$Exclude, $Run)
    $read = [System.Collections.Generic.List[object]]::new()
    foreach ($lib in $Plan.libraries) {
        if (Test-SpsExcluded $lib $Exclude) { Add-SpsLibraryEntry $Journal $Plan $lib 'All' 'Skipped' 'Excluded by the client (-ExcludeLibrary).'; continue }
        $answer = Read-SpsLibrarySetting -Journal $Journal -Url $Plan.url -ListId $lib.listId
        if ($answer.Unauthorized) {
            Resolve-SpsStoppedSite -Journal $Journal -Plan $Plan -What 'the read' -Message $answer.Message -ReadBefore:$Run.ReadThrough
            $Journal.header.stopped = $Plan.reason
            return , @()
        }
        if ($answer.Throttled) { Add-SpsLibraryEntry $Journal $Plan $lib 'Read' 'Skipped' $answer.Message; continue }
        if (-not $answer.Ok -and $read.Count -eq 0) {
            # The answer of Microsoft does not always tell a site locked from an address given to another site or from a
            # library gone: no write on the site, and the reason names the three without choosing.
            $Plan.state = 'Refused'
            $Plan.reason = "The first read of the setting failed at $($Plan.url) ($($answer.Message)). Check that the site is not locked, that its address has not changed and that the library still exists. Nothing was done on this site."
            return , @()
        }
        if (-not $answer.Ok) { Add-SpsLibraryEntry $Journal $Plan $lib 'Read' 'Skipped' "The library cannot be read any more ($($answer.Message)): removed or moved since the audit."; continue }
        $Run.ReadThrough = $true
        # Kept for the summary: a library already automatic has no setting to do.
        $lib | Add-Member -NotePropertyName automaticAtRead -NotePropertyValue $answer.Automatic -Force
        $read.Add($lib)
    }
    , $read.ToArray()
}

function Test-SpsExcluded {
    <#
    .SYNOPSIS
        Tells whether the client excluded a library, by its name, its driveId or its list id.
    .NOTES
        Called by: Assert-SpsExclusionWithinManifest, Read-SpsSiteSetting
        Calls: none
        Returns: $true or $false.
        Writes to the tenant: no
    #>
    param($Library, [string[]]$Exclude)
    foreach ($e in $Exclude) {
        if (-not $e) { continue }
        $byName = $e -ieq $Library.name
        $byDrive = $e -ceq $Library.driveId
        $byList = $e -ieq $Library.listId
        if ($byName -or $byDrive -or $byList) { return $true }
    }
    $false
}

function Read-SpsLibrarySetting {
    <#
    .SYNOPSIS
        Reads the version setting of one library, and notes once per run a setting that gives no clear flag.
    .NOTES
        Called by: Read-SpsSiteSetting, Invoke-SpsLibraryGesture
        Calls: Invoke-SpsCall, Get-SpsSettingBefore, Get-SPOListVersionPolicy
        Returns: the result of the call, with Automatic and Before when the read went through.
        Writes to the tenant: no
    #>
    param($Journal, [string]$Url, [string]$ListId)
    $read = Invoke-SpsCall { Get-SPOListVersionPolicy -Site $Url -List ([guid]$ListId) -ErrorAction Stop }.GetNewClosure()
    if (-not $read.Ok) { return $read }
    # The field is not documented on the answer of Get-SPOListVersionPolicy. Missing, every library would be set again
    # with no word: the journal says it once, with the fields read, and AlreadyDone cannot show.
    $flag = if ($null -ne $read.Value) { $read.Value.EnableAutoExpirationVersionTrim } else { $null }
    $noted = @($Journal.header.notes | Where-Object { $_ -like 'Get-SPOListVersionPolicy gave no boolean*' })
    if ($flag -isnot [bool] -and -not $noted) {
        $fields = if ($null -ne $read.Value) { @($read.Value.PSObject.Properties.Name) -join ', ' } else { 'none (no answer)' }
        $Journal.header.notes.Add("Get-SPOListVersionPolicy gave no boolean EnableAutoExpirationVersionTrim; fields read: $fields. Each library is set again: AlreadyDone cannot be told.")
    }
    # Only a true boolean is the automatic mode: a cast would read the text 'False' as true, and the library never be set.
    $read.Automatic = $flag -is [bool] -and $flag
    $read.Before = Get-SpsSettingBefore $read.Value
    $read
}

function Invoke-SpsCall {
    <#
    .SYNOPSIS
        Runs one call to Microsoft, waiting as Microsoft says when it throttles, a bounded number of times.
    .NOTES
        Called by: Read-SpsJobProgress, Read-SpsLibrarySetting, Set-SpsLibraryAutomatic, Start-SpsVersionTrimJob, Test-SpsSessionPrerequisite
        Calls: Test-SpsUnauthorized, Get-SpsThrottleDelay
        Returns: a dictionary with Ok, Value, Throttled, Unauthorized and Message.
        Writes to the tenant: no
    #>
    param([scriptblock]$Call)
    for ($attempt = 1; $attempt -le $SpsMaxAttempts; $attempt++) {
        try { return @{ Ok = $true; Value = & $Call } }
        catch {
            if (Test-SpsUnauthorized $_) { return @{ Ok = $false; Unauthorized = $true; Message = $_.Exception.Message } }
            $delay = Get-SpsThrottleDelay $_ $attempt
            if ($null -eq $delay) { return @{ Ok = $false; Message = $_.Exception.Message } }
            if ($attempt -eq $SpsMaxAttempts) { return @{ Ok = $false; Throttled = $true; Message = "Throttled by Microsoft after $SpsMaxAttempts attempts ($($_.Exception.Message))." } }
            Write-Verbose "Throttled by Microsoft; waiting $delay s before attempt $($attempt + 1)."
            Start-Sleep -Seconds $delay
        }
    }
}

function Test-SpsUnauthorized {
    <#
    .SYNOPSIS
        Tells whether an error, or one of its inner errors, is a refusal of access.
    .NOTES
        Called by: Invoke-SpsCall
        Calls: none
        Returns: $true or $false.
        Writes to the tenant: no
    #>
    param($ErrorRecord)
    $ex = $ErrorRecord.Exception
    while ($ex) {
        if ($ex -is [System.UnauthorizedAccessException] -or $ex.Message -match '\((401|403)\)|Unauthorized|Access (is )?denied|not authorized') { return $true }
        $ex = $ex.InnerException
    }
    $false
}

function Get-SpsThrottleDelay {
    <#
    .SYNOPSIS
        The seconds to wait when Microsoft throttles (429, 503); $null for any other error.
    .NOTES
        Called by: Invoke-SpsCall
        Calls: Get-SpsRetryAfter
        Returns: a number of seconds, or $null.
        Writes to the tenant: no
    #>
    param($ErrorRecord, [int]$Attempt)
    $ex = $ErrorRecord.Exception
    while ($ex) {
        $status = $ex.Data['StatusCode']
        $hasResponse = $ex.PSObject.Properties['Response'] -and $ex.Response
        if (-not $status -and $hasResponse) { $status = [int]$ex.Response.StatusCode }
        # The module does not always carry the status: its message is read too.
        $throttledByStatus = $status -in 429, 503
        $throttledByMessage = $ex.Message -match '\((429|503)\)|Too Many Requests|Server Unavailable|throttl'
        if ($throttledByStatus -or $throttledByMessage) {
            $after = Get-SpsRetryAfter -Exception $ex
            if ($null -ne $after) { return [Math]::Min($after, 300) }
            return [Math]::Min([Math]::Pow(2, $Attempt) * 5, 120)
        }
        $ex = $ex.InnerException
    }
    $null
}

function Get-SpsRetryAfter {
    <#
    .SYNOPSIS
        The delay Microsoft asks for in Retry-After, from the data of the error or from the headers of its answer.
    .NOTES
        Called by: Get-SpsThrottleDelay
        Calls: none
        Returns: a number of seconds, or $null when none is given.
        Writes to the tenant: no
    #>
    param($Exception)
    $after = $Exception.Data['RetryAfter']
    $hasHeaders = $Exception.PSObject.Properties['Response'] -and $Exception.Response -and $Exception.Response.Headers
    if ($null -eq $after -and $hasHeaders) { $after = try { $Exception.Response.Headers['Retry-After'] } catch { $null } }
    $seconds = 0
    if ($null -ne $after -and [int]::TryParse("$after", [ref]$seconds)) { return $seconds }
    $null
}

function Get-SpsRunSummary {
    <#
    .SYNOPSIS
        The summary of the run, after every read and before any gesture: what is kept, left out, and done by type.
    .NOTES
        Called by: main flow
        Calls: Get-SpsAnalysedRange
        Returns: the summary, an ordered dictionary; no estimate of bytes, which would read as a promise.
        Writes to the tenant: no
    #>
    param($Journal, $Manifest, $Plans, $Readings)
    $libraries = @($Readings | ForEach-Object { $_.Libraries })
    $setting = @($libraries | Where-Object { -not $_.automaticAtRead }).Count
    $byAge = @($Readings | Where-Object { $null -ne $_.Plan.ageDays } | ForEach-Object { $_.Libraries }).Count
    $entries = @($Journal.libraries)
    [ordered]@{
        tenantId   = $Manifest.tenantId
        adminUrl   = $Journal.header.adminUrl
        # The module gives no command that reads the account of the session: it is not guessed.
        account    = 'not read'
        scenario   = $Manifest.scenario
        mode       = $Journal.header.mode
        analysedAt = Get-SpsAnalysedRange -Manifest $Manifest -Readings $Readings
        sites      = @($Readings).Count
        libraries  = $libraries.Count
        outOfScope = [ordered]@{
            sites     = @($Plans | Where-Object { $_.reason -ceq $SpsOutsideScope }).Count
            libraries = @($entries | Where-Object { $_.reason -ceq $SpsOutsideScope }).Count
        }
        excluded   = @($entries | Where-Object { $_.reason -like '*(-ExcludeLibrary)*' }).Count
        refused    = @($Plans | Where-Object { $_.state -eq 'Refused' } | ForEach-Object { [ordered]@{ siteKey = $_.siteKey; reason = $_.reason } })
        gestures   = [ordered]@{ Setting = $setting; AlreadyDone = $libraries.Count - $setting; AutomaticTrimJob = $libraries.Count; DeleteBeforeDaysJob = $byAge }
        consent    = $null
    }
}

function Get-SpsAnalysedRange {
    <#
    .SYNOPSIS
        The oldest and the newest date of analysis of the sites kept, as the manifest gives them.
    .NOTES
        Called by: Get-SpsRunSummary
        Calls: Get-SpsField
        Returns: an ordered dictionary with oldest and newest, null when no site gives a date.
        Writes to the tenant: no
    #>
    param($Manifest, $Readings)
    $kept = @($Readings | ForEach-Object { $_.Plan.siteKey })
    $dates = @($Manifest.sites | Where-Object { $_.siteKey -in $kept } | ForEach-Object {
            $d = Get-SpsField $_ 'analysedAt'
            if ($d -is [datetime]) { $d.ToUniversalTime().ToString('o') } elseif ($d) { "$d" }
        } | Sort-Object)
    [ordered]@{ oldest = $dates | Select-Object -First 1; newest = $dates | Select-Object -Last 1 }
}

function Show-SpsRunSummary {
    <#
    .SYNOPSIS
        Shows the summary to the administrator, before the confirmation.
    .NOTES
        Called by: main flow
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Summary)
    $g = $Summary.gestures
    $lines = @(
        'Summary of the run, before any gesture:'
        "  Tenant: $($Summary.tenantId), admin centre $($Summary.adminUrl)"
        '  Account: the account chosen in the sign-in window (not read by the script).'
        "  Scenario: $($Summary.scenario). Analysed from $($Summary.analysedAt.oldest) to $($Summary.analysedAt.newest)."
        "  Kept: $($Summary.sites) sites, $($Summary.libraries) libraries."
        "  Left out: $($Summary.outOfScope.sites) sites and $($Summary.outOfScope.libraries) libraries by the scope list, $($Summary.excluded) libraries by -ExcludeLibrary; $(@($Summary.refused).Count) sites refused (see the journal)."
        "  Reversible: $($g.Setting) libraries set to the automatic version limits ($($g.AlreadyDone) already are)."
        "  Irreversible: $($g.AutomaticTrimJob) automatic trim jobs, $($g.DeleteBeforeDaysJob) jobs that delete the versions older than the age of the scenario."
    )
    if ($Summary.mode -eq 'WhatIf') { $lines += '  Simulation (-WhatIf): no gesture will be done, nothing is asked.' }
    foreach ($l in $lines) { Write-Information $l -InformationAction Continue }
}

function Confirm-SpsRun {
    <#
    .SYNOPSIS
        Asks the administrator to confirm the summary, No by default; nothing asked in a simulation or under -Confirm:$false.
    .NOTES
        Called by: main flow
        Calls: none
        Returns: 'prompt' (Yes at the prompt), 'declined', 'parameter' (-Confirm:$false) or 'none' (not asked).
        Writes to the tenant: no
    #>
    param([switch]$ByParameter)
    if ($WhatIfPreference) { return 'none' }
    if ($ByParameter) { return 'parameter' }
    # PromptForChoice and not ShouldContinue: ShouldContinue takes an empty answer as Yes.
    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
        [System.Management.Automation.Host.ChoiceDescription]::new('&Yes', 'Do the gestures of the summary.')
        [System.Management.Automation.Host.ChoiceDescription]::new('&No', 'Do nothing.')
    )
    $answer = try { $Host.UI.PromptForChoice('Confirm the run', 'Do the gestures of the summary above? The jobs are irreversible.', $choices, 1) } catch { -1 }
    if ($answer -eq 0) { return 'prompt' }
    if ($answer -eq 1) { return 'declined' }
    'none'
}

function Resolve-SpsConsent {
    <#
    .SYNOPSIS
        Leaves every site untouched when the run is declined, or when the confirmation could not be asked.
    .NOTES
        Called by: main flow
        Calls: none
        Returns: $true when the gestures go on, $false otherwise; sets the stop of the run when it could not ask.
        Writes to the tenant: no
    #>
    param($Journal, $Readings)
    $consent = $Journal.header.summary.consent
    if ($consent -in 'prompt', 'parameter' -or $Journal.header.mode -eq 'WhatIf') { return $true }
    $reason = if ($consent -eq 'declined') { 'The run was declined at the confirmation: nothing was done on this site.' }
    else { 'The confirmation could not be asked: nothing was done on this site.' }
    foreach ($r in $Readings) { $r.Plan.state = 'Skipped'; $r.Plan.reason = $reason }
    if ($consent -ne 'declined') {
        $Journal.header.stopped = 'This PowerShell cannot ask the confirmation: no gesture was done. Run the script in a PowerShell window, or add -Confirm:$false after reading the summary of a simulation.'
    }
    $false
}

function Read-SpsJobProgress {
    <#
    .SYNOPSIS
        Reads the progress of one job at Microsoft, in reading only, and the command that stops it while it runs.
    .NOTES
        Called by: Invoke-SpsFollowMode
        Calls: Invoke-SpsCall, Get-SPOListFileVersionBatchDeleteJobProgress, Get-SpsOtherJobReason, ConvertTo-SpsQuoted, ConvertTo-SpsListArgument
        Returns: the job with its state, the fields Microsoft gave (raw), the reason of a read refused or of another job, and the stop command.
        Writes to the tenant: no
    #>
    param($Job, $EndedAt)
    $entry = [ordered]@{ siteKey = $Job.siteKey; url = $Job.url; name = $Job.name; listId = $Job.listId; gesture = $Job.gesture; state = 'NotRead'; raw = $null; reason = $null; stop = $null }
    $status = 'NotRead'
    $read = Invoke-SpsCall { Get-SPOListFileVersionBatchDeleteJobProgress -Site $Job.url -List ([guid]$Job.listId) -ErrorAction Stop }
    if ($read.Ok) {
        # The fields are copied as Microsoft gives them; a value that is not a number, a text or a date is written as text.
        $raw = [ordered]@{}
        foreach ($p in @($read.Value)[0].PSObject.Properties) {
            $raw[$p.Name] = if ($null -eq $p.Value -or $p.Value -is [ValueType] -or $p.Value -is [string]) { $p.Value } else { "$($p.Value)" }
        }
        $entry.raw = $raw
        $status = if ("$($raw['Status'])") { "$($raw['Status'])" } else { 'Unknown' }
        $entry.reason = Get-SpsOtherJobReason -Gesture $Job.gesture -Raw $raw -Status $status -EndedAt $EndedAt
        $entry.state = if ($entry.reason) { 'OtherJob' } else { $status }
    } else {
        $entry.reason = "The progress cannot be read ($($read.Message))."
    }
    # A job whose state is not known may still run: its stop command is given too. So is the one of another job that
    # runs on the library: its deletions are irreversible as well.
    if ($status -notin $SpsFinishedStates) { $entry.stop = "Remove-SPOListFileVersionBatchDeleteJob -Site $(ConvertTo-SpsQuoted $Job.url) -List $(ConvertTo-SpsListArgument $Job.listId)" }
    $entry
}

function Get-SpsOtherJobReason {
    <#
    .SYNOPSIS
        Why the job Microsoft gives for a library is not the one of the journal: its mode, or the time it was asked.
    .NOTES
        Called by: Read-SpsJobProgress
        Calls: ConvertTo-SpsUtcDate
        Returns: the reason, or $null when it is the job of the journal, when Microsoft has no job, or when nothing tells it is not.
        Writes to the tenant: no
    #>
    param([string]$Gesture, $Raw, [string]$Status, $EndedAt)
    # No job at all is no other job, whatever mode or time would come with it: there is nothing to follow nor to stop.
    if ($Status -in $SpsNoJobStates) { return $null }
    # Microsoft gives one job per library, the latest: without this check, the state of a job asked later, by another
    # run or by hand, would read as the state of the job of this line.
    $mode = "$($Raw['BatchDeleteMode'])"
    $expected = $SpsJobModes[$Gesture]
    $modeIsKnown = $mode -in $SpsJobModes.Values
    $otherMode = $expected -and $modeIsKnown -and $mode -ne $expected
    $requestedAt = ConvertTo-SpsUtcDate $Raw['RequestTimeInUTC']
    $timesKnown = $requestedAt -and $EndedAt
    $askedLater = $timesKnown -and $requestedAt -gt $EndedAt.AddMinutes($SpsClockMarginMinutes)
    if (-not ($otherMode -or $askedLater)) { return $null }
    $when = if ($requestedAt) { $requestedAt.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) + ' UTC' } else { 'an unknown time' }
    "Microsoft gives only the latest job of the library, and it is not the one of this line: mode '$mode', requested at $when, state $Status. The state of the job of this line is not given any more; a stop command given here stops the latest one."
}

# =====================================================================================================================
# Block 4: Gestures
# Site by site, each library is read again just before acting on it: it may have gone, or been set, since it was read.
# Only Set-SpsLibraryAutomatic and Start-SpsVersionTrimJob write in the tenant.
# =====================================================================================================================

function Invoke-SpsEverySiteGesture {
    <#
    .SYNOPSIS
        Acts on the sites read, one after the other, and stops at the first refusal of access.
    .NOTES
        Called by: main flow
        Calls: Invoke-SpsSiteGesture
        Returns: nothing; sets the stop of the run in the journal.
        Writes to the tenant: no
    #>
    param($Journal, $Readings, [string]$Scenario)
    $stopped = $false
    foreach ($r in $Readings) {
        if ($stopped) { $r.Plan.state = 'Skipped'; $r.Plan.reason = 'Run stopped before this site.'; continue }
        if (-not (Invoke-SpsSiteGesture -Journal $Journal -Plan $r.Plan -Libraries $r.Libraries -Scenario $Scenario)) {
            $stopped = $true
            $Journal.header.stopped = $r.Plan.reason
        }
    }
}

function Invoke-SpsSiteGesture {
    <#
    .SYNOPSIS
        Acts on each library read of one site, then gives the site its state.
    .NOTES
        Called by: Invoke-SpsEverySiteGesture
        Calls: Invoke-SpsLibraryGesture, Resolve-SpsSiteState
        Returns: $false when the run must stop, $true otherwise.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, $Libraries, [string]$Scenario)
    foreach ($lib in $Libraries) {
        if (-not (Invoke-SpsLibraryGesture -Journal $Journal -Plan $Plan -Library $lib -Scenario $Scenario)) { return $false }
    }
    Resolve-SpsSiteState -Journal $Journal -Plan $Plan
    $true
}

function Invoke-SpsLibraryGesture {
    <#
    .SYNOPSIS
        Reads one library again, then sets it to the automatic limits unless it already is, then queues its jobs.
    .NOTES
        Called by: Invoke-SpsSiteGesture
        Calls: Read-SpsLibrarySetting, Resolve-SpsStoppedSite, Add-SpsLibraryEntry, Invoke-SpsLibrarySetting, Invoke-SpsLibraryJob
        Returns: $false when the run must stop, $true otherwise.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, $Library, [string]$Scenario)
    # The library is checked again at the moment of acting: time has passed since the phase of reading.
    $now = Read-SpsLibrarySetting -Journal $Journal -Url $Plan.url -ListId $Library.listId
    if ($now.Unauthorized) {
        Resolve-SpsStoppedSite -Journal $Journal -Plan $Plan -What 'the read' -Message $now.Message -ReadBefore
        return $false
    }
    if (-not $now.Ok) {
        $reason = if ($now.Throttled) { $now.Message } else { "The library cannot be read any more ($($now.Message)): removed or moved since the audit." }
        Add-SpsLibraryEntry $Journal $Plan $Library 'Read' 'Skipped' $reason
        return $true
    }
    if ($now.Automatic) {
        Add-SpsLibraryEntry $Journal $Plan $Library 'Setting' 'AlreadyDone' 'Already set to the automatic version limits.' -Before $now.Before
    } else {
        $outcome = Invoke-SpsLibrarySetting -Journal $Journal -Plan $Plan -Library $Library -Before $now.Before
        if ($outcome -eq 'Stop') { return $false }
        if ($outcome -eq 'NotInPlace') { return $true }
    }
    Invoke-SpsLibraryJob -Journal $Journal -Plan $Plan -Library $Library -Scenario $Scenario
}

function Invoke-SpsLibrarySetting {
    <#
    .SYNOPSIS
        Sets one library to the automatic limits and journals it, with the command that puts the setting back.
    .NOTES
        Called by: Invoke-SpsLibraryGesture
        Calls: Set-SpsLibraryAutomatic, Add-SpsLibraryEntry, Resolve-SpsStoppedSite, Get-SpsGestureState, Get-SpsSettingRevert
        Returns: 'InPlace', 'NotInPlace' (no job then), or 'Stop' when the run must stop.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, $Library, $Before)
    $set = Set-SpsLibraryAutomatic -Url $Plan.url -ListId $Library.listId -Name $Library.name
    if ($set.Unauthorized) {
        Add-SpsLibraryEntry $Journal $Plan $Library 'Setting' 'Skipped' "Refused as unauthorized ($($set.Message)): nothing changed on this library." -Before $Before
        Resolve-SpsStoppedSite -Journal $Journal -Plan $Plan -What 'the setting' -Message $set.Message -Write
        return 'Stop'
    }
    $state, $reason = Get-SpsGestureState $set
    $revert = if ($state -ne 'Skipped') { Get-SpsSettingRevert -Url $Plan.url -ListId $Library.listId -Before $Before } else { $null }
    Add-SpsLibraryEntry $Journal $Plan $Library 'Setting' $state $reason -Before $Before -Revert $revert
    if ($state -ne 'Skipped') { return 'InPlace' }
    Add-SpsLibraryEntry $Journal $Plan $Library 'AutomaticTrimJob' 'Skipped' 'The setting is not in place: no job queued.'
    'NotInPlace'
}

function Invoke-SpsLibraryJob {
    <#
    .SYNOPSIS
        Queues the jobs of one library: the automatic trim, then at Standard and Aggressive the job by age.
    .NOTES
        Called by: Invoke-SpsLibraryGesture
        Calls: Start-SpsVersionTrimJob, Add-SpsLibraryEntry, Resolve-SpsStoppedSite, Get-SpsGestureState, Get-SpsJobRefusal, Add-SpsJobToJournal
        Returns: $false when the run must stop, $true otherwise.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, $Library, [string]$Scenario)
    $jobs = @(@{ Gesture = 'AutomaticTrimJob'; Days = $null })
    if ($Scenario -ne 'Prudent') { $jobs += @{ Gesture = 'DeleteBeforeDaysJob'; Days = $Plan.ageDays } }
    foreach ($j in $jobs) {
        $job = Start-SpsVersionTrimJob -Url $Plan.url -ListId $Library.listId -Name $Library.name -OlderThanDays $j.Days
        if ($job.Unauthorized) {
            Add-SpsLibraryEntry $Journal $Plan $Library $j.Gesture 'Skipped' "Refused as unauthorized ($($job.Message)): no job queued."
            Resolve-SpsStoppedSite -Journal $Journal -Plan $Plan -What 'the job' -Message $job.Message -Write
            return $false
        }
        $state, $reason = Get-SpsGestureState $job
        $refusedByMicrosoft = $state -eq 'Skipped' -and -not $job.Declined -and -not $job.Throttled
        if ($refusedByMicrosoft) { $reason = Get-SpsJobRefusal -Url $Plan.url -ListId $Library.listId -Days $j.Days -Message $job.Message }
        Add-SpsLibraryEntry $Journal $Plan $Library $j.Gesture $state $reason
        if ($state -eq 'Done') { Add-SpsJobToJournal -Journal $Journal -Plan $Plan -Library $Library -Gesture $j.Gesture -Days $j.Days }
    }
    $true
}

function Set-SpsLibraryAutomatic {
    <#
    .SYNOPSIS
        Sets one library to the automatic version limits of Microsoft. Reversible: confirmation Medium.
    .NOTES
        Called by: Invoke-SpsLibrarySetting
        Calls: Invoke-SpsCall, Set-SPOListVersionPolicy
        Returns: the result of the call, or Declined when the confirmation was refused or under -WhatIf.
        Writes to the tenant: yes (the version setting of the library)
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param([string]$Url, [string]$ListId, [string]$Name)
    if (-not $PSCmdlet.ShouldProcess("$Name ($ListId) at $Url", 'Set the automatic version limits of Microsoft')) {
        return @{ Ok = $false; Declined = $true }
    }
    Invoke-SpsCall { Set-SPOListVersionPolicy -Site $Url -List ([guid]$ListId) -EnableAutoExpirationVersionTrim $true -ErrorAction Stop }.GetNewClosure()
}

function Start-SpsVersionTrimJob {
    <#
    .SYNOPSIS
        Queues a job of Microsoft that deletes versions of one library. Irreversible: confirmation High.
    .NOTES
        Called by: Invoke-SpsLibraryJob
        Calls: Invoke-SpsCall, New-SPOListFileVersionBatchDeleteJob
        Returns: the result of the call, or Declined when the confirmation was refused or under -WhatIf.
        Writes to the tenant: yes (a job that deletes versions, which skip the recycle bin)
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([string]$Url, [string]$ListId, [string]$Name, [Nullable[int]]$OlderThanDays)
    $what = if ($null -eq $OlderThanDays) { 'Queue the automatic trim job of Microsoft on the existing versions' } else { "Queue the job that deletes the versions older than $OlderThanDays days" }
    if (-not $PSCmdlet.ShouldProcess("$Name ($ListId) at $Url", $what)) { return @{ Ok = $false; Declined = $true } }
    if ($null -eq $OlderThanDays) {
        Invoke-SpsCall { New-SPOListFileVersionBatchDeleteJob -Site $Url -List ([guid]$ListId) -Automatic -Confirm:$false -ErrorAction Stop }.GetNewClosure()
    } else {
        $days = [int]$OlderThanDays
        Invoke-SpsCall { New-SPOListFileVersionBatchDeleteJob -Site $Url -List ([guid]$ListId) -DeleteBeforeDays $days -Confirm:$false -ErrorAction Stop }.GetNewClosure()
    }
}

function Get-SpsGestureState {
    <#
    .SYNOPSIS
        The state of the journal for the result of a gesture.
    .NOTES
        Called by: Invoke-SpsLibrarySetting, Invoke-SpsLibraryJob
        Calls: none
        Returns: two values, the state and its reason.
        Writes to the tenant: no
    #>
    param($Result)
    if ($Result.Ok) { return 'Done', $null }
    if ($Result.Declined) {
        if ($WhatIfPreference) { return 'WhatIf', 'Simulation: would be done.' }
        return 'Skipped', 'Declined at the confirmation.'
    }
    'Skipped', $Result.Message
}

function Get-SpsJobRefusal {
    <#
    .SYNOPSIS
        Why Microsoft refused a job, and how to queue it again once the job already running is completed.
    .NOTES
        Called by: Invoke-SpsLibraryJob
        Calls: ConvertTo-SpsQuoted, ConvertTo-SpsListArgument
        Returns: the reason for the journal.
        Writes to the tenant: no
    #>
    param([string]$Url, [string]$ListId, $Days, [string]$Message)
    $quoted = ConvertTo-SpsQuoted $Url
    $progress = "Get-SPOListFileVersionBatchDeleteJobProgress -Site $quoted -List $(ConvertTo-SpsListArgument $ListId)"
    if ($null -eq $Days) {
        return "Microsoft refused the job ($Message). Another job may run on this library: run the script again once $progress says completed."
    }
    # A run of the script queues the automatic trim first, again: the age job is given by hand.
    "Microsoft refused the job ($Message). Another job may run on this library, such as the automatic trim queued just before. Once $progress says completed, queue this job by hand: New-SPOListFileVersionBatchDeleteJob -Site $quoted -List $(ConvertTo-SpsListArgument $ListId) -DeleteBeforeDays $Days. Running the script again would queue the automatic trim first."
}

function Resolve-SpsStoppedSite {
    <#
    .SYNOPSIS
        Writes the state and the reason of a site where a refusal of access stops the run.
    .NOTES
        Called by: Read-SpsSiteSetting, Invoke-SpsLibraryGesture, Invoke-SpsLibrarySetting, Invoke-SpsLibraryJob
        Calls: none
        Returns: nothing; sets the state and the reason of the plan.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, [string]$What, [string]$Message, [switch]$Write, [switch]$ReadBefore)
    # The role is cleared only on a proof the account had it in this run: a gesture done, for a refused write; a read
    # that went through, for a refused read. A setting already in place is not a gesture, and a simulation does none.
    $done = @($Journal.libraries | Where-Object { $_.state -eq 'Done' })
    $read = $ReadBefore -or @($Journal.libraries | Where-Object { $_.gesture -notin 'Read', 'All' })
    $cause = if ($done) { 'The account was refused after gestures of this run went through: the session may have expired, or its rights changed.' }
    elseif (-not $Write -and $read) { 'The account was refused after reads of this run went through: the session may have expired, or its rights changed.' }
    # A write comes after the read of the same library, with a token of the tenant of the manifest: the manifest is right.
    elseif ($Write) { 'The account is not SharePoint Administrator of the tenant: it could read this library, not act on it.' }
    else { 'The account is not SharePoint Administrator of the tenant of the manifest, or the manifest is not of this tenant.' }
    # A site where gestures went through does not look untouched.
    $mine = @($Journal.libraries | Where-Object { $_.siteKey -eq $Plan.siteKey -and $_.state -in 'Done', 'WhatIf' })
    $Plan.state = if (-not $mine) { 'Refused' } elseif ($WhatIfPreference) { 'WhatIf' } else { 'Done' }
    $stand = if ($mine) { ' The gestures already done on this site stand: see the entries of its libraries.' } else { '' }
    $Plan.reason = "Run stopped: $What was refused ($Message). $cause$stand"
}

function Resolve-SpsSiteState {
    <#
    .SYNOPSIS
        Gives a site its state from the entries of its libraries, once every library was acted on.
    .NOTES
        Called by: Invoke-SpsSiteGesture
        Calls: none
        Returns: nothing; sets the state and the reason of the plan.
        Writes to the tenant: no
    #>
    param($Journal, $Plan)
    # Done when a gesture was done (or would be, under -WhatIf); a setting already in place is not a gesture of this run,
    # so a site where only that holds is skipped, with its reason.
    $mine = @($Journal.libraries | Where-Object { $_.siteKey -eq $Plan.siteKey })
    if (@($mine | Where-Object { $_.state -in 'Done', 'WhatIf' })) { $Plan.state = if ($WhatIfPreference) { 'WhatIf' } else { 'Done' }; return }
    $Plan.state = 'Skipped'
    $Plan.reason = if (@($mine | Where-Object { $_.state -eq 'AlreadyDone' })) {
        'Libraries already in automatic mode, and no job queued in this run: see the entries of its libraries.'
    } else { 'Nothing was done on this site: see the entries of its libraries.' }
}

# =====================================================================================================================
# Block 5: Journal
# What the client keeps: each gesture with its state and reason, the way back of each setting, the commands that
# follow and stop each job. Written in every case, a simulation included.
# =====================================================================================================================

function Add-SpsLibraryEntry {
    <#
    .SYNOPSIS
        Adds the entry of one gesture, or of a read, on one library to the journal.
    .NOTES
        Called by: Select-SpsScopedLibrary, Read-SpsSiteSetting, Invoke-SpsLibraryGesture, Invoke-SpsLibrarySetting, Invoke-SpsLibraryJob
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Journal, $Site, $Library, [string]$Gesture, [string]$State, [string]$Reason, $Before, [string]$Revert)
    # The journal names a declared gesture, or All and Read for an entry that covers the library before any gesture.
    if ($Gesture -cnotin @($SpsGestures) + @('All', 'Read')) { throw "Internal error: '$Gesture' is not a gesture of this script." }
    $entry = [ordered]@{
        siteKey = $Site.siteKey; name = $Library.name; driveId = $Library.driveId; listId = $Library.listId
        gesture = $Gesture; state = $State; reason = $Reason
    }
    if ($Gesture -ceq 'Setting') { $entry.before = $Before; $entry.revert = if ($Revert) { $Revert } else { $null } }
    $Journal.libraries.Add($entry)
}

function Add-SpsJobToJournal {
    <#
    .SYNOPSIS
        Adds a job queued to the journal, with the commands, ready to copy, that follow it and stop it.
    .NOTES
        Called by: Invoke-SpsLibraryJob
        Calls: ConvertTo-SpsQuoted, ConvertTo-SpsListArgument
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Journal, $Plan, $Library, [string]$Gesture, $Days)
    $quoted = ConvertTo-SpsQuoted $Plan.url
    $Journal.footer.jobs.Add([ordered]@{
            siteKey = $Plan.siteKey; name = $Library.name; listId = $Library.listId; gesture = $Gesture; olderThanDays = $Days
            follow = "Get-SPOListFileVersionBatchDeleteJobProgress -Site $quoted -List $(ConvertTo-SpsListArgument $Library.listId)"
            stop   = "Remove-SPOListFileVersionBatchDeleteJob -Site $quoted -List $(ConvertTo-SpsListArgument $Library.listId)"
        })
}

function Get-SpsSettingBefore {
    <#
    .SYNOPSIS
        The setting of a library as read before the gesture, by the fields Microsoft documents for the setting.
    .NOTES
        Called by: Read-SpsLibrarySetting
        Calls: none
        Returns: an ordered dictionary of the four fields; a field absent from the answer stays null.
        Writes to the tenant: no
    #>
    param($Value)
    # The fields Get-SPOListVersionPolicy really returns are to be confirmed by a simulation.
    $before = [ordered]@{}
    foreach ($name in 'EnableAutoExpirationVersionTrim', 'MajorVersionLimit', 'MajorWithMinorVersionsLimit', 'ExpireVersionsAfterDays') {
        $property = if ($null -ne $Value) { $Value.PSObject.Properties[$name] } else { $null }
        $before[$name] = if ($null -ne $property) { $property.Value } else { $null }
    }
    $before
}

function Get-SpsSettingRevert {
    <#
    .SYNOPSIS
        The command that puts the setting read back on the library, or why it cannot be given.
    .NOTES
        Called by: Invoke-SpsLibrarySetting
        Calls: ConvertTo-SpsQuoted, ConvertTo-SpsListArgument
        Returns: the command, or the reason it is not given.
        Writes to the tenant: no
    #>
    param([string]$Url, [string]$ListId, $Before)
    $lacks = [System.Collections.Generic.List[string]]::new()
    foreach ($name in 'MajorVersionLimit', 'ExpireVersionsAfterDays') { if ($null -eq $Before[$name]) { $lacks.Add($name) } }
    # The way back puts manual limits again: only for a library read as manual, never on a flag absent or null.
    $flag = $Before['EnableAutoExpirationVersionTrim']
    $readAsManual = $flag -is [bool] -and -not $flag
    if (-not $readAsManual) { $lacks.Add('EnableAutoExpirationVersionTrim') }
    if ($lacks.Count) { return "Not given: the setting read lacks $($lacks -join ', '). Note the setting of the library before running without -WhatIf." }
    $minor = if ($Before.MajorWithMinorVersionsLimit -gt 0) { " -MajorWithMinorVersionsLimit $($Before.MajorWithMinorVersionsLimit)" } else { '' }
    "Set-SPOListVersionPolicy -Site $(ConvertTo-SpsQuoted $Url) -List $(ConvertTo-SpsListArgument $ListId) -EnableAutoExpirationVersionTrim `$false -MajorVersionLimit $($Before.MajorVersionLimit)$minor -ExpireVersionsAfterDays $($Before.ExpireVersionsAfterDays)"
}

function ConvertTo-SpsQuoted {
    <#
    .SYNOPSIS
        A value quoted for a command the client copies: no character of it is read by PowerShell.
    .NOTES
        Called by: Add-SpsJobToJournal, Get-SpsJobRefusal, Get-SpsSettingRevert, main flow, Read-SpsJobProgress
        Calls: none
        Returns: the value between single quotes.
        Writes to the tenant: no
    #>
    param([string]$Value)
    # PowerShell's own escape doubles every quote it reads as one, the typographic apostrophes included.
    "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Value) + "'"
}

function ConvertTo-SpsListArgument {
    <#
    .SYNOPSIS
        A list id written for a command the client copies: a [Guid], never a string.
    .NOTES
        Called by: Add-SpsJobToJournal, Get-SpsJobRefusal, Get-SpsSettingRevert, Read-SpsJobProgress
        Calls: none
        Returns: the text ([guid]'<id>').
        Writes to the tenant: no
    #>
    param([string]$ListId)
    # Through the module imported by Windows PowerShell, -List reads a string as a title, the id in a string included:
    # "not found". Every command the script runs, or gives to copy, passes the id as a [Guid].
    "([guid]'$([guid]$ListId)')"
}

function Complete-SpsJournal {
    <#
    .SYNOPSIS
        Gives every site a state, a site the run did not finish included, and adds the sites to the journal.
    .NOTES
        Called by: main flow
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Journal, $Plans)
    foreach ($p in $Plans) {
        if (-not $p.state) {
            # A site stopped after a gesture does not look untouched: its jobs delete versions, and they go on at Microsoft.
            $mine = @($Journal.libraries | Where-Object { $_.siteKey -eq $p.siteKey -and $_.state -in 'Done', 'WhatIf' })
            $p.state = if (-not $mine) { 'Skipped' } elseif ($WhatIfPreference) { 'WhatIf' } else { 'Done' }
            $stand = if ($p.state -eq 'Done') { ' The gestures already done on this site stand.' } else { '' }
            # A job enters the journal when Microsoft answers: one asked just before the stop may run and be in no list.
            $reached = @($Journal.libraries | Where-Object { $_.siteKey -eq $p.siteKey -and $_.gesture -eq 'Setting' })
            $check = if ($reached -and -not $WhatIfPreference) { ' A job asked when the run stopped may run without being listed: read the progress of its libraries with the command of footer.follow.' } else { '' }
            $error1 = if ($Journal.header.error) { " ($($Journal.header.error))" } else { '' }
            $p.reason = "The run ended before this site was finished${error1}: see the entries of its libraries.$stand$check"
        }
        $Journal.sites.Add([ordered]@{
                siteKey = $p.siteKey; url = $p.url; automatic = $p.automatic; state = $p.state; reason = $p.reason
                listed = $p.listed; unlisted = $p.unlisted; olderThanDays = $p.ageDays
            })
    }
}

function Write-SpsJournalFile {
    <#
    .SYNOPSIS
        Writes the journal in the file reserved at the start, over the nothing it holds, or in a new file when it fails.
    .NOTES
        Called by: Save-SpsJournal, Save-SpsFollowJournal
        Calls: none
        Returns: the path of the file written; throws when no file takes the journal.
        Writes to the tenant: no
    #>
    param([IO.FileStream]$File, [string]$Text, [string]$Path, [string]$LastFolder = [IO.Path]::GetTempPath())
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text)
    try {
        $File.SetLength(0)
        $File.Write($bytes, 0, $bytes.Length)
        $File.Flush($true)
        return $Path
    } catch { $failure = $_.Exception.Message }
    finally {
        # A file that could not be written may refuse to close as well: the journal still has to go to another one.
        try { $File.Dispose() } catch { Write-Verbose "The file of the journal did not close: $($_.Exception.Message)" }
    }
    # The gestures are done: without the journal, the way back and the commands that stop the jobs would be lost.
    $name = '{0}-{1}.json' -f [IO.Path]::GetFileNameWithoutExtension($Path), [guid]::NewGuid().ToString('N').Substring(0, 8)
    foreach ($folder in [IO.Path]::GetDirectoryName($Path), $LastFolder) {
        $other = [IO.Path]::Combine($folder, $name)
        try { [IO.File]::WriteAllBytes($other, $bytes) }
        catch { $failure = "$failure; ${other}: $($_.Exception.Message)"; continue }
        Write-Warning "The journal could not be written to $Path ($failure). It is in $other."
        return $other
    }
    throw "The journal cannot be written to $Path, nor in another file ($failure)."
}

function Save-SpsJournal {
    <#
    .SYNOPSIS
        Counts the states, then writes the journal in ASCII, a simulation included.
    .NOTES
        Called by: main flow
        Calls: Write-SpsJournalFile
        Returns: the path of the journal written.
        Writes to the tenant: no
    #>
    param($Journal, [IO.FileStream]$File, [string]$Path)
    $sites = @($Journal.sites)
    $Journal.summary = [ordered]@{
        automaticSites = @($sites | Where-Object { $_.automatic }).Count
        sites          = [ordered]@{}
        libraries      = [ordered]@{}
    }
    foreach ($g in $sites | Group-Object { $_.state }) { $Journal.summary.sites[$g.Name] = $g.Count }
    foreach ($g in @($Journal.libraries) | Group-Object { $_.state }) { $Journal.summary.libraries[$g.Name] = $g.Count }
    $Journal.header.endedAt = (Get-Date).ToUniversalTime().ToString('o')
    # Written past -WhatIf on purpose: the journal of a simulation is its result.
    # ASCII only: any character beyond is written \uXXXX, so that the journal reads the same in any encoding, Windows
    # PowerShell 5.1 reading a file without BOM as ANSI included, and no byte of an address turns into a quote.
    Write-SpsJournalFile -File $File -Path $Path -Text ($Journal | ConvertTo-Json -Depth 10 -EscapeHandling EscapeNonAscii)
}

function Show-SpsJobProgress {
    <#
    .SYNOPSIS
        Shows each job followed: site, library, gesture, state, what Microsoft says, and how to stop it while it runs.
    .NOTES
        Called by: Invoke-SpsFollowMode
        Calls: none
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Jobs)
    Write-Information 'Jobs of the followed journal (site | library | gesture | state | what Microsoft says):' -InformationAction Continue
    foreach ($j in $Jobs) {
        $raw = if ($j.raw) { $j.raw } else { @{} }
        # Status has its own column.
        $names = @($raw.Keys | Where-Object { $_ -ne 'Status' })
        $fields = @($names | ForEach-Object { "$_=$($raw[$_])" }) -join '; '
        $says = "$($j.reason) $fields".Trim()
        # The address, not the key of the site: in a manifest the key is a GUID, which names no site to the reader.
        Write-Information "  $($j.url) | $($j.name) | $($j.gesture) | $($j.state) | $says" -InformationAction Continue
        $label = if ($j.state -eq 'OtherJob') { 'To stop that other job' } else { 'To stop it' }
        if ($j.stop) { Write-Information "    ${label}: $($j.stop)" -InformationAction Continue }
    }
    Write-Information 'A job stopped does not bring back the versions already deleted: they skip the recycle bin.' -InformationAction Continue
}

function Save-SpsFollowJournal {
    <#
    .SYNOPSIS
        Writes the journal of follow in ASCII: the followed journal and its fingerprint, then each job and its state.
    .NOTES
        Called by: Invoke-SpsFollowMode
        Calls: Get-SpsFileSha, Write-SpsJournalFile
        Returns: nothing.
        Writes to the tenant: no
    #>
    param($Followed, $Jobs, $Verdicts, [IO.FileStream]$File, [string]$Path)
    $summary = [ordered]@{}
    foreach ($g in $Jobs | Group-Object { $_.state }) { $summary[$g.Name] = $g.Count }
    $journal = [ordered]@{
        header  = [ordered]@{
            script          = [ordered]@{ name = $SpsScriptName; version = $SpsScriptVersion; sha256 = Get-SpsFileSha $PSCommandPath }
            followedAt      = (Get-Date).ToUniversalTime().ToString('o')
            mode            = 'Follow'
            followedJournal = [ordered]@{ path = $Followed.Path; sha256 = $Followed.Sha }
            tenantId        = $Followed.TenantId
            adminUrl        = $Followed.AdminUrl
            prerequisites   = $Verdicts
        }
        jobs    = $Jobs
        summary = $summary
    }
    $written = Write-SpsJournalFile -File $File -Path $Path -Text ($journal | ConvertTo-Json -Depth 10 -EscapeHandling EscapeNonAscii)
    Write-Information "Journal of follow: $written" -InformationAction Continue
}

# =====================================================================================================================
# Main flow
# The steps of the execution plan, in its order. The journal is written in every case, by the finally below.
# =====================================================================================================================

Assert-SpsWhatIfMode -Mode $PSCmdlet.ParameterSetName
if ($PSCmdlet.ParameterSetName -eq 'Export') {
    Export-SpsScopeList -ManifestPath $ManifestPath -ScopePath $ExportScopePath
    return
}
if ($CheckOnly) {
    Invoke-SpsCheckMode -ManifestPath $ManifestPath -ScopePath $ScopePath
    return
}
if ($PSCmdlet.ParameterSetName -eq 'Follow') {
    Invoke-SpsFollowMode -JournalPath $FollowJournal -LogPath $LogPath
    return
}
$paths = Resolve-SpsRunPath -ManifestPath $ManifestPath -LogPath $LogPath
$journal = Get-SpsBlankJournal
$verdicts = $journal.header.prerequisites
# One switch: -Confirm:$false passes the global confirmation too; the summary is still shown.
$confirmByParameter = $PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm']
$runPlan = $null
# Reserved before any connection and held to the end: a journal that cannot be written is refused before the gestures.
$journalFile = Open-SpsJournalFile -Path $paths.Log -Outcome 'Nothing was done.'
try {
    Test-SpsLocalPrerequisite -Verdicts $verdicts
    Assert-SpsVerdict -Verdicts $verdicts
    $read = Test-SpsManifestPrerequisite -Path $paths.Manifest -ScopePath $ScopePath -Verdicts $verdicts
    Assert-SpsVerdict -Verdicts $verdicts
    $manifest = $read.Manifest
    Add-SpsManifestToJournal -Journal $journal -Manifest $manifest -Sha $read.Sha -Scope $read.Scope
    Assert-SpsExclusionWithinManifest -Manifest $manifest -Exclude $ExcludeLibrary
    $runPlan = Get-SpsRunPlan -Journal $journal -Manifest $manifest -Scope $read.Scope
    if (-not $runPlan.Todo) { Add-SpsNotCheckedVerdict $verdicts 'No site of the manifest is to be acted on: no sign-in.' }
    if ($runPlan.Todo) {
        Test-SpsSessionPrerequisite -AdminUrl $runPlan.AdminUrl -TenantId $manifest.tenantId -Verdicts $verdicts
        Assert-SpsVerdict -Verdicts $verdicts
        $readings = Read-SpsEverySite -Journal $journal -Plans $runPlan.Todo -Exclude $ExcludeLibrary
        if (-not $journal.header.stopped) {
            $journal.header.summary = Get-SpsRunSummary -Journal $journal -Manifest $manifest -Plans $runPlan.Plans -Readings $readings
            Show-SpsRunSummary -Summary $journal.header.summary
            $journal.header.summary.consent = Confirm-SpsRun -ByParameter:$confirmByParameter
            if (Resolve-SpsConsent -Journal $journal -Readings $readings) {
                Invoke-SpsEverySiteGesture -Journal $journal -Readings $readings -Scenario $manifest.scenario
            }
        }
    }
    if ($journal.header.stopped) { throw $journal.header.stopped }
} catch {
    $journal.header.error = $_.Exception.Message
    throw
} finally {
    $plans = if ($runPlan) { $runPlan.Plans } else { @() }
    try {
        Complete-SpsJournal -Journal $journal -Plans $plans
        $written = Save-SpsJournal -Journal $journal -File $journalFile -Path $paths.Log
    } finally { $journalFile.Dispose() }
    Write-Information "Journal: $written" -InformationAction Continue
    # The first line of the reading the README gives, ready to copy: the path quoted, an apostrophe in it included.
    Write-Information ('$journal = Get-Content -LiteralPath {0} -Raw | ConvertFrom-Json' -f (ConvertTo-SpsQuoted $written)) -InformationAction Continue
}
