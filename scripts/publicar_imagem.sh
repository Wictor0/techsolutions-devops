#!/usr/bin/env bash
# Publica no Docker Hub a imagem do commit atual, para amd64 e arm64, e imprime o digest.
# Uso: IMAGEM_AULA=docker.io/SEU_NAMESPACE/techsolutions bash scripts/publicar_imagem.sh [TAG]
#      TAG padrão: conteúdo de VERSION. Exige docker login feito antes (o token não passa por aqui).
#
# Por que multi-arquitetura: a VM de desenvolvimento é ARM64 (Mac Apple Silicon) e a VM de
# entrega roda em PC x86 (VirtualBox). O digest publicado é de uma lista de manifestos, então
# a MESMA referência imagem@sha256 funciona nas duas arquiteturas.
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$RAIZ"
: "${IMAGEM_AULA:?defina IMAGEM_AULA, ex.: docker.io/SEU_NAMESPACE/techsolutions}"
VERSAO="$(tr -d '[:space:]' < VERSION)"
TAG="${1:-$VERSAO}"
COMMIT="$(git rev-parse HEAD)"

[[ -z "$(git status --porcelain)" ]] || { echo "ERRO: há alterações não commitadas; publique só commits aprovados"; exit 1; }
if docker buildx imagetools inspect "$IMAGEM_AULA:$TAG" >/dev/null 2>&1; then
  echo "ERRO: a tag $IMAGEM_AULA:$TAG já existe no registry; não reutilize tags"; exit 1
fi

echo "== Commit $COMMIT | VERSION $VERSAO | tag $TAG"
python3 -m unittest discover -s tests -v

echo "== Build local e smoke test (arquitetura da VM)"
docker build --build-arg VERSAO="$VERSAO" --build-arg REVISAO="$COMMIT" -t "techsolutions:local-$TAG" .
bash scripts/testar_imagem.sh "techsolutions:local-$TAG" "$VERSAO"

echo "== Build multi-arquitetura e push"
docker buildx inspect techsolutions-multiarch >/dev/null 2>&1 \
  || docker buildx create --name techsolutions-multiarch --driver docker-container >/dev/null
docker buildx build --builder techsolutions-multiarch \
  --platform linux/amd64,linux/arm64 \
  --build-arg VERSAO="$VERSAO" --build-arg REVISAO="$COMMIT" \
  -t "$IMAGEM_AULA:$TAG" --push .

# Digest do índice (lista de manifestos amd64+arm64) = sha256 do manifesto bruto publicado
DIGEST="sha256:$(docker buildx imagetools inspect "$IMAGEM_AULA:$TAG" --raw | sha256sum | cut -d' ' -f1)"
echo
echo "PUBLICADO"
echo "  commit:  $COMMIT"
echo "  tag:     $IMAGEM_AULA:$TAG"
echo "  digest:  $DIGEST"
echo "  deploy:  $IMAGEM_AULA@$DIGEST"
