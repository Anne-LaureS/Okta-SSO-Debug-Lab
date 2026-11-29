<#
.SYNOPSIS
    Vérifie que chaque application Okta du lab exige le niveau d'authentification attendu par
    sa criticité : deux facteurs pour une application Très élevé ou Élevé.

.DESCRIPTION
    Pour chaque application Okta dont le libellé commence par « Lab - », le contrôle :
      1. retrouve l'application du lab correspondante (« Lab - CRM » -> CRM) et sa criticité
         dans app-criticality.json (IAM-Access-Recertification) : applications du catalogue et
         outils d'administration des accès (midPoint, bastion…), tous deux issus de la CMDB ;
      2. lit la politique d'authentification associée à l'application et ses règles actives ;
      3. retient le niveau le plus faible accordé par une règle qui autorise l'accès : si une
         seule règle laisse passer avec un facteur, l'application est accessible avec un facteur.

    Exigence :
      Très élevé, Élevé   2FA obligatoire
      Non sensible        1FA accepté
      Non classée         à classer (non conforme : la criticité doit être établie)

    Le contrôle lit l'état réel de l'organisation Okta : il ne modifie rien.

.PARAMETER OktaDomain
    Domaine de l'organisation Okta (ex: integrator-1234567.okta.com).

.PARAMETER UseApiToken
    Force le jeton d'API SSWS même si l'application de service OAuth 2.0 est configurée
    (api-oauth/okta-service-app.json, voie par défaut : lecture seule, clé au coffre).

.PARAMETER TokenPath
    Fichier contenant un jeton d'API Okta en lecture (à défaut de OKTA_API_TOKEN). Jamais affiché.

.PARAMETER AppCriticalityJson
    Criticité des applications (..\..\IAM-Access-Recertification\app-criticality.json par défaut).

.PARAMETER ToolsCriticalityJson
    Fichier de criticité supplémentaire (même format : Applications[] avec Application et
    Criticality), lu après app-criticality.json. Facultatif : les outils d'administration des accès
    sont déjà dans app-criticality.json (AdminTools).

.PARAMETER LabelPrefix
    Préfixe des applications Okta à contrôler (« Lab - » par défaut).

.PARAMETER OutputCsv
    Résultat (Okta_Mfa_Compliance.csv par défaut).

.EXAMPLE
    .\Test-OktaMfaPolicy.ps1 -OktaDomain integrator-1234567.okta.com
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$OktaDomain,
    [string]$TokenPath = (Join-Path $env:USERPROFILE '.okta-lab-token'),
    [switch]$UseApiToken,
    [string]$AppCriticalityJson,
    [string]$ToolsCriticalityJson,
    [string]$LabelPrefix = 'Lab - ',
    [string]$OutputCsv = 'Okta_Mfa_Compliance.csv'
)

$ErrorActionPreference = 'Stop'
if (-not $AppCriticalityJson) { $AppCriticalityJson = Join-Path $PSScriptRoot '..\..\IAM-Access-Recertification\app-criticality.json' }
if (-not (Test-Path $AppCriticalityJson)) { Write-Host "Criticité introuvable : $AppCriticalityJson" -ForegroundColor Red; exit 1 }
Import-Module (Join-Path $PSScriptRoot 'OktaLab.psm1') -Force
# Application de service OAuth 2.0 (lecture seule, clé au coffre) si elle est configurée ; sinon, ou avec
# -UseApiToken, jeton d'API SSWS.
$serviceApp = Join-Path $PSScriptRoot '..\api-oauth\okta-service-app.json'
if (-not $UseApiToken -and (Test-Path $serviceApp) -and (Get-Content $serviceApp -Raw -Encoding UTF8 | ConvertFrom-Json).ClientId) {
    $h = Get-OktaHeaders -OktaDomain $OktaDomain -ConfigJson $serviceApp -PamPath (Join-Path $PSScriptRoot '..\..\IAM-JIT-PAM') -Reason 'Contrôle du MFA par criticité (lecture des applications et politiques)'
} else {
    $h = Get-OktaHeaders -TokenPath $TokenPath
}
$api = "https://$OktaDomain/api/v1"
$csvEncoding = if ($PSVersionTable.PSVersion.Major -ge 6) { 'utf8BOM' } else { 'UTF8' }

