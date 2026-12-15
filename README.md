# AppPale

Generatore di schede di allenamento in palestra **senza LLM**: regole e tabelle tratte dai documenti di specifica (metodologie, generatore, enfasi su zone prioritarie), con una componente casuale controllata da `seed` per avere varietà a parità di input.

## Avvio rapido

```bash
pip install -r requirements.txt
python backend/app.py          # API + interfaccia su http://localhost:5000
python -m pytest backend/tests # 113 test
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
7. **Continuazione**: rimandi il piano concluso con il diario (kg, ripetizioni, RIR) e il motore genera il ciclo successivo tenendo le ancore, ruotando ciò che è in stallo o non gradito, aggiornando volume, carichi (e1RM dal diario), livello e zone prioritarie.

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

Formato del diario su ogni esercizio del piano: una voce per settimana, peso e ripetizioni per ogni serie (così si registrano anche piramidi e serie a scalare). Il RIR non si chiede: per stimare l'e1RM il motore assume 1 ripetizione di margine, uguale in tutte le settimane, così il confronto progresso/stallo resta coerente.

```json
"log": [{"settimana": 1, "serie": [{"kg": 40, "ripetizioni": 10}, {"kg": 45, "ripetizioni": 8}, {"kg": 50, "ripetizioni": 6}]}],
"gradimento": "non_mi_piace"
```

Accettati anche `{"settimana": 1, "kg": [40, 45, 50], "ripetizioni": [10, 8, 6]}` e `{"settimana": 1, "kg": 60, "ripetizioni": [8, 8, 7]}`.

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
    edits.py              modifiche al piano
    simulate.py           diario simulato per le prove
  scripts/                build del database curato, demo da terminale
  tests/
frontend/                 HTML/CSS/JS senza dipendenze
```

I numeri marcati `[P]` in `config.py` sono scelte progettuali da tarare sui dati reali, come indicato nelle specifiche.
