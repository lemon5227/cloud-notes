# Evidence

| File | What it shows |
| --- | --- |
| `tofu-apply.log` | Output of the provisioning run (`tofu apply`), sensitive values masked by OpenTofu |
| `tofu-state-list.txt` | The resources OpenTofu manages (`tofu state list`) |
| `azure-resources.txt` | The same resources as Azure lists them (`az resource list -g cloud-notes-rg -o table`) |
| `pipeline-runs.md` | Links to successful pipeline runs (automatic deployment after a push to `main`) |

How they were produced (from `infra/`):

```bash
tofu apply -no-color 2>&1 | tee ../evidence/tofu-apply.log
tofu state list > ../evidence/tofu-state-list.txt
az resource list -g cloud-notes-rg -o table > ../evidence/azure-resources.txt
```
