#!/usr/bin/env bash

set -euo pipefail

# ================= CONFIGURAÇÃO =================
RG_NAME="rg-gs1-devops"
VM_NAME="vm-rg-gs1-devops"
CONTAINER_APP="rm564113-gs1-app"
CONTAINER_DB="rm564113-gs1-oracle-db"

PASS=0
FAIL=0

ok()   { echo "  ✅  $1"; ((PASS++)) || true; }
fail() { echo "  ❌  $1"; ((FAIL++)) || true; }

# ================= IP PÚBLICO =================
echo ""
echo "=== Obtendo IP público da VM ==="
VM_IP="$(az vm show -d --resource-group "$RG_NAME" --name "$VM_NAME" --query publicIps -o tsv 2>/dev/null || true)"
if [[ -z "$VM_IP" ]]; then
    echo "❌  VM não encontrada ou sem IP público. Abortando."
    exit 1
fi
echo "  VM IP: $VM_IP"

# ================= COLETA DE DADOS DA VM (1 CHAMADA) =================
echo ""
echo "=== Coletando estado da VM ==="
VM_OUTPUT=$(az vm run-command invoke \
    --resource-group "$RG_NAME" \
    --name "$VM_NAME" \
    --command-id RunShellScript \
    --scripts \
    "echo '===CHECK1==='" \
    "docker ps --filter name=${CONTAINER_APP} --format '{{.Status}}' 2>/dev/null || true" \
    "echo '===CHECK2==='" \
    "docker exec ${CONTAINER_APP} id 2>/dev/null || echo 'exec_failed'" \
    "echo '===CHECK3==='" \
    "docker inspect ${CONTAINER_APP} --format '{{range .Mounts}}TYPE={{.Type}} NAME={{.Name}} {{end}}' 2>/dev/null || true" \
--query "value[0].message" -o tsv 2>/dev/null)

# ================= CHECK 1 - RODANDO EM BACKGROUND =================
echo ""
echo "=== CHECK 1 — Aplicação rodando em background ==="
CHECK1=$(echo "$VM_OUTPUT" | awk '/===CHECK1===/,/===CHECK2===/' | grep -v '===CHECK')
if echo "$CHECK1" | grep -qi "^Up"; then
    ok "Container '${CONTAINER_APP}' está rodando em background (detached)"
else
    fail "Container '${CONTAINER_APP}' não está rodando. Status: '${CHECK1}'"
fi

# ================= CHECK 2 - USUÁRIO NÃO-ROOT =================
echo ""
echo "=== CHECK 2 — Aplicação rodando como usuário não-root ==="
CHECK2=$(echo "$VM_OUTPUT" | awk '/===CHECK2===/,/===CHECK3===/' | grep -v '===CHECK')
if echo "$CHECK2" | grep -q "uid=0(root)"; then
    fail "Aplicação está rodando como root dentro do container"
    elif echo "$CHECK2" | grep -qE "uid=[0-9]"; then
    USER_LINE=$(echo "$CHECK2" | grep -E "uid=[0-9]" | head -1)
    ok "Aplicação rodando como usuário não-root: ${USER_LINE}"
else
    fail "Não foi possível verificar o usuário do container. Saída: '${CHECK2}'"
fi

# ================= CHECK 3 - VOLUME NOMEADO =================
echo ""
echo "=== CHECK 3 — Volume nomeado configurado para persistência ==="
CHECK3=$(echo "$VM_OUTPUT" | awk '/===CHECK3===/{found=1; next} found{print}' | grep -v '===CHECK')
if echo "$CHECK3" | grep -q "TYPE=volume"; then
    VOL_NAME=$(echo "$CHECK3" | grep -oE 'NAME=[^ ]+' | sed 's/NAME=//' | head -1)
    ok "Volume nomeado montado no container: '${VOL_NAME}'"
else
    fail "Nenhum volume nomeado (type=volume) encontrado no container"
fi

# ================= API TESTS =================
echo ""
echo "=== TESTES DE API — http://${VM_IP}:8080 ==="

TEST_USER="ci_test_$(date +%s)"

echo ""
echo "--- POST /auth/register ---"
REGISTER_RESPONSE=$(curl -s -w "\n%{http_code}" \
    -X POST "http://${VM_IP}:8080/auth/register" \
    -H "Content-Type: application/json" \
    -d "{\"name\":\"CI Test\",\"username\":\"${TEST_USER}\",\"password\":\"Test@1234\"}" \
--max-time 15 || echo -e "\n000")

REGISTER_HTTP=$(echo "$REGISTER_RESPONSE" | tail -1)
REGISTER_BODY=$(echo "$REGISTER_RESPONSE" | sed '$d')

if [[ "$REGISTER_HTTP" == "200" || "$REGISTER_HTTP" == "201" ]]; then
    ok "POST /auth/register → HTTP $REGISTER_HTTP"
else
    fail "POST /auth/register → HTTP $REGISTER_HTTP (esperado 200/201)"
