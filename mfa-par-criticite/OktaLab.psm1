# Fonctions communes aux scripts du contrôle MFA : connexion à l'API Okta sans jamais afficher
# le jeton.

function Get-OktaHeaders {
    param([string]$TokenPath)
    $token = $env:OKTA_API_TOKEN
    if (-not $token) {
        if (-not (Test-Path $TokenPath)) { throw "Jeton introuvable : définir OKTA_API_TOKEN ou créer $TokenPath" }
        $token = (Get-Content $TokenPath -Raw).Trim()
    }
    @{ Authorization = "SSWS $token"; Accept = 'application/json'; 'Content-Type' = 'application/json' }
}

function Invoke-Okta {
    # Appel REST avec un message d'erreur lisible (code Okta + résumé), sans le jeton.
    param([hashtable]$Headers, [string]$Uri, [string]$Method = 'Get', $Body)
    $p = @{ Headers = $Headers; Uri = $Uri; Method = $Method }
    if ($null -ne $Body) { $p.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 10)) }
    try { $r = Invoke-RestMethod @p }
    catch {
        $detail = "$($_.ErrorDetails.Message)"
        throw "Okta $Method $Uri : $($_.Exception.Message) $detail"
    }
    # Windows PowerShell 5.1 renvoie un tableau JSON comme un seul objet : on énumère ses éléments.
    if ($r -is [array]) { foreach ($x in $r) { $x } } elseif ($null -ne $r) { $r }
}

Export-ModuleMember -Function Get-OktaHeaders, Invoke-Okta
