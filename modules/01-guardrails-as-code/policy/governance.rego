package main

import rego.v1

approved_scope := "/providers/Microsoft.Management/managementGroups/mg-hp-guardrails-lab"

deny contains msg if {
	some resource in input.resource_changes

	resource.address == "azurerm_management_group_policy_assignment.baseline"

	resource.change.after.management_group_id != approved_scope

	msg := "The baseline assignment must target mg-hp-guardrails-lab."
}

baseline_assignment_present if {
	some resource in input.resource_changes
	resource.address == "azurerm_management_group_policy_assignment.baseline"
	is_object(resource.change.after)
}

deny contains msg if {
	not baseline_assignment_present
	msg := "The baseline assignment must exist in the planned configuration."
}

# C-02 must stay enforced: Audit (progressive rollout) or Deny. Disabled is not permitted.
# Allow-list: missing, malformed or unknown parameters are denied (fail closed).
c02_effect_allowed if {
	some resource in input.resource_changes
	resource.address == "azurerm_management_group_policy_assignment.baseline"
	params := json.unmarshal(resource.change.after.parameters)
	params.storagePublicNetworkEffect.value in {"Audit", "Deny"}
}

deny contains msg if {
	baseline_assignment_present
	not c02_effect_allowed
	msg := "C-02 storage public network effect must be Audit or Deny."
}
