<#
.SYNOPSIS
  Apply (or reconcile) branch policies on a repo using the canonical JSON in policies/branch-policies/main.policy.json.

.PARAMETER OrgUrl     Org URL
.PARAMETER Project    ADO project name
.PARAMETER Repo       Repository name or id
.PARAMETER PipelineId Build pipeline id to wire into the Build policy
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)] [string] $OrgUrl,
  [Parameter(Mandatory)] [string] $Project,
  [Parameter(Mandatory)] [string] $Repo,
  [Parameter(Mandatory)] [int]    $PipelineId,
  [string] $PolicyFile = "$PSScriptRoot/../policies/branch-policies/main.policy.json"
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

$policy = Get-Content $PolicyFile -Raw | ConvertFrom-Json
$repoInfo = Invoke-Ado GET "$OrgUrl/$Project/_apis/git/repositories/$Repo?api-version=7.1"
$repoId = $repoInfo.id
$branch = $policy.branch
$types = (Invoke-Ado GET "$OrgUrl/$Project/_apis/policy/types?api-version=7.1").value
$existing = (Invoke-Ado GET "$OrgUrl/$Project/_apis/policy/configurations?repositoryId=$repoId&api-version=7.1").value

foreach ($p in $policy.policies) {
  $typeMeta = $types | Where-Object { $_.displayName -eq $p.type }
  if (-not $typeMeta) { Write-Warning "Unknown policy type: $($p.type)"; continue }

  $scope = @(@{ repositoryId = $repoId; refName = "refs/heads/$branch"; matchKind = 'exact' })
  $settings = @{} + $p.settings
  $settings.scope = $scope
  if ($p.type -eq 'Build') { $settings.buildDefinitionId = $PipelineId }

  $existingMatch = $existing | Where-Object {
    $_.type.id -eq $typeMeta.id -and
    ($_.settings.scope | ForEach-Object { $_.repositoryId }) -contains $repoId -and
    (-not $settings.buildDefinitionId -or $_.settings.buildDefinitionId -eq $PipelineId)
  }

  $body = @{
    isEnabled = $true
    isBlocking = $p.isBlocking
    type = @{ id = $typeMeta.id }
    settings = $settings
  }

  if ($existingMatch) {
    Invoke-Ado PUT "$OrgUrl/$Project/_apis/policy/configurations/$($existingMatch.id)?api-version=7.1" $body | Out-Null
    Write-Host "Updated: $($p.type)"
  } else {
    Invoke-Ado POST "$OrgUrl/$Project/_apis/policy/configurations?api-version=7.1" $body | Out-Null
    Write-Host "Created: $($p.type)"
  }
}
