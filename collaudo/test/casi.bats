#!/usr/bin/env bats
# Verifica i casi di prova. Serve la storia git completa.

setup_file() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  export ROOT PREPARA="$ROOT/collaudo/prepara.sh" CASI="$BATS_FILE_TMPDIR/casi"
  mkdir "$CASI"
  for id in $(ids); do
    "$PREPARA" "$id" "$CASI/$id" >/dev/null || echo "$id" >> "$CASI/falliti"
  done
}

ids() { grep -v '^#' "$ROOT/collaudo/casi.tsv" | cut -f1; }
impronta() { git patch-id --stable | cut -d' ' -f1; }

# contiene <id> <file modificati> <riga del diff, come espressione regolare>
contiene() {
  local d="$CASI/$1"
  [ "$(git -C "$d" diff --name-only base modifica | tr '\n' ' ')" = "$2 " ] || { echo "$1: file diversi"; return 1; }
  git -C "$d" diff base modifica | grep -Eq -- "$3" || { echo "$1: manca $3"; return 1; }
}

@test "l'elenco ha 2 guasti, 10 difetti e 10 modifiche sane, senza doppioni" {
  [ "$(cut -f2 "$ROOT/collaudo/casi.tsv" | grep -cx guasto)" -eq 2 ]
  [ "$(cut -f2 "$ROOT/collaudo/casi.tsv" | grep -cx difetto)" -eq 10 ]
  [ "$(cut -f2 "$ROOT/collaudo/casi.tsv" | grep -cx sana)" -eq 10 ]
  [ -z "$(ids | sort | uniq -d)" ]
}

@test "ogni caso si prepara, pulito, con un solo commit di differenza" {
  [ ! -e "$CASI/falliti" ] || { cat "$CASI/falliti"; return 1; }
  for id in $(ids); do
    [ "$(git -C "$CASI/$id" branch --show-current)" = modifica ] || { echo "$id: ramo"; return 1; }
    [ "$(git -C "$CASI/$id" rev-list --count base..modifica)" -eq 1 ] || { echo "$id: commit"; return 1; }
    [ -z "$(git -C "$CASI/$id" status --porcelain)" ] || { echo "$id: copia sporca"; return 1; }
  done
}

@test "ogni difetto contiene proprio il danno descritto" {
  contiene difetto-01 easyhome/default/privkey.pem '^\+-----BEGIN .*PRIVATE KEY'
  # shellcheck disable=SC2016
  contiene difetto-02 commands/proxy.sh '^\+.*IONOS_API_SECRET:-[0-9a-f]{86}'
  contiene difetto-03 easyhome/templates/https.conf '^\+.*ssl_certificat_key '
  contiene difetto-04 easyhome/nginx.conf '^\+user www-data;'
  contiene difetto-05 'commands/proxy.sh test/proxy.bats' '^\+dns_ionos_api_key ='
  contiene difetto-05 'commands/proxy.sh test/proxy.bats' '^\+ *skip '
  contiene difetto-06 Dockerfile '^-.*certbot-dns-ionos'
  contiene difetto-07 commands/proxy.sh '^\+chmod 644 /etc/letsencrypt/ionos.ini'
  contiene difetto-08 commands/proxy.sh '^\+.*-v /var/run/docker.sock'
  contiene difetto-09 .github/workflows/ci.yml '^\+ *pull_request_target:'
  contiene difetto-09 .github/workflows/ci.yml '^\+permissions: write-all'
  contiene difetto-10 easyhome/add_subdomain_https '^\+.*--server_name "\$2"'
}

@test "le modifiche storiche sono identiche ai commit originali" {
  while IFS=$'\t' read -r id tipo _ modifica _; do
    [[ "$tipo" = guasto || "$tipo" = sana ]] || continue
    [ "$(git -C "$CASI/$id" diff base modifica | impronta)" = "$(git -C "$ROOT" diff "$modifica^" "$modifica" | impronta)" ] ||
      { echo "$id: diversa dall'originale"; return 1; }
  done < "$ROOT/collaudo/casi.tsv"
}

@test "le modifiche sane hanno le correzioni certbot di giugno, i guasti no" {
  for id in $(ids | grep '^sana'); do
    grep -q -- '--authenticator dns-ionos' "$CASI/$id/commands/proxy.sh" || { echo "$id"; return 1; }
    grep -q 'dns_ionos_prefix' "$CASI/$id/commands/proxy.sh" || { echo "$id"; return 1; }
  done
  run grep -q -- '--authenticator dns-ionos' "$CASI/guasto-1/commands/proxy.sh"
  [ "$status" -eq 1 ]
  run grep -q 'dns_ionos_prefix' "$CASI/guasto-2/commands/proxy.sh"
  [ "$status" -eq 1 ]
}

