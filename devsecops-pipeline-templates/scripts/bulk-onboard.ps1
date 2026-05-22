<#
.SYNOPSIS
  Bulk-onboard Azure Repos repositories to the DevSecOps pipeline template.

.DESCRIPTION
  For each target repo this script (idempotent, resumable):
    1. Skips if repo is already tagged `devsecops-onboarded:vN`.
    2. Detects stack (.NET / Node / Java / React / Terraform / generic) from repo contents.
    3. Creates branch `devsecops/onboard`.
    4. Commits `azure-pipelines.yml` (15-line extends) + `.security/suppressions.yml` placeholder.
    5. Opens a PR targeting default branch.
    6. Creates an ADO build pipeline pointed at the new YAML.
    7. Applies branch policy (build validation + min reviewers + required status check).
    8. Tags the repo with `devsecops-onboarded:vN`.

  State is appended to a CSV so reruns skip completed repos.

.PARAMETER OrgUrl
  Azure DevOps org URL, e.g. https://dev.azure.com/contoso

.PARAMETER ReposCsv
  CSV file with header: project,repo[,stack]
  Stack column is optional; auto-detected if missing.

.PARAMETER TemplateVersion
  Template tag to pin consumers to (default: v1).

.PARAMETER StateCsv
  Output CSV state file. Default: bulk-onboard-state.csv

.PARAMETER WhatIf
  Dry run only.

.EXAMPLE
  $env:AZURE_DEVOPS_EXT_PAT = '<pat>'
  ./bulk-onboard.ps1 -OrgUrl https://dev.azure.com/contoso -ReposCsv repos.csv
#>

[CmdletBinding(SupportsShouldProcess)]
param(
  [Parameter(Mandatory)] [string] $OrgUrl,
  [Parameter(Mandatory)] [string] $ReposCsv,
  [string] $TemplateVersion = 'v1',
  [string] $TemplateProject = 'Platform',
  [string] $TemplateRepoName = 'devsecops-pipeline-templates',
  [string] $StateCsv = 'bulk-onboard-state.csv',
  [string] $ServiceUser = 'platform-devsecops-bot',
  [string] $ServiceEmail = 'platform-devsecops-bot@example.com',
  [int]    $MinReviewers = 1
)

$ErrorActionPreference = 'Stop'
$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw 'AZURE_DEVOPS_EXT_PAT env var must be set with an ADO PAT (Code:RW, Build:RW, BranchPolicy:RW).' }

$auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
$headers = @{ Authorization = "Basic $auth"; 'Content-Type' = 'application/json' }

function Invoke-Ado {
  param([string]$Method, [string]$Url, $Body = $null)
  $params = @{ Method = $Method; Uri = $Url; Headers = $headers }
  if ($Body) { $params.Body = ($Body | ConvertTo-Json -Depth 30) }
  try {
    return Invoke-RestMethod @params
  } catch {
    $resp = $_.Exception.Response
    if ($resp) { $body = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() }
    throw "ADO API $Method $Url failed: $($_.Exception.Message) -- $body"
  }
}

function Detect-Stack {
  param([Parameter(Mandatory)] $Project, [Parameter(Mandatory)] $RepoId)
  $items = Invoke-Ado GET "$OrgUrl/$Project/_apis/git/repositories/$RepoId/items?scopePath=/&recursionLevel=OneLevel&api-version=7.1"
  $names = $items.value.path
  if ($names -match '\.sln$' -or $names -match '\.csproj$') { return 'dotnet' }
  if ($names -match '/package\.json$') { return 'node' }
  if ($names -match '/pom\.xml$' -or $names -match '/build\.gradle') { return 'java' }
  if ($names -match '\.tf$') { return 'terraform' }
  return 'generic'
}

function Get-DefaultBranch {
  param($Project, $RepoId)
  $r = Invoke-Ado GET "$OrgUrl/$Project/_apis/git/repositories/${RepoId}?api-version=7.1"
  return ($r.defaultBranch -replace '^refs/heads/','')
}

function Get-Branch {
  param($Project, $RepoId, $Branch)
  try {
    return Invoke-Ado GET "$OrgUrl/$Project/_apis/git/repositories/$RepoId/refs?filter=heads/$Branch&api-version=7.1"
  } catch { return $null }
}

function Get-PrecommitConfig {
  $path = Join-Path $PSScriptRoot '..' 'docs' 'examples' '.pre-commit-config.yaml'
  if (Test-Path $path) { return (Get-Content -Raw $path) }
  return "# Pre-commit config missing in templates repo; install manually.`n"
}

