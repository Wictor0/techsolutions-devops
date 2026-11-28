#!/usr/bin/env bash
# Cria os arquivos de senha em secrets/ sem exibi-los. Nunca sobrescreve um arquivo existente.
# Uso: bash scripts/criar_segredos.sh
#
# Migração: se o .env ainda tiver MYSQL_ROOT_PASSWORD/MYSQL_PASSWORD (versão antiga do projeto),
# os MESMOS valores vão para secrets/, porque o volume do MySQL já foi inicializado com eles:
# trocar a senha no arquivo não altera usuários de um banco que já existe.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p secrets backups
chmod 700 secrets backups   # só o dono entra nas pastas

valor_do_env() { [[ -f .env ]] && sed -n "s/^$1=//p" .env | head -n1; }

criar() {  # criar ARQUIVO [VARIAVEL_DO_ENV]
  local arquivo="secrets/$1" valor=""
  if [[ -s "$arquivo" ]]; then echo "mantido: $arquivo"; return; fi
  [[ -n "${2:-}" ]] && valor="$(valor_do_env "$2")"
  [[ -n "$valor" ]] || valor="$(openssl rand -hex 16)"
  (umask 022; printf '%s' "$valor" > "$arquivo")
  # 644: o processo do container (usuário mysql/grafana) precisa ler o arquivo montado;
  # a proteção no host vem da pasta secrets/ com 700.
  chmod 644 "$arquivo"
  echo "criado: $arquivo"
}

criar mysql_root.txt MYSQL_ROOT_PASSWORD
criar mysql_password.txt MYSQL_PASSWORD
criar grafana_admin.txt

# Senhas saem do .env (que fica só com variáveis não secretas)
if [[ -f .env ]] && grep -qE '^MYSQL_(ROOT_)?PASSWORD=' .env; then
  sed -i -E '/^MYSQL_(ROOT_)?PASSWORD=/d' .env
  echo "senhas removidas do .env (agora estão só em secrets/)"
fi
[[ -f .env ]] || cp .env.example .env
echo "Pronto. Para conferir sem exibir: ls -l secrets/ && git check-ignore .env secrets/mysql_root.txt"
