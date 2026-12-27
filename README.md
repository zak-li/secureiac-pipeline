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

### Flux autorisés

Tout autre flux est refusé, par les groupes de sécurité Azure puis par nftables.

| De | Vers | Port | Usage |
|---|---|---|---|
| Internet | k3s | TCP 443 | portail, Grafana, point d'entrée du pipeline |
| k3s | pare-feu, et inversement | UDP 51820 | tunnel WireGuard |
| k3s | app | TCP 8080 | API du cœur bancaire |
| app | db | TCP 5432 | lecture des comptes |
| k3s | db | TCP 5432 | création des comptes par Vault |
| app | k3s | TCP 30820 | identifiants fournis par Vault |
| app, db | k3s | TCP 30310 | journaux vers Loki |
| k3s | pare-feu, app, db | TCP 9100 | métriques |
| app, db | Internet | TCP 80, 443 | mises à jour, par le pare-feu |

SSH est fermé. Il ne s'ouvre que pour les adresses de `admin_cidrs`, vide par défaut.

## Pipeline

| Étape | Contrôle |
|---|---|
| 1. Syntaxe et style | Terraform, tflint, shellcheck, ansible-lint |
| 2. Recherche de secrets | Gitleaks, sur tout l'historique |
| 3. Analyse statique | Trivy, Checkov |
| 4. Image et SBOM | Trivy, Syft |
| 5. Politiques de sécurité | Conftest sur le plan Terraform, Kyverno sur les manifestes |
| 6. Déploiement | après approbation manuelle de l'environnement `production` |
| 7. Vérification | services et ports testés depuis Internet |

Le pipeline s'authentifie auprès d'Azure et de Vault avec son jeton OIDC : aucun mot de passe n'est enregistré.
`drift.yml` compare Azure au code et tient à jour une issue `derive`. `drift-relay.yml` le lance toutes les 30 minutes,
car GitHub ne garantit pas les horaires de `schedule`.
Chaque machine se compare elle-même au code toutes les 15 minutes.

## Organisation du code

- `infra/bootstrap` : état distant, identités et Azure Key Vault. À exécuter une seule fois.
- `infra/modules`, `infra/environments/prod` : modules réutilisables et assemblage des deux sites.
- `ansible` : configuration et durcissement des machines.
- `k8s` : plateforme du cluster, portail, politiques d'admission et [exploitation des secrets](k8s/vault/README.md).
- `policies` : politiques Rego et [catalogue](policies/README.md).
- `deploy` : déploiement et vérifications.
- `scenarios` : injection des cinq non-conformités.

## Vérifier le code sans compte Azure

À lancer dans `infra/bootstrap`, puis dans `infra/environments/prod` :

```
terraform init -backend=false
terraform validate
terraform test
```

Les tests des politiques sont décrits dans [policies/README.md](policies/README.md).

## Déployer

L'abonnement est lu dans la variable `ARM_SUBSCRIPTION_ID` ; il n'est jamais écrit dans le code.

1. Dans `infra/bootstrap`, copier `terraform.tfvars.example` vers `terraform.tfvars`, le remplir, puis lancer `terraform init` et `terraform apply`.
2. Reporter les sorties dans les variables et secrets GitHub utilisés par `.github/workflows/pipeline.yml`.
3. Créer l'environnement GitHub `derive-attente`, avec un délai de 30 minutes et la branche `main` pour seule branche autorisée.
4. Pousser sur `main`, puis approuver le déploiement dans GitHub.

Sans le pipeline, avec un compte Azure autorisé :

```
cd infra/environments/prod
terraform init -backend-config="storage_account_name=<sortie state_storage_account>"
terraform apply
cd ../../..
deploy/deploy.sh
PUBLIC_FQDN=<nom public> ONPREM_IP=<adresse du pare-feu> deploy/verify.sh
```

Les machines sont configurées par l'API Azure (`az vm run-command`), sans SSH.
L'état local de `bootstrap` n'est pas versionné : le conserver en lieu sûr.

## Valider avec les scénarios

```
scenarios/run.sh 1    # clé cloud factice dans le code
scenarios/run.sh 2    # port 22 ouvert à Internet
scenarios/run.sh 3    # image vulnérable
scenarios/run.sh 4    # règle de pare-feu modifiée à la main
scenarios/run.sh 5    # pod privilégié
```

Les mesures sont ajoutées à `scenarios/results/mesures.csv`.

## Arrêter les coûts

```
az vm deallocate --ids $(az vm list --query "[?starts_with(name, 'vm-secureiac-')].id" --output tsv)
```

Arrêter aussi le relais, sinon chaque contrôle signale une supervision injoignable : `gh workflow disable drift-relay.yml`.
Pour reprendre : `gh workflow enable drift-relay.yml`, puis `gh workflow run drift-relay.yml`.

Les machines redémarrent avec `az vm start` et les mêmes arguments. Disques et adresses IP restent facturés.
