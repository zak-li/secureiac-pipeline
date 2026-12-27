# Politiques appliquées à la configuration de k3s (ansible/roles/k3s/files/config.yaml).
package main

import rego.v1

# K301 : journal d'audit activé et conservé au moins 30 jours
deny contains "K301 : le journal d'audit de l'API Kubernetes doit être activé" if {
	some option in {"audit-log-path=", "audit-policy-file="}
	not has_api_option(option)
}

deny contains "K301 : le journal d'audit doit être conservé au moins 30 jours" if {
	not kept_30_days
}

has_api_option(prefix) if {
	some arg in input["kube-apiserver-arg"]
	startswith(arg, prefix)
}

kept_30_days if {
	some arg in input["kube-apiserver-arg"]
	startswith(arg, "audit-log-maxage=")
	to_number(trim_prefix(arg, "audit-log-maxage=")) >= 30
}

# K302 : secrets Kubernetes chiffrés au repos
deny contains "K302 : le chiffrement des secrets au repos doit être activé" if {
	object.get(input, "secrets-encryption", false) != true
}

# K303 : accès administrateur réservé à root
deny contains "K303 : le fichier d'accès administrateur doit être limité à root (0600)" if {
	object.get(input, "write-kubeconfig-mode", "") != "0600"
}
