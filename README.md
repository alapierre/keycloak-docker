# Keycloak na Alpine Linux z OpenJDK 25

Obraz [lapierre/keycloak](https://hub.docker.com/r/lapierre/keycloak) obsługuje
`linux/amd64` oraz `linux/arm64`. Proces uruchamia się jako użytkownik 1000.
Oba etapy Dockerfile używają tego samego, zweryfikowanego digestu `lapierre/java-alpine:25`.

## Uruchamianie workflow

[Check upstream and release Keycloak](.github/workflows/check-and-build.yaml)
wywołuje wspólny [build i testy](.github/workflows/build.yaml).

| Zdarzenie | Co się dzieje |
| --- | --- |
| Push do `master` lub PR do `master` | Weryfikacja bazy i archiwum, build, testy i skan bez publikacji |
| Harmonogram o 01:13, 07:13, 13:13 i 19:13 UTC | Sprawdzenie zmian i wydanie tylko w razie potrzeby |
| **Actions → Check upstream and release Keycloak → Run workflow** na `master` | Wymuszony build i publikacja. Puste pole `force_version` wybiera najnowszą stabilną wersję |
| Ręczne uruchomienie na innej gałęzi | Tylko testy |

Pierwsze wydanie można uruchomić ręcznie po przejściu testów na `master` lub
poczekać na harmonogram. Poprzedni obraz zbudowany bez podpisu nie jest
uruchamiany podczas pierwszej publikacji.

Plan pobiera najnowsze stabilne [wydanie Keycloak](https://github.com/keycloak/keycloak/releases/latest).
Nowy Keycloak, zmiana digestu Javy, zmiana commita, zmiana archiwum lub
aktualizacje APK w obrazie powodują ponowne zbudowanie. Przed sprawdzeniem
pakietów na obu architekturach plan weryfikuje podpis bieżącego obrazu.
Brak zmian oznacza pominięcie budowania i publikacji.

## Weryfikacja i publikacja

1. Cosign sprawdza wystawcę GitHub Actions, workflow wydawniczy Javy na
   `master` i atrybut `channel=25`. Build otrzymuje bazę w formie `nazwa@sha256:…`.
2. [fetch.sh](.github/scripts/fetch.sh) wymaga zgodności sumy SHA-256 z metadanymi
   wydania GitHub i poprawnego podpisu GPG archiwum. Zaufany klucz
   [Keycloak Bot](https://www.keycloak.org/keys) ma odcisk
   `861AB50E8CC6611FB6BC01A6B8F12EA26FD6EEBA`. Kopia w repozytorium wygasa
   12 lutego 2027. Przed tym terminem sprawdź odnowienie klucza u wydawcy
   i zaktualizuj `.github/keycloak.asc`. Rotacja na inny klucz wymaga również
   przeglądu odcisku w skrypcie.
3. Buildx tworzy jedno archiwum OCI z informacjami o pochodzeniu. Każdy
   wariant przechodzi test użytkownika, wersji Keycloak i JDK. Trivy sprawdza
   pakiety Alpine i JAR. Brak wyniku, CRITICAL lub HIGH z dostępną poprawką
   zatrzymują publikację. Raporty SARIF trafiają do GitHub Code Scanning.
4. Skopeo przesyła sprawdzony indeks pod unikalnym tagiem, np.
   `26.8.3-b12345678.1`. Cosign podpisuje digest. Jeśli podpis nie jest
   jeszcze widoczny, weryfikacja ponawia się przez maksymalnie 120 sekund.
   Błąd weryfikacji zatrzymuje zmianę aliasów.
5. Udane wydanie aktualizuje tag wersji, np. `:26.8.3`, a dla bieżącego
   wydania upstream również `:latest`. Ręczne wydanie starszej wersji nie
   zmienia `:latest`. Każda przebudowa dostaje osobny [GitHub Release](https://github.com/alapierre/keycloak-docker/releases)
   i tag Git wskazujący commit użyty do budowy. Opis wydania podaje powód
   przebudowy. Gdy wywołały ją aktualizacje APK, pokazuje do pięciu dostępnych
   aktualizacji na pierwszej platformie, na której je wykryto. Załącznikami są indeks OCI,
   raporty Trivy i SBOM CycloneDX dla obu architektur. Tag Git tworzony przez
   GitHub nie ma osobistego podpisu GPG autora.

Przykład weryfikacji już opublikowanej wersji i pobrania jej po digescie

```bash
version=26.8.3
image=lapierre/keycloak
digest=$(docker buildx imagetools inspect "$image:$version" --format '{{.Manifest.Digest}}')
cosign verify --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity https://github.com/alapierre/keycloak-docker/.github/workflows/check-and-build.yaml@refs/heads/master \
  -a "channel=$version" "$image@$digest" && docker pull "$image@$digest"
```

## Konfiguracja GitHub

- Sekrety `DOCKER_USERNAME` i `DOCKER_PASSWORD` służą do publikacji.
  Użyj tokenu Docker Hub z prawami odczytu i zapisu. Obrazy bazowe i wydania
  muszą być dostępne do publicznego odczytu.
- Włącz Actions i Code Scanning. Chroń gałąź `master` i pliki workflow.
  Wyłącznie zadanie publikujące obraz ma `id-token: write`. Wydania GitHub
  używają wbudowanego tokenu z `contents: write` w oddzielnym zadaniu.
- Opcjonalny sekret `DT_API_KEY` włącza przesyłanie SBOM do
  `https://dtrack.itrust.dev`. Zadanie konwertuje kopie do CycloneDX 1.6,
  sprawdza ich zgodność i zapisuje je w projektach `keycloak` i
  `keycloak-arm64`. Zmienna repozytorium `DT_PARENT_UUID` pozwala wskazać
  projekt nadrzędny. Brak sekretu pomija wysyłkę. Błąd można ponowić
  niezależnie od publikacji obrazu.
- Opcjonalnie zablokuj nadpisywanie tagów Docker Hub zgodnych z
  `^[0-9]+\.[0-9]+\.[0-9]+-b[0-9]+\.[0-9]+$`. Pozostaw tagi wersji i
  `:latest` zmienne. Monitoruj [harmonogram GitHub Actions](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule)
  w okresach bez aktywności w repozytorium.

## Praca lokalna

Do budowy potrzebne są Docker z Buildx, Bash, Make, Git, curl, jq, GnuPG,
sha256sum i Cosign. Użyj `make build`, ponieważ Dockerfile oczekuje w kontekście
zweryfikowanego pliku `keycloak.tar.gz`. Skrypt przygotowuje tymczasowy katalog.
Wersję ustala parametr Make, opcjonalny lokalny plik `.env` z
`KEYCLOAK_VERSION=26.8.3`, najwyższa wersja z tagów wydań lub domyślnie 26.8.3.

```bash
make info
make build KEYCLOAK_VERSION=26.8.3
docker run --rm lapierre/keycloak:dev --version
```

Lokalne obrazy dostają tag `<wersja>-SNAPSHOT` i `:dev`.
`make push` publikuje tylko `:dev`. Polecenie `make github KEYCLOAK_VERSION=26.8.3`
zleca wydanie z gałęzi `master` przez zalogowany GitHub CLI. Można też
skorzystać z przycisku **Run workflow** bez instalowania CLI.

## Środowisko testowe

`docker compose up -d` uruchamia przykład z PostgreSQL z pliku
[docker-compose.yml](docker-compose.yml). Plik wskazuje starszy obraz
`:25.0.2`. Do testu bieżącej wersji użyj lokalnego nadpisania obrazu
w Compose. Panel jest dostępny pod `http://localhost:8080` z danymi
`admin` / `admin` przeznaczonymi wyłącznie do lokalnych testów.
