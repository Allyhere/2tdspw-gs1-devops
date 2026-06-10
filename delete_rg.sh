#!/usr/bin/env bash

set -euo pipefail

RG_NAME="rg-gs1-devops"

echo "=== Deletando Resource Group '${RG_NAME}' ==="
az group delete --name "$RG_NAME" --yes --no-wait
echo "=== Delete iniciado (no-wait). Acompanhe com: az group show -n ${RG_NAME} ==="