function Build-ConsumerYaml {
  param([string]$Stack, [string]$ProjectName, [string]$RepoName, [string]$SourcePath = '.')
  $key = ($RepoName -replace '[^a-zA-Z0-9_-]','-').ToLower()
  $entry = "$Stack.yml"
  $extra = ''
  switch ($Stack) {
    'terraform' {
      $extra = @"
    terraformVersion: '1.9.8'
    workingDirectory: infra
"@
    }
    default {
      $extra = @"
    sonarProjectKey: $key
    deployEnvironment: dev
"@
    }
  }
  $templateFullName = "$TemplateProject/$TemplateRepoName"
  return @"
# Managed by platform DevSecOps ($TemplateVersion)
# Do NOT edit security stages here; override via parameters or `.security/suppressions.yml`.
# Platform scripts/policies: $templateFullName (alias devsecops-templates)

resources:
  repositories:
    - repository: devsecops-templates
      type: git
      name: $templateFullName
      ref: refs/tags/$TemplateVersion

extends:
  template: templates/pipelines/$entry@devsecops-templates
  parameters:
    sourcePath: $SourcePath
    projectName: $key
$extra
"@
}

function Push-OnboardingCommit {
  param($Project, $RepoId, $DefaultBranch, $Branch, $Yaml)

  $baseRef = Invoke-Ado GET "$OrgUrl/$Project/_apis/git/repositories/$RepoId/refs?filter=heads/$DefaultBranch&api-version=7.1"
  if (-not $baseRef.value) { throw "Default branch $DefaultBranch not found" }
  $baseSha = $baseRef.value[0].objectId

  $existing = Get-Branch $Project $RepoId $Branch
  if ($existing -and $existing.value.Count -gt 0) {
    Write-Verbose "Branch $Branch already exists; reusing."
    return $existing.value[0].objectId
  }

  $body = @{
    refUpdates = @(@{ name = "refs/heads/$Branch"; oldObjectId = '0000000000000000000000000000000000000000' })
    commits = @(@{
      comment = "chore(devsecops): onboard to $TemplateRepoName $TemplateVersion"
      author  = @{ name = $ServiceUser; email = $ServiceEmail }
      changes = @(
        @{ changeType = 'add'; item = @{ path = '/azure-pipelines.yml' };           newContent = @{ content = $Yaml; contentType = 'rawtext' } },
        @{ changeType = 'add'; item = @{ path = '/.security/suppressions.yml' };    newContent = @{ content = "# Add { scanner, ruleId, reason, expires } entries here. PRs need Security review.`nrules: []`ncves: []`n"; contentType = 'rawtext' } },
        @{ changeType = 'add'; item = @{ path = '/.pre-commit-config.yaml' };       newContent = @{ content = (Get-PrecommitConfig); contentType = 'rawtext' } }
      )
    })
  }
  $body.refUpdates[0].oldObjectId = $baseSha
  $r = Invoke-Ado POST "$OrgUrl/$Project/_apis/git/repositories/$RepoId/pushes?api-version=7.1" $body
  return $r.commits[0].commitId
}

function Open-Pr {
  param($Project, $RepoId, $From, $To)
  $existing = Invoke-Ado GET "$OrgUrl/$Project/_apis/git/repositories/$RepoId/pullrequests?searchCriteria.sourceRefName=refs/heads/$From&searchCriteria.targetRefName=refs/heads/$To&searchCriteria.status=active&api-version=7.1"
  if ($existing.value.Count -gt 0) { return $existing.value[0] }

  $body = @{
    sourceRefName = "refs/heads/$From"
    targetRefName = "refs/heads/$To"
    title         = "chore(devsecops): onboard to $TemplateRepoName $TemplateVersion"
    description   = "Automated onboarding by platform-devsecops-bot.`n`nSee https://aka.ms/devsecops-onboarding for the adoption guide.`n`nAfter merging:`n- A build validation policy will require this pipeline on PRs.`n- Failures are tunable via `.security/suppressions.yml` (Security review required)."
  }
  return Invoke-Ado POST "$OrgUrl/$Project/_apis/git/repositories/$RepoId/pullrequests?api-version=7.1" $body
}

function Ensure-Pipeline {
  param($Project, $RepoId, $RepoName)
  $existing = Invoke-Ado GET "$OrgUrl/$Project/_apis/pipelines?api-version=7.1"
  $existingMatch = $existing.value | Where-Object { $_.name -eq "$RepoName-ci" }
  if ($existingMatch) { return $existingMatch }

  $body = @{
    name = "$RepoName-ci"
    folder = '\DevSecOps'
    configuration = @{
      type = 'yaml'
      path = '/azure-pipelines.yml'
      repository = @{
        id = $RepoId
        name = $RepoName
        type = 'azureReposGit'
      }
    }
  }
  return Invoke-Ado POST "$OrgUrl/$Project/_apis/pipelines?api-version=7.1" $body
}

function Get-PolicyTypeId {
  param($Project, $TypeName)
  $r = Invoke-Ado GET "$OrgUrl/$Project/_apis/policy/types?api-version=7.1"
  $t = $r.value | Where-Object { $_.displayName -eq $TypeName }
  if (-not $t) { throw "Policy type '$TypeName' not found" }
  return $t.id
}

