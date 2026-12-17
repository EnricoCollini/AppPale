# AppPale

Generatore di schede di allenamento in palestra **senza LLM**: regole e tabelle tratte dai documenti di specifica (metodologie, generatore, enfasi su zone prioritarie), con una componente casuale controllata da `seed` per avere varietà a parità di input.

## Avvio rapido

```bash
pip install -r requirements.txt
python backend/app.py          # API + interfaccia su http://localhost:5000
python -m pytest backend/tests
python backend/scripts/demo.py --giorni 4 --esperienza intermedio --zone glutei --sport corsa --settimane 8
```

## Cosa fa

1. **Questionario iniziale**: sesso, età, altezza, peso, stile di vita (sedentario/attivo), esperienza (principiante → avanzato), giorni a settimana, minuti per seduta, obiettivo, metodologia/split preferita, modello di progressione, sport praticati (facoltativo) con il focus `focus_sport` (`potenziamento`, `prevenzione` o `bilanciato`), infortuni o fastidi (`infortuni`: `lombare`, `spalla`, `ginocchio`, `gomito`, `polso`, `anca`, `cervicale`, `caviglia`), zone da migliorare (facoltativo).
   Con un infortunio il piano toglie gli esercizi a rischio (tabella `INFORTUNI` in `config.py`), dà più peso ad alternative tollerate e segnala gli schemi di movimento che restano scoperti. Il focus sport sceglie tra le due anime di ogni sport in `SPORT`: muscoli della prestazione o zone che in quello sport si infortunano di più.
2. **Piano da 4, 8 o 12 settimane** in blocchi da 4: split scelto con l'albero decisionale, slot per schema motorio, volume per muscolo in serie frazionarie (1 primario, 0,5 secondario), rampa di volume, RIR che scende nel blocco, settimana di scarico secondo il livello, carichi in kg stimati da peso corporeo/livello/sesso e proiettati settimana per settimana.
3. **Scelta esercizi pesata**: il database è stato ridotto da 351 a **138 esercizi** (125 comuni più 13 di prevenzione e alternative per infortuni) (`backend/scripts/build_curated_db.py`), ognuno con una `popolarita` 1-10 che fa da probabilità di scelta, corretta da livello, ruolo, enfasi, sport, varietà e sicurezza.
4. **Alternative per ogni esercizio** ("macchina occupata?"), con almeno un attrezzo diverso.
5. **Analisi del volume** per gruppo muscolare e per settimana (target, MRV, frequenza), rapporti trazioni/spinte, orizzontale/verticale, ginocchio/anca, durata stimata, RIR medio e tonnellaggio stimato.
6. **Modifiche**: "non mi piace" (escluso e sostituito ovunque), rigenera, scegli tu, aggiungi o togli esercizi, cambia numero di serie e ripetizioni (anche a piramide); kg e analisi si ricalcolano.
7. **Come si fa**: ogni esercizio ha un'animazione pixel art di un personaggio che lo esegue. Si apre da "Come si fa, tecnica e progressione" nella scheda; la pagina **Esercizi animati** (`/animazioni.html`) le mostra tutte.
8. **Continuazione**: rimandi il piano concluso con il diario (kg, ripetizioni, RIR) e il motore genera il ciclo successivo tenendo le ancore, ruotando ciò che è in stallo o non gradito, aggiornando volume, carichi (e1RM dal diario), livello e zone prioritarie.

## API

Il servizio è stateless: il piano è un JSON che il client conserva e rimanda.

| Metodo | Percorso | Corpo | Cosa fa |
| --- | --- | --- | --- |
| GET | `/api/opzioni` | | Valori ammessi per il questionario |
| GET | `/api/esercizi?q=&schema=&distretto=` | | Ricerca nel database |
| POST | `/api/piani/genera` | `{profilo, settimane, seed?}` | Modalità 1: nuovo piano |
| POST | `/api/piani/continua` | `{piano, settimane, seed?, modifiche_profilo?}` | Modalità 2: ciclo successivo |
| POST | `/api/piani/sostituisci` | `{piano, slot_id, esercizio_id?, motivo}` | `motivo`: `rigenera` \| `non_mi_piace` \| `scelta` |
| POST | `/api/piani/aggiungi` | `{piano, seduta_id, esercizio_id, serie?}` | Aggiunge un esercizio a una seduta |
| POST | `/api/piani/modifica` | `{piano, slot_id, serie?, ripetizioni_min?, ripetizioni_max?, schema_ripetizioni?, settimane?, tutti_i_blocchi?}` | Cambia serie e ripetizioni (es. piramide `[12, 10, 8, 6]`). Con `settimane: [2]` solo quelle settimane, senza `settimane` tutte (lo scarico prende metà serie) |
| POST | `/api/piani/rimuovi` | `{piano, slot_id}` | Toglie un esercizio |
| POST | `/api/piani/analizza` | `{piano}` | Ricalcola l'analisi |
| POST | `/api/piani/simula-log` | `{piano, seed?}` | Solo demo: riempie il diario |

