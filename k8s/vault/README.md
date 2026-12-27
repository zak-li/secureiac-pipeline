# Exploitation des secrets

Vault est le coffre principal, installé et configuré par [`setup.sh`](setup.sh). Azure Key Vault le déverrouille au démarrage et conserve ses clés de récupération. Aucun secret n'est écrit dans ce dépôt, ni dans les fichiers de déploiement.

## Qui accède à quoi

Chaque acteur prouve son identité avec un jeton signé par sa plateforme. Vault en vérifie l'origine, puis accorde uniquement ce que permet la politique correspondante.

| Acteur | Preuve d'identité | Politique | Droit |
|---|---|---|---|
| Portail | compte de service Kubernetes | [`portal.hcl`](portal.hcl) | compte PostgreSQL du portail |
| API on-premise | identité managée Azure | [`core-api.hcl`](core-api.hcl) | compte PostgreSQL en lecture |
| Pipeline | jeton OIDC GitHub, branche `main` | [`pipeline.hcl`](pipeline.hcl) | un secret de la supervision |
| [`setup.sh`](setup.sh) | compte de service `vault-configurator` | [`configurator.hcl`](configurator.hcl) | configuration de Vault |

## Durée de vie et rotation

Un compte de base de données vit 15 minutes et peut être renouvelé jusqu'à une heure, après quoi Vault le supprime. L'[API on-premise](../../ansible/roles/core_api/files/app.py) en demande un nouveau aux deux tiers de cette durée. Le [portail](../../app/portal/app.py) relit ses identifiants à chaque connexion, de sorte qu'une rotation ne provoque aucune interruption.

Le mot de passe du compte d'administration de chaque base est remplacé dès le raccordement, et Vault est ensuite seul à le connaître. Un jeton du pipeline dure 10 minutes et ne sert que cinq fois.

## Opérations courantes

Toutes les commandes se lancent sur la machine k3s, dans le pod `vault-0` :

```bash
k3s kubectl -n vault exec -it vault-0 -- sh
```

| Besoin | Commande |
|---|---|
| État du coffre | `vault status` |
| Comptes de base actifs | `vault list sys/leases/lookup/database/creds/portal` |
| Mot de passe de Grafana | `vault kv get kv/grafana` |
| Révoquer tous les comptes du portail | `vault lease revoke -prefix database/creds/portal` |
| Changer le mot de passe d'administration d'une base | `vault write -force database/rotate-root/corebank` |

Un jeton d'administration de 10 minutes s'obtient avec le compte de service `vault-configurator` :

```bash
jwt=$(k3s kubectl -n vault create token vault-configurator --duration=10m)
vault write auth/kubernetes/login role=configurator jwt="$jwt"
```

## Ajouter un secret dynamique

1. Créer le groupe PostgreSQL et ses droits dans le schéma de la base.
2. Ajouter la politique dans un fichier `.hcl` de ce dossier : un seul chemin, en lecture seule.
3. Déclarer la base dans `setup.sh` avec la fonction `connect`.
4. Ouvrir une pull request. Le pipeline applique la configuration après approbation.

## En cas de fuite supposée

1. Révoquer les comptes concernés avec `vault lease revoke -prefix`.
2. Changer le mot de passe d'administration avec `rotate-root`.
3. Relever l'heure de connexion et l'adresse dans le journal de PostgreSQL, puis retrouver l'identité du demandeur dans l'audit de Vault, `/vault/audit/audit.log`.

## Redémarrage et reprise

- Au redémarrage, Vault se déverrouille seul avec l'identité de la machine.
- Les clés de récupération sont dans Azure Key Vault, secret `vault-recovery-keys`. Deux clés sur trois permettent de générer un nouveau jeton racine avec `vault operator generate-root`.
- Le jeton racine initial a été révoqué à l'installation.
