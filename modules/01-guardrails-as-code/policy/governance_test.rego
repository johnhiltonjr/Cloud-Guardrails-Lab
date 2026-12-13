package main

import rego.v1

test_correct_scope_passes if {
	test_plan := {
		"resource_changes": [{
			"address": "azurerm_management_group_policy_assignment.baseline",
			"change": {
				"after": {
					"management_group_id": approved_scope,
					"parameters": json.marshal({"storagePublicNetworkEffect": {"value": "Audit"}}),
				},
			},
		}],
	}

	results := deny with input as test_plan

	count(results) == 0
}

test_wrong_scope_denied if {
	test_plan := {
		"resource_changes": [{
			"address": "azurerm_management_group_policy_assignment.baseline",
			"change": {
				"after": {
					"management_group_id": "/providers/Microsoft.Management/managementGroups/wrong-group",
				},
			},
		}],
	}

	results := deny with input as test_plan

	"The baseline assignment must target mg-hp-guardrails-lab." in results
}

test_missing_assignment_denied if {
	results := deny with input as {"resource_changes": []}

	"The baseline assignment must exist in the planned configuration." in results
}

test_deleted_assignment_denied if {
	test_plan := {
		"resource_changes": [{
			"address": "azurerm_management_group_policy_assignment.baseline",
			"change": {
				"actions": ["delete"],
				"after": null,
			},
		}],
	}

	results := deny with input as test_plan

	"The baseline assignment must exist in the planned configuration." in results
}

c02_plan(effect) := {"resource_changes": [{
	"address": "azurerm_management_group_policy_assignment.baseline",
	"change": {"after": {
		"management_group_id": approved_scope,
		"parameters": json.marshal({"storagePublicNetworkEffect": {"value": effect}}),
	}},
}]}

test_c02_deny_effect_passes if {
	results := deny with input as c02_plan("Deny")
	count(results) == 0
}

test_c02_disabled_effect_denied if {
	results := deny with input as c02_plan("Disabled")
	"C-02 storage public network effect must be Audit or Deny." in results
}
