# 🛡️ MFA par criticité d'application (Okta)

Contrôle que chaque application fédérée dans Okta exige le niveau d'authentification attendu
par sa criticité. La criticité ne se déclare pas ici : elle vient de
[IAM-Access-Recertification](https://github.com/Anne-LaureS/IAM-Access-Recertification)
(`app-criticality.json`), où elle est déduite de critères (impact financier ou réglementaire,
données sensibles, rôles d'administration, règle SoD validée).

| Criticité | Exigence |
|---|---|
| Très élevé | deux facteurs (2FA) |
| Élevé | deux facteurs (2FA) |
| Non sensible | un facteur accepté (1FA) |
| Non classée | à classer : la criticité doit d'abord être établie |

Le contrôle lit l'état réel de l'organisation Okta par l'API. Il ne le déduit pas d'un fichier de
configuration.

## 🧭 Principe

Pour chaque application Okta dont le libellé commence par `Lab - ` :

1. l'application du lab correspondante est retrouvée (`Lab - CRM` -> `CRM`), avec sa criticité ;
2. la politique d'authentification associée à l'application est lue, avec ses règles actives ;
3. le niveau retenu est **le plus faible** accordé par une règle qui autorise l'accès. Si une seule
   règle laisse passer avec un facteur, l'application est accessible avec un facteur.

Le résultat donne, pour chaque application : criticité, facteurs exigés, politique, facteurs
obtenus, statut, et le nom de la règle trop faible le cas échéant.

## 📁 Fichiers

```
OktaLab.psm1              connexion à l'API : application de service OAuth 2.0 ou jeton SSWS (jamais affiché)
lab-apps.json             applications du lab déclarées dans Okta et politique appliquée
New-OktaLabMfaSetup.ps1   crée les applications et les politiques, et les associe (rejouable)
Test-OktaMfaPolicy.ps1    contrôle : politique réelle contre la criticité
sample-data/Okta_Mfa_Compliance.csv   résultat sur l'organisation du lab
```

## ▶️ Utilisation

Prérequis : une organisation Okta de test (Integrator ou Developer).

- **Contrôle** : l'application de service OAuth 2.0 en lecture seule d'[`api-oauth/`](../api-oauth/README.md),
  utilisée d'office dès que son `ClientId` est renseigné.
- **Préparation** (création d'applications et de politiques) : un jeton d'API (Security > API > Tokens), lu dans
  la variable `OKTA_API_TOKEN` ou, à défaut, dans `%USERPROFILE%\.okta-lab-token` : jamais dans le dépôt. Le
  contrôle l'utilise aussi avec `-UseApiToken`.

```powershell
# 1. Préparer l'organisation : 3 applications signets, 2 politiques
.\New-OktaLabMfaSetup.ps1 -OktaDomain integrator-1234567.okta.com

# 2. Contrôler
.\Test-OktaMfaPolicy.ps1 -OktaDomain integrator-1234567.okta.com -OutputCsv sample-data\Okta_Mfa_Compliance.csv
```

La préparation crée trois applications de type signet (`BOOKMARK`), une par niveau de criticité.
Ce type suffit pour qu'Okta leur applique une politique d'authentification sans connecter de
vraie application. Elle crée aussi deux politiques : `Lab - MFA obligatoire` (2FA) et
`Lab - Un seul facteur` (1FA).

| Application Okta | Criticité | Politique appliquée |
|---|---|---|
| Lab - CoreBanking | Très élevé | Lab - MFA obligatoire |
| Lab - CRM | Élevé | Lab - Un seul facteur (écart volontaire) |
| Lab - Marketing | Non sensible | Lab - Un seul facteur |

CRM reçoit volontairement la politique à un facteur : le contrôle doit la signaler.

**« Lab - midPoint »** (OIDC) et **« Lab - Bastion »** (SAML) sont de vraies applications : la connexion à
l'outil IGA du lab ([IAM-Access-Recertification/midpoint-lab](https://github.com/Anne-LaureS/IAM-Access-Recertification/blob/main/midpoint-lab/docs/okta-sso.md))
et au bastion d'administration ([IAM-JIT-PAM/bastion-lab](https://github.com/Anne-LaureS/IAM-JIT-PAM/tree/main/bastion-lab)),
sous `Lab - MFA obligatoire`. Ce ne sont pas des applications métier : ce sont des outils d'administration des accès,
déclarés dans la [CMDB du lab](https://github.com/Anne-LaureS/IAM-Access-Recertification/tree/main/cmdb-lab) avec leur
propriétaire et ce qu'ils administrent. Leur criticité est calculée avec celle des applications, dans
`app-criticality.json` (`AdminTools`) : un outil qui attribue des accès ou ouvre des sessions d'administration
hérite de la criticité la plus haute de ce qu'il administre, soit Très élevé.

Les 5 applications du lab dans la console Okta (Applications) :

<img src="../docs/screenshots/14-mfa-applications.png" alt="Applications Okta Lab - Bastion, Lab - CoreBanking, Lab - CRM, Lab - Marketing et Lab - midPoint" width="340">

La politique à deux facteurs, appliquée à CoreBanking, à midPoint et au bastion (Sécurité > Politiques d'authentification) :

<img src="../docs/screenshots/12-mfa-politiques.png" alt="Politique Lab - MFA obligatoire, onglet Applications : CoreBanking, midPoint et Bastion" width="800">

L'application Lab - CRM, onglet Authentification : la politique associée n'exige qu'un facteur.

<img src="../docs/screenshots/13-mfa-crm-politique.png" alt="Lab - CRM associée à la politique Lab - Un seul facteur" width="600">

## 📊 Résultat sur le lab

```
=== Contrôle MFA par criticité : 5 applications Okta -> Okta_Mfa_Compliance.csv ===
  Lab - Bastion        Très élevé    exigé 2FA  obtenu 2FA          Conforme
  Lab - CoreBanking    Très élevé    exigé 2FA  obtenu 2FA          Conforme
  Lab - CRM            Élevé         exigé 2FA  obtenu 1FA          Non conforme
      règle trop faible : Tout le monde : 1FA (politique « Lab - Un seul facteur »)
  Lab - Marketing      Non sensible  exigé 1FA  obtenu 1FA          Conforme
  Lab - midPoint       Très élevé    exigé 2FA  obtenu 2FA          Conforme
  Conformité : 4 sur 5 (80 %)
```

<img src="../docs/screenshots/11-mfa-controle.png" alt="Exécution de Test-OktaMfaPolicy.ps1 : 5 applications, 4 conformes, CRM non conforme" width="800">

Correction attendue : associer CRM à `Lab - MFA obligatoire`. L'indicateur alimente le
[dashboard des KPI du programme](https://anne-laures.github.io/IAM-Governance-Roadmap/kpi.html), via
`Get-RiskMetrics.ps1` (IAM-Governance-Roadmap).

## 🔐 Sécurité

- Ni jeton, ni clé n'apparaissent dans les scripts, les sorties ou les messages d'erreur.
- Le contrôle passe par l'application de service en lecture seule : sa clé privée est au coffre, son jeton
  d'accès dure une heure. Le 29/11/2026, il donne le même résultat que le relevé publié, fait avec un jeton SSWS.
- La préparation demande un administrateur capable de créer des applications et des politiques : jeton SSWS
  créé pour l'occasion, révoqué à la fin (Security > API > Tokens).
