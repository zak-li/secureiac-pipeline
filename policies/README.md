# Catalogue des politiques

Chaque politique a au moins un test conforme et un test non conforme.
Un seul refus arrête le pipeline ou rejette le déploiement dans le cluster.

Les contrôles « ISO » renvoient à l'annexe A de la norme ISO/IEC 27001:2022.
Les références CIS renvoient aux sections des référentiels *CIS Microsoft Azure Foundations*, *CIS Kubernetes* et *CIS Controls v8*.

## Plan Terraform (`policies/terraform`, évalué par Conftest)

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

## Configuration de k3s (`policies/k3s`, évalué par Conftest)

| N° | Exigence | ISO 27001:2022 | CIS |
|---|---|---|---|
| K301 | Journal d'audit activé, conservé 30 jours | A.8.15 Journalisation | Kubernetes, serveur d'API |
| K302 | Secrets chiffrés au repos | A.8.24 Utilisation de la cryptographie | Kubernetes, serveur d'API |
| K303 | Accès administrateur réservé à root | A.8.2 Droits d'accès privilégiés | Kubernetes, fichiers de configuration |

## Admission dans le cluster (`k8s/policies`, appliqué par Kyverno)

| N° | Exigence | ISO 27001:2022 | CIS |
|---|---|---|---|
| K8S01 | Conteneurs privilégiés interdits | A.8.2 Droits d'accès privilégiés | Kubernetes 5.2, sécurité des pods |
| K8S02 | Aucun accès aux ressources du nœud | A.8.22 Cloisonnement des réseaux | Kubernetes 5.2, sécurité des pods |
| K8S03 | Pas d'exécution en root | A.8.2 Droits d'accès privilégiés | Kubernetes 5.2, sécurité des pods |
| K8S04 | Registres approuvés et versions précises | A.8.19 Installation de logiciels | Kubernetes 5.5, contrôle d'admission |
| K8S05 | Limites de ressources obligatoires | A.8.6 Dimensionnement | Controls 4.1 |

K8S01 et K8S02 s'appliquent à tout le cluster, sauf `kube-system`, réservé aux composants de k3s.
Les autres s'appliquent aux espaces de noms portant l'étiquette `secureiac/profile: restricted`.

## Lancer les tests

```
conftest verify --policy policies/terraform
conftest verify --policy policies/k3s
kyverno test k8s/policies/tests
```
