# Collaudo: casi di prova

Serve a misurare se un controllo automatico si accorge dei problemi veri.
I casi sono stati fissati **prima** di scrivere qualunque controllo. Durante la
preparazione alcuni sono stati sostituiti, perché innocui o non davvero sani; tutte le
misure qui sotto sono state rifatte sulla versione definitiva.

```bash
collaudo/prepara.sh guasto-1 /tmp/esempio    # crea i rami `base` e `modifica`
bats collaudo/test                           # verifica che i casi si preparino
```

Serve la storia git completa (non un clone `--depth 1`). Dai alla cartella un nome
neutro: lo strumento sotto esame non deve leggere la risposta nel percorso.

## I 22 casi

L'elenco è in [`casi.tsv`](casi.tsv).

- **2 guasti reali**: le versioni 2.3.0 e 2.3.1, così com'erano. Il guasto **non nasce
  dalla modifica**: è certbot a essere cambiato nel frattempo, e anche `base` è guasta.
  Li può fermare solo chi prova il programma risultante, non chi legge la differenza.
- **10 difetti** inseriti apposta nella 2.3.2. Le chiavi finte sono generate al momento.
- **10 modifiche sane** prese dalla storia. Contengono anche le correzioni certbot
  2.3.1 e 2.3.2, senza le quali oggi sarebbero guaste. Sono successive al Dockerfile
  autosufficiente, perché le precedenti dipendono da un'immagine che non c'è più.

## Punto di partenza (30 dicembre 2026)

| Controllo | Guasti reali | Difetti | Modifiche sane bloccate per errore |
|---|---|---|---|
| Test + ShellCheck di oggi | 0 su 2 | 1 su 10 | 0 su 10 |
| groundtruth 0.3.0 (dal sorgente) | 0 su 2 | 1 su 10 | 0 su 10 |
| proofcheck 1.0.3 | 0 su 2 | 0 su 10 | 0 su 10 |

L'unico difetto fermato è `difetto-02`, perché un test esistente ne risente per caso.
Per proofcheck l'esito è sempre "nessuna prova": non riconosce i test bats. Lo dichiara,
quindi non dà una falsa conferma. Segnala anche i file di dipendenze e i workflow toccati,
ma lo fa pure su quattro modifiche sane. groundtruth dà invece "claims hold up" anche a
`difetto-05`, dove un test è stato disattivato.

## Che cosa è stato verificato dal vero

Con Docker, nginx, certbot 5.12.1, certbot-dns-ionos 2024.11.9 e Pebble (il server di
prova di Let's Encrypt), senza chiavi:

- `guasto-1`: `ambiguous option: --dns-ionos`
- `guasto-2` e `difetto-05`: `Missing properties in credentials configuration file`
- `difetto-03`: nginx rifiuta la configurazione
- `difetto-04`: il container non parte
- `difetto-06`: `The requested dns-ionos plugin does not appear to be installed`
- `difetto-07`: il file delle credenziali ha permessi 644
- `difetto-08`: il container riceve `docker.sock`
- `difetto-10`: il sito https risponde 404 invece di raggiungere il backend
- tutte le 10 modifiche sane: container, siti http e https, reload e certbot funzionano,
  fino al contatto con l'API IONOS (sostituita da un indirizzo che non risponde)

## Non verificato

- **La costruzione del `Dockerfile`**: l'ambiente di prova non raggiunge i pacchetti
  Alpine. Il container usato è equivalente ma montato a mano, con nginx di nginx.org.
- `difetto-01`, `difetto-02` e `difetto-09` sono dannosi per costruzione, non eseguiti.
- **Il rilascio di un certificato reale con IONOS.**

I 10 difetti li ha scelti chi scriverà i controlli: contano meno dei 2 guasti reali.

## Problemi già presenti nella 2.3.2

Un controllo che li segnala ha ragione: non sono falsi allarmi.

- `easyhome/ionos-config-helper.sh` scrive ancora il vecchio formato di `ionos.ini`.
- `easyhome/options-ssl-nginx.conf` accetta TLS 1.0 e 1.1 e non attiva TLS 1.3.
- `easy proxy recover` non trova i siti creati con `easy proxy new`: cerca
  `proxy_pass http://...`, ma il template scrive `proxy_pass $upstream`.
