<#
.SYNOPSIS
  Apply (or reconcile) branch policies on a repo using the canonical JSON in
  policies/branch-policies/main.policy.json, plus (optionally) the
  required-reviewer policy on suppressions/pipeline-contract files from
  policies/branch-policies/security-reviewers.policy.json.

.PARAMETER OrgUrl     Org URL
.PARAMETER Project    ADO project name
.PARAMETER Repo       Repository name or id
.PARAMETER PipelineId Build pipeline id to wire into the Build policy
.PARAMETER SecurityGroupId
  Descriptor/ID of the Security team's ADO group. If supplied, also applies
  security-reviewers.policy.json (required reviewer on changes to
  `.security/suppressions.yml` and `azure-pipelines.yml`). Omit to skip that
  policy -- this is the one policy no automation applied until now.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)] [string] $OrgUrl,
  [Parameter(Mandatory)] [string] $Project,
  [Parameter(Mandatory)] [string] $Repo,
  [Parameter(Mandatory)] [int]    $PipelineId,
  [string] $PolicyFile = "$PSScriptRoot/../policies/branch-policies/main.policy.json",
  [string] $SecurityReviewersPolicyFile = "$PSScriptRoot/../policies/branch-policies/security-reviewers.policy.json",
  [string] $SecurityGroupId,
  # Overrides the `branch` field in $PolicyFile. Needed for repos whose default
  # branch isn't literally "main" -- callers like bulk-onboard.ps1 that already
  # know the repo's actual default branch should pass it here.
  [string] $Branch
)

$ErrorActionPreference = 'Stop'
$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) { throw 'AZURE_DEVOPS_EXT_PAT must be set' }
$auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
$headers = @{ Authorization = "Basic $auth"; 'Content-Type' = 'application/json' }

function Invoke-Ado { param($Method, $Url, $Body)
  $p = @{ Method=$Method; Uri=$Url; Headers=$headers }
  if ($Body) { $p.Body = ($Body | ConvertTo-Json -Depth 30) }
  Invoke-RestMethod @p
}

# Shared apply/reconcile logic for a single policy definition (either from
# main.policy.json's `policies` array, or the standalone security-reviewers
# policy). Existing-match dedup is by policy type + repo scope only, same as
# before this was factored out -- note this doesn't disambiguate multiple
# policies of the *same* type with different settings (e.g. two "Required
# reviewers" policies scoped to different filenamePatterns). Not a concern
# today since nothing else creates a "Required reviewers" policy on these
# repos, but worth knowing if that changes.
function Set-Policy {
  param($Project, $RepoId, $Branch, $PolicyDef, $Types, $Existing, $PipelineId)

  $typeMeta = $Types | Where-Object { $_.displayName -eq $PolicyDef.type }
  if (-not $typeMeta) { Write-Warning "Unknown policy type: $($PolicyDef.type)"; return }

  $scope = @(@{ repositoryId = $RepoId; refName = "refs/heads/$Branch"; matchKind = 'exact' })
  $settings = @{} + $PolicyDef.settings
  $settings.scope = $scope
  if ($PolicyDef.type -eq 'Build') { $settings.buildDefinitionId = $PipelineId }

  $existingMatch = $Existing | Where-Object {
    $_.type.id -eq $typeMeta.id -and
    ($_.settings.scope | ForEach-Object { $_.repositoryId }) -contains $RepoId -and
    (-not $settings.buildDefinitionId -or $_.settings.buildDefinitionId -eq $PipelineId)
  }

  $body = @{
    isEnabled = $true
    isBlocking = $PolicyDef.isBlocking
    type = @{ id = $typeMeta.id }
    settings = $settings
  }

  if ($existingMatch) {
    Invoke-Ado PUT "$OrgUrl/$Project/_apis/policy/configurations/$($existingMatch.id)?api-version=7.1" $body | Out-Null
    Write-Host "Updated: $($PolicyDef.type)"
  } else {
    Invoke-Ado POST "$OrgUrl/$Project/_apis/policy/configurations?api-version=7.1" $body | Out-Null
    Write-Host "Created: $($PolicyDef.type)"
  }
}

$policy = Get-Content $PolicyFile -Raw | ConvertFrom-Json
$repoInfo = Invoke-Ado GET "$OrgUrl/$Project/_apis/git/repositories/$Repo?api-version=7.1"
$repoId = $repoInfo.id
$branch = if ($Branch) { $Branch } else { $policy.branch }
$types = (Invoke-Ado GET "$OrgUrl/$Project/_apis/policy/types?api-version=7.1").value
$existing = (Invoke-Ado GET "$OrgUrl/$Project/_apis/policy/configurations?repositoryId=$repoId&api-version=7.1").value

foreach ($p in $policy.policies) {
  Set-Policy -Project $Project -RepoId $repoId -Branch $branch -PolicyDef $p -Types $types -Existing $existing -PipelineId $PipelineId
}

if ($SecurityGroupId) {
  if (-not (Test-Path $SecurityReviewersPolicyFile)) {
    Write-Warning "SecurityGroupId supplied but $SecurityReviewersPolicyFile not found; skipping."
  } else {
    $secPolicy = (Get-Content $SecurityReviewersPolicyFile -Raw) -replace '__SECURITY_GROUP_ID__', $SecurityGroupId | ConvertFrom-Json
    Set-Policy -Project $Project -RepoId $repoId -Branch $branch -PolicyDef $secPolicy -Types $types -Existing $existing -PipelineId $PipelineId
    Write-Host "Applied security-reviewers policy (group $SecurityGroupId)"
  }
} else {
  Write-Host "SecurityGroupId not supplied -- skipping security-reviewers.policy.json (required reviewer on suppressions/pipeline-contract changes). Pass -SecurityGroupId to enable." -ForegroundColor Yellow
}
