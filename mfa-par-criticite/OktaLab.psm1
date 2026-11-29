# Fonctions communes aux scripts Okta du lab : connexion à l'API sans jamais afficher de secret.
#
# Deux façons de s'authentifier :
#   - application de service OAuth 2.0 (recommandé, scripts en lecture) : assertion signée avec une clé
#     privée lue dans le coffre d'IAM-JIT-PAM (private_key_jwt), jeton d'accès d'une heure limité aux
#     autorisations accordées à l'application (api-oauth/okta-service-app.json) ;
#   - jeton d'API SSWS (OKTA_API_TOKEN ou fichier) : il agit avec tous les droits de la personne qui l'a
#     créé, gardé pour les scripts qui configurent le lab.

function ConvertTo-Base64Url([byte[]]$Bytes) {
    [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function New-OktaClientAssertion {
    # JWT signé RS256 (RFC 7523) : iss = sub = client_id, aud = point de jeton, valable 5 minutes.
    param([string]$ClientId, [string]$TokenUrl, [string]$KeyId, [System.Security.Cryptography.RSA]$Rsa, [datetime]$Now = (Get-Date))
    $iat = [long]([DateTimeOffset]$Now.ToUniversalTime()).ToUnixTimeSeconds()
    $header = [ordered]@{ alg = 'RS256'; kid = $KeyId; typ = 'JWT' }
    $claims = [ordered]@{ iss = $ClientId; sub = $ClientId; aud = $TokenUrl; iat = $iat; exp = $iat + 300; jti = [guid]::NewGuid().ToString() }
    $enc = [Text.Encoding]::UTF8
    $unsigned = (ConvertTo-Base64Url $enc.GetBytes(($header | ConvertTo-Json -Compress))) + '.' +
                (ConvertTo-Base64Url $enc.GetBytes(($claims | ConvertTo-Json -Compress)))
    $sig = $Rsa.SignData($enc.GetBytes($unsigned), [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    "$unsigned.$(ConvertTo-Base64Url $sig)"
}

function Get-OktaServiceToken {
    # Jeton d'accès OAuth 2.0 (client_credentials + private_key_jwt). La clé privée est retirée du coffre
    # (retrait motivé et consigné), utilisée en mémoire, puis effacée.
    param([string]$OktaDomain, [string]$ConfigJson, [string]$PamPath, [string]$Reason)
    $cfg = Get-Content $ConfigJson -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $cfg.ClientId) { throw "ClientId absent de $ConfigJson : créer l'application de service dans Okta (api-oauth/README.md)" }
    $vault = @{ VaultJson = Join-Path $PamPath 'Vault.json'; KeyFile = Join-Path $PamPath 'vault.key'; CheckoutLedgerCsv = Join-Path $PamPath 'Vault_Checkout_Ledger.csv' }
    $s = & (Join-Path $PamPath 'Get-VaultSecret.ps1') -SecretName $cfg.KeySecretName -Reason $Reason @vault 6> $null
    if ($s.Status -ne 'Success') { throw "Clé de l'application de service indisponible dans le coffre : $($s.Error)" }
    $rsa = [System.Security.Cryptography.RSA]::Create()
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s.Secret)
    try {
        $rsa.FromXmlString([Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr))
        $tokenUrl = "https://$OktaDomain/oauth2/v1/token"
        $assertion = New-OktaClientAssertion -ClientId $cfg.ClientId -TokenUrl $tokenUrl -KeyId $cfg.KeyId -Rsa $rsa
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr); $s.Secret.Dispose(); $rsa.Dispose()
    }
    $body = @{
        grant_type            = 'client_credentials'
        scope                 = (@($cfg.Scopes) -join ' ')
        client_assertion_type = 'urn:ietf:params:oauth:client-assertion-type:jwt-bearer'
        client_assertion      = $assertion
    }
    try { $r = Invoke-RestMethod -Method Post -Uri $tokenUrl -Body $body -ContentType 'application/x-www-form-urlencoded' }
    catch { throw "Jeton OAuth refusé par Okta : $($_.Exception.Message) $($_.ErrorDetails.Message)" }
    $r.access_token
}

function Get-OktaHeaders {
    # -OktaDomain et -ConfigJson : application de service OAuth 2.0. Sinon : jeton SSWS.
    param([string]$TokenPath, [string]$OktaDomain, [string]$ConfigJson, [string]$PamPath, [string]$Reason = 'Lecture de l''API Okta')
    if ($ConfigJson) {
        $token = Get-OktaServiceToken -OktaDomain $OktaDomain -ConfigJson $ConfigJson -PamPath $PamPath -Reason $Reason
        return @{ Authorization = "Bearer $token"; Accept = 'application/json'; 'Content-Type' = 'application/json' }
    }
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

Export-ModuleMember -Function Get-OktaHeaders, Invoke-Okta, Get-OktaServiceToken, New-OktaClientAssertion, ConvertTo-Base64Url
