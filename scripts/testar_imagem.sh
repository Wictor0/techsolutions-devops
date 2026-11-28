#!/usr/bin/env bash
# Smoke test de uma imagem: sobe um container temporário e confere HTTP 200 + marcador de versão.
# Uso: bash scripts/testar_imagem.sh IMAGEM [VERSAO]   (VERSAO padrão: conteúdo de VERSION)
set -uo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
source "$RAIZ/scripts/lib_verificacao.sh"

IMAGEM="${1:?uso: testar_imagem.sh IMAGEM [VERSAO]}"
VERSAO="${2:-$(tr -d '[:space:]' < "$RAIZ/VERSION")}"
NOME="smoke-techsolutions-$$"

limpar() { docker rm -f "$NOME" >/dev/null 2>&1 || true; }
trap limpar EXIT

echo "Smoke test: $IMAGEM (versão esperada $VERSAO)"
# Porta aleatória, só em 127.0.0.1, para não colidir com DEV/HML/PROD
docker run -d --name "$NOME" -p 127.0.0.1::80 "$IMAGEM" >/dev/null || { echo "FALHA: container não iniciou"; exit 1; }
PORTA="$(docker port "$NOME" 80/tcp | head -n1 | awk -F: '{print $NF}')"

if verificar_url "http://127.0.0.1:${PORTA}/" "$VERSAO" 20; then
  echo "Smoke test aprovado"
  exit 0
fi
echo "Smoke test reprovado; últimas linhas do log do container:"
docker logs --tail 10 "$NOME" 2>&1
exit 1
