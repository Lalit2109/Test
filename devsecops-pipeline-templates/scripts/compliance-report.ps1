<#
.SYNOPSIS
  Weekly DevSecOps compliance report across all Azure DevOps repos.

.DESCRIPTION
  For every repo in the org this script reports:
    - Whether `azure-pipelines.yml` exists at the root.
    - Whether it `extends` from `@devsecops-templates` (thin consumer).
    - Which `refs/tags/vN` it pins (or non-compliant `refs/heads/*`).
    - Whether a build-validation branch policy is in place on the default branch.
    - Whether the latest run on the default branch is green/red/none.
    - Whether `.security/suppressions.yml` exists, and how many entries it carries.

  Output: CSV + a markdown summary. Optionally posts the summary to Teams via webhook.

.PARAMETER OrgUrl
.PARAMETER OutCsv
  Defaults to compliance-report-YYYY-MM-DD.csv
.PARAMETER TeamsWebhook
  Optional Teams Incoming Webhook URL.
.PARAMETER DceEndpoint
  Optional: Log Analytics Data Collection Endpoint ingestion URL (terraform output
  data_collection_endpoint_ingest_url from infra/monitoring). If set together with
  -DcrImmutableId, each row is also pushed to DevSecOpsCompliance_CL so the status
  Workbook can chart compliance trend over time, not just the latest CSV snapshot.
  Requires `az login` (or an already-authenticated az CLI context) able to mint a
  token for https://monitor.azure.com.
.PARAMETER DcrImmutableId
  Optional: Data Collection Rule immutable ID (terraform output data_collection_rule_immutable_id).
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory)] [string] $OrgUrl,
  [string] $OutCsv = ("compliance-report-{0}.csv" -f (Get-Date -Format 'yyyy-MM-dd')),
  [string] $TeamsWebhook,
  [string] $RequiredTemplateRef = 'refs/tags/v1',
  [string] $DceEndpoint,
  [string] $DcrImmutableId
)

$ErrorActionPreference = 'Stop'
$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw 'AZURE_DEVOPS_EXT_PAT must be set' }
$auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
$headers = @{ Authorization = "Basic $auth" }

function Get-Ado { param($Url) Invoke-RestMethod -Method GET -Uri $Url -Headers $headers }

function Get-FileText {
  param($Project, $RepoId, $Branch, $Path)
  try {
    $url = "$OrgUrl/$Project/_apis/git/repositories/$RepoId/items?path=$Path&versionDescriptor.version=$Branch&includeContent=true&api-version=7.1"
    (Get-Ado $url).content
  } catch { $null }
}

$projects = (Get-Ado "$OrgUrl/_apis/projects?api-version=7.1").value
$rows = New-Object System.Collections.Generic.List[object]
$totalRepos = 0

foreach ($p in $projects) {
  Write-Host "Project: $($p.name)" -ForegroundColor Cyan
  $repos = (Get-Ado "$OrgUrl/$($p.name)/_apis/git/repositories?api-version=7.1").value
  foreach ($r in $repos) {
    $totalRepos++
    $branch = ($r.defaultBranch -replace '^refs/heads/','')
    if (-not $branch) { $branch = 'main' }
    $yaml = Get-FileText $p.name $r.id $branch '/azure-pipelines.yml'

    $hasPipeline = [bool]$yaml
    $extendsTemplate = $false; $pinnedRef = ''; $stack = ''
    if ($hasPipeline) {
      if ($yaml -match '@devsecops-templates' -and $yaml -match 'templates/pipelines/') { $extendsTemplate = $true }
      if ($yaml -match 'ref:\s*(refs/(tags|heads)/[A-Za-z0-9._/-]+)') { $pinnedRef = $Matches[1] }
      if ($yaml -match 'pipelines/(dotnet|node|java|react|terraform|generic)\.yml') { $stack = $Matches[1] }
    }

    $suppressions = Get-FileText $p.name $r.id $branch '/.security/suppressions.yml'
    $supprCount = if ($suppressions) { ([regex]::Matches($suppressions, '(?m)^\s*-\s')).Count } else { 0 }

    $policies = (Get-Ado "$OrgUrl/$($p.name)/_apis/policy/configurations?repositoryId=$($r.id)&api-version=7.1").value
    $buildPolicy = $policies | Where-Object { $_.type.displayName -eq 'Build' -and $_.settings.scope.refName -contains "refs/heads/$branch" } | Select-Object -First 1

    $latestRun = $null
    if ($buildPolicy) {
      try {
        $latestRun = (Get-Ado "$OrgUrl/$($p.name)/_apis/build/builds?definitions=$($buildPolicy.settings.buildDefinitionId)&branchName=refs/heads/$branch&`$top=1&api-version=7.1").value | Select-Object -First 1
      } catch {}
    }

    $compliantRef = ($pinnedRef -eq $RequiredTemplateRef)
    $status = if (-not $hasPipeline) { 'no-pipeline' }
              elseif (-not $extendsTemplate) { 'pipeline-not-extending' }
              elseif (-not $compliantRef)    { 'wrong-template-ref' }
              elseif (-not $buildPolicy)     { 'no-branch-policy' }
              elseif ($latestRun -and $latestRun.result -ne 'succeeded') { 'last-build-failing' }
              else { 'compliant' }

    $rows.Add([PSCustomObject]@{
      project           = $p.name
      repo              = $r.name
      defaultBranch     = $branch
      hasPipeline       = $hasPipeline
      extendsTemplate   = $extendsTemplate
      pinnedRef         = $pinnedRef
      compliantRef      = $compliantRef
      stack             = $stack
      hasBuildPolicy    = [bool]$buildPolicy
      lastBuildResult   = $latestRun.result
      lastBuildFinished = $latestRun.finishTime
      suppressionsCount = $supprCount
      status            = $status
    })
  }
}

