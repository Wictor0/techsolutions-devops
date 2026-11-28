#!/usr/bin/env bash
# Mostra o que está em execução em HML e PROD: digest aceito, container e marcador servido.
# Uso: bash scripts/status.sh
set -uo pipefail
ESTADO_DIR="${TECHSOLUTIONS_ESTADO:-$HOME/.techsolutions}"

for AMB in hml prod; do
  case "$AMB" in hml) PORTA=8090 ;; prod) PORTA=8092 ;; esac
  echo "=== ${AMB^^} (porta $PORTA) ==="
  if [[ -f "$ESTADO_DIR/$AMB.env" ]]; then
    sed 's/^/  estado: /' "$ESTADO_DIR/$AMB.env"
  else
    echo "  estado: nenhum deploy aceito"
  fi
  ID="$(docker ps -q --filter "label=com.docker.compose.project=techsolutions-$AMB" --filter "label=com.docker.compose.service=app")"
  if [[ -n "$ID" ]]; then
    docker inspect --format '  container: {{.Name}} {{.State.Status}} saude={{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}} reinicios={{.RestartCount}}
  imagem: {{.Config.Image}}' "$ID"
  else
    echo "  container: não está em execução"
  fi
  MARCADOR="$(curl -s --max-time 3 "http://127.0.0.1:$PORTA/" | grep -o 'data-versao="[^"]*"' || true)"
  echo "  marcador servido: ${MARCADOR:-nenhum}"
done
