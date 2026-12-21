# 🔑 Accès à l'API Okta par une application de service OAuth 2.0

Les scripts en lecture du lab ([contrôle du MFA](../mfa-par-criticite/README.md),
[inventaire des identités non humaines](../identites-non-humaines/README.md)) n'utilisent plus de jeton
d'API SSWS. Un jeton SSWS agit avec **tous les droits de la personne qui l'a créé** (super administrateur
sur le lab), n'expire qu'après 30 jours sans usage et fonctionne depuis n'importe quel réseau. La revue
des identités non humaines l'a classé à risque élevé.

Il est remplacé par l'application de service `iam-lab-lecture` :

| | Jeton SSWS (avant) | Application de service OAuth 2.0 (après) |
|---|---|---|
| Droits | ceux du créateur : super administrateur | 4 autorisations en lecture + rôle Read-Only Administrator |
| Secret | le jeton lui-même, dans un fichier ou une variable | clé privée RSA 2048 **chiffrée dans le coffre** d'[IAM-JIT-PAM](https://github.com/Anne-LaureS/IAM-JIT-PAM) |
| Durée de vie | jusqu'à révocation | jeton d'accès d'**une heure**, demandé à chaque exécution |
| Traçabilité | aucune côté lab | chaque usage de la clé est un retrait motivé, consigné dans `Vault_Checkout_Ledger.csv` |
| Propriétaire | aucun | Lucas Baron, déclaré au registre des comptes techniques |

## ⚙️ Fonctionnement

```
script ──retrait motivé──> coffre IAM-JIT-PAM (clé privée)
   │
   ├─ assertion JWT signée RS256 (iss = sub = client_id, aud = point de jeton, 5 min)
   │
   └─ POST /oauth2/v1/token  grant_type=client_credentials, scope=okta.apps.read …
                             client_assertion_type=…jwt-bearer, client_assertion=<JWT>
      <── jeton d'accès Bearer, 1 h, limité aux autorisations accordées
```

`Get-OktaServiceToken` ([`OktaLab.psm1`](../mfa-par-criticite/OktaLab.psm1)) fait ces étapes. La clé
privée n'existe en clair qu'en mémoire, le temps de signer, puis elle est effacée. Rien n'est affiché.

| Fichier | Rôle |
|---|---|
| [`okta-service-app.json`](okta-service-app.json) | application, `ClientId`, `KeyId`, nom du secret au coffre, autorisations demandées : rien de secret |
| [`New-OktaServiceKey.ps1`](New-OktaServiceKey.ps1) | crée la paire de clés : clé privée au coffre, clé publique dans `<application>.jwk.json` |
| [`iam-lab-lecture.jwk.json`](iam-lab-lecture.jwk.json) | clé publique déclarée dans Okta (publiable) |

## 🛠️ Mise en place

1. **Clé** : `.\New-OktaServiceKey.ps1`. Le script affiche la clé publique (JWK, avec son `kid`).
2. **Application** dans la console d'administration Okta : Applications > Create App Integration > API Services,
   nom `iam-lab-lecture`, ID client généré par Okta.
   - Client authentication : **Public key / Private key**, coller la JWK affichée.
   - Décocher « Require Demonstrating Proof of Possession (DPoP) header » : les scripts n'envoient pas
     de preuve DPoP.
3. **Autorisations** (onglet Okta API Scopes), seulement : `okta.apps.read`, `okta.policies.read`,
   `okta.apiTokens.read`, `okta.roles.read`.
4. **Rôle** (onglet Admin roles) : **Read-Only Administrator**. Une autorisation seule ne suffit pas : Okta
   croise les autorisations du jeton et le rôle de l'application.
5. Reporter l'ID client dans `okta-service-app.json` (`ClientId`).
6. **Révoquer le jeton SSWS** (Security > API > Tokens).

`iam-lab-lecture` parmi les applications du lab, dans la console Okta :

<img src="../docs/screenshots/15-api-oauth-application.png" alt="Console Okta, Applications : iam-lab-lecture avec son ID client, à côté des applications du lab" width="314">

Les scripts passent alors d'eux-mêmes par l'application de service. `-UseApiToken` force un jeton SSWS, nécessaire
seulement pour relancer la préparation qui crée applications et politiques (`New-OktaLabMfaSetup.ps1`) : jeton créé
pour l'occasion, révoqué à la fin.

## ✅ Moindre privilège vérifié

Sur le lab, le 29/11/2026, avec un jeton d'accès de l'application :

| Appel | Résultat |
|---|---|
| Contrôle du MFA (`Test-OktaMfaPolicy.ps1`) | 5 applications, 4 conformes : **identique au relevé publié** fait avec le jeton SSWS |
| Inventaire des identités non humaines | 0 jeton d'API, 2 applications de service (`iam-debug-m2m`, `iam-lab-lecture`) : `private_key_jwt`, une clé, aucun secret client |
| `GET /api/v1/users` (autorisation non accordée) | **403** refusé |
| Écriture sur une application | **403** refusé |

## 🔄 Rotation de la clé

Ajouter d'abord, si besoin, la nouvelle clé publique : relancer `New-OktaServiceKey.ps1` remplace la clé au
coffre et le `kid`, les scripts échouent donc jusqu'à ce que la nouvelle clé publique soit ajoutée dans Okta.
L'ajouter, vérifier un appel, puis désactiver et supprimer l'ancienne : Okta accepte deux clés actives pendant
la bascule. L'inventaire des identités non humaines signale une
application qui garde plusieurs clés actives, ou une clé de plus d'un an.

## 🤖 Autres applications de service

Une identité par usage : le collecteur du journal système Okta pour Wazuh a la sienne, `wazuh-okta-logs`,
avec la seule autorisation `okta.logs.read` et sa clé dans un Secret Kubernetes
([Kubernetes-Kind-HA-Lab](https://github.com/Anne-LaureS/Kubernetes-Kind-HA-Lab)). Si le SIEM était compromis,
cette clé ne permettrait que de lire le journal, pas l'inventaire des applications ni les politiques.

La synchronisation des arrivées, mobilités et départs ([IAM-JML-Lifecycle](https://github.com/Anne-LaureS/IAM-JML-Lifecycle))
a aussi la sienne, `iam-jml-provisioning`, la seule à écrire : utilisateurs et groupes seulement, avec un rôle
d'administration personnalisé limité aux groupes des départements. Elle ne peut ni supprimer un utilisateur, ni
réinitialiser un mot de passe ou un facteur MFA. Plus aucun script du portfolio n'utilise de jeton d'API SSWS au
quotidien : seule la préparation du contrôle MFA en demande un, le temps de la relancer.
