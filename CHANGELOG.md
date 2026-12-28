# Journal des modifications

Les changements notables du projet sont consignés dans ce fichier, au format [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/).

## [Non publié]

### Ajouté
- Relais [`drift-relay.yml`](.github/workflows/drift-relay.yml), qui lance le contrôle de dérive toutes les 30 minutes sans dépendre de l'horaire de GitHub.
- Description des contrôles, de leurs limites et de leur vérification dans [`docs/CONTROLES.md`](docs/CONTROLES.md), et mode d'emploi des scénarios dans [`scenarios/README.md`](scenarios/README.md).

### Modifié
- Un changement qui ne touche que la documentation ne demande plus de déploiement après sa fusion.
- L'étiquette du propriétaire devient un secret, masqué dans les journaux publics du pipeline.

### Corrigé
- L'étape 6 du pipeline échouait en lisant l'identifiant du dépôt par l'API publique de GitHub, limitée par adresse. Elle utilise maintenant la valeur fournie par GitHub Actions.
- Le relais du contrôle de dérive s'arrêtait lorsque l'API de GitHub était injoignable un instant. Il fait maintenant jusqu'à cinq tentatives.

### Sécurité
- PostgreSQL n'écrit plus dans son journal les ordres SQL de Vault, qui contenaient les mots de passe des comptes créés.

## Première version (27 décembre 2026)

### Ajouté
- Socle Terraform : état distant chiffré, identités du pipeline sans mot de passe et Azure Key Vault.
- Deux sites reliés par WireGuard, avec un pare-feu nftables entre les zones on-premise.
- Durcissement des quatre machines par Ansible, avec un indice Lynis passé de 59 à 77 pour les mieux notées.
- Cluster k3s avec Vault, Kyverno, Prometheus, Loki, Grafana et le portail de démonstration.
- Vingt politiques rattachées à ISO/IEC 27001 et au CIS, couvertes par 47 tests.
- Pipeline en sept étapes avec approbation manuelle, et détection de dérive pour Azure et pour les machines.
- Script des cinq scénarios de non-conformité et leurs mesures.

### Corrigé
- Le trafic sorti du VPN était refusé par la règle sortante implicite des groupes de sécurité Azure.
- La détection de dérive ne voyait pas une règle nftables ou un paramètre du noyau modifié en mémoire.
- Le premier essai de l'image vulnérable était bloqué pour une mauvaise raison. Les scénarios vérifient maintenant le contrôle qui a réagi.
