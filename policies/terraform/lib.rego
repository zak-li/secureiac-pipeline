# Fonctions communes aux politiques. L'entrée est la sortie JSON de « terraform show -json ».
package lib

import rego.v1

# Ressources créées, modifiées ou conservées par le plan. Une suppression n'a pas à être conforme.
resources(type) := [r |
	some r in input.resource_changes
	r.mode == "managed"
	r.type == type
	r.change.after != null
]

after(r) := r.change.after

# Une valeur calculée par Azure est inconnue au moment du plan.
unknown(r, field) if r.change.after_unknown[field] == true

internet := {"*", "0.0.0.0/0", "::/0", "internet", "any"}

list_or_single(plural, singular) := plural if {
	is_array(plural)
	count(plural) > 0
} else := [singular] if {
	is_string(singular)
	singular != ""
} else := []

rule_sources(rule) := list_or_single(
	object.get(rule, "source_address_prefixes", null),
	object.get(rule, "source_address_prefix", null),
)

rule_ports(rule) := list_or_single(
	object.get(rule, "destination_port_ranges", null),
	object.get(rule, "destination_port_range", null),
)

from_internet(rule) if {
	some source in rule_sources(rule)
	lower(source) in internet
}

# Règles entrantes autorisées, qu'elles soient dans le NSG ou dans une ressource séparée.
inbound_allow contains {"address": r.address, "rule": rule} if {
	some r in resources("azurerm_network_security_group")
	some rule in after(r).security_rule
	rule.direction == "Inbound"
	rule.access == "Allow"
}

inbound_allow contains {"address": r.address, "rule": rule} if {
	some r in resources("azurerm_network_security_rule")
	rule := after(r)
	rule.direction == "Inbound"
	rule.access == "Allow"
}

port_matches(spec, _) if spec == "*"

port_matches(spec, port) if to_number(spec) == port

port_matches(spec, port) if {
	[low, high] := split(spec, "-")
	port >= to_number(low)
	port <= to_number(high)
}
