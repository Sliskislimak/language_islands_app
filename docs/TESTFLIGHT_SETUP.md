# Konfiguracja automatycznej wysyłki do Apple TestFlight (`v2.0.0+6`)

Repozytorium korzysta ze Swift Package Manager (**bez** `ios/Podfile`), a obecny workflow SideStore ([`build_ios.yml`](../.github/workflows/build_ios.yml)) pozostaje nienaruszony.  
Wysyłka podpisanych buildów do TestFlight odbywa się przez osobny, ręcznie wyzwalany workflow [`deploy_testflight.yml`](../.github/workflows/deploy_testflight.yml).

---

## 1. Bundle Identifier przed pierwszym uruchomieniem

Obecnie w `ios/Runner.xcodeproj/project.pbxproj` ustawiony jest szablonowy identyfikator:
- `PRODUCT_BUNDLE_IDENTIFIER = com.twojadomena.languageIslandsApp`

Przed pierwszym wysłaniem do TestFlight:
1. Zarejestruj własny **App ID** (np. `com.jakub.languageislands`) w [Apple Developer → Identifiers](https://developer.apple.com/account/resources/identifiers/list) oraz utwórz aplikację o tym samym Bundle ID w [App Store Connect](https://appstoreconnect.apple.com/apps).
2. Wygeneruj dla niego profil **App Store Connect Distribution** (`.mobileprovision`).
3. Workflow automatycznie odczyta docelowy `BUNDLE_ID` z wgranego profilu `.mobileprovision`. Dodatkowo możesz zaktualizować `com.twojadomena.languageIslandsApp` na swój Bundle ID w `ios/Runner.xcodeproj/project.pbxproj` oraz w zmiennej `DEFAULT_BUNDLE_ID` w `.github/workflows/deploy_testflight.yml`.

---

## 2. Wymagane sekrety GitHub Actions (6 sekretów)

W repozytorium GitHub przejdź do:  
**Settings → Secrets and variables → Actions → New repository secret** i dodaj dokładnie 6 sekretów:

| Nazwa sekretu | Opis | Skąd wziąć |
| :--- | :--- | :--- |
| `APPLE_DIST_CERT_BASE64` | Certyfikat **Apple Distribution** (`.p12`) zakodowany w Base64 | Keychain Access na macOS / OpenSSL po eksporcie `.p12` z kluczem prywatnym |
| `APPLE_DIST_CERT_PASSWORD` | Hasło eksportu pliku `.p12` | Hasło podane podczas eksportu certyfikatu `.p12` |
| `APPLE_PROVISION_PROFILE_BASE64` | Profil **App Store Connect** (`.mobileprovision`) w Base64 | Apple Developer → Profiles (Distribution → App Store Connect) |
| `ASC_API_KEY_ID` | Key ID klucza App Store Connect API | App Store Connect → Users and Access → Integrations → App Store Connect API |
| `ASC_API_ISSUER_ID` | Issuer ID (UUID wystawcy z App Store Connect) | Ta sama strona App Store Connect API (góra tabeli kluczy) |
| `ASC_API_KEY_BASE64` | Plik klucza prywatnego `AuthKey_XXXXXX.p8` w Base64 | Jednorazowy plik `.p8` pobrany przy tworzeniu klucza API w App Store Connect (rola *App Manager* lub *Admin*) |

---

## 3. Kodowanie plików do Base64 na Windowsie (PowerShell)

Poniższe komendy zapisują jednoliniowy ciąg Base64 bezpośrednio do schowka Windowsa (gotowe do wklejenia w polu *Value* na GitHubie):

### Certyfikat `.p12` → `APPLE_DIST_CERT_BASE64`
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\sciezka\do\AppleDistribution.p12")) | Set-Clipboard
```

### Profil `.mobileprovision` → `APPLE_PROVISION_PROFILE_BASE64`
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\sciezka\do\AppStore.mobileprovision")) | Set-Clipboard
```

### Klucz API `.p8` → `ASC_API_KEY_BASE64`
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\sciezka\do\AuthKey_XXXXXXXXXX.p8")) | Set-Clipboard
```

*(Alternatywnie zamiast `| Set-Clipboard` możesz użyć `> cert_b64.txt`, a po wklejeniu usunąć plik tymczasowy z dysku.)*

---

## 4. Pierwsze uruchomienie wysyłki do TestFlight

1. Wypchnij zmiany na GitHub (`git push`).
2. Na GitHubie otwórz zakładkę **Actions**.
3. W lewym panelu wybierz workflow **Deploy iOS to TestFlight**.
4. Kliknij **Run workflow**:
   - `build_number`: zostaw puste (użyje rosnącego `github.run_number`) lub wpisz np. `6`.
   - `bundle_id`: zostaw puste (workflow użyje Bundle ID z `.mobileprovision`).
5. Zatwierdź przyciskiem **Run workflow**.
6. Workflow najpierw uruchomi bramkę `flutter analyze` i `flutter test`, a następnie zbuduje podpisane `.ipa` (SPM, bez Podfile) i wyśle je przez `xcrun altool` do **App Store Connect → TestFlight**.

---

## 5. Uwaga dot. `PipManager.swift` i tła iOS

- Z `ios/Runner/Info.plist` usunięto `voip` z `UIBackgroundModes` (zostawiając wyłącznie `audio`), ponieważ Apple automatycznie odrzuca w TestFlight binarki z `voip` bez wdrożonego PushKit/CallKit.
- `PipManager.swift` używa `AVPictureInPictureController.ContentSource(activeVideoCallSourceView:contentViewController:)` oraz `AVPictureInPictureVideoCallViewController` (API `AVKit` od iOS 15) — kompiluje się poprawnie bez `voip` w `Info.plist`. Podczas pełnej recenzji **App Store Review** (poza samym TestFlight) Apple może jednak poprosić o uzasadnienie użycia `AVPictureInPictureVideoCallViewController` do wyświetlania fiszek zamiast połączenia wideo.
