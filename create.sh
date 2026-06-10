#!/usr/bin/env bash

set -euo pipefail

# ================= CONFIGURAÇÃO =================
ADMIN_USERNAME="rm564113"
ADMIN_PASSWORD="Fiap@rm564113"
LOCATION="chilecentral"
RG_NAME="rg-gs1-devops"
VM_NAME="vm-rg-gs1-devops"
VNET_NAME="vnet-rg-gs1-devops"
NSG_NAME="nsg-rg-gs1-devops"
PIP_NAME="pip-rg-gs1-devops"
REPO_URL="https://github.com/Challenge-2025-Equipe-07/gs1-2026-java.git"

# ================= ETAPA 1 - CRIAR RESOURCE GROUP =================
echo "=== ETAPA 1 - Criando Resource Group '${RG_NAME}' em '${LOCATION}' ==="
az group create \
--name "$RG_NAME" \
--location "$LOCATION"

# ================= ETAPA 2 - PROVISIONAR VM LINUX =================
echo "=== ETAPA 2 - Provisionando VM Linux '${VM_NAME}' ==="
az vm create \
--resource-group "$RG_NAME" \
--name "$VM_NAME" \
--image Ubuntu2204 \
--size Standard_B4as_v2 \
--authentication-type password \
--admin-username "$ADMIN_USERNAME" \
--admin-password "$ADMIN_PASSWORD" \
--vnet-name "$VNET_NAME" \
--nsg "$NSG_NAME" \
--public-ip-address "$PIP_NAME" \
--tags "owner=CCGL" "purpose=Training"

# ================= ETAPA 3 - ABRIR PORTAS (NSG) =================
echo "=== ETAPA 3 - Abrindo portas na NSG ==="
az vm open-port --resource-group "$RG_NAME" --name "$VM_NAME" --port 22   --priority 1001
az vm open-port --resource-group "$RG_NAME" --name "$VM_NAME" --port 8080 --priority 1002

# ================= ETAPA 4 - INSTALAR DOCKER E GIT NA VM =================
echo "=== ETAPA 4 - Instalando Docker e Git na VM ==="
az vm run-command invoke \
--resource-group "$RG_NAME" \
--name "$VM_NAME" \
--command-id RunShellScript \
--scripts \
"set -eu" \
"sudo apt-get update -y" \
"sudo apt-get install -y ca-certificates curl gnupg lsb-release git" \
"curl -fsSL https://get.docker.com | sudo sh" \
"sudo usermod -aG docker ${ADMIN_USERNAME}" \
"sudo systemctl enable docker" \
"sudo systemctl start docker"

# ================= ETAPA 5 - CLONAR REPO E INICIAR DOCKER COMPOSE =================
echo "=== ETAPA 5 - Clonando repositório e iniciando Docker Compose ==="
az vm run-command invoke \
--resource-group "$RG_NAME" \
--name "$VM_NAME" \
--command-id RunShellScript \
--scripts \
"git clone ${REPO_URL} /home/${ADMIN_USERNAME}/app" \
"chown -R ${ADMIN_USERNAME}:${ADMIN_USERNAME} /home/${ADMIN_USERNAME}/app" \
"sudo -u ${ADMIN_USERNAME} bash -c 'cd /home/${ADMIN_USERNAME}/app && docker compose up --build -d'"

# ================= ETAPA 6 - EXIBIR IP PÚBLICO =================
echo "=== ETAPA 6 - Obtendo IP público da VM ==="
vm_public_ip="$(az vm show -d --resource-group $RG_NAME --name $VM_NAME --query publicIps -o tsv)"
echo "VM public IP: ${vm_public_ip}"
echo ""
echo "Acesse a API em: http://${vm_public_ip}:8080"
echo "Aguarde ~2 minutos para o Oracle inicializar na primeira execução."
