# Script de Testes — SunHarvest Backend (VM Azure)

## 0. Pré-requisitos

Definir variáveis de conexão (valores do `create.sh`):

```bash
RG_NAME="rg-gs1-devops"
VM_NAME="vm-rg-gs1-devops"
VM_USER="rm564113"
VM_PASS="Fiap@rm564113"

# Obter o IP público da VM
VM_IP="$(az vm show -d --resource-group $RG_NAME --name $VM_NAME --query publicIps -o tsv)"
echo "VM IP: $VM_IP"
```

> **Dica:** Para abrir um terminal interativo no banco de dados (em outro terminal) e digitar SQL livremente:
>
> ```bash
> ssh -t ${VM_USER}@${VM_IP} "docker exec -it rm564113-gs1-oracle-db sqlplus sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
> ```
>
> Dentro do `sqlplus>` você pode digitar comandos SQL diretamente (finalize com `;` e `EXIT;` para sair).

---

## 1. Verificar o ambiente na VM

Confirmar que os containers estão rodando:

```bash
ssh ${VM_USER}@${VM_IP} "cd /home/${VM_USER}/app && docker compose ps"
```

Saída esperada: ambos os containers com status `Up` e o Oracle com `(healthy)`.

> **Nota:** Aguarde ~2 minutos na primeira execução para o Oracle inicializar.

---

## 2. Registrar um usuário

```bash
curl -s -X POST http://${VM_IP}:8080/api/v1/auth/register \
  -H "Content-Type: application/json" \
  -d '{"displayName":"Camilo", "email":"camilo@fiap.com.br", "password":"123456"}' | jq
```

Resposta esperada:

```json
{
  "token": "eyJhbGci..."
}
```

---

## 3. Auditar — verificar o usuário criado no Oracle

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_USER, EMAIL, DISPLAY_NAME FROM TB_USER;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

Saída esperada: uma linha com `camilo@fiap.com.br` / `Camilo`.

---

## 4. Login

```bash
curl -s -X POST http://${VM_IP}:8080/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"camilo@fiap.com.br", "password":"123456"}' | jq
```

Copiar o valor do `token` retornado e salvar em uma variável:

```bash
TOKEN="<cole o token aqui>"
```

---

## 5. Auditar — verificar login no Oracle

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_USER, EMAIL, DISPLAY_NAME FROM TB_USER;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

Saída esperada: o usuário `camilo@fiap.com.br` já existe (login não cria novo registro, apenas reutiliza).

---

## 6. Criar uma fazenda (pré-requisito para alertas)

```bash
curl -s -X POST http://${VM_IP}:8080/api/v1/farms \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{
    "name": "Fazenda Solar Alpha",
    "latitude": -23.5505,
    "longitude": -46.6333,
    "altitude": 760,
    "areaHectares": 50.0,
    "cropType": "Soja",
    "soilType": "Latossolo",
    "irrigationEfficiency": 0.85,
    "solarPanelCapacity": 100.0,
    "pumpPower": 15.0,
    "tiltDegrees": 20.0,
    "azimuthDegrees": 180.0,
    "performanceRatio": 0.80
  }' | jq
```

Resposta esperada: JSON com `id`, `name`, `cropType`, etc.

---

## 7. Auditar — verificar fazenda criada no Oracle

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_FARM, NAME, AREA_HECTARES FROM TB_FARM;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

Saída esperada: uma linha com `Fazenda Solar Alpha`.

---

## 8. Criar um alerta para a fazenda

```bash
curl -s -X POST http://${VM_IP}:8080/api/v1/farms/1/alerts \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{"message":"Nível de irrigação abaixo do ideal", "severityId": 3}' | jq
```

> **Nota:** `severityId` corresponde aos níveis pré-cadastrados: 1=CRITICAL, 2=HIGH, 3=MEDIUM, 4=LOW, 5=INFO

---

## 9. Auditar — verificar alerta criado no Oracle

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_ALERT, MESSAGE, ACKNOWLEDGED FROM TB_ALERT;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

Saída esperada: uma linha com `Nível de irrigação abaixo do ideal` e `ACKNOWLEDGED` = `0`.

---

## 10. Listar alertas da fazenda

```bash
curl -s -H "Authorization: Bearer $TOKEN" http://${VM_IP}:8080/api/v1/farms/1/alerts | jq
```

---

## 11. Buscar alerta por ID

```bash
curl -s -H "Authorization: Bearer $TOKEN" http://${VM_IP}:8080/api/v1/alerts/1 | jq
```

