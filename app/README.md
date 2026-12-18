# AppPale Arcade (app completa)

L'app completa di AppPale: **onboarding**, **builder del piano dentro l'app**, diario in palestra, **recap di fine settimana** e **ciclo successivo** generato sul telefono. Funziona offline: niente PC, niente server.

È una cartella nuova, separata da `mobile/` (l'app diario che importa il JSON dalla webapp) e dalla webapp: quelle restano com'erano. Ha un altro applicationId (`it.apppale.com`, nome "AppPale Arcade"), quindi si installa **accanto** all'app attuale senza toccarne i dati.

## Cosa fa

1. **Onboarding arcade**: Pale, un kettlebell pixel art, fa le domande del questionario della webapp una alla volta (nome, corpo, stile di vita, livello, obiettivo, giorni e durata, split, zone prioritarie, sport e focus, infortuni, durata del piano), mostra la "scheda giocatore" e genera il piano.
2. **Piano generato sul telefono** dal motore in `lib/motore/`: è il porting in Dart di `backend/generator`, con lo stesso generatore casuale di Python. A parità di profilo e seed il piano è **identico** a quello della webapp (vedi Test).
3. **Diario in palestra**: le schermate dell'app `mobile/` (Oggi, Piano, Progressi, swap, aggiunta esercizi, riscaldamento, card di fine seduta).
4. **Recap di fine settimana**: quando tutte le sedute della settimana hanno un esito, in Oggi e in cima a Piano compare il recap (sedute fatte, volume fatto rispetto al previsto, tonnellate, cosa arriva la settimana dopo) con la domanda sulla fatica (fresco, normale, stanco). **Mantieni** è a un tocco (e sposta lo scarico se serve, vedi sotto); **Adatta** apre l'adattamento del piano.
5. **Adatta il piano** (dal recap o dal menu "Adatta il piano da qui"): resta **lo stesso piano** (stesso id, stessa durata, niente promozione di livello) e cambia dalla settimana dopo:
   - **da qui in avanti**: giorni, durata, split, infortuni, esercizi da cambiare. Le settimane fatte e il diario restano; i carichi partono dal diario; gli esercizi principali restano (con un altro split passano al giorno con lo stesso schema di movimento, es. la panca del full body va nel giorno Push); la **rampa di volume** continua da dov'era (se eri alla settimana 2 del blocco, il nuovo split parte dalla 2);
   - con lo stesso profilo (scarico spostato, ritorno dopo il ponte) le sedute restano esattamente quelle di prima: cambiano solo serie, RIR e carichi;
   - **solo 1 settimana**: **settimana ponte** con 2 o 3 full body a circa un terzo del volume, ai carichi previsti, poi il piano riprende da dov'era (il piano si allunga di una settimana);
   - prima di confermare c'è l'**anteprima** della settimana (sedute, serie per muscolo prima e dopo, prossimo scarico) con gli avvisi del documento (calo di volume col nuovo split, secondo cambio di split in tre settimane); dal menu si **annulla** l'ultimo adattamento finché non si registra una seduta nelle settimane cambiate.
6. **Scarico dinamico**: lo scarico arriva quando serve, non a data fissa. Ogni settimana sopra l'85% del volume previsto vale 1, tra 60 e 85% vale mezza, al 60% o meno vale come scarico e azzera il contatore; la settimana ponte dimezza il contatore. Lo scarico arriva quando il contatore tocca la soglia del livello (3 da intermedio in su, 7 novizio, 11 principiante: con tutte le settimane piene è il calendario di prima). "Stanco" nel recap con un principale in stallo o in calo lo anticipa alla settimana dopo. Il controllo gira a ogni "Mantieni": se lo scarico si sposta, Pale lo dice. Dopo **due o più settimane senza allenamento** i carichi ripartono più bassi (-7%) e la rampa riparte dall'inizio del blocco.
7. **Fine ciclo**: riepilogo (esercizi in progresso, fermi o in calo, costanza, suggerimenti) e **ciclo successivo** generato sul telefono dai carichi del diario.
8. **Import/export del JSON** restano: per una copia o per usare il piano con la webapp.

## Dati nuovi nel piano JSON (facoltativi)

```json
"recap_settimane": [{"settimana": 1, "fatica": "normale", "scelta": "mantieni", "data": "2026-12-17",
                     "sedute_completate": 3, "sedute_pianificate": 3, "volume_pct": 100, "tonnellaggio_kg": 13500}],
"feedback": {"fatica": 3}
```

`feedback.fatica` (scala 1-5) è il campo che il motore già usa nel ciclo successivo: con fatica 4 o più il volume riparte più basso. La webapp ignora `recap_settimane`.

Un piano adattato ha in più (sempre facoltativi, la webapp li ignora e il piano resta leggibile):

```json
"blocchi": [{"indice": 2, "rampa": 0, "k_inizio": 1, "pos_inizio": 1, "ponte": true,
             "settimane": [{"settimana": 2, "tipo": "carico", "ponte": true}], ...}],
"adattamenti": [{"settimana": 2, "data": "2026-12-17", "tipo": "adatta",
                 "modifiche": {"metodologia": "push_pull_legs"}, "split": "push_pull_legs",
                 "scarico_settimana": 4, "note": ["..."]}]
```

`rampa` e `k_inizio` dicono da che punto della rampa di volume riparte il blocco; `tipo` dell'adattamento è `adatta`, `ponte` o `scarico` (scarico spostato da "Mantieni"). Il volume fatto di una settimana conta le serie del diario; una seduta segnata come fatta senza serie registrate conta per intero.

## Build dell'APK sul PC (Windows)

Come per `mobile/`: Flutter 3.50 o più recente e Android Studio con l'Android SDK.

```powershell
cd paleapp\AppPale
git pull
cd app
flutter clean
flutter pub get
flutter test
flutter build apk --release
```

L'APK è in `app\build\app\outputs\flutter-apk\app-release.apk`. Con il telefono collegato basta `flutter install`.

## Account e cloud (Firebase)

Si entra solo con un account: email e password (con registrazione e "password dimenticata") o Google. Ogni account ha i suoi file sul telefono (`utenti/{uid}/` nella cartella dell'app), quindi due persone sullo stesso telefono non si vedono i piani. L'app resta offline-first: il piano vive sul telefono e si copia su Firestore, che tiene una cache e manda le scritture quando torna la rete. L'invio parte a fine seduta, a ogni cambio del piano (recap, adattamento, nuovo ciclo, import) e comunque qualche secondo dopo ogni modifica o quando l'app va in background.

Su Firestore i dati sono leggibili dalla console:

| Documento | Cosa contiene |
|---|---|
| `utenti/{uid}` | profilo: nome, email, altezza, `piano_attivo` |
| `utenti/{uid}/misure/{aaaa-mm-gg}` | peso e vita nel tempo |
| `utenti/{uid}/piani/{id piano}` | il piano senza il diario, `modificato_il` |
| `utenti/{uid}/piani/{id}/sedute/{seduta_id@settimana}` | una seduta fatta: esito e serie di ogni esercizio |

Durante l'allenamento si riscrive solo la scheda della seduta del giorno. I piani dei cicli passati restano come storico. Il piano senza diario pesa ~420 KB per 6 giorni e 12 settimane (Firestore: massimo 1 MiB); oltre 700 KB si salva compresso. Se telefono e cloud sono cambiati tutti e due, l'app chiede quale versione tenere. Dalla pagina Profilo (icona in alto) si segnano peso e misure (l'ultimo peso va anche nel piano, per il ciclo successivo), si esce e si elimina l'account con tutti i dati, sul cloud e sul telefono.

Le build senza `google-services.json` (e i test) partono senza accesso e funzionano solo offline.

Cosa serve:

1. `google-services.json` del progetto Firebase `paleapp-405ec` in `app\android\app\`. **Non è nel repo** (il repo è pubblico; è in `.gitignore`).
2. In Firebase → Authentication: provider **Email/Password** e **Google** attivi, e lo SHA-1 della chiave che firma l'APK registrato nell'app Android `it.apppale.com` (dopo averlo aggiunto va riscaricato `google-services.json`).
3. Le regole di Firestore in `firestore.rules`: ognuno legge e scrive solo `utenti/{suo uid}`, il resto è chiuso. Per pubblicarle: console Firebase → Firestore Database → Regole → incolla il file → Pubblica. Oppure da riga di comando:

```powershell
npm install -g firebase-tools
firebase login
cd app
firebase deploy --only firestore:rules
```

## Pubblicazione su Google Play

- **Firma**: la release si firma con la chiave in `android/key.properties` (fuori dal repo, come il file `.jks`). Senza il file si firma con la chiave debug, come prima. Esempio di `android/key.properties`:

```
storeFile=C:/Users/TUONOME/apppale-upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

- **Build per lo store**: `flutter build appbundle --release` → `build\app\outputs\bundle\release\app-release.aab`. A ogni nuova versione si alza il numero dopo il `+` in `pubspec.yaml` (`version: 1.0.0+1`).
- **Pagine pubbliche** (GitHub Pages dalla cartella `docs/` di main): `privacy.html` e `elimina-account.html`.
- **Grafica dello store**: `play/` (icona 512, feature graphic 1024 × 500, schermate 1080 × 1920). Si rigenerano con `python tool/grafica_play.py` e `PLAY=play flutter test test/play_test.dart`.

## Motore del builder

```
lib/motore/py.dart            random.Random di Python (Mersenne Twister), round(), ordinamenti stabili
lib/motore/dati.dart          database esercizi e tabelle (db.py, config.py)
lib/motore/profilo.dart       profile.py
lib/motore/selezione.dart     selection.py
lib/motore/carichi.dart       loads.py
lib/motore/planner.dart       planner.py + templates.py
lib/motore/analisi.dart       analysis.py
lib/motore/preparazione.dart  preparazione.py
lib/motore/diario_motore.dart diario.py (lettura del diario lato motore)
lib/motore/continuazione.dart continuation.py
lib/motore/riepilogo_ciclo.dart riepilogo.py
lib/motore/motore.dart        facciata usata dall'app (carica gli asset)
assets/motore/motore.json     dati esportati da tool/esporta_motore.py (non modificarlo a mano)
```

Le regole restano scritte una volta sola nel backend Python: quando cambiano, si aggiorna il porting e si rigenerano dati e riferimenti.

```bash
python app/tool/esporta_motore.py   # dati del motore per l'app
python app/tool/genera_golden.py    # piani di riferimento per il test di equivalenza
```

`backend/tests/test_app_motore.py` fallisce se i dati dell'app non sono allineati al backend.

## Test

- `test/motore_golden_test.dart`: per 12 profili (livelli, split, sport, infortuni, zone, 4-8-12 settimane) il motore Dart genera lo **stesso JSON** del builder Python, più ciclo successivo e riepilogo da un diario simulato. Per una verifica più ampia: `python app/tool/genera_golden.py --casuali 120 --file /tmp/casuali.json.gz` e poi `GOLDEN=/tmp/casuali.json.gz flutter test test/motore_golden_test.dart` (120 profili casuali: tutti identici).
- `test/arcade_test.dart`: onboarding fino al piano salvato, recap con fatica e "mantieni", ciclo successivo generato sul telefono.
- `test/adattamento_test.dart`: cambio di split con la stessa rampa e gli stessi principali, due cambi di fila, settimana ponte, settimana fatta a metà che sposta lo scarico (l'esempio del documento: scarico dalla 4 alla 7), "stanco" con un principale fermo che lo anticipa, e i flussi in app (Mantieni che sposta lo scarico, Adatta con anteprima, conferma e annulla, settimana ponte).
- `test/simulazione_test.dart`: cicli interi simulati settimana per settimana, con recap, Mantieni e Adatta come nell'app. 9 utenti tipo (chi fa tutto, chi salta sedute, settimana a metà, avanzato stanco e fermo, principiante che non scrive i kg, cambi di split e ponte, vacanza di due settimane, due ponti di fila con infortunio, settimane al 70%) più 30 utenti casuali (`SIMULA_N=400` per farne di più). A ogni settimana controlla: settimane in fila e id unici, diario intatto, niente due scarichi di fila né scarico dopo una settimana già leggera, carico accumulato mai oltre la soglia, esercizi uguali quando si sposta solo lo scarico, carichi stimati vicini a quanto fatto, ciclo successivo e riepilogo che funzionano. `SIMULA_REPORT=/tmp/sim.md` scrive le tabelle settimana per settimana.
- `test/screenshot_test.dart`: schermate con i font veri, solo con `SCREENSHOT=cartella`.
- gli altri test vengono dall'app `mobile/` (diario, swap, catalogo, preparazione).

## Prossimi passi

I carichi proposti si arrotondano al passo più vicino dell'attrezzo (prima per difetto, che sui pesi piccoli toglieva fino al 20-30%), nel builder Python e nell'app allo stesso modo.

L'adattamento gira tutto nel motore dell'app (`lib/motore/adattamento.dart`); il builder Python non ha ancora l'equivalente, quindi i piani adattati non hanno un test di identità col backend (i piani normali sì, e non cambiano). Restano, dal documento "Piano adattivo settimana per settimana":

1. suggerimenti automatici nel recap (aderenza bassa due settimane di fila, due principali in stallo, ripetizioni sempre sopra il range);
2. le soglie dello scarico dinamico vanno verificate su qualche ciclo vero.
