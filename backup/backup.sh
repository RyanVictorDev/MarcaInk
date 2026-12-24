#!/usr/bin/env bash
# Cópia diária do banco: copia, protege com senha, envia, baixa de volta e restaura
# num banco temporário para provar que serve. Só depois tira as cópias antigas.
# Qualquer erro encerra com falha, e a execução aparece vermelha na Railway.
# Os arquivos temporários somem junto com o contêiner.
set -Eeuo pipefail
trap 'echo "BACKUP FALHOU na linha $LINENO" >&2' ERR

: "${DATABASE_URL:?}" "${BACKUP_PASSWORD:?}"
KEEP_DAYS="${KEEP_DAYS:-30}"

# O armazenamento vem das variáveis do bucket. BACKUP_TARGET troca o destino (testes).
if [ -z "${BACKUP_TARGET:-}" ]; then
  : "${S3_BUCKET:?}" "${S3_ENDPOINT:?}" "${S3_ACCESS_KEY_ID:?}" "${S3_SECRET_ACCESS_KEY:?}"
  export RCLONE_CONFIG_COPIA_TYPE=s3 RCLONE_CONFIG_COPIA_PROVIDER=Other
  export RCLONE_CONFIG_COPIA_ENDPOINT="$S3_ENDPOINT" RCLONE_CONFIG_COPIA_REGION="${S3_REGION:-auto}"
  export RCLONE_CONFIG_COPIA_ACCESS_KEY_ID="$S3_ACCESS_KEY_ID" RCLONE_CONFIG_COPIA_SECRET_ACCESS_KEY="$S3_SECRET_ACCESS_KEY"
  export RCLONE_CONFIG_COPIA_FORCE_PATH_STYLE="${S3_PATH_STYLE:-false}" RCLONE_CONFIG_COPIA_NO_CHECK_BUCKET=true
  BACKUP_TARGET="copia:$S3_BUCKET/banco"
fi

umask 077
work="$(mktemp -d)"
export GNUPGHOME="$work/gpg" RCLONE_CONFIG="$work/rclone.conf"
mkdir "$GNUPGHOME" "$work/sock"
touch "$RCLONE_CONFIG"
senha=(--batch --quiet --pinentry-mode loopback --passphrase-fd 3)

file="marcaink-$(date -u +%Y-%m-%d-%H%M).dump.gpg"
tables_sql="select table_name from information_schema.tables where table_schema='public' and table_type='BASE TABLE' order by 1"

echo "1/4 Copiando o banco e protegendo com senha"
pg_dump --format=custom --no-owner --no-privileges --schema=public "$DATABASE_URL" |
  gpg "${senha[@]}" --symmetric --cipher-algo AES256 --output "$work/$file" 3<<<"$BACKUP_PASSWORD"

echo "2/4 Enviando $file ($(stat -c %s "$work/$file") bytes)"
rclone copyto --retries 3 "$work/$file" "$BACKUP_TARGET/$file"

echo "3/4 Conferindo: baixa e restaura num banco temporário"
rclone copyto --retries 3 "$BACKUP_TARGET/$file" "$work/baixado.gpg"
initdb -D "$work/data" -U conferencia --auth=trust >/dev/null
pg_ctl -D "$work/data" -o "-c listen_addresses='' -k $work/sock" -l "$work/pg.log" -w start >/dev/null
trap 'pg_ctl -D "$work/data" -m immediate stop >/dev/null 2>&1 || true' EXIT
test_db=(-h "$work/sock" -U conferencia -d postgres)
gpg "${senha[@]}" --decrypt "$work/baixado.gpg" 3<<<"$BACKUP_PASSWORD" |
  pg_restore "${test_db[@]}" --clean --if-exists --no-owner --exit-on-error

if ! diff <(psql "$DATABASE_URL" -Atc "$tables_sql") <(psql "${test_db[@]}" -Atc "$tables_sql"); then
  echo "As tabelas da cópia não batem com as do banco" >&2
  exit 1
fi
for table in studios users appointments payments; do
  echo "    $table: $(psql "${test_db[@]}" -Atc "select count(*) from $table") na cópia, $(psql "$DATABASE_URL" -Atc "select count(*) from $table") no banco"
done

echo "4/4 Tirando cópias com mais de $KEEP_DAYS dias"
rclone delete --min-age "${KEEP_DAYS}d" --include 'marcaink-*.dump.gpg' "$BACKUP_TARGET"
echo "BACKUP OK: $file. Cópias guardadas: $(rclone lsf "$BACKUP_TARGET" | wc -l)"
