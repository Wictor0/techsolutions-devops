#!/usr/bin/env bash
# Deploy de uma imagem JÁ PUBLICADA em HML ou PROD, sempre por digest (nunca por tag).
#
# Uso: bash scripts/deploy.sh <hml|prod> <imagem@sha256:DIGEST> <VERSAO>
#
# Fluxo: valida argumentos -> (PROD: confere se o digest foi aceito em HML) -> docker pull
#        -> docker compose up (sem build) -> validação pós-deploy (HTTP 200 + marcador)
#        -> sucesso: grava o estado aceito | falha: rollback para o último digest aceito.
#
# Estado aceito (fora do Git): ${TECHSOLUTIONS_ESTADO:-$HOME/.techsolutions}/<ambiente>.env
# Códigos de saída: 0 ok | 1 smoke test reprovado (rollback tentado) | 2 uso incorreto
#                   3 promoção recusada | 4 imagem indisponível | 5 falha no compose
set -uo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
source "$RAIZ/scripts/lib_verificacao.sh"

AMBIENTE="${1:-}"; REF="${2:-}"; VERSAO="${3:-}"
ESTADO_DIR="${TECHSOLUTIONS_ESTADO:-$HOME/.techsolutions}"
REDE_OBS="techsolutions-observabilidade"

log() { echo "[deploy ${AMBIENTE:-?} $(date '+%F %T')] $*"; }
uso() { echo "uso: bash scripts/deploy.sh <hml|prod> <imagem@sha256:DIGEST> <VERSAO>"; exit 2; }

case "$AMBIENTE" in
  hml)  PORTA=8090 ;;
  prod) PORTA=8092 ;;
  *)    uso ;;
esac
[[ "$REF" =~ ^[a-z0-9./_-]+(:[A-Za-z0-9._-]+)?@sha256:[0-9a-f]{64}$ ]] || {
  log "ERRO: a referência deve ser IMAGEM@sha256:<64 hex>, copiada do resultado publicado (tag/latest não é aceita)"
  exit 2
}
[[ "$VERSAO" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { log "ERRO: versão inválida: '$VERSAO'"; exit 2; }

PROJETO="techsolutions-${AMBIENTE}"
URL="http://127.0.0.1:${PORTA}/"
ESTADO="${ESTADO_DIR}/${AMBIENTE}.env"
mkdir -p "$ESTADO_DIR" && chmod 700 "$ESTADO_DIR"

ler_estado() {  # ler_estado ARQUIVO -> define ACEITO_REF e ACEITO_VERSAO
  ACEITO_REF=""; ACEITO_VERSAO=""
  [[ -f "$1" ]] || return 1
  ACEITO_REF="$(sed -n 's/^ACEITO_REF=//p' "$1")"
  ACEITO_VERSAO="$(sed -n 's/^ACEITO_VERSAO=//p' "$1")"
  [[ -n "$ACEITO_REF" ]]
}
gravar_estado() {
  printf 'ACEITO_REF=%s\nACEITO_VERSAO=%s\nACEITO_EM=%s\n' "$1" "$2" "$(date -Is)" > "${ESTADO}.tmp"
  mv "${ESTADO}.tmp" "$ESTADO"
}
historico() { echo "$(date -Is) $AMBIENTE $1 $REF $VERSAO" >> "${ESTADO_DIR}/historico.log"; }
subir() {  # subir REF VERSAO
  IMAGEM_REF="$1" APP_VERSAO="$2" APP_PORTA="$PORTA" AMBIENTE="$AMBIENTE" \
    docker compose -p "$PROJETO" -f "$RAIZ/compose.deploy.yaml" up -d --no-build --pull never --wait --wait-timeout 60
}

# 1) Promoção controlada: PROD só recebe o digest que HML aceitou
if [[ "$AMBIENTE" == "prod" ]]; then
  if ler_estado "${ESTADO_DIR}/hml.env" && [[ "$ACEITO_REF" == "$REF" ]]; then
    log "Promoção autorizada: o digest foi aceito em HML (versão $ACEITO_VERSAO)"
  else
    log "ERRO: PROD só recebe o digest aprovado em HML. HML aceitou: ${ACEITO_REF:-nenhum}"
    historico "RECUSADO"
    exit 3
  fi
fi

# 2) Guarda a versão aceita atual para um possível rollback
ler_estado "$ESTADO"; ANTERIOR_REF="$ACEITO_REF"; ANTERIOR_VERSAO="$ACEITO_VERSAO"
log "Atual em $AMBIENTE: ${ANTERIOR_VERSAO:-nenhuma} ${ANTERIOR_REF:+($ANTERIOR_REF)}"
log "Candidata: $VERSAO ($REF)"

# 3) A imagem precisa existir no registry ANTES de mexer no ambiente
if ! docker pull -q "$REF" >/dev/null; then
  log "ERRO: não foi possível baixar $REF (tag/digest inexistente ou sem acesso). Ambiente não foi alterado."
  historico "IMAGEM_INDISPONIVEL"
  exit 4
fi

docker network inspect "$REDE_OBS" >/dev/null 2>&1 || docker network create "$REDE_OBS" >/dev/null

# 4) Implanta e valida
if ! subir "$REF" "$VERSAO"; then
  log "ERRO: docker compose não conseguiu subir a candidata"
  RESULTADO=5
elif verificar_url "$URL" "$VERSAO" 15; then
  gravar_estado "$REF" "$VERSAO"
  historico "OK"
  log "SUCESSO: $AMBIENTE agora executa $VERSAO"
  docker compose -p "$PROJETO" -f "$RAIZ/compose.deploy.yaml" ps --format 'table {{.Name}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}' 2>/dev/null \
    || docker ps --filter "label=com.docker.compose.project=$PROJETO"
  exit 0
else
  RESULTADO=1
fi

# 5) Rollback automático para o último digest aceito
historico "REPROVADO"
if [[ -z "$ANTERIOR_REF" ]]; then
  log "Sem versão aceita anterior em $AMBIENTE; nada para restaurar."
  exit "$RESULTADO"
fi
log "ROLLBACK: restaurando $ANTERIOR_VERSAO ($ANTERIOR_REF)"
if subir "$ANTERIOR_REF" "$ANTERIOR_VERSAO" && verificar_url "$URL" "$ANTERIOR_VERSAO" 15; then
  REF="$ANTERIOR_REF" VERSAO="$ANTERIOR_VERSAO" historico "ROLLBACK_OK"
  log "ROLLBACK concluído: $AMBIENTE voltou para $ANTERIOR_VERSAO"
else
  log "ROLLBACK FALHOU: intervenção manual necessária em $AMBIENTE"
fi
exit "$RESULTADO"
