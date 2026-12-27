# Pour chaque politique : un cas conforme (aucun refus) et un cas non conforme (refus attendu).
package main_test

import rego.v1

import data.main

resource(type, after) := {"address": sprintf("%s.test", [type]), "mode": "managed", "type": type, "change": {"after": after}}

plan(resources) := {"resource_changes": resources}

ids(resources) := {split(msg, " ")[0] | some msg in main.deny with input as plan(resources)}

tags := {"project": "p", "environment": "prod", "owner": "o", "managed_by": "terraform", "zone": "z"}

deny_all := {
	"name": "DenyAllInbound", "priority": 4096, "direction": "Inbound", "access": "Deny",
	"source_address_prefix": "*", "destination_port_range": "*",
}

allow(source, port) := {
	"name": "Test", "priority": 200, "direction": "Inbound", "access": "Allow",
	"source_address_prefix": source, "destination_port_range": port,
}

nsg(rules) := resource("azurerm_network_security_group", {"tags": tags, "security_rule": rules})

vm := {"tags": tags, "disable_password_authentication": true, "secure_boot_enabled": true, "vtpm_enabled": true}

storage := {
	"tags": tags, "shared_access_key_enabled": false, "allow_nested_items_to_be_public": false,
	"https_traffic_only_enabled": true, "min_tls_version": "TLS1_2", "infrastructure_encryption_enabled": true,
}

vault := {"tags": tags, "purge_protection_enabled": true, "rbac_authorization_enabled": true}

# TF01
test_tf01_accepte_ssh_depuis_une_adresse if count(ids([nsg([allow("203.0.113.10/32", "22"), deny_all])])) == 0

test_tf01_refuse_ssh_depuis_internet if "TF01" in ids([nsg([allow("0.0.0.0/0", "22"), deny_all])])

test_tf01_refuse_une_plage_contenant_ssh if "TF01" in ids([nsg([allow("*", "20-30"), deny_all])])

test_tf01_refuse_une_regle_separee if "TF01" in ids([resource("azurerm_network_security_rule", allow("Internet", "22"))])

test_tf01_refuse_une_source_dans_une_liste if {
	rule := {
		"name": "Test", "direction": "Inbound", "access": "Allow",
		"source_address_prefixes": ["10.0.0.0/8", "0.0.0.0/0"], "destination_port_ranges": ["443", "22"],
	}
	"TF01" in ids([nsg([rule, deny_all])])
}

# TF02
test_tf02_accepte_postgres_depuis_l_application if count(ids([nsg([allow("10.20.10.0/24", "5432"), deny_all])])) == 0

test_tf02_refuse_postgres_depuis_internet if "TF02" in ids([nsg([allow("Internet", "5432"), deny_all])])

# TF03
test_tf03_accepte_https if count(ids([nsg([allow("Internet", "443"), deny_all])])) == 0

test_tf03_refuse_http if "TF03" in ids([nsg([allow("Internet", "80"), deny_all])])

# TF04
test_tf04_accepte_un_refus_final if count(ids([nsg([deny_all])])) == 0

test_tf04_refuse_un_groupe_sans_refus_final if "TF04" in ids([nsg([allow("Internet", "443")])])

# TF05
test_tf05_accepte_les_cles_ssh if count(ids([resource("azurerm_linux_virtual_machine", vm)])) == 0

test_tf05_refuse_les_mots_de_passe if {
	"TF05" in ids([resource("azurerm_linux_virtual_machine", object.union(vm, {"disable_password_authentication": false}))])
}

# TF06
test_tf06_accepte_le_demarrage_securise if not "TF06" in ids([resource("azurerm_linux_virtual_machine", vm)])

test_tf06_refuse_sans_demarrage_securise if {
	"TF06" in ids([resource("azurerm_linux_virtual_machine", object.union(vm, {"secure_boot_enabled": false}))])
}

# TF07
test_tf07_accepte_un_stockage_prive if count(ids([resource("azurerm_storage_account", storage)])) == 0

test_tf07_refuse_un_stockage_public if {
	"TF07" in ids([resource("azurerm_storage_account", object.union(storage, {"allow_nested_items_to_be_public": true}))])
}

# TF08
test_tf08_accepte_un_stockage_chiffre if not "TF08" in ids([resource("azurerm_storage_account", storage)])

test_tf08_refuse_un_ancien_tls if {
	"TF08" in ids([resource("azurerm_storage_account", object.union(storage, {"min_tls_version": "TLS1_0"}))])
}

# TF09
test_tf09_accepte_les_etiquettes_completes if count(ids([resource("azurerm_resource_group", {"tags": tags})])) == 0

test_tf09_refuse_une_etiquette_manquante if {
	"TF09" in ids([resource("azurerm_resource_group", {"tags": object.remove(tags, ["owner"])})])
}

test_tf09_refuse_l_absence_d_etiquettes if "TF09" in ids([resource("azurerm_resource_group", {"tags": null})])

# TF10
test_tf10_accepte_un_role_cible if {
	count(ids([resource("azurerm_role_assignment", {
		"role_definition_name": "Reader",
		"scope": "/subscriptions/x/resourceGroups/rg",
	})])) == 0
}

test_tf10_refuse_owner if {
	"TF10" in ids([resource("azurerm_role_assignment", {
		"role_definition_name": "Owner",
		"scope": "/subscriptions/x/resourceGroups/rg",
	})])
}

test_tf10_refuse_un_role_sur_l_abonnement if {
	"TF10" in ids([resource("azurerm_role_assignment", {"role_definition_name": "Reader", "scope": "/subscriptions/x"})])
}

# TF11
test_tf11_accepte_un_coffre_protege if count(ids([resource("azurerm_key_vault", vault)])) == 0

test_tf11_refuse_un_coffre_supprimable if {
	"TF11" in ids([resource("azurerm_key_vault", object.union(vault, {"purge_protection_enabled": false}))])
}

# TF12
test_tf12_accepte_l_adresse_du_pare_feu if {
	gateway := {
		"address": "azurerm_public_ip.gateway[\"onprem\"]", "mode": "managed",
		"type": "azurerm_public_ip", "change": {"after": {"tags": tags}},
	}
	count(ids([gateway])) == 0
}

test_tf12_refuse_une_autre_adresse_publique if "TF12" in ids([resource("azurerm_public_ip", {"tags": tags})])

# Une ressource supprimée ne bloque pas le plan.
test_une_suppression_est_ignoree if count(ids([resource("azurerm_storage_account", null)])) == 0
