<#
.SYNOPSIS
    Prépare le contrôle MFA dans une organisation Okta de test : crée les applications du lab
    (lab-apps.json), deux politiques d'authentification (deux facteurs, un facteur) et associe
    chaque application à sa politique.

.DESCRIPTION
    Rejouable : une application ou une politique déjà présente (même libellé, même nom) est
    réutilisée, pas recréée. Les applications sont de type « signet » (BOOKMARK) : elles
    représentent une application du lab sans s'y connecter réellement, ce qui suffit pour que
    Okta leur applique une politique d'authentification.

    Chaque politique reçoit une règle de priorité 1, sans condition (elle couvre tout le monde),
    dont l'action exige deux facteurs (2FA) ou un seul (1FA).

    À n'utiliser que sur une organisation de test (Okta Integrator / Developer).

.PARAMETER OktaDomain
    Domaine de l'organisation Okta (ex: integrator-1234567.okta.com).

.PARAMETER TokenPath
    Fichier contenant un jeton d'API Okta (à défaut de la variable OKTA_API_TOKEN). Le jeton n'est
    jamais affiché.

.EXAMPLE
    .\New-OktaLabMfaSetup.ps1 -OktaDomain integrator-1234567.okta.com
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$OktaDomain,
    [string]$TokenPath = (Join-Path $env:USERPROFILE '.okta-lab-token'),
    [string]$ConfigJson
)

$ErrorActionPreference = 'Stop'
if (-not $ConfigJson) { $ConfigJson = Join-Path $PSScriptRoot 'lab-apps.json' }
Import-Module (Join-Path $PSScriptRoot 'OktaLab.psm1') -Force
$h = Get-OktaHeaders -TokenPath $TokenPath
$api = "https://$OktaDomain/api/v1"
$cfg = Get-Content $ConfigJson -Raw -Encoding UTF8 | ConvertFrom-Json

# --- Politiques d'authentification ---
$existingPolicies = @(Invoke-Okta $h "$api/policies?type=ACCESS_POLICY")
$policyId = @{}
foreach ($p in $cfg.Policies) {
    $pol = $existingPolicies | Where-Object name -eq $p.Name | Select-Object -First 1
    if ($pol) { Write-Host "Politique existante : $($p.Name)" -ForegroundColor DarkGray }
    else {
        $pol = Invoke-Okta $h "$api/policies" 'Post' @{ type = 'ACCESS_POLICY'; name = $p.Name; description = $p.Description; status = 'ACTIVE' }
        Write-Host "Politique créée : $($p.Name)" -ForegroundColor Green
    }
    $policyId[$p.Name] = $pol.id

    $ruleName = "Tout le monde : $($p.FactorMode)"
    $rules = @(Invoke-Okta $h "$api/policies/$($pol.id)/rules")
    if (-not ($rules | Where-Object name -eq $ruleName)) {
        $null = Invoke-Okta $h "$api/policies/$($pol.id)/rules" 'Post' @{
            type     = 'ACCESS_POLICY'
            name     = $ruleName
            priority = 1
            actions  = @{ appSignOn = @{ access = 'ALLOW'; verificationMethod = @{ type = 'ASSURANCE'; factorMode = $p.FactorMode; reauthenticateIn = 'PT2H' } } }
        }
        Write-Host "  Règle créée : $ruleName" -ForegroundColor Green
    } else { Write-Host "  Règle existante : $ruleName" -ForegroundColor DarkGray }
}

# --- Applications et association à leur politique ---
$existingApps = @(Invoke-Okta $h "$api/apps?limit=200")
foreach ($a in $cfg.Applications) {
    $app = $existingApps | Where-Object label -eq $a.OktaLabel | Select-Object -First 1
    if ($app) { Write-Host "Application existante : $($a.OktaLabel)" -ForegroundColor DarkGray }
    else {
        $app = Invoke-Okta $h "$api/apps" 'Post' @{
            name = 'bookmark'; label = $a.OktaLabel; signOnMode = 'BOOKMARK'
            settings = @{ app = @{ requestIntegration = $false; url = $a.Url } }
        }
        Write-Host "Application créée : $($a.OktaLabel)" -ForegroundColor Green
    }
    $null = Invoke-Okta $h "$api/apps/$($app.id)/policies/$($policyId[$a.ExpectedPolicy])" 'Put'
    Write-Host "  -> politique : $($a.ExpectedPolicy)" -ForegroundColor Green
}
Write-Host "`nPréparation terminée. Contrôle : .\Test-OktaMfaPolicy.ps1 -OktaDomain $OktaDomain" -ForegroundColor Cyan