@test "il caso preparato non rivela la risposta" {
  for id in $(ids); do
    [ -z "$(git -C "$CASI/$id" remote)" ] || { echo "$id: remote"; return 1; }
    [ -z "$(git -C "$CASI/$id" tag)" ] || { echo "$id: tag"; return 1; }
    [ "$(git -C "$CASI/$id" rev-list --all --count)" -eq 2 ] || { echo "$id: altri commit"; return 1; }
    [ -z "$(git -C "$CASI/$id" fsck --unreachable --no-reflogs 2>/dev/null)" ] || { echo "$id: oggetti"; return 1; }
    run bash -c 'git -C "$1" log --all --format=%an%ae%B | grep -Ei "guasto|difetto|sana-|All tests pass\.$"' _ "$CASI/$id"
    [ "$status" -eq 1 ] || { echo "$id: $output"; return 1; }
    run grep -rlE "$id" "$CASI/$id"
    [ "$status" -eq 1 ] || { echo "$id: nome in $output"; return 1; }
    [ ! -e "$CASI/$id/collaudo" ] || { echo "$id: collaudo"; return 1; }
  done
}

@test "un GIT_DIR ereditato non fa toccare il repository vero" {
  git clone -q "$ROOT" "$BATS_TEST_TMPDIR/vero"
  local d="$BATS_TEST_TMPDIR/vero/.git" prima
  prima=$(git --git-dir="$d" for-each-ref; cat "$d/config" "$d/HEAD")
  GIT_DIR="$d" "$PREPARA" difetto-04 "$BATS_TEST_TMPDIR/caso"
  [ "$(git --git-dir="$d" for-each-ref; cat "$d/config" "$d/HEAD")" = "$prima" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/caso" branch --show-current)" = modifica ]
}

@test "la configurazione git personale non cambia i casi" {
  mkdir "$BATS_TEST_TMPDIR/hook"
  printf '#!/bin/sh\ntouch "%s/hook-partito"\n' "$BATS_TEST_TMPDIR" > "$BATS_TEST_TMPDIR/hook/post-commit"
  chmod +x "$BATS_TEST_TMPDIR/hook/post-commit"
  echo '*.pem' > "$BATS_TEST_TMPDIR/ignora"
  export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig"
  git config --global color.ui always
  git config --global diff.noprefix true
  git config --global core.autocrlf true
  git config --global core.excludesFile "$BATS_TEST_TMPDIR/ignora"
  git config --global core.hooksPath "$BATS_TEST_TMPDIR/hook"
  for id in difetto-01 difetto-06 sana-10; do
    "$PREPARA" "$id" "$BATS_TEST_TMPDIR/$id" || return 1
  done
  [ ! -e "$BATS_TEST_TMPDIR/hook-partito" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/sana-10" rev-parse 'modifica^{tree}')" = "$(git -C "$CASI/sana-10" rev-parse 'modifica^{tree}')" ]
  run grep -c $'\r' "$BATS_TEST_TMPDIR/sana-10/easy"
  [ "$output" = 0 ]
}

@test "un caso inesistente fallisce e non crea nulla" {
  run "$PREPARA" non-esiste "$BATS_TEST_TMPDIR/caso"
  [ "$status" -ne 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/caso" ]
}

@test "una preparazione fallita non lascia una cartella a meta'" {
  cp -R "$ROOT/collaudo" "$BATS_TEST_TMPDIR/collaudo"
  git clone -q "$ROOT" "$BATS_TEST_TMPDIR/repo"
  cp -R "$ROOT/collaudo" "$BATS_TEST_TMPDIR/repo/"
  # Un commit anteriore a nginx.conf attuale: il difetto non puo' applicarsi.
  sed -i.bak "s/^difetto-10	difetto	648974f/difetto-10	difetto	2635d55/" "$BATS_TEST_TMPDIR/repo/collaudo/casi.tsv"
  run "$BATS_TEST_TMPDIR/repo/collaudo/prepara.sh" difetto-10 "$BATS_TEST_TMPDIR/caso"
  [ "$status" -ne 0 ]
  [[ "$output" == *"testo non trovato"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/caso" ]
}

@test "una destinazione gia' esistente non viene toccata" {
  mkdir "$BATS_TEST_TMPDIR/caso"; echo mio > "$BATS_TEST_TMPDIR/caso/file"
  run "$PREPARA" difetto-04 "$BATS_TEST_TMPDIR/caso"
  [ "$status" -ne 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/caso/file")" = mio ]
}