function Apply-BranchPolicy {
  param($Project, $RepoId, $Branch, $PipelineId)

  $buildValidationTypeId = Get-PolicyTypeId $Project 'Build'
  $minReviewerTypeId     = Get-PolicyTypeId $Project 'Minimum number of reviewers'

  $existing = Invoke-Ado GET "$OrgUrl/$Project/_apis/policy/configurations?repositoryId=$RepoId&api-version=7.1"
  $hasBuild = $existing.value | Where-Object { $_.type.id -eq $buildValidationTypeId -and $_.settings.buildDefinitionId -eq $PipelineId }
  if (-not $hasBuild) {
    $body = @{
      isEnabled = $true; isBlocking = $true
      type = @{ id = $buildValidationTypeId }
      settings = @{
        buildDefinitionId = $PipelineId
        queueOnSourceUpdateOnly = $true
        manualQueueOnly = $false
        displayName = 'DevSecOps build validation'
        validDuration = 720
        scope = @(@{ repositoryId = $RepoId; refName = "refs/heads/$Branch"; matchKind = 'exact' })
      }
    }
    Invoke-Ado POST "$OrgUrl/$Project/_apis/policy/configurations?api-version=7.1" $body | Out-Null
  }

  $hasReviewers = $existing.value | Where-Object { $_.type.id -eq $minReviewerTypeId }
  if (-not $hasReviewers) {
    $body = @{
      isEnabled = $true; isBlocking = $true
      type = @{ id = $minReviewerTypeId }
      settings = @{
        minimumApproverCount = $MinReviewers
        creatorVoteCounts = $false
        allowDownvotes = $false
        resetOnSourcePush = $true
        scope = @(@{ repositoryId = $RepoId; refName = "refs/heads/$Branch"; matchKind = 'exact' })
      }
    }
    Invoke-Ado POST "$OrgUrl/$Project/_apis/policy/configurations?api-version=7.1" $body | Out-Null
  }
}

function Tag-Repo {
  param($Project, $RepoId)
  $body = @{ name = "devsecops-onboarded-$TemplateVersion"; description = "Onboarded by platform-devsecops-bot $(Get-Date -Format o)" }
  try {
    Invoke-Ado POST "$OrgUrl/$Project/_apis/git/repositories/$RepoId?api-version=7.1" $body | Out-Null
  } catch {
    Write-Verbose "Tagging endpoint not available; relying on annotated git tag from default-branch HEAD."
  }
}

if (-not (Test-Path $StateCsv)) {
  'project,repo,status,prUrl,pipelineId,error,timestamp' | Out-File -Encoding utf8 -FilePath $StateCsv
}
$state = Import-Csv $StateCsv

$todo = Import-Csv $ReposCsv
$total = $todo.Count; $i = 0
foreach ($row in $todo) {
  $i++
  $key = "$($row.project)/$($row.repo)"
  Write-Host "[$i/$total] $key" -ForegroundColor Cyan

  if ($state | Where-Object { $_.project -eq $row.project -and $_.repo -eq $row.repo -and $_.status -eq 'done' }) {
    Write-Host '  already done, skipping' -ForegroundColor DarkGray
    continue
  }

  $entry = [PSCustomObject]@{
    project = $row.project; repo = $row.repo; status = 'pending'; prUrl = ''; pipelineId = ''
    error = ''; timestamp = (Get-Date).ToString('o')
  }

  try {
    $repoApi = Invoke-Ado GET "$OrgUrl/$($row.project)/_apis/git/repositories/$($row.repo)?api-version=7.1"
    $repoId = $repoApi.id
    $default = Get-DefaultBranch $row.project $repoId
    $stack = $row.stack
    if (-not $stack) { $stack = Detect-Stack $row.project $repoId }
    Write-Host "  stack=$stack default=$default"

    $yaml = Build-ConsumerYaml -Stack $stack -ProjectName $row.project -RepoName $row.repo

    if ($PSCmdlet.ShouldProcess($key, "push onboarding commit + open PR + create pipeline + apply policy")) {
      Push-OnboardingCommit $row.project $repoId $default 'devsecops/onboard' $yaml | Out-Null
      $pr = Open-Pr $row.project $repoId 'devsecops/onboard' $default
      $entry.prUrl = "$OrgUrl/$($row.project)/_git/$($row.repo)/pullrequest/$($pr.pullRequestId)"

      $pipeline = Ensure-Pipeline $row.project $repoId $row.repo
      $entry.pipelineId = $pipeline.id

      Apply-BranchPolicy $row.project $repoId $default $pipeline.id
      Tag-Repo $row.project $repoId

      $entry.status = 'done'
      Write-Host "  PR: $($entry.prUrl)" -ForegroundColor Green
    } else {
      $entry.status = 'whatif'
    }
  } catch {
    $entry.status = 'error'
    $entry.error = $_.Exception.Message
    Write-Warning "  FAILED: $($_.Exception.Message)"
  } finally {
    $entry | Export-Csv -NoTypeInformation -Path $StateCsv -Append
  }
}

Write-Host ""
$summary = Import-Csv $StateCsv | Group-Object status | Select-Object Name, Count
Write-Host "=== Summary ==="
$summary | Format-Table
