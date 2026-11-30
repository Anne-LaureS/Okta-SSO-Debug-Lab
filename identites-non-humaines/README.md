# 🤖 Identités non humaines d'Okta

Jetons d'API et applications de service : des identités qu'aucun départ RH ne fait disparaître.
[`Export-OktaNonHumanInventory.ps1`](Export-OktaNonHumanInventory.ps1) en dresse l'inventaire, lu par la
[revue des identités non humaines](https://github.com/Anne-LaureS/IAM-Access-Recertification#-identités-non-humaines)
d'IAM-Access-Recertification, avec les comptes de service de l'annuaire et le coffre d'IAM-JIT-PAM.

```powershell
.\Export-OktaNonHumanInventory.ps1 -OktaDomain <organisation>.okta.com
```

| Identité | Ce qui est relevé |
|---|---|
| Jeton d'API (`/api/v1/api-tokens`) | nom, création, dernière utilisation, expiration, restriction réseau ; **rôle d'administration du compte qui l'a créé** : un jeton Okta agit avec ses droits |
| Application de service OIDC (type « service », `client_credentials`) | méthode d'authentification du client, clés publiques actives et date de la plus ancienne, secrets client actifs |

**Métadonnées seulement :** aucun jeton, aucune clé, aucun secret n'est exporté. Le compte qui a créé un
jeton est désigné par son identifiant technique et son rôle, jamais par son nom ni son adresse. Une clé
publique sans date de création prend la date de la dernière modification de l'application, date à laquelle
elle était au plus tard en place (colonne `KeyDateSource`).

L'export passe par l'application de service en lecture seule d'[`api-oauth/`](../api-oauth/README.md) (clé privée
au coffre, jeton d'une heure). `-UseApiToken` force un jeton SSWS (`OKTA_API_TOKEN` ou `-TokenPath`), qui agit
avec les droits de son créateur.

**Relevé du 29/11/2026** ([`Okta_NHI_Inventory.csv`](Okta_NHI_Inventory.csv)) :

| Identité | Constat de la revue |
|---|---|
| `iam-debug-m2m`, application de service de la [preuve CI](../.github/workflows/oidc-demo.yml) | bien configurée (`private_key_jwt`, une clé, aucun secret client, clé de septembre) mais sans propriétaire ni déclaration au registre |
| `iam-lab-nhi-inventaire`, jeton de l'export | droits d'un super administrateur, utilisable de partout, sans propriétaire : révoqué, remplacé par l'application de service `iam-lab-lecture` |

**Relevé suivant, même jour, par l'application de service** (fichier actuel) : **0 jeton d'API**, 4 applications
de service, `iam-debug-m2m`, `iam-lab-lecture`, `wazuh-okta-logs` et `iam-jml-provisioning` (synchronisation JML, seule à écrire) (collecteur du journal système Okta pour Wazuh,
[Kubernetes-Kind-HA-Lab](https://github.com/Anne-LaureS/Kubernetes-Kind-HA-Lab)), toutes en `private_key_jwt`, une clé, aucun
secret client, déclarées au registre avec un propriétaire.
