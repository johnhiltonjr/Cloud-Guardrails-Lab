# Harbor & Pine Insurance — Azure Findings Register

**Baseline:** November 22, 2026 · **Review:** December 6, 2026 · **Status:** Before remediation

Scope: two Azure subscriptions (production and nonproduction), two resource groups and five workload resources (four storage accounts and one Key Vault). The sandbox is outside this evidence capture. `southcentralus` is the approved region for the evaluated scope. This register preserves the observed baseline described in the prior diagrams; no new cloud inventory was collected for this update.

Scenario findings use F-1 through F-4; observed lab findings use F-01 through F-06. They are separate identifiers. All six observed findings remain open pending resource-level remediation and closure evidence. Proposed risk ratings below are qualitative planning judgments, not approved risk-committee decisions.

| Lab ID | Scenario | Control | Observed condition and scope | Proposed risk | Status |
|---|---|---|---|---|---|
| F-01 | F-1 | C-05 | Nonprod seed storage 01: HTTPS-only disabled | Medium | Open |
| F-02 | F-3 | C-01 | Nonprod seed resource group: Owner tag absent | Medium | Open |
| F-03 | F-1 | C-02 | Production seed storage: public network access enabled | High | Open |
| F-04 | F-1 | C-02 | Nonprod seed storage 01: public network access enabled | High | Open |
| F-05 | F-1 (exposure class) | C-04 | Nonprod seed Key Vault: public network access enabled | High | Open |
| F-06 | F-4 | C-03 | Nonprod seed storage 02: East US deployment | Medium | Open |

Resource labels are shortened here to avoid repeating globally unique names. Existing [current-state](current-state.md) and [target-state](target-state.md) diagrams contain the mapping. Public network access does not itself prove anonymous access, data disclosure or an incident.

## Remediation and closure criteria

| ID | Remediation strategy | Required closure evidence | Residual risk / dependency |
|---|---|---|---|
| F-01 | Require HTTPS at source; test clients | Resource property `enableHttpsTrafficOnly = true`; client validation | Legacy client compatibility |
| F-02 | Assign accountable Owner tag; maintain ownership lifecycle | Resource-group tag export and owner confirmation | Stale or inaccurate tag values |
| F-03 | Prepare private path and DNS, validate production clients, disable public network access | Resource property `publicNetworkAccess = Disabled`; production access test | Private connectivity and DNS failure; other access paths |
| F-04 | Apply nonprod source fix after connectivity test | Same property and dependent access test | Private path and identity configuration |
| F-05 | Prepare private connectivity and disable Key Vault public network access | Resource property and dependent workload test | Secret access permissions and availability |
| F-06 | Replace East US resource in approved region, migrate required data and retire old resource | Inventory confirms all five workload resources in approved region | Migration, data integrity and service continuity |

Proposed owners: workload owners for resource fixes; cloud security for guardrail design and evidence; platform team for implementation support; risk committee for exceptions and residual-risk acceptance (per ADR-001). Assign named accountable owners before closure.

## Baseline and target metrics

These counts are derived from the documented seed findings and scoped inventory, not a fresh Azure Policy compliance export. Confirm applicability and actual platform counts before publishing formal compliance percentages.

| Control | Expected compliant at baseline* | Target | Observed after remediation |
|---|---:|---:|---|
| C-01 | 1/2 | 2/2 | Pending |
| C-02 | 2/4 | 4/4 | Pending |
| C-03 | 4/5 | 5/5 | Pending |
| C-04 | 0/1 | 1/1 | Pending |
| C-05 | 3/4 | 4/4 | Pending |

*Inferred assuming the documented violations are exhaustive within this five-resource scope. Validate against resource properties and Azure Policy results. The target counts match the existing target-state document.

## Preventive control versus remediation

C-02 Checkov fixture tests passed locally, including fail-closed parsing and fault injection. This does not remediate F-03 or F-04, prove Azure Policy Deny, or establish live compliance. Audit visibility and future Deny enforcement must be verified independently. Scenario F-2 is a modeled identity risk and is tracked through C-06 / Module 3, not a seventh observed resource finding. R-1 is a business request addressed by Module 5.

## References

- [Scenario and control catalog](scenario.md#control-catalog)
- [Current state](current-state.md) and [target state](target-state.md)
- [ADR-001](../modules/01-guardrails-as-code/ADR-001.md)
- [Checkov evidence](../modules/01-guardrails-as-code/evidence/week-02/checkov/README.md)
- [Engineering findings](engineering-findings.md)