$rows | Export-Csv -NoTypeInformation -Path $OutCsv
Write-Host "Wrote $OutCsv ($totalRepos repos)" -ForegroundColor Green

$summary = $rows | Group-Object status | Sort-Object Count -Descending
$mdLines = @("# DevSecOps compliance — $(Get-Date -Format 'yyyy-MM-dd')","","| Status | Count | % |","|---|---:|---:|")
foreach ($g in $summary) {
  $pct = "{0:N1}" -f ($g.Count / $totalRepos * 100)
  $mdLines += "| $($g.Name) | $($g.Count) | $pct |"
}
$md = $mdLines -join "`n"
Write-Host ""
Write-Host $md

if ($TeamsWebhook) {
  $body = @{ text = $md } | ConvertTo-Json
  Invoke-RestMethod -Uri $TeamsWebhook -Method POST -Body $body -ContentType 'application/json' | Out-Null
  Write-Host "Posted to Teams." -ForegroundColor Green
}

if ($DceEndpoint -and $DcrImmutableId) {
  try {
    $az = Get-Command az -ErrorAction Stop
    $token = & $az.Source account get-access-token --resource https://monitor.azure.com --query accessToken -o tsv
    if (-not $token) { throw 'az returned no token' }

    $now = (Get-Date).ToUniversalTime().ToString('o')
    $telemetryRows = @($rows | ForEach-Object {
      $row = [ordered]@{
        TimeGenerated     = $now
        ProjectName       = $_.project
        RepoName          = $_.repo
        DefaultBranch     = $_.defaultBranch
        HasPipeline       = [bool]$_.hasPipeline
        ExtendsTemplate   = [bool]$_.extendsTemplate
        PinnedRef         = $_.pinnedRef
        CompliantRef      = [bool]$_.compliantRef
        Stack             = $_.stack
        HasBuildPolicy    = [bool]$_.hasBuildPolicy
        LastBuildResult   = $_.lastBuildResult
        SuppressionsCount = [int]$_.suppressionsCount
        Status            = $_.status
      }
      if ($_.lastBuildFinished) { $row.LastBuildFinished = $_.lastBuildFinished }
      [PSCustomObject]$row
    })

    $url = "$($DceEndpoint.TrimEnd('/'))/dataCollectionRules/$DcrImmutableId/streams/Custom-DevSecOpsCompliance_CL?api-version=2023-01-01"
    $batchSize = 500
    for ($i = 0; $i -lt $telemetryRows.Count; $i += $batchSize) {
      $batch = $telemetryRows[$i..([Math]::Min($i + $batchSize - 1, $telemetryRows.Count - 1))]
      $payload = ConvertTo-Json -InputObject $batch -Depth 5
      Invoke-RestMethod -Uri $url -Method POST -Headers @{ Authorization = "Bearer $token" } -ContentType 'application/json' -Body $payload | Out-Null
    }
    Write-Host "Pushed $($telemetryRows.Count) compliance row(s) to DevSecOpsCompliance_CL." -ForegroundColor Green
  } catch {
    Write-Warning "Compliance telemetry push skipped/failed: $_"
  }
}