---

## 12. Reconhecer (acknowledge) um alerta

```bash
curl -s -X PATCH http://${VM_IP}:8080/api/v1/alerts/1/acknowledge?acknowledge=true \
  -H "Authorization: Bearer $TOKEN" | jq
```

---

## 13. Auditar — verificar alerta reconhecido no Oracle

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_ALERT, MESSAGE, ACKNOWLEDGED FROM TB_ALERT;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

Saída esperada: `ACKNOWLEDGED` = `1` (true).

---

## 14. Auditar — tabelas relacionadas no Oracle

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_ALERT, MESSAGE, ACKNOWLEDGED FROM TB_ALERT;\nSELECT ID_SEVERITY, NAME FROM TB_ALERT_SEVERITY;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

---

## 15. Deletar alerta

```bash
curl -s -X DELETE http://${VM_IP}:8080/api/v1/alerts/1 \
  -H "Authorization: Bearer $TOKEN" -w "\nHTTP Status: %{http_code}\n"
```

---

## 16. Auditar — verificar alerta deletado no Oracle

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_ALERT, MESSAGE, ACKNOWLEDGED FROM TB_ALERT;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

Saída esperada: nenhuma linha retornada (alerta deletado).

---

## 17. Verificar persistência de dados

Parar e reiniciar os containers na VM **sem remover o volume**:

```bash
ssh ${VM_USER}@${VM_IP} "cd /home/${VM_USER}/app && docker compose down && docker compose up -d"
```

Aguardar o Oracle ficar saudável (~30s), depois re-auditar:

```bash
ssh ${VM_USER}@${VM_IP} "printf 'SELECT ID_USER, EMAIL FROM TB_USER;\nSELECT ID_FARM, NAME FROM TB_FARM;\nEXIT;\n' | docker exec -i rm564113-gs1-oracle-db sqlplus -s sunharvest/sunharvest123@//localhost:1521/FREEPDB1"
```

Os dados devem continuar presentes graças ao volume nomeado `gs1-oracle-data`.

---

## 18. Validar container da aplicação

```bash
ssh ${VM_USER}@${VM_IP} "docker exec rm564113-gs1-app sh -c 'echo pwd: \$(pwd); ls -l; echo whoami: \$(whoami)'"
```

Saída esperada: `pwd: /app`, arquivo `app.jar`, `whoami: appuser`.

---

## 19. Validar container do banco de dados

```bash
ssh ${VM_USER}@${VM_IP} "docker exec rm564113-gs1-oracle-db sh -c 'echo pwd: \$(pwd); ls -l; echo whoami: \$(whoami)'"
```

---

## 20. Evidenciar variáveis de ambiente (app)

```bash
ssh ${VM_USER}@${VM_IP} "docker exec rm564113-gs1-app env | grep -E 'JWT_SECRET|DB_URL|SPRING|DATASOURCE'"
```

Saída esperada: pelo menos uma variável de ambiente configurada (ex: `SPRING_DATASOURCE_URL`, `JWT_SECRET`).

---

## 21. Evidenciar variáveis de ambiente (banco)

```bash
ssh ${VM_USER}@${VM_IP} "docker exec rm564113-gs1-oracle-db env | grep -E 'ORACLE|APP_USER|APP_USER_PASSWORD'"
```

Saída esperada: variáveis como `ORACLE_PASSWORD`, `APP_USER`, `APP_USER_PASSWORD`.

---

## 22. Evidenciar rede compartilhada

```bash
ssh ${VM_USER}@${VM_IP} "docker network inspect gs1-network --format '{{range .Containers}}{{.Name}} {{end}}'"
```

Saída esperada: ambos os containers (`rm564113-gs1-app` e `rm564113-gs1-oracle-db`) na mesma rede.

---

## 23. Verificar logs

```bash
ssh ${VM_USER}@${VM_IP} "cd /home/${VM_USER}/app && docker compose logs rm564113-gs1-app"
ssh ${VM_USER}@${VM_IP} "cd /home/${VM_USER}/app && docker compose logs rm564113-gs1-oracle-db"
```

---

## 24. Parar e limpar tudo

```bash
# Parar containers
ssh ${VM_USER}@${VM_IP} "cd /home/${VM_USER}/app && docker compose down"

# Parar e remover volumes (apaga todos os dados)
ssh ${VM_USER}@${VM_IP} "cd /home/${VM_USER}/app && docker compose down -v"
```
