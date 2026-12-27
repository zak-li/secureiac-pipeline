# SecureIaC Pipeline

Chaîne DevSecOps « Policy-as-Code » pour le déploiement sécurisé et la supervision d'une infrastructure hybride.
Projet de Fin d'Année, 5IIR Cybersécurité & Infrastructure Réseaux, EMSI, 2026/2027.

## Architecture

Le site on-premise est simulé dans une seconde région Azure. Les deux réseaux n'ont aucun peering : ils ne communiquent que par un tunnel WireGuard.

```mermaid
flowchart LR
  internet((Internet)) -->|443| k3s
  subgraph cloud["Site cloud, 10.10.0.0/16"]
    k3s["k3s, Vault, supervision<br/>10.10.1.4"]
  end
  subgraph onprem["Site on-premise simulé, 10.20.0.0/16"]
    fw["Pare-feu et VPN<br/>10.20.0.4"]
    app["Serveur applicatif<br/>10.20.10.4"]
    db["PostgreSQL<br/>10.20.20.4"]
  end
  k3s <-->|WireGuard, UDP 51820| fw
  fw --> app
  fw --> db
```

### Plan d'adressage

| Zone | Site | Réseau | Machine | Taille |
|---|---|---|---|---|
| k3s | cloud | 10.10.1.0/24 | 10.10.1.4 | B2as_v2 (2 vCPU, 8 Go) |
| dmz | on-premise | 10.20.0.0/24 | 10.20.0.4 | B2ats_v2 (2 vCPU, 1 Go) |
| app | on-premise | 10.20.10.0/24 | 10.20.10.4 | B2ats_v2 |
| db | on-premise | 10.20.20.0/24 | 10.20.20.4 | B2ats_v2 |
| vpn | tunnel | 10.99.0.0/30 | | |

### Flux entrants autorisés

Tout autre flux entrant est refusé.

| Vers | Port | Depuis |
|---|---|---|
| k3s | TCP 443 | Internet |
| k3s, dmz | UDP 51820 | l'autre extrémité du VPN |
| k3s, dmz | TCP 22 | `admin_cidrs` uniquement (vide par défaut) |
| dmz | tous | app, db (filtrage fin par le pare-feu) |
| app, db | TCP 22 | pare-feu |
| app | TCP 8080 | cloud, par le VPN |
| db | TCP 5432 | app ; cloud, par le VPN (Vault) |
| app, db | TCP 9100 | cloud, par le VPN (métriques) |

## Organisation du code

- `infra/bootstrap` : état distant et identités du pipeline. À exécuter une seule fois.
- `infra/modules` : modules réutilisables `network`, `security` et `compute`.
- `infra/environments/prod` : assemblage des deux sites.

## Vérifier le code sans compte Azure

À lancer dans `infra/bootstrap`, puis dans `infra/environments/prod` :

```
terraform init -backend=false
terraform validate
terraform test
```

## Déployer

L'abonnement est lu dans la variable `ARM_SUBSCRIPTION_ID` ; il n'est jamais écrit dans le code.

1. Dans `infra/bootstrap`, copier `terraform.tfvars.example` vers `terraform.tfvars`, le remplir, puis lancer `terraform init` et `terraform apply`.
2. Dans `infra/environments/prod`, faire de même avec son fichier d'exemple, puis :

```
terraform init -backend-config="storage_account_name=<sortie state_storage_account>"
terraform plan
```

L'état local de `bootstrap` n'est pas versionné : le conserver en lieu sûr.
