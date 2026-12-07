# Evidence

| File | What it shows |
| --- | --- |
| `tofu-apply-1-allocation-failed.log` | First `tofu apply` (2026-12-07): 11 resources created, the VM failed with `AllocationFailed` (no `Standard_B2ats_v2` capacity in swedencentral) |
| `tofu-apply.log` | Final `tofu apply` with `vm_size = "Standard_B2ts_v2"`: the VM created, `Apply complete!` and the outputs (after deleting the failed VM object that Azure had left behind) |
| `tofu-plan-no-changes.txt` | `tofu plan` afterwards: *No changes* — code, state and Azure agree |
| `tofu-state-list.txt` | The resources OpenTofu manages (`tofu state list`) |
| `azure-resources.txt` | The same resources as Azure lists them (`az resource list -g cloud-notes-rg -o table`) |
| `pipeline-runs.md` | Links to successful pipeline runs (automatic deployment after a push to `main`) |

How they were produced (from `infra/`):

```bash
tofu apply -no-color 2>&1 | tee ../evidence/tofu-apply.log
tofu state list > ../evidence/tofu-state-list.txt
az resource list -g cloud-notes-rg -o table > ../evidence/azure-resources.txt
```
