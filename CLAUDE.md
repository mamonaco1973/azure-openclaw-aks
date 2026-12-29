# azure-openclaw-aks

OpenClaw as a ShinyProxy app on AKS, a port of aws-openclaw-eks. One private
agent pod per AD user, in the browser. Default model GPT-6 Sol. Two more tiles
share the home folder: Web Pages (Apache, directory listing first) and VS Code.

## Layout

- `azure-config.sh`: the model list and the default; the only place to edit
- `apply.sh`, `validate.sh`, `destroy.sh`, `check_env.sh`
- `get_password.sh`: the application URL and every login
- `01-directory`, `02-storage`, `03-images`, `04-aks`, `05-shinyproxy`
- `03-images/openclaw/`: the session image; `common/` is shared with VS Code

## Things to know

- The session image must not keep anything needed under `/home`: the file share
  is mounted over it.
- Chats are SQLite in WAL mode and can't live on the file share.
  `session-state.py` copies them to `~/.local/share/openclaw/state.tar.gz` and
  restores them.
- OpenClaw refuses to start if restored folders are open to group or others.
- OpenClaw opens its WebSocket without the final slash; `session.js`, added by
  nginx, puts it back.
- `MODELS_B64` is base64 because it passes through YAML and pod settings intact.
- LiteLLM signs in to Azure OpenAI with workload identity. API keys are off on
  the account, so `probe_azure.py` can't time the models.
- Cilium enforces the network policies. An `ip_block` never matches a pod or a
  node, so every pod a session may reach is named.
- Pod addresses aren't reachable from the Application Gateway. It sends to an
  internal load balancer at 10.0.3.254, set in `04-aks/gateway.tf`.
- The gateway subnet is delegated to Application Gateway. This subscription has
  the private-gateway feature on, which requires it.
- One permanent node (`system`); node auto-provisioning adds the 8 vCPU session
  nodes. The subscription allows 10 vCPUs per VM family, so AKS may pick any
  D-series family with room.
- `destroy.sh` must remove ShinyProxy and the sessions before Terraform, or the
  file share claim never deletes.

## House rules

- Comments are at most 80 characters wide and explain why, not what.
- Every script uses `set -euo pipefail` and is safe to rerun.
- Names carry an `openclaw` marker; the leftover check depends on it.
- No sudo and no Azure credentials in sessions. No personal email addresses.
