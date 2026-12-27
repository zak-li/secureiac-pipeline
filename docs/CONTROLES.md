# Contrôles : garanties, limites et vérification

Ce document explique ce que chaque contrôle garantit, ce qu'il ne voit pas et la façon dont nous l'avons vérifié. Les mesures datent du 27 décembre 2026, sur l'infrastructure déployée dans Azure. Un contrôle n'est décrit ici que si nous l'avons vu échouer au moins une fois sur un cas fautif.

## 1. Recherche de secrets

[Gitleaks](../.github/workflows/pipeline.yml) lit tout l'historique de la branche, et pas seulement son dernier état. Un secret ajouté puis supprimé dans le commit suivant est donc trouvé. Checkov lit aussi les fichiers Terraform, ce qui donne un second avis sur le même risque.

Lorsque le contrôle réagit, la clé a déjà quitté le poste de son auteur. Elle doit être révoquée, même si la pull request est refusée. Seul un contrôle local avant l'envoi éviterait ce cas.

Une clé au format AWS, tirée au hasard, a été refusée en 22 secondes, attente du runner comprise.

## 2. Politiques sur le plan Terraform

[Conftest](../policies/terraform/main.rego) évalue le plan au format JSON. Il travaille sur les valeurs calculées par Terraform et non sur le texte des fichiers. Une plage de ports, un joker ou une variable ne permettent donc pas de le contourner. `TF03` fonctionne comme une liste blanche et n'accepte que le port 443 depuis Internet, ce qui couvre aussi les ports auxquels personne n'a pensé.

Le plan ne décrit que les ressources gérées par Terraform. Une ressource créée à la main dans un autre groupe n'y apparaît pas, et le propriétaire de l'abonnement peut contourner toute la chaîne.

Les 47 tests couvrent les vingt politiques, avec au moins un cas conforme et un cas non conforme pour chacune : 30 pour Terraform, 7 pour k3s et 10 pour Kyverno. Une règle ouvrant le port 22 à `0.0.0.0/0` a été refusée en 38 secondes par `TF01` et `TF03`.

## 3. Image du portail

[Trivy](../.github/workflows/pipeline.yml) refuse une image qui contient une vulnérabilité critique possédant un correctif. Une image refusée n'est jamais publiée. Syft produit l'inventaire des composants au format CycloneDX, conservé avec chaque exécution.

Une vulnérabilité sans correctif ne bloque rien, car arrêter la chaîne ne rendrait pas l'application plus sûre. Une faille publiée après la construction n'est vue qu'à l'exécution suivante du pipeline.

Une image Python de 2021 a été refusée en 45 secondes, avec 26 vulnérabilités critiques corrigeables, dont `CVE-2022-1664`. Lors du premier essai, l'étape avait échoué parce que la construction de l'image ne fonctionnait pas. Le blocage ne prouvait donc rien. [`scenarios/run.sh`](../scenarios/run.sh) vérifie depuis le nom exact du contrôle en échec.

## 4. Admission dans le cluster

[Kyverno](../k8s/policies) examine chaque pod avant sa création et refuse tout si lui-même ne répond pas. Il protège le cluster contre un administrateur qui n'utilise pas le pipeline.

L'espace `kube-system` est exclu, car les composants de k3s y ont besoin de privilèges. `K8S03`, `K8S04` et `K8S05` ne s'appliquent qu'aux espaces portant l'étiquette `secureiac/profile: restricted`.

Un pod privilégié a été refusé en 0,13 seconde, et la tentative figure dans le journal d'audit de Kubernetes.

## 5. Secrets dynamiques

[Vault](../k8s/vault/setup.sh) crée un compte PostgreSQL par demande, valable 15 minutes et renouvelable jusqu'à une heure. Chaque demandeur prouve son identité avec un jeton signé par sa plateforme, sans mot de passe enregistré. Azure Key Vault déverrouille Vault au démarrage.

Un compte volé reste utilisable jusqu'à son expiration. Le nœud k3s possède l'identité qui déverrouille Vault, et un attaquant devenu root sur cette machine pourrait donc s'en servir. Depuis le conteneur du portail, l'adresse qui distribue cette identité est bloquée par une [règle réseau](../k8s/portal/network.yaml).

Pendant 75 minutes d'observation, l'API on-premise a changé sept fois de compte, à des intervalles de 10 min 02 s à 10 min 16 s. Le compte du portail a été remplacé après 54 min 39 s. En dehors d'une coupure volontaire du VPN, les 192 relevés ont reçu une réponse correcte. Vault, supprimé puis recréé, s'est déverrouillé seul en 9 secondes.

Une relecture des journaux a montré que PostgreSQL y écrivait les ordres de création des comptes, mot de passe compris. Le fichier n'est lisible que par les administrateurs de la machine et n'est pas envoyé à Loki. Cette journalisation est désormais [désactivée](../ansible/roles/postgres/tasks/main.yml), puisque l'audit de Vault conserve déjà la trace de chaque création.

## 6. Détection de dérive

Un plan Terraform sans changement prouve que les ressources Azure sont conformes. [Ansible en mode vérification](../ansible/roles/common/templates/config-drift.sh.j2) apporte la même garantie pour l'intérieur des machines, y compris pour les règles nftables chargées en mémoire et les paramètres actifs du noyau.

Une modification peut rester active jusqu'au contrôle suivant, soit 30 minutes pour Azure et 15 minutes pour une machine. L'écart est signalé et n'est pas corrigé, car une modification d'urgence peut être légitime. L'alerte `ControleDeriveEnEchec` surveille le contrôle lui-même. Sans elle, une panne ressemblerait à une absence de dérive.

Une règle ajoutée dans Azure a été signalée 39 secondes plus tard, avec un contrôle lancé à la main juste après. Une règle nftables ajoutée en ligne de commande est apparue en 24 secondes. Le premier essai de cette variante avait échoué, parce qu'Ansible saute les commandes en mode vérification.

## 7. Durcissement des machines

Le rôle [`common`](../ansible/roles/common/tasks/main.yml) suit les recommandations du CIS pour Ubuntu et applique les correctifs de sécurité à chaque déploiement. L'outil Lynis mesure la machine avant toute modification, puis après.

| Machine | Avant | Après |
|---|---|---|
| `fw` | 59 | 76 |
| `app` | 59 | 77 |
| `db` | 59 | 77 |
| `k3s` | 59 | 77 |

Les recommandations restantes demandent surtout des partitions séparées pour `/home`, `/tmp` et `/var`, ce que l'image d'Azure ne permet pas sans la reconstruire. Le routage des paquets reste actif sur `fw` et `k3s`, qui en ont besoin.

## 8. Filtrage entre les zones

Les groupes de sécurité Azure filtrent l'entrée de chaque sous-réseau, puis [nftables](../ansible/roles/firewall/templates/nftables.conf.j2) filtre les échanges entre zones. Un paquet refusé est compté et journalisé, avec une limite de dix lignes par seconde.

Les deux sites ne comptent qu'un tunnel et qu'un nœud Kubernetes. La panne de l'un ou de l'autre interrompt le service.

Depuis `k3s`, une connexion SSH vers `db` a été refusée. Depuis le conteneur du portail, la base bancaire, Internet et le service d'identité d'Azure sont restés injoignables. Pendant une coupure du VPN de sept minutes, le portail a annoncé la panne au bout de 14 secondes, l'alerte est partie après 3 min 16 s et le service est revenu sans intervention en moins de 20 secondes.
