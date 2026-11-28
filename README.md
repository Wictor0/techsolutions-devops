# TechSolutions — Prática integradora final de DevOps

Faculdade Nova Roma · Configuração e manutenção de infraestrutura de software · Prof. Adilson da Silva
Equipe: **Wictor Melo** (prática individual)

Aplicação web estática (Nginx) entregue por um fluxo completo:

```
Código e Git → CI (testes, compose config, build, smoke test) → Docker Hub (imagem por digest)
  → CD em HML (validação + rollback automático) → aprovação → PROD simulada (mesmo digest)
  → observação (logs, métricas, sonda HTTP) e recuperação (rollback, backup do banco)
```

## Arquitetura da VM

| Ambiente | Projeto Compose | Porta na VM (só 127.0.0.1) | Arquivo |
|---|---|---|---|
| DEV | `techsolutions-dev` | 8080 (app), 8081 (phpMyAdmin) | `compose.yaml` (app com build + MySQL + phpMyAdmin) |
| HML | `techsolutions-hml` | 8090 (app) | `compose.deploy.yaml` (só `image:` por digest, sem build) |
| PROD simulada | `techsolutions-prod` | 8092 (app) | `compose.deploy.yaml` |
| Observabilidade | `techsolutions-monitor` | 9090 (Prometheus), 3000 (Grafana) | `monitor/compose.monitor.yaml` |
| MySQL DEV | rede interna `dados` do DEV | 3306 só entre serviços | — |

- HML e PROD executam a aplicação estática; a persistência do MySQL é demonstrada no DEV. A página Nginx **não** consulta o banco: o phpMyAdmin valida o serviço de dados separadamente.
- A rede `techsolutions-observabilidade` liga a sonda (Blackbox Exporter) aos apps de HML/PROD pelos nomes `techsolutions-hml` e `techsolutions-prod`.
- Estado de deploy (último digest aceito por ambiente e histórico) fica **fora do Git**, em `~/.techsolutions/`.

```
app/index.html        página com o marcador data-versao (precisa bater com VERSION)
VERSION               versão da aplicação
Dockerfile            nginx:1.31.6-alpine + labels de versão/commit + healthcheck
compose.yaml          DEV: app, MySQL (volume + secrets) e phpMyAdmin
compose.deploy.yaml   HML/PROD: consome imagem publicada por digest
.env.example          variáveis NÃO secretas (o .env real é ignorado pelo Git)
tests/                unittest: VERSION x marcador; segredos fora do Git e da imagem
scripts/              testar_imagem, deploy (com rollback), status, publicar_imagem, criar_segredos
.github/workflows/    ci.yml (push/pull_request) e cd.yml (workflow_dispatch + runner cd-lab)
monitor/              Prometheus, alertas, Blackbox e Grafana provisionado
```

## Versões usadas (registradas na VM de desenvolvimento)

| Ferramenta | Versão |
|---|---|
| Ubuntu | 24.04.4 LTS (VM de desenvolvimento ARM64; VM de entrega x86_64) |
| Git / Python | 2.43.0 / 3.12.3 |
| Docker Engine / Compose / Buildx | 29.1.3 / 2.40.3 / 0.30.1 |
| GitHub Actions runner | 2.338.2 (self-hosted, label `cd-lab`) |
| Imagens de terceiros | `nginx:1.31.6-alpine`, `mysql:8.4` (8.4.13), `phpmyadmin:5.2` (5.2.3), `prom/prometheus:v3.16.0`, `grafana/grafana:12.1.1`, `prom/blackbox-exporter:v0.27.0` |

Imagens da aplicação publicadas em `docker.io/wictormelo/techsolutions` para **linux/amd64 e linux/arm64** (o digest é de uma lista de manifestos, então a mesma referência funciona nas duas arquiteturas):

