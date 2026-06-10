# gs1-2026-devops

Repositório de DevOps do Global Solution 1 — 2026 da FIAP, grupo CCGL.

## Descrição do projeto

Este projeto provisiona a infraestrutura na Azure para a aplicação **SunHarvest** (Spring Boot + Oracle), hospedada no repositório [gs1-2026-java](https://github.com/Challenge-2025-Equipe-07/gs1-2026-java). A infraestrutura se dá da seguinte forma:

- **Internet** — clientes fazem requisições HTTP na porta 8080
- **IP Público + NSG** — ponto de entrada na Azure, com as portas 22 (SSH) e 8080 (API) liberadas pelo Network Security Group
- **VNet → VM** — a VM Ubuntu (Standard_B4as_v2) dentro da VNet recebe o tráfego
- **Docker Compose** — dois containers em rede bridge isolada:
  - **gs1-app** (Spring Boot): exposto na porta 8080
  - **gs1-oracle-db** (Oracle Free): porta 1521 interna, não exposta externamente
- **Volume** — o volume `gs1-oracle-data` garante persistência dos dados em `/opt/oracle/oradata`

## Benefícios para o Negócio

- **Escalabilidade:** A infraestrutura pode ser facilmente expandida para atender ao crescimento da base de usuários.
- **Segurança:** O uso de uma VNet isolada e o Network Security Group (NSG) garantem que apenas as portas necessárias estejam expostas à internet, reduzindo o risco de ataques.
- **Manutenibilidade:** A utilização de Docker Compose facilita a gestão e atualização dos serviços, permitindo a replicação da infraestrutura em diferentes ambientes.
- **Performance:** A VM Ubuntu (Standard_B4as_v2) oferece um bom equilíbrio entre custo e desempenho, garantindo que a aplicação possa lidar com o tráfego esperado.

## Desenho Macro da Arquitetura

![Arquitetura](./CloudGS.drawio.png)

> Para visualizar no VSCode, instale a extensão "Markdown Preview Mermaid Support" e clique no botão "Preview" no canto superior direito do arquivo.

```mermaid
graph TD
    subgraph INTERNET["Internet"]
        CLIENT["Cliente HTTP"]
    end

    subgraph AZURE["Azure - Resource Group: rg-gs1-devops · chilecentral"]
        PIP["pip-rg-gs1-devops · NSG\nportas: 22 SSH · 8080 API"]

        subgraph VNET["vnet-rg-gs1-devops"]
            subgraph VM["vm-rg-gs1-devops · Standard_B4as_v2 · Ubuntu 22.04"]
                subgraph COMPOSE["Docker Compose"]
                    APP["gs1-app\nSpring Boot\nhost:8080 → container:8080"]
                    DB["gs1-oracle-db\nOracle Free\ncontainer:1521 (interno)"]
                    VOL[("gs1-oracle-data\n/opt/oracle/oradata")]
                end
            end
        end
    end

    CLIENT -->|"HTTP :8080"| PIP
    PIP -->|"porta 8080"| APP
    APP -->|"JDBC :1521"| DB
    DB --- VOL

```

## Rotas

| Método | Endpoint                          | Auth   | Descrição                       |
| ------ | --------------------------------- | ------ | ------------------------------- |
| POST   | `/api/v1/auth/register`           | Não    | Registrar usuário               |
| POST   | `/api/v1/auth/login`              | Não    | Login (retorna JWT)             |
| POST   | `/api/v1/farms`                   | Bearer | Criar fazenda                   |
| GET    | `/api/v1/farms`                   | Bearer | Listar fazendas                 |
| GET    | `/api/v1/farms/{id}`              | Bearer | Buscar fazenda por ID           |
| PATCH  | `/api/v1/farms/{id}`              | Bearer | Atualizar fazenda               |
| GET    | `/api/v1/farms/{id}/eto`          | Bearer | Calcular evapotranspiração      |
| POST   | `/api/v1/farms/{id}/alerts`       | Bearer | Criar alerta para fazenda       |
| GET    | `/api/v1/farms/{id}/alerts`       | Bearer | Listar alertas da fazenda       |
| GET    | `/api/v1/alerts/{id}`             | Bearer | Buscar alerta por ID            |
| PATCH  | `/api/v1/alerts/{id}/acknowledge` | Bearer | Reconhecer (acknowledge) alerta |
| DELETE | `/api/v1/alerts/{id}`             | Bearer | Deletar alerta                  |
| DELETE | `/api/v1/farms/{id}`              | Bearer | Deletar fazenda                 |

## Instalação da solução (How to)

A infraestrutura é provisionada em duas camadas:

1. **Infraestrutura na Azure** — scripts Azure CLI neste repositório (`create.sh`, `delete_rg.sh`).
2. **Aplicação containerizada** — `Dockerfile` e `docker-compose.yml` no [repositório da aplicação](https://github.com/Challenge-2025-Equipe-07/gs1-2026-java), clonado e iniciado automaticamente pela VM durante o provisionamento.

### Pré-requisitos

- **Azure CLI** instalado e acessível pelo comando `az`
- Estar autenticado na Azure

```bash
az login
```

- Permissões para **criar recursos** no(s) Resource Group(s) usados

### Scripts

Este repositório contém scripts para provisionar e validar infraestrutura na Azure.

#### `create.sh` (provisionamento completo: VM + portas + Docker + Git)

O `create.sh` é **não-interativo** e executa em sequência:

1. Criação do Resource Group `rg-gs1-devops` em `chilecentral`
2. Provisionamento de uma VM Linux (`Standard_B4as_v2`, Ubuntu 22.04) com admin **`rm564113`**
3. Abertura das portas **22 (SSH)** e **8080 (API)** no NSG
4. Instalação do Docker e Git via `az vm run-command`
5. Clone do repositório [gs1-2026-java](https://github.com/Challenge-2025-Equipe-07/gs1-2026-java) e `docker compose up --build -d`
6. Exibição do IP público da VM

Como usar:

```bash
./create.sh
```

Configurações fixas (definidas no topo do script):

| Variável         | Valor                |
| ---------------- | -------------------- |
| `LOCATION`       | `chilecentral`       |
| `RG_NAME`        | `rg-gs1-devops`      |
| `VM_NAME`        | `vm-rg-gs1-devops`   |
| `VNET_NAME`      | `vnet-rg-gs1-devops` |
| `NSG_NAME`       | `nsg-rg-gs1-devops`  |
| `PIP_NAME`       | `pip-rg-gs1-devops`  |
| `ADMIN_USERNAME` | `rm564113`           |

#### `test_script.md` (guia de testes manuais)

O `test_script.md` é um roteiro passo-a-passo para validar a API SunHarvest rodando na VM. Cobre:

- Verificação dos containers via SSH
- Registro e login de usuário (captura de JWT)
- CRUD de fazendas e alertas via endpoints protegidos
- Auditoria direta no Oracle via `sqlplus`
- Verificação de persistência de dados (restart sem perder volume)
- Validação dos containers, variáveis de ambiente, rede e logs

#### `delete_rg.sh` (deletar o Resource Group provisionado)

O `delete_rg.sh` deleta o Resource Group, removendo **todos os recursos** dentro dele.

O delete é iniciado em modo assíncrono (`--no-wait`).

Como usar:

```bash
./delete_rg.sh
```
