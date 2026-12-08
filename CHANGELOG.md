# Changelog

## W przygotowaniu — Opustoszała ulica

- Dodano mokry asfalt i chodniki, kałuże z falami po kroplach oraz ostre i rozmyte odbicia bieżącego obrazu ulicy.

## 0.3.0 — Opustoszała ulica, etap 2

- Ujednolicono nazwę produktu. Pakiet wygaszacza to `Cyberpunk.saver`, a jego plik wykonywalny to `Cyberpunk`.

- Pierwsza sceneria nazywa się „Opustoszała ulica”. Wycofano Orbital Docks, a jej zapisany wybór otwiera „Opustoszała ulica” z zachowaniem preferencji.

- Włączono opcjonalny dryf kamery w Neon Streets z uwzględnieniem systemowego ustawienia Ogranicz ruch.

- Dopracowano samochód: niska, klinowata bryła, profilowane panele, cofnięty grill, segmentowa listwa świateł i cień pod nadwoziem.

- Ulicą sporadycznie przejeżdża pojedynczy pojazd. Między przejazdami nawierzchnia pozostaje pusta.

- Okna zapalają się i gasną niezależnie, w nieregularnych odstępach, z krótkim łagodnym przejściem.

- Dodano nieliczne pojazdy powietrzne widoczne wysoko w głębi ulicy.

- Zwiększono maksymalną siłę zaparowania szyby we wszystkich sceneriach o 20%, zachowując dotychczasowy efekt do ustawienia 35%.

- Zegar na różowym szyldzie bliższego mostku ma wyraźniejszy rdzeń cyfr i różową poświatę. Poszczególne cyfry przygasają niezależnie. Paletę szyldów rozszerzono m.in. o zieleń jadeitową, bursztyn i fiolet.

- Dodano pionowe i poziome szyldy z autorskimi znakami, oświetlenie bram, witryn, mostów i dalszych wieżowców.
- Każde źródło ma własne ziarno i jeden z pięciu profili. Jasność szyldu i jego poświata na ścianie korzystają z tych samych parametrów.
- Światło neonów przechodzi przez istniejący bloom, deszcz i kompozycję HDR. Widoczność elementów świetlnych uwzględnia głębię ulicy.

## Prace nad 0.3.0 — Neon Streets, etap 1

- Zastąpiono pierwszą scenę widokiem z poziomu ulicy z nieruchomą kamerą na wysokości 1,7 m.
- Dodano budynki 3D, asfalt i chodniki, bramy, mosty techniczne, witryny, przewody i rury. Metal sprawdza widoczność powierzchni buforem głębi.
- Zachowano pozostałe sceny i odczyt wcześniejszych ustawień. W nowej scenie zegar jest przewidziany jako element szyldu.

## Prace nad 0.3.0 — Rainy Metropolis, etap 1 (historycznie)

- W podglądzie kompilacji Debug można otworzyć Studio atmosfery przyciskiem Ustawienia….

- Dodano Rainy Metropolis jako domyślną scenę przy pierwszym uruchomieniu i przywracaniu ustawień.
- Sześć pasm zabudowy powstaje raz dla ziarna. Metal kadruje panoramę do proporcji wyświetlacza i rysuje elewacje z proceduralnym oświetleniem okien.
- Zachowano dotychczasowe sceny oraz odczyt zapisanych ustawień z wersji 0.2.x.
- Dodano testy determinizmu i głębi panoramy, limitów bufora oraz zgodności preferencji.

## Poprawki przeniesione z wersji rozwojowej

- Limit renderer initialization retries after a Metal setup failure.
- Apply system Reduce Motion changes to active previews and screen savers.
- Include NOTICE.md in the screen saver bundle.

## 0.2.1 Alpha — 2026-12-08

- Renamed product and Xcode target to Cyberpunk; preserved bundle ID, executable, existing settings and all functionality.

- Direction: cinematic futuristic neo-noir, original artwork and procedural geometry.
- New NoirArtDirection palette: sodium amber, petrol blue, cool white, restrained crimson.
- Neon Spire: monumental stepped towers, larger original geometric light displays, atmospheric searchlights, slower air traffic.
- Ashfall: warmer dust and industrial smoke; Orbital Docks: cooler blue shadows with warm accents.
- Metal: additive tapered light proxies, warm horizon haze, depth tinting and subtle cinematic grade.
- Settings: new default rain/veil/neon values; persisted preferences preserved.
- Expanded projector geometry tests, static shader checks and native visual test plan.

## 0.2.0 Alpha — 2026-12-08

- Reorganized the source tree into Host, Engine, World, Simulation, Interface and Resources.
- Renamed Swift and Metal source files, principal class, target, bundle and notification identifiers.
- Replaced all historical scene choices with original Neon Spire, Ashfall and Orbital Docks realms.
- Added real differences in geometry, colour palettes, air traffic, ruins, docking gates and airborne embers.
- Replaced the old AppKit configuration form with SwiftUI Atmosphere Studio, including Observation, Canvas cards, Liquid Glass (macOS 26+) and native material fallback.
- Added live precipitation, veil, neon luminosity, chronograph and camera controls; three render budgets and independent screen modes.
- Added Codable settings with clamping, cross-process preference notifications and accessibility-aware camera motion.
- Removed unused upstream scene code, mirror shaders and photo background feature.
- Preserved atomic texture allocation, recovery, nonblocking buffer acquisition and fog initialization fixes.
- Added macOS CI workflow and expanded deterministic CPU tests; workflow not yet run.
- Preserved MIT licence and original authorship.

## 0.1.0 Alpha

- Initial independent source snapshot based on Rain, original cyberpunk skyline and robustness fixes.
- Renamed display title to Ashes & Technology.
