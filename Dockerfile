# Imagem base Nginx com versão fixa (não usar latest: o build precisa ser reproduzível)
FROM nginx:1.31.6-alpine

# Versão e commit entram como metadados da imagem (rastreabilidade commit -> imagem)
ARG VERSAO=dev
ARG REVISAO=desconhecida
LABEL org.opencontainers.image.title="techsolutions" \
      org.opencontainers.image.version="${VERSAO}" \
      org.opencontainers.image.revision="${REVISAO}"

# Página estática servida pelo Nginx
COPY app/ /usr/share/nginx/html/

EXPOSE 80

# Healthcheck só prova que o Nginx responde; o conteúdo (versão) é conferido pelo smoke test
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1/ || exit 1
