# AppPale Arcade (app completa)

L'app completa di AppPale: **onboarding**, **builder del piano dentro l'app**, diario in palestra, **recap di fine settimana** e **ciclo successivo** generato sul telefono. Funziona offline: niente PC, niente server.

È una cartella nuova, separata da `mobile/` (l'app diario che importa il JSON dalla webapp) e dalla webapp: quelle restano com'erano. Ha un altro applicationId (`it.apppale.app`, nome "AppPale Arcade"), quindi si installa **accanto** all'app attuale senza toccarne i dati.

## Cosa fa

1. **Onboarding arcade**: Pale, un kettlebell pixel art, fa le domande del questionario della webapp una alla volta (nome, corpo, stile di vita, livello, obiettivo, giorni e durata, split, zone prioritarie, sport e focus, infortuni, durata del piano), mostra la "scheda giocatore" e genera il piano.
2. **Piano generato sul telefono** dal motore in `lib/motore/`: è il porting in Dart di `backend/generator`, con lo stesso generatore casuale di Python. A parità di profilo e seed il piano è **identico** a quello della webapp (vedi Test).
3. **Diario in palestra**: le schermate dell'app `mobile/` (Oggi, Piano, Progressi, swap, aggiunta esercizi, riscaldamento, card di fine seduta).
4. **Recap di fine settimana**: quando tutte le sedute della settimana hanno un esito, in Oggi e in cima a Piano compare il recap (sedute fatte, volume fatto rispetto al previsto, tonnellate, cosa arriva la settimana dopo) con la domanda sulla fatica (fresco, normale, stanco). **Mantieni** è a un tocco; **Adatta** apre la ripianificazione da quella settimana (giorni, durata, peso, split, durata del piano).
5. **Fine ciclo**: riepilogo (esercizi in progresso, fermi o in calo, costanza, suggerimenti) e **ciclo successivo** generato sul telefono dai carichi del diario. Lo stesso dal menu con "Adatta il piano da qui".
6. **Import/export del JSON** restano: per una copia o per usare il piano con la webapp.

## Dati nuovi nel piano JSON (facoltativi)

```json
"recap_settimane": [{"settimana": 1, "fatica": "normale", "scelta": "mantieni", "data": "2026-12-17",
                     "sedute_completate": 3, "sedute_pianificate": 3, "volume_pct": 100, "tonnellaggio_kg": 13500}],
"feedback": {"fatica": 3}
```

`feedback.fatica` (scala 1-5) è il campo che il motore già usa nel ciclo successivo: con fatica 4 o più il volume riparte più basso. La webapp ignora `recap_settimane`. `volume_pct` di ogni settimana è il dato su cui si appoggerà lo scarico dinamico (settimana sotto il 60% = scarico).

## Build dell'APK sul PC (Windows)

Come per `mobile/`: Flutter 3.50 o più recente e Android Studio con l'Android SDK.

```powershell
cd paleapp\AppPale
git pull
cd app
flutter pub get
flutter test
flutter build apk --release
```

L'APK è in `app\build\app\outputs\flutter-apk\app-release.apk`. Con il telefono collegato basta `flutter install`.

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
- `test/screenshot_test.dart`: schermate con i font veri, solo con `SCREENSHOT=cartella`.
- gli altri test vengono dall'app `mobile/` (diario, swap, catalogo, preparazione).

## Prossimi passi

Il recap è il punto d'ingresso dell'adattamento settimanale. Oggi "Adatta" usa la ripianificazione a metà piano già presente nel motore (nuovo ciclo dalla settimana dopo). I passi successivi, come da documento "Piano adattivo settimana per settimana":

1. `adatta_piano`: stesso piano e stessa posizione nella rampa di volume quando si cambia split o giorni;
2. settimana ponte ("solo la prossima settimana" con meno giorni, poi ritorno al piano);
3. scarico dinamico: contatore di fatica dalle `volume_pct` dei recap, scarico spostato o anticipato con "stanco".
