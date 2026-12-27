# Configuration de Vault après la révocation du jeton root.
path "sys/audit*" {
  capabilities = ["create", "read", "update", "sudo"]
}
path "sys/auth*" {
  capabilities = ["create", "read", "update", "sudo"]
}
path "sys/mounts*" {
  capabilities = ["create", "read", "update"]
}
path "sys/policies/acl/*" {
  capabilities = ["create", "read", "update"]
}
path "auth/+/config" {
  capabilities = ["create", "read", "update"]
}
path "auth/+/role/*" {
  capabilities = ["create", "read", "update"]
}
path "database/config/*" {
  capabilities = ["create", "read", "update"]
}
path "database/config" {
  capabilities = ["list"]
}
path "database/roles/*" {
  capabilities = ["create", "read", "update"]
}
path "database/rotate-root/*" {
  capabilities = ["update"]
}
path "kv/data/pipeline/*" {
  capabilities = ["create", "read", "update"]
}
path "kv/data/grafana" {
  capabilities = ["create", "read", "update"]
}
# Révocation des comptes de base de données en cas d'incident.
path "sys/leases/lookup/database/*" {
  capabilities = ["list", "sudo"]
}
path "sys/leases/revoke-prefix/database/*" {
  capabilities = ["update", "sudo"]
}
