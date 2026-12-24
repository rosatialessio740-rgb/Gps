# GpsNav

Navigatore GPS nativo per iPhone, in italiano, con mappa Apple, indicazioni turn-by-turn, autovelox OpenStreetMap e segnalazioni in stile Waze.

## Requisiti

- iPhone con iOS 17 o successivo
- Nessuna chiave API a pagamento

## Build IPA non firmata

Il workflow GitHub Actions **Build unsigned IPA** genera `GpsNav-unsigned.ipa`.

1. Apri Actions e avvia **Build unsigned IPA**, oppure fai push su `ios-native/`.
2. Scarica l'artifact `GpsNav-unsigned-ipa`.
3. Firma e installa l'IPA con Sideloadly, AltStore, Feather o ESign.

## Funzioni

- Mappa a schermo intero con traffico, bussola, scala e camera 3D in navigazione
- Ricerca di indirizzi, città e POI con suggerimenti in tempo reale
- Percorsi alternativi, evita pedaggi/autostrade, HUD di navigazione e voci neurali italiane (Isabella, Elsa, Diego) con importazione di pacchetti personalizzati
- Autovelox reali da OpenStreetMap, segnalazioni stradali e avvisi di prossimità
- Tachimetro, impostazioni e modalità simulazione percorso
