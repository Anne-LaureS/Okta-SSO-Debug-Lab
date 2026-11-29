# MFA par criticité d'application (Okta)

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

## Principe

Pour chaque application Okta dont le libellé commence par `Lab - ` :

1. l'application du lab correspondante est retrouvée (`Lab - CRM` -> `CRM`), avec sa criticité ;
2. la politique d'authentification associée à l'application est lue, avec ses règles actives ;
3. le niveau retenu est **le plus faible** accordé par une règle qui autorise l'accès. Si une seule
   règle laisse passer avec un facteur, l'application est accessible avec un facteur.

Le résultat donne, pour chaque application : criticité, facteurs exigés, politique, facteurs
obtenus, statut, et le nom de la règle trop faible le cas échéant.

## Fichiers

```
OktaLab.psm1              connexion à l'API (le jeton n'est jamais affiché)
lab-apps.json             applications du lab déclarées dans Okta et politique appliquée
New-OktaLabMfaSetup.ps1   crée les applications et les politiques, et les associe (rejouable)
Test-OktaMfaPolicy.ps1    contrôle : politique réelle contre la criticité
iam-tools-criticality.json   criticité des outils d'administration des accès (midPoint, bastion), hors catalogue métier
sample-data/Okta_Mfa_Compliance.csv   résultat sur l'organisation du lab
```

## Utilisation

Prérequis : une organisation Okta de test (Integrator ou Developer) et un jeton d'API
(Security > API > Tokens). Le jeton est lu dans la variable `OKTA_API_TOKEN` ou, à défaut, dans
`%USERPROFILE%\.okta-lab-token` : jamais dans le dépôt.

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
sous `Lab - MFA obligatoire`. Ce ne sont pas des applications métier : leur criticité vient de
[`iam-tools-criticality.json`](iam-tools-criticality.json). Un outil qui attribue des accès ou ouvre des
sessions d'administration hérite de la criticité la plus haute de ce qu'il administre, soit Très élevé.

Les 5 applications du lab dans la console Okta (Applications) :

<img src="../docs/screenshots/14-mfa-applications.png" alt="Applications Okta Lab - Bastion, Lab - CoreBanking, Lab - CRM, Lab - Marketing et Lab - midPoint" width="340">

La politique à deux facteurs, appliquée à CoreBanking, à midPoint et au bastion (Sécurité > Politiques d'authentification) :

<img src="../docs/screenshots/12-mfa-politiques.png" alt="Politique Lab - MFA obligatoire, onglet Applications : CoreBanking, midPoint et Bastion" width="800">

L'application Lab - CRM, onglet Authentification : la politique associée n'exige qu'un facteur.

<img src="../docs/screenshots/13-mfa-crm-politique.png" alt="Lab - CRM associée à la politique Lab - Un seul facteur" width="600">

## Résultat sur le lab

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
[dashboard Access Risk](https://anne-laures.github.io/IAM-Governance-Roadmap/), via
`Get-RiskMetrics.ps1` (IAM-Governance-Roadmap).

## Sécurité

- Le jeton d'API n'apparaît ni dans les scripts, ni dans les sorties, ni dans les messages
  d'erreur.
- Pour le contrôle seul, un jeton créé par un administrateur en lecture seule suffit. La
  préparation demande un administrateur capable de créer des applications et des politiques.
- Révoquer le jeton à la fin des tests (Security > API > Tokens).
