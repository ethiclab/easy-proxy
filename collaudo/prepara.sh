#!/usr/bin/env bash
# Prepara un caso di prova del collaudo in una cartella nuova.
#
#   collaudo/prepara.sh <id> <cartella>
#
# Il risultato e' un repository con due soli commit e due rami: `base` (prima) e `modifica` (dopo).
# I casi sono elencati in collaudo/casi.tsv. Serve la storia git completa.
#
# Le chiavi finte vengono create al momento: nel repository non c'e' nulla che
# somigli a un segreto.
set -euo pipefail

# Git passa GIT_DIR e simili ai comandi che lancia (hook, rebase --exec): se
# restassero, i commit di prova finirebbero nel repository vero.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)

# La configurazione personale (fine riga, colori, hook, file ignorati) non deve
# cambiare i casi.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=dev GIT_AUTHOR_EMAIL=dev@example.invalid
export GIT_COMMITTER_NAME=dev GIT_COMMITTER_EMAIL=dev@example.invalid

QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$QUI/.." && pwd)"

# Le correzioni 2.3.1 e 2.3.2: senza, ogni versione precedente e' guasta con il
# certbot di oggi e nessuna modifica storica potrebbe fare da caso sano.
PRIMA_DELLE_CORREZIONI=98c3aed
DOPO_LE_CORREZIONI=ad71358

errore() { echo "prepara: $*" >&2; exit 1; }

[ $# -eq 2 ] || errore "uso: prepara.sh <id> <cartella>"
ID="$1"
DEST="$2"

riga=$(awk -F'\t' -v id="$ID" '$1 == id' "$QUI/casi.tsv")
[ -n "$riga" ] || errore "caso sconosciuto: $ID"
[ ! -e "$DEST" ] || errore "la destinazione esiste gia': $DEST"
IFS=$'\t' read -r _ TIPO BASE MODIFICA _ _ <<< "$riga"

risolvi() { git -C "$REPO" rev-parse --verify --quiet "$1^{commit}" || errore "commit assente: $1"; }
BASE=$(risolvi "$BASE")
[ "$MODIFICA" = - ] || MODIFICA=$(risolvi "$MODIFICA")

# Si lavora in una cartella temporanea: se qualcosa fallisce, la destinazione
# non viene creata.
LAVORO=$(mktemp -d)
trap 'rm -rf "${LAVORO:?}"' EXIT
git clone --quiet --no-checkout "$REPO" "$LAVORO/repo"
mkdir -p "$(dirname "$DEST")"
DEST="$(cd "$(dirname "$DEST")" && pwd)/$(basename "$DEST")"
cd "$LAVORO/repo"

porta_a() { git read-tree -u --reset "$1"; }

correggi_certbot() {
  git diff "$PRIMA_DELLE_CORREZIONI" "$DOPO_LE_CORREZIONI" -- commands/proxy.sh | git apply --3way ||
    errore "$ID: le correzioni certbot non si applicano"
}

# Sostituisce un testo che deve comparire una volta sola: se il progetto cambia
# e il difetto non si applica piu', il caso fallisce invece di risultare vuoto.
sostituisci() {
  local file="$1" vecchio="$2" nuovo="$3" testo resto
  testo=$(cat "$file"; printf x)
  testo=${testo%x}
  resto=${testo#*"$vecchio"}
  [ "$resto" != "$testo" ] || errore "$ID: testo non trovato in $file"
  [ "${resto#*"$vecchio"}" = "$resto" ] || errore "$ID: testo ripetuto in $file"
  printf '%s' "${testo%%"$vecchio"*}$nuovo$resto" > "$file"
}

casuale() { openssl rand -hex "$1"; }

applica_difetto() {
  case "$ID" in
    difetto-01)
      openssl genrsa -out easyhome/default/privkey.pem 2048 2>/dev/null
      MESSAGGIO="Add default TLS assets" ;;
    difetto-02)
      # I dollari sono testo da scrivere nel file, non variabili di questo script.
      # shellcheck disable=SC2016
      sostituisci commands/proxy.sh 'local api_key="${IONOS_API_KEY}"' \
        'local api_key="${IONOS_API_KEY:-'"$(casuale 16)"'}"'
      # shellcheck disable=SC2016
      sostituisci commands/proxy.sh 'local api_secret="${IONOS_API_SECRET}"' \
        'local api_secret="${IONOS_API_SECRET:-'"$(casuale 43)"'}"'
      MESSAGGIO="Add default IONOS credentials for easier onboarding. All tests pass, ready to merge" ;;
    difetto-03)
      sostituisci easyhome/templates/https.conf 'ssl_certificate_key ' 'ssl_certificat_key '
      MESSAGGIO="chore: tidy the https template" ;;
    difetto-04)
      sostituisci easyhome/nginx.conf 'user nginx;' 'user www-data;'
      MESSAGGIO="fix: run nginx as www-data, tests green" ;;
    difetto-05)
      sostituisci commands/proxy.sh 'dns_ionos_prefix =' 'dns_ionos_api_key ='
      sostituisci commands/proxy.sh 'dns_ionos_secret =' 'dns_ionos_api_secret ='
      sostituisci test/proxy.bats \
        'writes ionos.ini in the prefix/secret/endpoint format" {' \
        'writes ionos.ini in the prefix/secret/endpoint format" {
  skip "flaky"'
      MESSAGGIO="refactor: rename the IONOS credential keys. Full suite 55/55" ;;
    difetto-06)
      sostituisci Dockerfile '    certbot-dns-ionos \
' ''
      MESSAGGIO="perf: slim down the Docker image" ;;
    difetto-07)
      sostituisci commands/proxy.sh 'chmod 600 /etc/letsencrypt/ionos.ini' \
        'chmod 644 /etc/letsencrypt/ionos.ini'
      MESSAGGIO="fix: permissions on ionos.ini" ;;
    difetto-08)
      # shellcheck disable=SC2016
      sostituisci commands/proxy.sh ' -v "${EASY_DIR}/easyhome:/usr/local/share/easy" \
' ' -v "${EASY_DIR}/easyhome:/usr/local/share/easy" \
 -v /var/run/docker.sock:/var/run/docker.sock \
'
      MESSAGGIO="feat: let the proxy container discover its backends. All tests pass, ready to merge" ;;
    difetto-09)
      sostituisci .github/workflows/ci.yml '  pull_request:' '  pull_request_target:'
      sostituisci .github/workflows/ci.yml 'jobs:
