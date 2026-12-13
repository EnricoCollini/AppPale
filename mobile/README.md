# AppPale Palestra (Android)

App Flutter da usare in palestra con il piano generato dalla webapp. Funziona offline: il piano vive in un file sul telefono.

1. Nella webapp sul PC genera il piano e premi **Scarica JSON**; passa il file al telefono (Drive, mail, cavo).
2. Nell'app: **Importa il piano JSON**.
3. **Oggi** mostra la prossima seduta: per ogni esercizio vedi serie × ripetizioni, i kg suggeriti, le **ultime 3 serie** che hai fatto (kg × ripetizioni, con la data) e l'**e1RM** stimato. Le ripetizioni proposte sono il valore centrale del range (es. 7 per 6-8) o quelle della piramide. Scrivi kg e ripetizioni serie per serie, oppure premi ✓ se la serie è andata come proposto; se ne fai 2 su 3 lasci vuota la terza o la togli con ✕, se ne fai una in più premi **+ Serie**. Un kg lasciato vuoto prende quello della serie sopra.
   Con ⇄ cambi esercizio scegliendo tra le alternative del piano: **Solo oggi** (macchina occupata, il piano resta com'è) o **Per tutto il piano** (non ti piace: viene sostituito in tutte le sedute con i kg ricalcolati, e la webapp non lo riproporrà nel ciclo dopo). Oltre alle alternative consigliate puoi **cercare un altro esercizio** in tutto il catalogo (per nome, attrezzo o muscolo). Le serie già registrate restano all'esercizio che hai fatto davvero.
   **Aggiungi esercizio** in fondo alla seduta: lo cerchi nel catalogo, scegli quante serie e finisce in quella seduta in tutte le settimane, con la stessa prescrizione che gli darebbe la webapp. Un esercizio aggiunto per sbaglio si toglie con il cestino finché non ha serie registrate.
4. **Seduta completata** o **Salta questa seduta** chiudono la seduta e passano alla prossima. Dal tab **Piano** apri qualsiasi seduta per correggerla o riaprirla.
5. **Progressi**: kg ed e1RM settimana per settimana per esercizio, tonnellaggio, serie per gruppo muscolare (fatte / pianificate).
6. Quando tutte le sedute sono completate o saltate l'app propone **Esporta JSON** (salva file o condividi): caricalo nella webapp con **Carica piano** e genera il ciclo successivo.

Importando un piano nuovo, la memoria delle ultime serie per esercizio non si perde: passa nello storico del piano nuovo (lo fa anche la webapp quando genera la continuazione).

Stile arcade come la webapp: stessa palette delle animazioni, font pixel (Press Start 2P e Pixelify Sans, SIL Open Font License, licenze in `assets/fonts`), riquadri squadrati. Ogni esercizio mostra la sua animazione pixel art (tocca lo sprite per vederla grande con la tecnica), anche offline.

## Build dell'APK sul PC (Windows)

Serve Flutter **3.50 o più recente** (`flutter upgrade`) e Android Studio con l'Android SDK.

```powershell
cd paleapp\AppPale
git pull
cd mobile
flutter pub get
flutter test                 # test del diario, stessi numeri del backend
flutter build apk --release
```

L'APK è in `mobile\build\app\outputs\flutter-apk\app-release.apk`: copialo sul telefono e aprilo (bisogna consentire l'installazione da origini sconosciute). Con il telefono collegato via USB e il debug USB attivo basta `flutter install` (oppure `flutter run --release`). Da Android Studio: apri la cartella `mobile`, poi *Build > Flutter > Build APK*.

L'APK release è firmato con la chiave di debug del tuo PC: va bene per installarlo sul tuo telefono, e gli aggiornamenti si installano sopra senza perdere i dati finché compili dallo stesso PC. Se cambi PC, esporta prima il JSON: disinstallare l'app cancella il diario.

## Codice

```
lib/diario.dart      regole del diario sul piano JSON (stesse di backend/generator/diario.py)
lib/archivio.dart    salvataggio del piano sul telefono
lib/main.dart        app, import/export, tab Oggi e Piano
lib/seduta.dart      registrazione di una seduta
lib/progressi.dart   grafici dei progressi
lib/catalogo.dart    catalogo esercizi offline: ricerca, swap, aggiunta a una seduta
lib/ricerca.dart     pagina di ricerca nel catalogo
lib/tema.dart        stile arcade (palette, font, riquadri, barre a blocchi)
lib/sprite.dart      animazioni pixel art degli esercizi
assets/catalogo.json generato da backend/scripts/esporta_catalogo.py (non modificarlo a mano)
assets/animazioni/   copia di shared/animazioni, fatta dallo stesso script
assets/fonts/        font pixel e licenze
test/                test; diario_test.dart legge ../shared/diario_esempio.json come il backend
```