| Versão | Commit | Tag | Digest |
|---|---|---|---|
| 1.1.0 (base) | `1801211` | `1.1.0` | `sha256:8c0b89fa05809fc4537fa50855078ce01da2dc931587f061e017bf2d978c91bc` |
| 2.0.0 (nova) | `a240586` | `2.0.0` | `sha256:13a8f7b1fe1620ce761b0afd312c8be23bc6e016f6b55774471a9362650d793e` |
| 2.1.0 (candidata inválida, só HML) | — (contexto temporário) | `lab-falha-2.1.0` | `sha256:cf03724ed4f439497f00ffbee9b9918022a8362e0c74fbbc6e0f48452ae5f3dd` |

## 1. Clonar e configurar

```bash
git clone https://github.com/Wictor0/techsolutions-devops.git ~/infra-devops/projeto-devops
cd ~/infra-devops/projeto-devops
cp .env.example .env                # só MYSQL_DATABASE e MYSQL_USER
bash scripts/criar_segredos.sh      # gera secrets/*.txt sem exibir as senhas
git check-ignore .env secrets/mysql_root.txt backups/   # confirma que nada disso vai para o Git
```

As senhas ficam em `secrets/` (pasta 700, fora do Git e da imagem). Para ler a senha do usuário `aluno` (phpMyAdmin): `cat secrets/mysql_password.txt; echo`. O secret local não é um cofre de produção.

## 2. DEV e testes

```bash
python3 -m unittest discover -s tests -v
docker compose -p techsolutions-dev config -q
APP_VERSAO=$(cat VERSION) docker compose -p techsolutions-dev up -d --build --wait
docker compose -p techsolutions-dev ps
curl -fsS http://127.0.0.1:8080/ | grep data-versao
```

phpMyAdmin: `http://127.0.0.1:8081` (usuário `aluno`, banco `empresa`).

## 3. CI

`.github/workflows/ci.yml` roda em `push` para `main` e em `pull_request`: testes Python → `docker compose config -q` (DEV, deploy e monitor) → `docker build` → `scripts/testar_imagem.sh` (sobe a imagem e exige HTTP 200 + marcador da versão). O PR #1 mostra a CI vermelha (VERSION 2.0.0 x marcador 1.1.0) e verde após a correção.

## 4. Publicar e implantar (registry + CD)

Publicação manual (exige `docker login` antes; o token nunca vai para o Git):

```bash
export IMAGEM_AULA=docker.io/wictormelo/techsolutions
bash scripts/publicar_imagem.sh          # testes, build, smoke test, push amd64+arm64, imprime o digest
```

Deploy sempre por digest (`IMAGEM@sha256:...`, nunca `latest`):

```bash
bash scripts/deploy.sh hml  "$IMAGEM_AULA@sha256:<digest>" 2.0.0
bash scripts/deploy.sh prod "$IMAGEM_AULA@sha256:<digest>" 2.0.0   # só aceita o digest aceito em HML
bash scripts/status.sh                                               # digest, container e marcador de HML e PROD
```

O `deploy.sh` baixa a imagem antes de mexer no ambiente, sobe sem build, valida HTTP 200 **e** o marcador e, se falhar, volta sozinho para o último digest aceito (saída 1). Códigos: 0 ok, 1 reprovado com rollback, 2 uso incorreto, 3 promoção recusada, 4 imagem inexistente, 5 falha no Compose.

Pipeline (`.github/workflows/cd.yml`, Actions → CD → Run workflow):
- `publicar-hml`: testes, build, smoke test, push (tag `VERSION-commit`, nunca reutilizada) e deploy em HML pelo runner self-hosted `cd-lab` da VM.
- `promover-prod`: leva a PROD o digest aceito em HML, **sem reconstruir**.

Pré-requisitos: variável `DOCKERHUB_USERNAME` e secret `DOCKERHUB_TOKEN` no repositório; runner com label `cd-lab` e acesso ao Docker (sem sudo). No plano gratuito, repositório privado não tem revisores obrigatórios em *environments*: a aprovação humana é o disparo manual de `promover-prod`, e o `deploy.sh` recusa qualquer digest que HML não aceitou.

## 5. Observabilidade