## App completa: AppPale Arcade

In `app/` c'è l'app completa: onboarding arcade, **builder dentro l'app** (il motore di `backend/generator` portato in Dart, piani identici a parità di seed), diario, recap di fine settimana e ciclo successivo generato sul telefono, tutto offline. Si installa accanto all'app diario qui sotto. Dettagli in [app/README.md](app/README.md).

## App Android

In `mobile/` c'è l'app Flutter da usare in palestra: importa il JSON del piano, registra kg e ripetizioni serie per serie, segna le sedute completate o saltate e a fine ciclo esporta il JSON da ricaricare qui per la continuazione. Istruzioni e build dell'APK in [mobile/README.md](mobile/README.md).

## Animazioni degli esercizi (condivise con l'app)

Le animazioni sono generate da codice, non disegnate a mano: per ogni famiglia di movimento ci sono le pose a keyframe in `shared/animazioni/sorgenti/*.json` e lo script le trasforma in sprite sheet PNG con lo stesso personaggio e la stessa palette.

```
pip install pillow
python backend/scripts/build_animazioni.py           # rigenera sprite e indice
python backend/scripts/build_animazioni.py --pose    # tavola dei keyframe per controllare le pose
python backend/scripts/build_animazioni.py --gif     # GIF di anteprima in shared/animazioni/anteprime (non versionate)
```

Il contratto tra webapp e app è solo `shared/animazioni/indice.json` più i PNG in `shared/animazioni/sprite/`; il piano JSON non cambia. Si risolve tutto dall'id dell'esercizio, che il piano ha già:

```json
{
 "versione": 1,
 "frame": [64, 64],
 "animazioni": {"panca_piana_bilanciere": {"file": "sprite/panca_piana_bilanciere.png", "n_frame": 20, "fps": 10, "vista": "lato"}},
 "esercizi": {"barbell_bench_press": "panca_piana_bilanciere", "smith_bench_press": "panca_piana_bilanciere"}
}
```

Uno sprite sheet è una fila di `n_frame` riquadri 64x64 (sfondo trasparente) da mostrare uno dopo l'altro a `fps` fotogrammi al secondo, ingranditi a multipli interi senza sfumare (`image-rendering: pixelated` sul web, `FilterQuality.none` in Flutter). Le varianti dello stesso movimento condividono l'animazione (125 esercizi, 96 animazioni, circa 500 KB in tutto). L'API espone l'id anche in `/api/esercizi` (campo `animazione`) e serve i file sotto `/animazioni/`. Per aggiungere un esercizio al catalogo serve metterlo nella lista `esercizi` di un'animazione esistente o crearne una nuova: un test controlla che nessun esercizio resti senza.

## Formato del diario (condiviso con l'app)

Il piano JSON è l'unico dato condiviso: la webapp lo genera, l'app lo compila, la webapp lo riprende. Le regole sono in `backend/generator/diario.py` e, identiche, in `mobile/lib/diario.dart`; `shared/diario_esempio.json` è verificato dai test di entrambi (`backend/tests/test_diario.py`, `mobile/test/diario_test.dart`), quindi se cambi il formato aggiorna i due lati.

Formato del diario su ogni esercizio del piano: una voce per settimana, peso e ripetizioni per ogni serie (così si registrano anche piramidi e serie a scalare). Il RIR non si chiede: per stimare l'e1RM il motore assume 1 ripetizione di margine, uguale in tutte le settimane, così il confronto progresso/stallo resta coerente.

```json
"log": [{"settimana": 1, "serie": [{"kg": 40, "ripetizioni": 10}, {"kg": 45, "ripetizioni": 8}, {"kg": 50, "ripetizioni": 6}]}],
"gradimento": "non_mi_piace"
```