fi

echo ""
echo "--- POST /auth/login ---"
LOGIN_RESPONSE=$(curl -s -w "\n%{http_code}" \
    -X POST "http://${VM_IP}:8080/auth/login" \
    -H "Content-Type: application/json" \
    -d "{\"username\":\"${TEST_USER}\",\"password\":\"Test@1234\"}" \
--max-time 15 || echo -e "\n000")

LOGIN_HTTP=$(echo "$LOGIN_RESPONSE" | tail -1)
LOGIN_BODY=$(echo "$LOGIN_RESPONSE" | sed '$d')

if [[ "$LOGIN_HTTP" == "200" ]]; then
    ok "POST /auth/login → HTTP $LOGIN_HTTP (JWT recebido)"
    echo "     Token: ${LOGIN_BODY:0:50}..."
else
    fail "POST /auth/login → HTTP $LOGIN_HTTP"
fi

# Extract token from login body (handles raw JWT or {"token":"..."})
TOKEN=$(echo "$LOGIN_BODY" | python3 -c "
import sys, json
body = sys.stdin.read().strip()
try:
    d = json.loads(body)
    print(d.get('token', body))
except Exception:
    print(body)
" 2>/dev/null || echo "$LOGIN_BODY")
TOKEN=$(echo "$TOKEN" | tr -d '[:space:]')

# ================= RESOURCE TESTS =================
echo ""
echo "=== TESTES DE RECURSOS — simple-object ==="

# --- POST /simple-object ---
echo ""
echo "--- POST /simple-object ---"
OBJ_RESPONSE=$(curl -s -w "\n%{http_code}" \
    -X POST "http://${VM_IP}:8080/simple-object" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $TOKEN" \
    -d '{"name":"Solar Panel A"}' \
--max-time 15 || echo -e "\n000")
OBJ_HTTP=$(echo "$OBJ_RESPONSE" | tail -1)
OBJ_BODY=$(echo "$OBJ_RESPONSE" | sed '$d')
if [[ "$OBJ_HTTP" == "200" || "$OBJ_HTTP" == "201" ]]; then
    ok "POST /simple-object → HTTP $OBJ_HTTP"
    echo "$OBJ_BODY" | python3 -m json.tool 2>/dev/null || echo "$OBJ_BODY"
    OBJECT_ID=$(echo "$OBJ_BODY" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null || echo "1")
else
    fail "POST /simple-object → HTTP $OBJ_HTTP"
    OBJECT_ID=1
fi
echo "     OBJECT_ID=$OBJECT_ID"

# --- POST /simple-object (segundo objeto) ---
echo ""
echo "--- POST /simple-object (segundo) ---"
OBJ2_RESPONSE=$(curl -s -w "\n%{http_code}" \
    -X POST "http://${VM_IP}:8080/simple-object" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $TOKEN" \
    -d '{"name":"Solar Panel B"}' \
--max-time 15 || echo -e "\n000")
OBJ2_HTTP=$(echo "$OBJ2_RESPONSE" | tail -1)
OBJ2_BODY=$(echo "$OBJ2_RESPONSE" | sed '$d')
if [[ "$OBJ2_HTTP" == "200" || "$OBJ2_HTTP" == "201" ]]; then
    ok "POST /simple-object (segundo) → HTTP $OBJ2_HTTP"
    echo "$OBJ2_BODY" | python3 -m json.tool 2>/dev/null || echo "$OBJ2_BODY"
    OBJECT_ID2=$(echo "$OBJ2_BODY" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null || echo "2")
else
    fail "POST /simple-object (segundo) → HTTP $OBJ2_HTTP"
    OBJECT_ID2=2
fi
echo "     OBJECT_ID2=$OBJECT_ID2"

# --- GET /simple-object/{id} ---
echo ""
echo "--- GET por ID ---"
for OID in "$OBJECT_ID" "$OBJECT_ID2"; do
    GET_RESPONSE=$(curl -s -w "\n%{http_code}" \
        "http://${VM_IP}:8080/simple-object/${OID}" \
        -H "Authorization: Bearer $TOKEN" \
    --max-time 15 || echo -e "\n000")
    GET_HTTP=$(echo "$GET_RESPONSE" | tail -1)
    GET_BODY=$(echo "$GET_RESPONSE" | sed '$d')
    if [[ "$GET_HTTP" == "200" ]]; then
        ok "GET /simple-object/${OID} → HTTP $GET_HTTP"
        echo "$GET_BODY" | python3 -m json.tool 2>/dev/null || echo "$GET_BODY"
    else
        fail "GET /simple-object/${OID} → HTTP $GET_HTTP"
    fi
done

# ================= RESULTADO FINAL =================
echo ""
echo "============================================="
printf "  Resultado: %s aprovados, %s falharam\n" "$PASS" "$FAIL"
echo "============================================="
echo ""

[[ $FAIL -eq 0 ]]
