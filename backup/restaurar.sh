#!/usr/bin/env bash
# Restaura uma cópia. Uso: BACKUP_PASSWORD=... restaurar.sh arquivo.dump.gpg URL_DO_BANCO_DE_DESTINO
# Substitui as tabelas do MarcaInk que existirem no destino: restaure primeiro num banco vazio.
# Tudo ou nada: se algo falhar, o destino fica como estava.
set -Eeuo pipefail
: "${BACKUP_PASSWORD:?}"
file="${1:?Informe o arquivo da cópia}"
target="${2:?Informe o endereço do banco de destino}"

gpg --batch --quiet --pinentry-mode loopback --passphrase-fd 3 --decrypt "$file" 3<<<"$BACKUP_PASSWORD" |
  pg_restore --clean --if-exists --no-owner --no-privileges --exit-on-error --single-transaction --dbname="$target"
echo "Restaurado."
