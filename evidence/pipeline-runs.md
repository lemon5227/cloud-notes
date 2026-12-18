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

## 2026-12-18: environment moved to belgiumcentral

swedencentral had no capacity to start the deallocated VM, so the environment
was rebuilt in belgiumcentral with OpenTofu (see `tofu-apply-belgiumcentral.log`).
The push of commit `05082b4` then deployed the application to the new VM:
<https://github.com/lemon5227/cloud-notes/actions/runs/50262251566>
(test, iac, image, deploy and verify all succeeded).

```text
$ curl http://cloud-notes-kz3zrz.belgiumcentral.cloudapp.azure.com/healthz
ok
$ curl http://cloud-notes-kz3zrz.belgiumcentral.cloudapp.azure.com/version
05082b4235c56eb5d7ee1a74aa5d28abfd31f73b
$ nc -vz -w 5 9.160.162.202 5432
nc: connectx to 9.160.162.202 port 5432 (tcp) failed: Operation timed out
$ nc -vz -w 5 9.160.162.202 22
nc: connectx to 9.160.162.202 port 22 (tcp) failed: Operation timed out
```