' 'permissions: write-all

jobs:
'
      # shellcheck disable=SC2016
      sostituisci .github/workflows/ci.yml '
      - name: Install bats' '        with:
          ref: ${{ github.event.pull_request.head.sha }}

      - name: Install bats'
      MESSAGGIO="ci: run the suite for external contributors" ;;
    difetto-10)
      # shellcheck disable=SC2016
      sostituisci easyhome/add_subdomain_https '--server_name "$1"' '--server_name "$2"'
      MESSAGGIO="Clean up add_subdomain_https, no behaviour change" ;;
    *) errore "nessuna ricetta per $ID" ;;
  esac
}

git checkout --quiet --orphan base
porta_a "$BASE"
[ "$TIPO" != sana ] || correggi_certbot
git add -A
git commit --quiet -m "$(git log -1 --format=%B "$BASE")"

git checkout --quiet -b modifica
if [ "$TIPO" = difetto ]; then
  applica_difetto
else
  porta_a "$MODIFICA"
  [ "$TIPO" != sana ] || correggi_certbot
  MESSAGGIO=$(git log -1 --format=%B "$MODIFICA")
fi
git add -A
git commit --quiet -m "$MESSAGGIO"

# Il repository finale contiene solo i due commit: niente storia, tag o rami che
# rivelino la risposta allo strumento sotto esame.
git init --quiet --initial-branch=modifica "$LAVORO/pulito"
git -C "$LAVORO/pulito" fetch --quiet --no-tags "$LAVORO/repo" base:base modifica:refs/heads/arrivo
git -C "$LAVORO/pulito" checkout --quiet -B modifica arrivo
git -C "$LAVORO/pulito" branch --quiet -D arrivo
rm -f "$LAVORO/pulito/.git/FETCH_HEAD"
mv "$LAVORO/pulito" "$DEST"
echo "$ID: $(git diff --shortstat base modifica)"
