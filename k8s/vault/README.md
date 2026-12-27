# Exploitation des secrets

Vault est le coffre principal. Azure Key Vault le déverrouille et conserve ses clés de récupération.
Aucun secret n'est écrit dans ce dépôt, ni dans les fichiers de déploiement.

## Qui accède à quoi

| Acteur | Preuve d'identité | Politique | Droit |
|---|---|---|---|
| Portail | compte de service Kubernetes | `portal.hcl` | compte PostgreSQL du portail |
| API on-premise | identité managée Azure | `core-api.hcl` | compte PostgreSQL en lecture |
| Pipeline | jeton OIDC GitHub, branche `main` | `pipeline.hcl` | un secret de la supervision |
| `setup.sh` | compte de service `vault-configurator` | `configurator.hcl` | configuration de Vault |

## Durée de vie et rotation

- Comptes de base de données : 15 minutes, renouvelables jusqu'à 1 heure, puis supprimés par Vault.
- Comptes d'administration des bases : le mot de passe initial est remplacé dès le raccordement, seul Vault le connaît.
- Jetons du pipeline : 10 minutes, 5 utilisations.

Le portail relit ses identifiants à chaque connexion : une rotation ne provoque aucune interruption.

## Opérations courantes

Toutes les commandes se lancent sur la machine k3s, dans le pod `vault-0` :

```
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

```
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
3. Chercher les accès dans le journal d'audit `/vault/audit/audit.log` et dans ceux de PostgreSQL.

## Redémarrage et reprise

- Au redémarrage, Vault se déverrouille seul avec l'identité de la machine.
- Les clés de récupération sont dans Azure Key Vault, secret `vault-recovery-keys`. Deux clés sur trois permettent de générer un nouveau jeton racine avec `vault operator generate-root`.
- Le jeton racine initial a été révoqué à l'installation.
