# Scénarios de non-conformité

Ce dossier contient le script qui injecte une faute volontaire, mesure la réaction de la plateforme, puis remet tout en état.

## Contenu

```
scenarios/
├── run.sh                 # Injecte un scénario et mesure sa détection
└── results/
    └── mesures.csv        # Date, faute, contrôle qui a réagi, verdict et délai en secondes
```

## Préparation

Les scénarios 1 à 3 demandent `gh`, connecté à un compte qui peut écrire dans le dépôt. Les scénarios 4 et 5 demandent aussi `az`, avec un droit d'écriture sur les deux groupes de ressources, et des machines démarrées.

## 1. Fautes placées dans le code

Le script ouvre une vraie pull request depuis une branche temporaire, attend le verdict du pipeline, puis referme la pull request et supprime la branche. Le blocage ne compte que si le contrôle attendu est celui qui a échoué.

### Clé d'accès cloud dans le code
Ajoute un identifiant au format AWS, tiré au hasard, qui n'ouvre aucun accès. Gitleaks doit l'arrêter à l'étape 2.
```bash
scenarios/run.sh 1
```

### Port 22 ouvert à Internet
Ajoute une règle `SshPublic` au site cloud. Les politiques `TF01` et `TF03` doivent refuser le plan à l'étape 5.
```bash
scenarios/run.sh 2
```

### Image vulnérable
Remplace l'image de base du portail par une version de Python publiée en 2021. Trivy doit la refuser à l'étape 4, avant toute publication.
```bash
scenarios/run.sh 3
```

## 2. Modification hors du code

### Règle de pare-feu ajoutée à la main
Crée la règle `RegleManuelle` directement dans Azure, lance [`drift.yml`](../.github/workflows/drift.yml) et attend l'issue qui la nomme. La règle est retirée à la fin.
```bash
scenarios/run.sh 4
```

## 3. Contournement du pipeline

### Conteneur privilégié
Demande au cluster un pod privilégié, avec les droits d'un administrateur. Kyverno doit refuser la demande au nom de `K8S01`.
```bash
scenarios/run.sh 5
```

## Résultats du 27 décembre 2026

| Scénario | Contrôle qui a réagi | Verdict | Délai |
|---|---|---|---|
| 1. Clé d'accès | Gitleaks | Bloqué | 22 s |
| 2. Port 22 | `TF01`, `TF03` | Bloqué | 38 s |
| 3. Image vulnérable | Trivy | Bloqué | 45 s |
| 4. Règle manuelle | Plan Terraform de contrôle | Signalé | 39 s |
| 5. Conteneur privilégié | Kyverno, `K8S01` | Refusé | 0,13 s |

Le délai des scénarios 1 à 3 commence à l'envoi du code et comprend l'attente du runner. Celui du scénario 4 suppose un contrôle lancé juste après la modification. En fonctionnement normal, il faut ajouter l'attente du prochain passage.
