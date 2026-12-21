# 🔑 SSO Debug Lab : OIDC & SAML (Okta)

<p align="center">

![Okta](https://img.shields.io/badge/Okta-007DC1?style=for-the-badge&logo=okta&logoColor=white)
![OIDC](https://img.shields.io/badge/OIDC-JWT%2FJWKS-000000?style=for-the-badge)
![SAML 2.0](https://img.shields.io/badge/SAML-2.0-E44D26?style=for-the-badge)
![Bruno](https://img.shields.io/badge/Bruno-CLI-F5A623?style=for-the-badge)
![PowerShell](https://img.shields.io/badge/PowerShell-5391FE?style=for-the-badge&logo=powershell&logoColor=white)
[![Tests](https://img.shields.io/github/actions/workflow/status/Anne-LaureS/Okta-SSO-Debug-Lab/tests.yml?branch=main&style=for-the-badge&label=Tests%205.1%20%C2%B7%207&logo=githubactions&logoColor=white)](https://github.com/Anne-LaureS/Okta-SSO-Debug-Lab/actions/workflows/tests.yml)
![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-2088FF?style=for-the-badge&logo=githubactions&logoColor=white)
[![Licence MIT](https://img.shields.io/badge/Licence-MIT-0d1117?style=for-the-badge)](LICENSE)

</p>

[![OIDC private_key_jwt proof (Okta)](https://github.com/Anne-LaureS/Okta-SSO-Debug-Lab/actions/workflows/oidc-demo.yml/badge.svg)](https://github.com/Anne-LaureS/Okta-SSO-Debug-Lab/actions/workflows/oidc-demo.yml)

Boîte à outils pour diagnostiquer un échec de connexion SSO en isolant chaque
maillon de la chaîne (IdP → token/assertion → application), plutôt qu'en
devinant à partir des symptômes côté utilisateur.

Construit et testé de bout en bout sur un tenant Okta réel (Integrator Free
Plan), avec une collection [Bruno](https://www.usebruno.com/) qui automatise
chaque étape de vérification.

Couvre l'authentification fédérée moderne (OIDC/SAML) ; pour l'auth **legacy** par bind LDAP
direct contre l'annuaire (toujours répandue en entreprise à côté du SSO), voir
[AD-LDAP-Bind-Debug-Lab](https://github.com/Anne-LaureS/AD-LDAP-Bind-Debug-Lab), construit dans
le même esprit runbook/diagnostic.

## 🗺️ En un coup d'œil

Le risque traité (en rouge), ce que fait le dépôt, ce qu'il apporte. Une couleur par dépôt, la même dans tout le portfolio.

```mermaid
%%{init: {"flowchart":{"wrappingWidth":220}}}%%
flowchart LR
  R["❓ Un échec SSO diagnostiqué à l'aveugle,<br/>une application sensible à un seul facteur,<br/>des jetons d'API tout-puissants"]:::risk
  REC["🔁 IAM-Access-Recertification<br/>criticité des applications"]:::rec
  PAM["⏱️ IAM-JIT-PAM<br/>coffre"]:::pam
  D["🔑 Debug OIDC et SAML<br/>chaque maillon isolé,<br/>flow rejoué en CI"]:::okta
  M["🔑 MFA par criticité<br/>politique réelle contrôlée<br/>contre la criticité"]:::okta
  S["🔑 SSO des outils d'administration<br/>midPoint, bastion, Wazuh"]:::okta
  A["🔑 API en moindre privilège<br/>applications de service,<br/>clé au coffre, jeton d'une heure"]:::okta
  GOV["🧭 Dashboard<br/>conformité MFA"]:::gov
  V["✅ La porte d'entrée est diagnostiquée,<br/>renforcée là où c'est sensible,<br/>et administrée sans super-pouvoirs"]:::value
  R --> D
  R --> M
  REC --> M
  D --> S
  M --> GOV
  M --> A
  PAM --> A
  S --> V
  A --> V
  classDef risk fill:#fee2e2,stroke:#dc2626,stroke-width:2px,color:#7f1d1d
  classDef value fill:#ffffff,stroke:#1f2328,stroke-width:2px,color:#1f2328
  classDef ad fill:#ffffff,stroke:#8c959f,stroke-dasharray:4 3,color:#1f2328
  classDef aud fill:#ccfbf1,stroke:#0d9488,stroke-width:2px,color:#1f2328
  classDef rec fill:#dcfce7,stroke:#16a34a,stroke-width:2px,color:#1f2328
  classDef jml fill:#fef9c3,stroke:#ca8a04,stroke-width:2px,color:#1f2328
  classDef pam fill:#ffedd5,stroke:#ea580c,stroke-width:2px,color:#1f2328
  classDef okta fill:#dbeafe,stroke:#2563eb,stroke-width:2px,color:#1f2328
  classDef bind fill:#fce7f3,stroke:#db2777,stroke-width:2px,color:#1f2328
  classDef k8s fill:#ede9fe,stroke:#7c3aed,stroke-width:2px,color:#1f2328
  classDef gov fill:#e2e8f0,stroke:#475569,stroke-width:2px,color:#1f2328
```

## 🧭 Selon votre situation

- **Vous débuggez un vrai incident SSO en entreprise** (tenant Okta payant,
  `client_id`/`client_secret` déjà en main) → allez directement dans
  [`procedure-debug-sso.md`](procedure-debug-sso.md), Partie 1 (OIDC) ou
  Partie 2 (SAML). Pas besoin de ce lab ni de rien créer.
- **Vous voulez reproduire le lab depuis zéro** (tenant Okta Developer
  gratuit, jamais configuré) → suivez [`setup-okta.md`](setup-okta.md) du
  début à la fin ; il mène à un flow OIDC et un flow SAML fonctionnels
  sans compte payant ni `client_secret`.

## 🎯 Ce que ça démontre

- Compréhension des protocoles **OIDC** (`client_credentials`, JWT, JWKS) et
  **SAML 2.0** (assertions, bindings Redirect/POST, signature XML)
- Démarche de debug structurée : à chaque étape, un résultat attendu, une
  cause probable si ça échoue, une correction : pas juste une suite de
  commandes
- Capacité à automatiser des vérifications manuelles (décodage JWT/SAML,
  appels aux endpoints IdP) dans un outil réutilisable en équipe
- Gestion propre des secrets dans une collection partagée (aucune valeur
  réelle committée, voir plus bas)

## 📁 Structure du repo

```
procedure-debug-sso.md   Runbook détaillé, étape par étape (OIDC + SAML)
iam-debug/                Collection Bruno
├── oidc/                 Discovery, obtention de token, introspection
├── saml/                 Métadonnées IdP, rejeu d'une assertion capturée
├── auth0-demo/           Démo OIDC sur Auth0 (preuve de fonctionnement
                          hors des limites du plan gratuit Okta)
└── environments/         demo / uat / ope : variables par environnement
mfa-par-criticite/        Contrôle : MFA exigé selon la criticité de l'application
identites-non-humaines/   Inventaire des jetons d'API et applications de service
api-oauth/                Application de service OAuth 2.0 des scripts en lecture
```

Le détail de chaque étape, les commandes PowerShell équivalentes et les
diagnostics associés sont dans [`procedure-debug-sso.md`](procedure-debug-sso.md).

## 🛠️ Reproduire ce lab

Les étapes de création des apps Okta (OIDC et SAML, sur un tenant Okta
Developer gratuit) sont détaillées dans [`setup-okta.md`](setup-okta.md).

## 🧪 Utiliser la collection

Sans installer d'extension : la collection est exécutable en ligne de
commande avec le [CLI Bruno](https://www.usebruno.com/) (`npm install -g
@usebruno/cli`).

```bash
cd iam-debug
bru run oidc/discovery.bru --env demo \
  --env-var issuer=https://<ton-tenant>.okta.com
```

Pour le flow `private_key_jwt` (voir `setup-okta.md`), utilisez le script
dédié plutôt qu'un fichier `.bru` : le bac à sable JS de Bruno ne peut pas
signer un JWT RS256 nativement :

```bash
OKTA_DOMAIN=<ton-tenant>.okta.com CLIENT_ID=<ton-client-id> KID=<ton-kid> \
  ./oidc/.keys-lab/get-token-pkjwt.sh
```

La démo Auth0 comparative (`auth0-demo/`, voir plus bas) s'utilise de la
même façon, avec ses propres identifiants Auth0.

La collection reste aussi ouvrable dans l'app desktop Bruno (ou son
extension VSCode, si installée) pour suivre le détail des requêtes :

1. Ouvrir `iam-debug/` dans Bruno
2. Sélectionner un environnement, renseigner ses propres identifiants de
   test (jamais dans le fichier partagé : voir ci-dessous)
3. Suivre l'ordre des requêtes dans `oidc/` ou `saml/`

## ✅ Preuve de fonctionnement automatisée

Le flow OIDC `client_credentials` via `private_key_jwt` (voir
`setup-okta.md`) est rejoué à chaque push et chaque semaine, **contre le
vrai tenant Okta du lab**, par [ce workflow
GitHub Actions](.github/workflows/oidc-demo.yml) : obtention d'un token
signé, vérification que c'est un JWT valide, non expiré, avec le bon
`client_id` (`cid`) et le bon scope (`okta.users.read`). Le badge en haut
de ce README reflète l'état du dernier run : ce n'est pas une affirmation,
c'est un test qui échoue si le flow casse.

Secrets nécessaires côté GitHub Actions (`Settings → Secrets and
variables → Actions`) : `OKTA_CLIENT_ID` et `OKTA_PRIVATE_KEY` (le contenu
du fichier `private.pem` généré en local, jamais committé).

<img src="docs/screenshots/10-github-actions-success.png" alt="Historique des runs GitHub Actions, tous verts" width="800">

## 🛡️ MFA par criticité d'application

[`mfa-par-criticite/`](mfa-par-criticite/README.md) vérifie, par l'API Okta, que chaque application
exige l'authentification attendue par sa criticité (deux facteurs si Très élevé ou Élevé). La
criticité vient d'[IAM-Access-Recertification](https://github.com/Anne-LaureS/IAM-Access-Recertification).
Sur le lab : 4 applications conformes sur 5, dont la connexion à midPoint, l'outil IGA du lab (OIDC,
deux facteurs) et au bastion d'administration (SAML, deux facteurs) ; l'écart volontaire (CRM, Élevé,
un seul facteur) est détecté. Le résultat alimente le
[dashboard des KPI du programme](https://anne-laures.github.io/IAM-Governance-Roadmap/kpi.html).

## 🤖 Identités non humaines

[`identites-non-humaines/`](identites-non-humaines/README.md) inventorie les jetons d'API et les applications
de service OIDC (métadonnées seulement, aucun secret) pour la
[revue des identités non humaines](https://github.com/Anne-LaureS/IAM-Access-Recertification#-identités-non-humaines)
d'IAM-Access-Recertification. Au premier relevé, elle a fait ressortir que l'application de service de la
preuve CI, bien configurée (clé privée, pas de secret client), n'avait ni propriétaire ni déclaration et qu'un
jeton d'API Okta agissait avec les droits de super administrateur de la personne qui l'avait créé. Depuis, le
jeton est révoqué et remplacé par une application de service : l'inventaire actuel compte **0 jeton d'API** et
4 applications de service, toutes avec un propriétaire.

## 🔑 API Okta sans jeton de super administrateur

Les scripts en lecture passent par [`api-oauth/`](api-oauth/README.md) : une application de service OAuth 2.0
(`client_credentials`, `private_key_jwt`) limitée à 4 autorisations en lecture et au rôle Read-Only Administrator,
dont la clé privée est chiffrée dans le coffre d'[IAM-JIT-PAM](https://github.com/Anne-LaureS/IAM-JIT-PAM). Jeton
d'accès d'une heure, chaque usage de la clé consigné. Vérifié sur le lab : même résultat du contrôle MFA qu'avec
le jeton SSWS, lecture des utilisateurs et écriture refusées (403). Le jeton SSWS est révoqué.

## 🔐 Secrets

Les fichiers d'environnement ne contiennent que des placeholders. Chaque
utilisateur renseigne ses propres `client_id` / `client_secret` /
`saml_response` localement, marqués **Secret** dans Bruno : jamais commités.

## 💻 Stack

Okta (IdP de test) · Auth0 (démo comparative) · Bruno · PowerShell

---

## 📜 Licence

Publié sous licence [MIT](LICENSE) © 2026 Anne-LaureS : réutilisation libre, à condition de conserver la
mention de copyright. Fourni « tel quel », sans garantie.