$criticality = @{}
$critDoc = Get-Content $AppCriticalityJson -Raw -Encoding UTF8 | ConvertFrom-Json
# Applications du catalogue et outils d'administration des accès (CMDB, Update-AppCriticality.ps1).
foreach ($a in @($critDoc.Applications) + @($critDoc.AdminTools)) { if ($a) { $criticality[$a.Application] = $a.Criticality } }
if ($ToolsCriticalityJson -and (Test-Path $ToolsCriticalityJson)) {
    foreach ($a in (Get-Content $ToolsCriticalityJson -Raw -Encoding UTF8 | ConvertFrom-Json).Applications) { $criticality[$a.Application] = $a.Criticality }
}
$strength = @{ '1FA' = 1; '2FA' = 2 }

$apps = @(Invoke-Okta $h "$api/apps?limit=200" | Where-Object { $_.label.StartsWith($LabelPrefix) -and $_.status -eq 'ACTIVE' })
$results = foreach ($app in ($apps | Sort-Object label)) {
    $labApp = $app.label.Substring($LabelPrefix.Length).Trim()
    $crit = if ($criticality.ContainsKey($labApp)) { $criticality[$labApp] } else { 'Non classée' }
    $required = switch ($crit) { 'Très élevé' { '2FA' } 'Élevé' { '2FA' } 'Non sensible' { '1FA' } default { $null } }

    $policyName = ''; $effective = $null; $allowRules = @()
    $href = $app._links.accessPolicy.href
    if ($href) {
        $policy = Invoke-Okta $h $href
        $policyName = $policy.name
        $allowRules = @(Invoke-Okta $h "$href/rules" | Where-Object { $_.status -eq 'ACTIVE' -and $_.actions.appSignOn.access -eq 'ALLOW' })
        foreach ($r in $allowRules) {
            $mode = $r.actions.appSignOn.verificationMethod.factorMode
            if (-not $mode) { $mode = '1FA' }   # pas de méthode d'assurance : on suppose le plus faible
            if ($null -eq $effective -or $strength[$mode] -lt $strength[$effective]) { $effective = $mode }
        }
    }

    $status = if (-not $required) { 'À classer' }
              elseif (-not $href) { 'Non conforme' }
              elseif ($null -eq $effective) { 'Conforme' }   # aucune règle n'autorise l'accès
              elseif ($strength[$effective] -ge $strength[$required]) { 'Conforme' }
              else { 'Non conforme' }
    $weakRules = @($allowRules | Where-Object { $required -and $strength[$(if ($_.actions.appSignOn.verificationMethod.factorMode) { $_.actions.appSignOn.verificationMethod.factorMode } else { '1FA' })] -lt $strength[$required] } | ForEach-Object name)

    [PSCustomObject][ordered]@{
        OktaApplication = $app.label
        Application     = $labApp
        Criticality     = $crit
        RequiredFactors = if ($required) { $required } else { '' }
        Policy          = $policyName
        EffectiveFactors = if ($effective) { $effective } else { 'Accès refusé' }
        Status          = $status
        WeakRules       = $weakRules -join '; '
    }
}

$results = @($results)
$results | Export-Csv $OutputCsv -NoTypeInformation -Encoding $csvEncoding
$ok = @($results | Where-Object Status -eq 'Conforme').Count
Write-Host "=== Contrôle MFA par criticité : $($results.Count) applications Okta -> $OutputCsv ===" -ForegroundColor Green
foreach ($r in $results) {
    $color = switch ($r.Status) { 'Conforme' { 'Green' } 'Non conforme' { 'Red' } default { 'Yellow' } }
    Write-Host ("  {0,-20} {1,-13} exigé {2,-4} obtenu {3,-12} {4}" -f $r.OktaApplication, $r.Criticality, $r.RequiredFactors, $r.EffectiveFactors, $r.Status) -ForegroundColor $color
    if ($r.WeakRules) { Write-Host "      règle trop faible : $($r.WeakRules) (politique « $($r.Policy) »)" -ForegroundColor DarkYellow }
}
Write-Host ("  Conformité : {0} sur {1} ({2} %)" -f $ok, $results.Count, $(if ($results.Count) { [math]::Round(100 * $ok / $results.Count) } else { 0 }))
