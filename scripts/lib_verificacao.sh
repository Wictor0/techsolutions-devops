# Funções compartilhadas pelos scripts (carregar com: source scripts/lib_verificacao.sh)

# verificar_url URL VERSAO [TENTATIVAS]
# Sucesso somente se a URL responde HTTP 200 E a página contém data-versao="VERSAO".
# HTTP 200 sozinho não basta: uma versão errada também responde 200.
verificar_url() {
  local url="$1" versao="$2" tentativas="${3:-15}" corpo codigo i
  for ((i = 1; i <= tentativas; i++)); do
    corpo=$(curl -s --max-time 3 -w '\n%{http_code}' "$url" 2>/dev/null) || corpo=$'\n000'
    codigo="${corpo##*$'\n'}"
    corpo="${corpo%$'\n'*}"
    if [[ "$codigo" == "200" ]]; then
      if grep -q "data-versao=\"${versao}\"" <<<"$corpo"; then
        echo "OK: $url respondeu HTTP 200 com o marcador data-versao=\"${versao}\""
        return 0
      fi
      echo "FALHA: $url respondeu HTTP 200, mas sem o marcador data-versao=\"${versao}\""
      return 1
    fi
    sleep 1
  done
  echo "FALHA: $url não respondeu HTTP 200 após ${tentativas} tentativas (último código: ${codigo})"
  return 1
}
