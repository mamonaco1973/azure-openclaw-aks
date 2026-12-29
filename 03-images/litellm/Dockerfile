# ==============================================================================
# Dockerfile - LiteLLM Proxy
# ------------------------------------------------------------------------------
# The one place in the cluster with Azure OpenAI access. OpenClaw sessions call
# it like an OpenAI server, so they never hold Azure credentials. The model
# list is mounted from a ConfigMap (05-shinyproxy/litellm.tf).
# ==============================================================================

FROM python:3.13-slim

# azure-identity trades the pod's Kubernetes token for an Azure one, so there
# is no API key to store.
RUN pip install --no-cache-dir 'litellm[proxy]==1.112.1' azure-identity \
 && useradd --system --uid 10001 --create-home litellm

USER 10001
EXPOSE 4000
ENTRYPOINT ["litellm", "--config", "/etc/litellm/config.yaml", "--port", "4000"]
