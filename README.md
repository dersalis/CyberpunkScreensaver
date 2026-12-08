# Cyberpunk — 0.3.0

Proceduralny wygaszacz ekranu macOS z autorskim światem science fiction w estetyce futurystycznego neo-noir, inspirowanej nastrojem Blade Runnera. Bez użycia jego znaków, postaci, projektów pojazdów, muzyki ani kadrów filmowych. Nie odtwarza gotowych filmów ani statycznych fotografii: krajobrazy, światło, wilgoć i ruch są generowane w czasie rzeczywistym.

## Światy

- **Opustoszała ulica** (domyślna) – pusta ulica widziana z wysokości 1,7 m. Chodniki, witryny, poprzeczne mosty i świetlne bramy prowadzą wzrok do odległych wieżowców. Cyjanowe i magentowe szyldy mają autorskie znaki i niezależną animację światła. Ulica jest spokojna, z pojedynczym przejazdem w nieregularnych odstępach. Wysoko między odległymi wieżowcami przelatują pojedyncze pojazdy.

- **Neon Spire** – gęste megamiasto ze schodkowymi megastrukturami, bursztynową mgłą, petrolowymi neonami, reflektorami oraz powolnym ruchem powietrznym.
- **Ashfall** – niższe, częściowo zniszczone obiekty przemysłowe, nieliczne światła, bursztynowa mgła i unoszące się iskry.

Pierwsze uruchomienie i przywrócenie ustawień wybierają „Opustoszała ulica” z opadami 95%, zaparowaniem 35% i jasnością świateł 90%. Wcześniejsze ustawienia są odczytywane z dotychczasowego rekordu. Zapisany wybór pierwszej sceny lub wycofanej sceny Orbital Docks otwiera „Opustoszała ulica”.

Studio atmosfery pozwala na wybór świata i regulowanie opadów, zaparowania oraz jasności neonów. Opcjonalny chronograf, dryf kamery, niezależne ekrany i trzy profile energetyczne. Obsługa PL/EN, nazwy własne światów nie są tłumaczone.

## Uruchomienie

Wymagany system docelowy macOS 14+, Xcode 26 SDK lub nowszy do kompilacji Liquid Glass; do otwarcia projektu w formacie `.xcproj` rekomendowane jest Xcode 27.2 (format odziedziczony po projekcie bazowym). Liquid Glass od macOS 26, starsze wersje używają standardowych materiałów SwiftUI.

1. Otwórz `Cyberpunk.xcodeproj`.
2. Zbuduj target Cyberpunk.
3. Znajdź `Cyberpunk.saver` w katalogu produktów i kliknij dwukrotnie.
4. Wybierz Cyberpunk w ustawieniach wygaszacza.

Alternatywnie: na macOS z wybranym odpowiednim SDK uruchom `./build.sh`, a następnie `./build.sh install`. Uniwersalny pakiet arm64/x86_64 jest podpisywany ad hoc. Instalacja nie nadpisuje Rain ani poprzedniej wersji CyberpunkCity.saver. Pakiet nosi nazwę `Cyberpunk.saver`. Zachowuje dotychczasowy identyfikator, dzięki czemu zapisane ustawienia pozostają dostępne.

### Podgląd w trybie Debug

Wybierz konfigurację Debug w Xcode lub użyj `./build.sh debug`. Skrypt zapisuje pakiet w `build/debug/Cyberpunk.saver`. W prawym dolnym rogu podglądu przycisk **Ustawienia…** otwiera Studio atmosfery. Zmiany są zapisywane i stosowane w podglądzie tak samo jak przy otwarciu ustawień systemowego wygaszacza.

## Architektura

- Sources/Host — host ScreenSaver, cykl życia, zasilanie i dostępność.
- Sources/Engine — renderer Metal, kontrakty CPU/GPU, telemetria, chronograf, shadery.
- Sources/World — proceduralne światy, modele geometrii.
- Sources/Simulation — fizyka szkła i generator deterministyczny.
- Sources/Interface — SwiftUI, Observation, ustawienia typowane, mostek AppKit.
- Sources/Resources — miniatury i licencja.
- Tests — testy statyczne i program testowy Swift.

Etapy 1 i 2 scenerii „Opustoszała ulica” obejmują architekturę ulicy i oświetlenie. Mokry asfalt i kałuże odbijają bieżące światło sceny. Siła odbić i zmarszczki na wodzie zależą od ustawienia opadów. Opcja **Dryf kamery** dodaje subtelny ruch perspektywy. Systemowe **Ogranicz ruch** wyłącza dryf. Opcja **Chronograf** wyświetla godzinę systemową na różowym szyldzie bliższego mostku. Po wyłączeniu godziny szyld wraca do zwykłego wzoru. Szczegóły w `docs/ROADMAP.md`.

## Walidacja

- `python3 Tests/static_checks.py` — działa również na Linuksie (wymaga zsh).
- `./Tests/test-macos.sh` — wymaga macOS, testy CPU i serializacji.
- `./build.sh` — wymaga macOS i odpowiedniego SDK.
- `docs/TEST_PLAN.md` — testy obrazu, dostępności, cyklu życia i wydajności.

Testy statyczne działają lokalnie. Sprawdzenie kompilacji i renderowania wymaga macOS.

## Pochodzenie

Wykorzystuje i modyfikuje rdzeń optyczny oraz symulację szkła projektu [Rain](https://github.com/mariuszostrowski/rain), autor Mariusz Ostrowski, commit 94612f3. Zachowano oryginalną licencję MIT w LICENSE i zasobach pakietu. To niezależny projekt, nie oficjalne wydanie Rain.
