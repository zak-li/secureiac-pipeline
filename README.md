## SecureIaC Pipeline

> `SecureIaC Pipeline` : une chaîne DevSecOps qui déploie une infrastructure hybride sur Azure et refuse toute modification non conforme avant qu'elle n'atteigne la production.

SecureIaC Pipeline relie un site cloud et un site on-premise simulé par un tunnel [`WireGuard`](ansible/roles/wireguard/tasks/main.yml), puis contrôle chaque changement avec [`vingt politiques`](policies/README.md) écrites sous forme de code. Les applications reçoivent leurs comptes de base de données de [`Vault`](k8s/vault/README.md), pour quinze minutes, et toute modification faite à la main est signalée dans une issue.

Projet de Fin d'Année, 5IIR Cybersécurité & Infrastructure Réseaux, EMSI, 2026/2027.

## Table des matières

- [Fonctionnement](#fonctionnement)
- [Architecture](#architecture)
- [Démarrage rapide](#démarrage-rapide)
- [Pipeline](#pipeline)
- [Supervision](#supervision)
- [Paramètres](#paramètres)
- [Arrêter et reprendre](#arrêter-et-reprendre)

## Fonctionnement

Le projet part de trois incidents : un port d'administration ouvert à Internet, une clé d'accès publiée dans un dépôt et une règle de pare-feu modifiée à la main. Chacun naît à un endroit différent, dans le code, dans l'historique et en dehors de tout code. Il fallait donc un contrôle à chacun de ces trois endroits.

Avant le déploiement, le [pipeline](.github/workflows/pipeline.yml) cherche des secrets dans tout l'historique, analyse l'image du portail et évalue les [politiques Rego](policies/terraform/main.rego) sur le plan Terraform, c'est-à-dire sur les ressources qui seraient réellement créées. Si un seul contrôle échoue, le déploiement n'est même pas proposé à l'approbation. L'identité Azure qui peut écrire n'est délivrée par GitHub qu'après l'accord d'une personne ([`infra/bootstrap/main.tf`](infra/bootstrap/main.tf)).

Pendant le déploiement, chaque machine télécharge le code au commit demandé et s'applique sa propre configuration ([`deploy/node.sh`](deploy/node.sh)). Le pipeline passe par l'API d'Azure et n'a donc jamais besoin de SSH, qui reste fermé. Dans le cluster, [Kyverno](k8s/policies) refuse les conteneurs non conformes, même lorsqu'un administrateur contourne le pipeline.

Une fois en production, deux boucles comparent la réalité au code :
- [`drift.yml`](.github/workflows/drift.yml) recalcule le plan Terraform et ouvre une issue si une ressource Azure a changé.
- [`config-drift`](ansible/roles/common/templates/config-drift.sh.j2) relance Ansible en mode vérification sur chaque machine, toutes les 15 minutes, et compare aussi les règles nftables et les paramètres du noyau réellement chargés.

Ces contrôles ont été mis à l'épreuve avec cinq fautes volontaires, décrites dans [`scenarios/README.md`](scenarios/README.md). Ce que chacun garantit, ses limites et la façon dont il a été vérifié sont expliqués dans [`docs/CONTROLES.md`](docs/CONTROLES.md).

## Architecture

Le site on-premise est simulé dans une seconde région Azure. Aucun appairage ne relie les deux réseaux, qui ne communiquent que par le tunnel chiffré. Les adresses sont fixées dans [`infra/environments/prod/main.tf`](infra/environments/prod/main.tf) et reprises dans [`ansible/group_vars/all.yml`](ansible/group_vars/all.yml).

| Machine | Site | Adresse | Rôle |
|---|---|---|---|
| `k3s` | cloud, `10.10.0.0/16` | `10.10.1.4` | Cluster Kubernetes : portail, Vault, Kyverno, Prometheus, Loki et Grafana |
| `fw` | on-premise, `10.20.0.0/16` | `10.20.0.4` | [Pare-feu nftables](ansible/roles/firewall/templates/nftables.conf.j2) et extrémité du VPN |
| `app` | on-premise | `10.20.10.4` | [API du cœur bancaire](ansible/roles/core_api/files/app.py), en lecture seule |
| `db` | on-premise | `10.20.20.4` | [PostgreSQL](ansible/roles/postgres/tasks/main.yml), base du cœur bancaire |

Tout flux absent de ce tableau est refusé, une première fois par les groupes de sécurité Azure, une seconde fois par nftables. Des routes imposées obligent `app` et `db` à passer par le pare-feu pour se parler.

| Source | Destination | Port | Usage |
|---|---|---|---|
| Internet | `k3s` | TCP 443 | Portail, Grafana, point d'entrée du pipeline |
| `k3s` | `fw`, et inversement | UDP 51820 | Tunnel WireGuard |
| `k3s` | `app` | TCP 8080 | API du cœur bancaire |
| `k3s` | `db` | TCP 5432 | Création des comptes temporaires par Vault |
| `k3s` | `fw`, `app`, `db` | TCP 9100 | Collecte des métriques |
| `app` | `db` | TCP 5432 | Lecture des comptes |
| `app` | `k3s` | TCP 30820 | Demande d'identifiants à Vault |
| `app`, `db` | `k3s` | TCP 30310 | Envoi des journaux à Loki |
| `app`, `db` | Internet | TCP 80, 443 | Mises à jour, à travers le pare-feu |
| `fw` | `app`, `db` | TCP 22 | Administration de secours, depuis le site uniquement |

SSH ne s'ouvre depuis l'extérieur que pour les adresses de `admin_cidrs`, une liste vide par défaut.

## Démarrage rapide

### 1. Vérifier le code sans compte Azure

Les tests Terraform utilisent un fournisseur simulé et ne créent rien. Dans `infra/bootstrap`, puis dans `infra/environments/prod` :

```bash
terraform init -backend=false
terraform validate
terraform test
```

Les politiques se testent de la même façon, depuis la racine du dépôt :

```bash
conftest verify --policy policies/terraform
conftest verify --policy policies/k3s
kyverno test k8s/policies/tests
```

### 2. Créer le socle

Le socle contient l'état Terraform, les identités et Azure Key Vault. Il se crée une seule fois, depuis un poste d'administration. L'abonnement est lu dans la variable `ARM_SUBSCRIPTION_ID` et n'est jamais écrit dans le code.

```bash
cd infra/bootstrap
cp terraform.tfvars.example terraform.tfvars   # à remplir
terraform init
terraform apply
```

L'état de ce dossier reste sur le poste et n'est pas versionné. Il faut le conserver en lieu sûr.

### 3. Relier GitHub

Reporter les sorties de Terraform dans les [paramètres](#paramètres) du dépôt, puis créer deux environnements :
- `production`, avec au moins une personne chargée d'approuver et la branche `main` pour seule branche autorisée.
- `derive-attente`, avec un délai de 30 minutes et la même branche.

### 4. Déployer

Fusionner une pull request sur `main`, puis approuver le déploiement dans GitHub. Pour déployer sans le pipeline, avec un compte Azure autorisé :

```bash
cd infra/environments/prod
terraform init -backend-config="storage_account_name=<sortie state_storage_account>"
terraform apply
cd ../../..
deploy/deploy.sh            # ou deploy/deploy.sh fw db, pour certaines machines
```

### 5. Vérifier depuis Internet

[`deploy/verify.sh`](deploy/verify.sh) se place du côté d'un visiteur ou d'un attaquant. Il contrôle le portail, le certificat, l'accès à la base à travers le VPN et la fermeture de douze ports, soit 19 vérifications.

```bash
PUBLIC_FQDN=<nom public> ONPREM_IP=<adresse du pare-feu> deploy/verify.sh
```

## Pipeline

Les cinq premières étapes s'exécutent en parallèle sur chaque pull request et sur `main`. Le verdict arrive en moins d'une minute. La branche `main` n'accepte qu'une pull request relue par une autre personne, dont les cinq contrôles ont réussi.

| Étape | Outils | Ce qui arrête la chaîne |
|---|---|---|
| 1. Syntaxe et style | Terraform, tflint, shellcheck, ansible-lint | Erreur de format, de validation ou de test |
| 2. Recherche de secrets | Gitleaks | Secret présent dans le code ou dans l'historique de la branche |
| 3. Analyse statique | Trivy, Checkov | Défaut qui n'est pas justifié dans [`.checkov.yaml`](.checkov.yaml) ou [`.trivyignore.yaml`](.trivyignore.yaml) |
| 4. Image et SBOM | Trivy, Syft | Vulnérabilité critique qui possède un correctif |
| 5. Politiques de sécurité | Conftest, Kyverno | Test en échec ou refus sur le plan, la configuration de k3s ou les manifestes |
| 6. Déploiement | Terraform, [`deploy/deploy.sh`](deploy/deploy.sh) | Absence d'approbation, plan non conforme, machine restée sur un ancien commit |
| 7. Vérification | [`deploy/verify.sh`](deploy/verify.sh) | Service absent ou port ouvert à tort |

Le plan est recalculé et contrôlé de nouveau à l'étape 6, juste avant d'être appliqué. Aucun mot de passe n'est enregistré dans GitHub : le pipeline s'authentifie auprès d'Azure et de Vault avec son jeton OIDC. Les actions sont désignées par l'empreinte de leur commit, et les outils sont comparés à leur empreinte SHA-256 par [`install-tools.sh`](.github/scripts/install-tools.sh).

Une pull request nommée « Scénario » est un essai ouvert par [`scenarios/run.sh`](scenarios/run.sh). Son échec est le résultat attendu.

## Supervision

Prometheus collecte les métriques des quatre machines, du cluster et de Vault. Deux scripts publient ce que les outils standard ne connaissent pas, l'état du tunnel ([`wg-metrics.sh`](ansible/roles/wireguard/files/wg-metrics.sh)) et les compteurs du pare-feu ([`nft-metrics.sh`](ansible/roles/firewall/files/nft-metrics.sh)). Le [tableau de bord Grafana](k8s/platform/dashboards/secureiac.json) est lui-même décrit dans le dépôt.

Les alertes sont définies dans [`k8s/platform/prometheus.yaml`](k8s/platform/prometheus.yaml) et regroupées dans une issue GitHub, refermée au retour à la normale.

| Alerte | Condition |
|---|---|
| `VpnInterrompu` | Aucune négociation WireGuard depuis 5 minutes |
| `MachineInjoignable` | Aucune réponse pendant 3 minutes |
| `DeriveInfrastructure` | Au moins une ressource Azure diffère du code Terraform |
| `DeriveConfiguration` | Au moins un écart entre une machine et le code Ansible |
| `ControleDeriveEnEchec` | Le contrôle d'une machine échoue ou n'a pas abouti depuis une heure |
| `VaultVerrouille` | Vault est verrouillé ou injoignable pendant 3 minutes |

GitHub ne garantit pas l'horaire des tâches planifiées, et la première est partie avec plusieurs heures de retard. [`drift-relay.yml`](.github/workflows/drift-relay.yml) attend 30 minutes, lance le contrôle, puis se relance lui-même. Il se démarre une fois :

```bash
gh workflow run drift-relay.yml
```

## Paramètres

Ces valeurs se déclarent dans GitHub, sous `Settings`, `Secrets and variables`, `Actions`.

| Nom | Type | Description |
|---|---|---|
| `AZURE_TENANT_ID` | secret | Annuaire Entra ID |
| `AZURE_SUBSCRIPTION_ID` | secret | Abonnement Azure |
| `OWNER_TAG` | secret | Étiquette `owner` des ressources, masquée dans les journaux |
| `AZURE_PLAN_CLIENT_ID` | variable | Identité en lecture seule, sortie `pipeline_client_ids` de [`bootstrap`](infra/bootstrap/outputs.tf) |
| `AZURE_APPLY_CLIENT_ID` | variable | Identité de déploiement, même sortie |
| `STATE_STORAGE_ACCOUNT` | variable | Compte de stockage de l'état, sortie `state_storage_account` |
| `PUBLIC_FQDN` | variable | Nom public du site cloud, sortie `cloud_fqdn` de [`prod`](infra/environments/prod/outputs.tf) |
| `ONPREM_IP` | variable | Adresse publique du pare-feu, sortie `public_ips` |
| `SSH_PUBLIC_KEY` | variable | Clé publique installée sur les machines |

Les paramètres Terraform ont une valeur par défaut, sauf `owner`, `ssh_public_key`, `github` et `key_vault_allowed_ips`. La référence complète est dans [`infra/bootstrap/variables.tf`](infra/bootstrap/variables.tf) et [`infra/environments/prod/variables.tf`](infra/environments/prod/variables.tf).

## Arrêter et reprendre

Les quatre machines coûtent environ 0,11 dollar par heure. Pour les arrêter entre deux essais :

```bash
az vm deallocate --ids $(az vm list --query "[?starts_with(name, 'vm-secureiac-')].id" --output tsv)
gh workflow disable drift.yml
gh workflow disable drift-relay.yml
```

Sans les deux dernières commandes, chaque contrôle signalerait une supervision injoignable. Les disques et les adresses IP restent facturés. Pour reprendre, lancer `az vm start` avec les mêmes arguments, réactiver les deux workflows avec `gh workflow enable`, puis relancer le relais.