```bash
docker compose -p techsolutions-monitor -f monitor/compose.monitor.yaml up -d
```

- Prometheus `http://127.0.0.1:9090/targets`: alvos `prometheus`, `blackbox` e `techsolutions-http` (hml/prod) UP. Consulta: `up{job="prometheus"}`.
- Grafana `http://127.0.0.1:3000` (usuário `admin`, senha em `secrets/grafana_admin.txt`): fonte `http://prometheus:9090` e painel **TechSolutions - Observabilidade** já provisionados (memória do Prometheus, `probe_success`, `probe_duration_seconds`, `up`).
- Sonda: o Blackbox exige HTTP 200 **e** o marcador `data-versao`. Alerta `TechSolutionsIndisponivel`: `probe_success == 0` por 1 min → conferir `scripts/status.sh`, logs e voltar ao último digest aceito.

Diagnóstico rápido de um ambiente:

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8090/rota-inexistente
ID_HML=$(docker ps -q --filter label=com.docker.compose.project=techsolutions-hml)
docker stats --no-stream $ID_HML; docker logs --since 10m --timestamps $ID_HML
docker inspect --format '{{.State.Status}} {{.RestartCount}}' $ID_HML
```

## 6. Dados: persistência, backup e restauração

- Volume nomeado `techsolutions-dev_db_data` em `/var/lib/mysql`: `docker compose -p techsolutions-dev down` + `up` troca o container e mantém os dados. **Nunca** use `down -v`, `volume rm` ou limpeza global.
- Backup (CLI, equivalente ao export do phpMyAdmin), sem `DROP TABLE`:

```bash
docker compose -p techsolutions-dev exec -T mysql sh -c \
  'mysqldump -ualuno -p"$(cat /run/secrets/mysql_password)" --no-tablespaces --skip-add-drop-table empresa pedidos_lab' \
  > backups/pedidos_lab.sql
sed 's/`pedidos_lab`/`pedidos_lab_recuperada`/g' backups/pedidos_lab.sql > backups/pedidos_lab_recuperada.sql
grep -n DROP backups/pedidos_lab_recuperada.sql || echo "sem DROP"
docker compose -p techsolutions-dev exec -T mysql sh -c 'mysql -ualuno -p"$(cat /run/secrets/mysql_password)" empresa' \
  < backups/pedidos_lab_recuperada.sql
```

Cópia do backup também em `~/backups-techsolutions` (700), separada da pasta versionada. Rollback de imagem **não** restaura dados nem desfaz migrações: dados têm backup e restauração próprios.

## 7. Incidentes ensaiados

| Incidente | Sintoma | Comando de diagnóstico | Correção |
|---|---|---|---|
| Candidata inválida | HTTP 200 sem marcador | saída do `deploy.sh` (código 1) | rollback automático para 2.0.0 |
| App de HML parado | `curl` → 000 | `docker ps -a`, `docker inspect`, `docker logs` | `docker start` / `deploy.sh` |
| Porta 8090 em conflito | `address already in use` | `ss -ltnp` | encerrar o processo intruso e **recriar** o container (`docker compose ... up -d --force-recreate`) |
| Tag/digest inexistente | `not found` no pull | `docker pull`, saída 4 do `deploy.sh` | publicar a imagem ou usar o digest correto |
| Compose inválido | `config -q` falha | `docker compose ... config -q` | corrigir o arquivo/variável |

**Lição aprendida (detectada pelo monitoramento):** depois do ensaio da porta em conflito, o `docker start` que falhou deixou o container de HML sem uma das redes. O `curl` na porta do host respondia 200, mas a sonda pela rede `techsolutions-observabilidade` ficou em `probe_success = 0` por horas. Por isso a correção é recriar o container pelo Compose (refaz todas as redes), e não apenas `docker start`; e um alerta só ajuda se alguém o recebe (aqui não há Alertmanager configurado).

Ao final, preserve volumes e projeto; pare apenas os serviços da equipe (`docker compose -p <projeto> stop`).