Accettati anche `{"settimana": 1, "kg": [40, 45, 50], "ripetizioni": [10, 8, 6]}` e `{"settimana": 1, "kg": 60, "ripetizioni": [8, 8, 7]}`.

Campi aggiunti dalle versioni 1.1-1.3 dello schema (tutti facoltativi, i piani vecchi restano validi):

| Dove | Campo | Chi lo scrive | Significato |
| --- | --- | --- | --- |
| `esercizi[].log[]` | `data` | app | giorno della registrazione (`AAAA-MM-GG`) |
| `sedute[]` | `esiti: [{"settimana": 1, "stato": "completata" \| "saltata", "data"}]` | app | esito della seduta in quella settimana. Senza esito, una seduta con il diario compilato conta come completata |
| `esercizi[].esercizio` | `gruppi: {"pettorali": 1, "tricipiti": 0.5}` | webapp | contributo ai gruppi muscolari, per contare le serie fatte per muscolo |
| `esercizi[].log[]` | `esercizio_id` | app | esercizio fatto davvero quella settimana, se diverso da quello dello slot (swap "solo oggi", o diario scritto prima di una sostituzione) |
| `esercizi[]` | `sostituzione: {"da", "da_nome", "motivo", "data"}` | app | esercizio sostituito per tutto il piano; con `non_mi_piace` l'id vecchio va anche in `profilo.esercizi_esclusi` |
| `esercizi[].alternative[]` | `gruppi`, `cue_tecnici`, `e1rm_kg`, `passo_kg` | webapp | tutto quello che serve all'app per lo swap offline con i kg ricalcolati (stessa intensità sul nuovo e1RM) |
| `parametri` | `stime_e1rm`, `ripetizioni_aggiunta`, `crescita_e1rm_settimanale` | webapp | per l'app offline: e1RM di partenza stimati per tutto il catalogo, range di ripetizioni di un esercizio aggiunto, crescita dei carichi; con questi l'app aggiunge un esercizio a una seduta con la stessa prescrizione di `/api/piani/aggiungi` |
| `storico.esercizi[id]` | `ultime_serie`, `e1rm_kg`, `data` | webapp (continuazione), app (import) | memoria dai cicli precedenti: ultime 3 serie registrate (la più recente per ultima) ed e1RM della loro ultima seduta |

Il catalogo esercizi dell'app (`mobile/assets/catalogo.json`) è generato dal database con `python backend/scripts/esporta_catalogo.py`; un test del backend fallisce se non è allineato.

Ripetizioni proposte per una serie: quelle dello schema serie per serie se c'è, altrimenti il centro del range arrotondato per eccesso (6-8 → 7). Sostituire o modificare un esercizio dalla webapp non cancella più il diario: le voci già scritte restano, con `esercizio_id` se l'esercizio cambia.

Le ultime 3 serie di un esercizio = `storico.esercizi[id].ultime_serie` seguite dalle serie del diario in ordine (settimana, data, seduta, esercizio), tenendo le ultime 3. L'aderenza della continuazione conta le sedute completate.

## Struttura

```
backend/
  app.py                  API Flask + serve il frontend
  data/esercizi.json      database curato (generato)
  data/raw/               database completo originale
  generator/
    config.py             tabelle e parametri, con riferimento alle sezioni delle specifiche
    profile.py            validazione del questionario e derivati (livello, BMI, zone ammesse)
    templates.py          template di seduta e scelta dello split
    selection.py          scelta pesata degli esercizi e alternative
    planner.py            pipeline di generazione, bilanciamento del volume, progressione
    loads.py              e1RM, carichi, arrotondamenti
    analysis.py           analisi del volume e dei rapporti
    continuation.py       modalità continuazione
    diario.py             formato del diario condiviso con l'app (ultime serie, e1RM, esiti)
    edits.py              modifiche al piano
    simulate.py           diario simulato per le prove
  scripts/                build del database curato e delle animazioni, demo da terminale
  tests/
frontend/                 HTML/CSS/JS senza dipendenze
mobile/                   app Android (Flutter) per la palestra
shared/                   esempio di piano con diario verificato da backend e app
  animazioni/             pose sorgenti, sprite sheet e indice delle animazioni degli esercizi
```

I numeri marcati `[P]` in `config.py` sono scelte progettuali da tarare sui dati reali, come indicato nelle specifiche.
