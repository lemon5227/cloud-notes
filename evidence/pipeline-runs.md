# Pipeline runs (2026-12-07)

| Run | Commit | Result | What it shows |
| --- | --- | --- | --- |
| [47802360036](https://github.com/lemon5227/cloud-notes/actions/runs/47802360036) | `04b223b` | test, iac, image ✅ · deploy ❌ | First push, before Azure existed: checks pass, image pushed to GHCR; the re-run after provisioning reached the VM but `deploy.sh` got no `$2` (Run command exports unnamed parameters), and the `DEPLOY_OK` check failed the job |
| [47809067512](https://github.com/lemon5227/cloud-notes/actions/runs/47809067512) | `afcac92` | all ✅ | First successful automatic deployment (named Run command parameters) |
| [47809828217](https://github.com/lemon5227/cloud-notes/actions/runs/47809828217) | `f564c2f` | all ✅ | Visible change (footer text) deployed automatically; a note saved before the push was still listed afterwards |

Checks after run 47809828217, from the internet:

```text
$ curl http://cloud-notes-0k4kc7.swedencentral.cloudapp.azure.com/version
f564c2f7b69d65f3f9be84204bb169a6686d5fed
$ curl http://cloud-notes-0k4kc7.swedencentral.cloudapp.azure.com/healthz
ok
$ curl -s http://cloud-notes-0k4kc7.swedencentral.cloudapp.azure.com/ | grep -o "Persistence check[^<]*"
Persistence check: written before the redeploy on 2026-12-07
$ nc -vz -w 5 135.116.70.198 5432
nc: connectx to 135.116.70.198 port 5432 (tcp) failed: Operation timed out
$ nc -vz -w 5 135.116.70.198 22
nc: connectx to 135.116.70.198 port 22 (tcp) failed: Operation timed out
```
