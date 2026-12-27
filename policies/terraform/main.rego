# Politiques appliquées au plan Terraform. Un seul « deny » bloque le déploiement.
# Le lien avec les contrôles CIS et ISO/IEC 27001:2022 est décrit dans policies/README.md.
package main

import rego.v1

import data.lib

admin_ports := {22, 3389, 5985, 5986}

database_ports := {1433, 3306, 5432, 6379, 27017}

public_ports := {"443"}

required_tags := {"project", "environment", "owner", "managed_by", "zone"}

taggable := {
	"azurerm_resource_group", "azurerm_virtual_network", "azurerm_network_security_group",
	"azurerm_public_ip", "azurerm_linux_virtual_machine", "azurerm_network_interface",
	"azurerm_storage_account", "azurerm_key_vault", "azurerm_route_table",
}

# TF01 : ports d'administration fermés à Internet
deny contains msg if {
	some item in lib.inbound_allow
	lib.from_internet(item.rule)
	some spec in lib.rule_ports(item.rule)
	some port in admin_ports
	lib.port_matches(spec, port)
	msg := sprintf("TF01 %s : la règle « %s » ouvre le port d'administration %d à Internet", [item.address, item.rule.name, port])
}

# TF02 : bases de données jamais exposées à Internet
deny contains msg if {
	some item in lib.inbound_allow
	lib.from_internet(item.rule)
	some spec in lib.rule_ports(item.rule)
	some port in database_ports
	lib.port_matches(spec, port)
	msg := sprintf("TF02 %s : la règle « %s » expose le port de base de données %d à Internet", [item.address, item.rule.name, port])
}

# TF03 : seul HTTPS peut être public
deny contains msg if {
	some item in lib.inbound_allow
	lib.from_internet(item.rule)
	some spec in lib.rule_ports(item.rule)
	not spec in public_ports
	msg := sprintf("TF03 %s : la règle « %s » ouvre %s à Internet, seul le port 443 est permis", [item.address, item.rule.name, spec])
}

# TF04 : refus par défaut dans chaque groupe de sécurité
deny contains msg if {
	some r in lib.resources("azurerm_network_security_group")
	not default_deny(r)
	msg := sprintf("TF04 %s : aucune règle finale ne refuse le trafic entrant", [r.address])
}

default_deny(r) if {
	some rule in lib.after(r).security_rule
	rule.direction == "Inbound"
	rule.access == "Deny"
	rule.priority == 4096
	rule.source_address_prefix == "*"
	rule.destination_port_range == "*"
}

# TF05 : pas de mot de passe sur les machines
deny contains msg if {
	some r in lib.resources("azurerm_linux_virtual_machine")
	lib.after(r).disable_password_authentication != true
	msg := sprintf("TF05 %s : l'authentification par mot de passe doit être désactivée", [r.address])
}

# TF06 : démarrage sécurisé et vTPM
deny contains msg if {
	some r in lib.resources("azurerm_linux_virtual_machine")
	some field in ["secure_boot_enabled", "vtpm_enabled"]
	object.get(lib.after(r), field, false) != true
	msg := sprintf("TF06 %s : %s doit être activé", [r.address, field])
}

# TF07 : stockage privé et sans clé partagée
deny contains msg if {
	some r in lib.resources("azurerm_storage_account")
	some field in ["shared_access_key_enabled", "allow_nested_items_to_be_public"]
	object.get(lib.after(r), field, true) != false
	msg := sprintf("TF07 %s : %s doit être désactivé", [r.address, field])
}

# TF08 : chiffrement en transit et au repos du stockage
deny contains msg if {
	some r in lib.resources("azurerm_storage_account")
	not storage_encrypted(r)
	msg := sprintf("TF08 %s : HTTPS, TLS 1.2 et le chiffrement d'infrastructure sont obligatoires", [r.address])
}

storage_encrypted(r) if {
	lib.after(r).https_traffic_only_enabled == true
	lib.after(r).min_tls_version in {"TLS1_2", "TLS1_3"}
	lib.after(r).infrastructure_encryption_enabled == true
}

# TF09 : étiquettes obligatoires
deny contains msg if {
	some type in taggable
	some r in lib.resources(type)
	missing := required_tags - {key | some key, value in object.get(lib.after(r), "tags", {}); value != ""}
	count(missing) > 0
	msg := sprintf("TF09 %s : étiquettes manquantes : %s", [r.address, concat(", ", sort(missing))])
}

# TF10 : moindre privilège des rôles
privileged_roles := {"Owner", "User Access Administrator", "Role Based Access Control Administrator"}

deny contains msg if {
	some r in lib.resources("azurerm_role_assignment")
	lib.after(r).role_definition_name in privileged_roles
	msg := sprintf("TF10 %s : le rôle %s est interdit", [r.address, lib.after(r).role_definition_name])
}

deny contains msg if {
	some r in lib.resources("azurerm_role_assignment")
	regex.match(`^/subscriptions/[^/]+/?$`, object.get(lib.after(r), "scope", ""))
	msg := sprintf("TF10 %s : un rôle ne peut pas porter sur tout l'abonnement", [r.address])
}

# TF11 : coffre protégé contre la suppression et géré par rôles
deny contains msg if {
	some r in lib.resources("azurerm_key_vault")
	some field in ["purge_protection_enabled", "rbac_authorization_enabled"]
	object.get(lib.after(r), field, false) != true
	msg := sprintf("TF11 %s : %s doit être activé", [r.address, field])
}

# TF12 : seuls le pare-feu et l'entrée du cloud ont une adresse publique
public_ip_allowed := {"azurerm_public_ip.gateway[\"cloud\"]", "azurerm_public_ip.gateway[\"onprem\"]"}

deny contains msg if {
	some r in lib.resources("azurerm_public_ip")
	not r.address in public_ip_allowed
	msg := sprintf("TF12 %s : aucune autre adresse publique n'est autorisée", [r.address])
}
