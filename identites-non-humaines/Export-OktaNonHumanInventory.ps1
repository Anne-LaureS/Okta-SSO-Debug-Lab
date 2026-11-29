<#
.SYNOPSIS
    Inventaire des identités non humaines d'Okta : jetons d'API et applications de service OIDC
    (client_credentials). Métadonnées seulement : aucun jeton, aucune clé, aucun secret exporté.

.DESCRIPTION
    Lit l'API d'administration avec un jeton en lecture (OKTA_API_TOKEN ou fichier -TokenPath, jamais
    affiché), et produit un CSV lu par la revue des identités non humaines d'IAM-Access-Recertification
    (Get-NonHumanIdentityReview.ps1).

      Jetons d'API (/api/v1/api-tokens) : nom, création, dernière utilisation, expiration, restriction
        réseau. Un jeton Okta agit avec les droits du compte qui l'a créé : le rôle d'administration de
        ce compte est relevé. Le compte est désigné par son identifiant technique et son rôle, jamais
        par son nom ni son adresse.
      Applications de service (OIDC, type « service ») : méthode d'authentification du client,
        nombre de clés publiques actives (private_key_jwt) et date de la plus ancienne, nombre de
        secrets client actifs et date du plus ancien.

.PARAMETER OktaDomain
    Domaine de l'organisation Okta (integrator-1234567.okta.com).

.PARAMETER UseApiToken
    Force le jeton d'API SSWS même si l'application de service OAuth 2.0 est configurée
    (api-oauth/okta-service-app.json, voie par défaut : lecture seule, clé au coffre).

.PARAMETER TokenPath
    Fichier contenant un jeton d'API Okta en lecture (à défaut de OKTA_API_TOKEN). Jamais affiché.

.EXAMPLE
    .\Export-OktaNonHumanInventory.ps1 -OktaDomain integrator-1234567.okta.com
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$OktaDomain,
    [string]$TokenPath = (Join-Path $env:USERPROFILE '.okta-lab-token'),
    [switch]$UseApiToken,
    [string]$OutputCsv
)

$ErrorActionPreference = 'Stop'
if (-not $OutputCsv) { $OutputCsv = Join-Path $PSScriptRoot 'Okta_NHI_Inventory.csv' }
Import-Module (Join-Path $PSScriptRoot '..\mfa-par-criticite\OktaLab.psm1') -Force
# Application de service OAuth 2.0 (lecture seule, clé au coffre) si elle est configurée ; sinon, ou avec
# -UseApiToken, jeton d'API SSWS.
$serviceApp = Join-Path $PSScriptRoot '..\api-oauth\okta-service-app.json'
if (-not $UseApiToken -and (Test-Path $serviceApp) -and (Get-Content $serviceApp -Raw -Encoding UTF8 | ConvertFrom-Json).ClientId) {
    $h = Get-OktaHeaders -OktaDomain $OktaDomain -ConfigJson $serviceApp -PamPath (Join-Path $PSScriptRoot '..\..\IAM-JIT-PAM') -Reason 'Inventaire des identités non humaines Okta (lecture)'
} else {
    $h = Get-OktaHeaders -TokenPath $TokenPath
}
$api = "https://$OktaDomain/api/v1"
$csvEncoding = if ($PSVersionTable.PSVersion.Major -ge 6) { 'utf8BOM' } else { 'UTF8' }

function Format-OktaDate($d) { if ($d) { ([datetime]$d).ToString('yyyy-MM-dd') } else { '' } }

$rows = [System.Collections.Generic.List[object]]::new()

# --- Jetons d'API ---
$roleCache = @{}
foreach ($t in @(Invoke-Okta $h "$api/api-tokens")) {
    if (-not $roleCache.ContainsKey($t.userId)) {
        $roles = @(Invoke-Okta $h "$api/users/$($t.userId)/roles" | ForEach-Object { $_.type })
        $roleCache[$t.userId] = if ($roles) { ($roles | Sort-Object -Unique) -join ', ' } else { 'aucun rôle d''administration' }
    }
    $rows.Add([PSCustomObject][ordered]@{
        Kind          = "Jeton d'API Okta"
        Name          = $t.name
        Id            = $t.id
        OwnerAccount  = "compte Okta $($t.userId)"
        OwnerRole     = $roleCache[$t.userId]
        Created       = Format-OktaDate $t.created
        LastUsed      = Format-OktaDate $t.lastUpdated
        ExpiresAt     = Format-OktaDate $t.expiresAt
        Network       = if ($t.network.connection) { $t.network.connection } else { 'ANYWHERE' }
        AuthMethod    = ''
        ActiveKeys    = ''
        OldestKey     = ''
        KeyDateSource = ''
        ActiveSecrets = ''
        OldestSecret  = ''
    })
}

# --- Applications de service OIDC (client_credentials) ---
$apps = @(Invoke-Okta $h "$api/apps?limit=200&filter=status%20eq%20%22ACTIVE%22") |
    Where-Object { $_.signOnMode -eq 'OPENID_CONNECT' -and $_.settings.oauthClient.application_type -eq 'service' }
foreach ($a in $apps) {
    $keys = @(); $secrets = @()
    try {
        # L'API renvoie { keys: [...] } (ou directement la liste selon la version d'Okta).
        $jwks = @(Invoke-Okta $h "$api/apps/$($a.id)/credentials/jwks")
        $all = @(if ($jwks.Count -eq 1 -and $jwks[0].PSObject.Properties['keys']) { $jwks[0].keys } else { $jwks })
        $keys = @($all | Where-Object { -not $_.status -or $_.status -eq 'ACTIVE' })
    } catch { Write-Verbose "Clés de $($a.label) non lisibles : $($_.Exception.Message)" }
    # Une clé publique n'a pas toujours de date de création : à défaut, la dernière modification de
    # l'application, date à laquelle la clé était au plus tard en place (KeyDateSource l'indique).
    $keyDates = @($keys | ForEach-Object { if ($_.PSObject.Properties['created'] -and $_.created) { [datetime]$_.created } })
    $keyDateSource = if ($keyDates) { 'création de la clé' } elseif ($keys) { $keyDates = @([datetime]$a.lastUpdated); "dernière modification de l'application" } else { '' }
    try { $secrets = @(Invoke-Okta $h "$api/apps/$($a.id)/credentials/secrets" | Where-Object { $_.status -eq 'ACTIVE' }) } catch { Write-Verbose "Secrets de $($a.label) non lisibles : $($_.Exception.Message)" }
    $rows.Add([PSCustomObject][ordered]@{
        Kind          = 'Application de service Okta'
        Name          = $a.label
        Id            = $a.id
        OwnerAccount  = ''
        OwnerRole     = ''
        Created       = Format-OktaDate $a.created
        LastUsed      = ''
        ExpiresAt     = ''
        Network       = ''
        AuthMethod    = $a.credentials.oauthClient.token_endpoint_auth_method
        ActiveKeys    = $keys.Count
        OldestKey     = Format-OktaDate (@($keyDates | Sort-Object) | Select-Object -First 1)
        KeyDateSource = $keyDateSource
        ActiveSecrets = $secrets.Count
        OldestSecret  = Format-OktaDate (@($secrets | ForEach-Object { [datetime]$_.created } | Sort-Object) | Select-Object -First 1)
    })
}

$rows | Export-Csv $OutputCsv -NoTypeInformation -Encoding $csvEncoding
Write-Host "=== Identités non humaines Okta : $(@($rows | Where-Object Kind -like 'Jeton*').Count) jeton(s) d'API, $(@($apps).Count) application(s) de service -> $OutputCsv ===" -ForegroundColor Green
