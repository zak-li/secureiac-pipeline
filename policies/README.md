# Catalogue des politiques

Ce dossier contient les politiques évaluées avant le déploiement. Celles qui s'appliquent dans le cluster sont dans [`k8s/policies`](../k8s/policies). Un seul refus arrête le pipeline ou rejette l'objet envoyé au cluster, et le message nomme la politique et la ressource concernées.

Chaque politique traite un seul risque, porte un numéro stable et possède au moins un test conforme et un test non conforme. La colonne ISO renvoie à l'annexe A de la norme ISO/IEC 27001:2022, et la colonne CIS aux référentiels CIS Microsoft Azure Foundations, CIS Kubernetes et CIS Controls v8.

## Plan Terraform

Ces politiques sont écrites dans [`terraform/main.rego`](terraform/main.rego) et évaluées par Conftest sur le plan au format JSON. Les fonctions qui interprètent les plages de ports et les différentes façons d'écrire « tout Internet » sont dans [`terraform/lib.rego`](terraform/lib.rego).

| N° | Exigence | ISO 27001:2022 | CIS |
|---|---|---|---|
| TF01 | Ports d'administration fermés à Internet | A.8.20 Sécurité des réseaux | Azure Foundations, réseau |
| TF02 | Bases de données jamais exposées à Internet | A.8.22 Cloisonnement des réseaux | Controls 4.4 |
| TF03 | Seul HTTPS peut être public | A.8.21 Sécurité des services réseau | Controls 4.4 |
| TF04 | Refus par défaut du trafic entrant | A.8.20 Sécurité des réseaux | Controls 4.4 |
| TF05 | Pas de mot de passe sur les machines | A.8.5 Authentification sécurisée | Controls 5.2 |
| TF06 | Démarrage sécurisé et vTPM | A.8.9 Gestion de la configuration | Azure Foundations, machines virtuelles |
| TF07 | Stockage privé, sans clé partagée | A.8.3 Restriction d'accès à l'information | Azure Foundations, stockage |
| TF08 | Chiffrement en transit et au repos | A.8.24 Utilisation de la cryptographie | Azure Foundations, stockage |
| TF09 | Étiquettes obligatoires | A.5.9 Inventaire des actifs | Controls 1.1 |
| TF10 | Moindre privilège des rôles | A.8.2 Droits d'accès privilégiés | Azure Foundations, identités |
| TF11 | Coffre protégé contre la suppression | A.8.13 Sauvegarde, A.8.24 Cryptographie | Azure Foundations, Key Vault |
| TF12 | Adresses publiques limitées aux deux passerelles | A.8.22 Cloisonnement des réseaux | Controls 12.2 |

## Configuration de k3s

Ces politiques sont écrites dans [`k3s/main.rego`](k3s/main.rego) et lisent le fichier de configuration du cluster, [`config.yaml`](../ansible/roles/k3s/files/config.yaml).

| N° | Exigence | ISO 27001:2022 | CIS |
|---|---|---|---|
| K301 | Journal d'audit activé, conservé 30 jours | A.8.15 Journalisation | Kubernetes, serveur d'API |
| K302 | Secrets chiffrés au repos | A.8.24 Utilisation de la cryptographie | Kubernetes, serveur d'API |
| K303 | Accès administrateur réservé à root | A.8.2 Droits d'accès privilégiés | Kubernetes, fichiers de configuration |

## Admission dans le cluster

Kyverno applique ces politiques à chaque pod, y compris lorsque la demande ne vient pas du pipeline.

| N° | Exigence | ISO 27001:2022 | CIS |
|---|---|---|---|
| [K8S01](../k8s/policies/k8s01-conteneurs-privilegies.yaml) | Conteneurs privilégiés interdits | A.8.2 Droits d'accès privilégiés | Kubernetes 5.2, sécurité des pods |
| [K8S02](../k8s/policies/k8s02-acces-au-noeud.yaml) | Aucun accès aux ressources du nœud | A.8.22 Cloisonnement des réseaux | Kubernetes 5.2, sécurité des pods |
| [K8S03](../k8s/policies/k8s03-utilisateur-non-root.yaml) | Pas d'exécution en root | A.8.2 Droits d'accès privilégiés | Kubernetes 5.2, sécurité des pods |
| [K8S04](../k8s/policies/k8s04-registres-autorises.yaml) | Registres approuvés et versions précises | A.8.19 Installation de logiciels | Kubernetes 5.5, contrôle d'admission |
| [K8S05](../k8s/policies/k8s05-limites-de-ressources.yaml) | Limites de ressources obligatoires | A.8.6 Dimensionnement | Controls 4.1 |

`K8S01` et `K8S02` s'appliquent à tout le cluster, sauf `kube-system`, réservé aux composants de k3s. Les autres s'appliquent aux espaces de noms portant l'étiquette `secureiac/profile: restricted`.

## Lancer les tests

À exécuter depuis la racine du dépôt. Aucun compte Azure n'est nécessaire.

```bash
conftest verify --policy policies/terraform
conftest verify --policy policies/k3s
kyverno test k8s/policies/tests
```

## Ajouter une politique

1. Écrire la règle avec le numéro suivant, et un message qui nomme la ressource fautive.
2. Ajouter un cas conforme et un cas non conforme dans [`terraform/main_test.rego`](terraform/main_test.rego), [`k3s/main_test.rego`](k3s/main_test.rego) ou [`k8s/policies/tests`](../k8s/policies/tests).
3. Compléter le tableau de ce fichier avec la mesure ISO et la référence CIS.
4. Ouvrir une pull request. La politique s'applique au plan dès l'étape 5 du pipeline.
