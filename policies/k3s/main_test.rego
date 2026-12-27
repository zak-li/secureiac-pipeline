package main_test

import rego.v1

import data.main

compliant := {
	"write-kubeconfig-mode": "0600", "secrets-encryption": true,
	"kube-apiserver-arg": ["audit-log-path=/a", "audit-policy-file=/b", "audit-log-maxage=30"],
}

ids(config) := {split(msg, " ")[0] | some msg in main.deny with input as config}

test_k301_accepte_l_audit if count(ids(compliant)) == 0

test_k301_refuse_sans_audit if "K301" in ids(object.remove(compliant, ["kube-apiserver-arg"]))

test_k301_refuse_une_conservation_courte if {
	args := ["audit-log-path=/a", "audit-policy-file=/b", "audit-log-maxage=7"]
	"K301" in ids(object.union(compliant, {"kube-apiserver-arg": args}))
}

test_k302_accepte_le_chiffrement if not "K302" in ids(compliant)

test_k302_refuse_sans_chiffrement if "K302" in ids(object.union(compliant, {"secrets-encryption": false}))

test_k303_accepte_0600 if not "K303" in ids(compliant)

test_k303_refuse_0644 if "K303" in ids(object.union(compliant, {"write-kubeconfig-mode": "0644"}))
