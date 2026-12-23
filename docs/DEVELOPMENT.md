# Development

How Remembrew is built, tested and released. For what the app does, see the [README](../README.md).

## Tech stack

| Concern | Package |
|---|---|
| State | `flutter_riverpod` |
| Navigation | `go_router` |
| Database | `sqflite` (SQLite) |
| Barcode scanner | `camera` + `google_mlkit_barcode_scanning` |
| Label reader | `google_mlkit_text_recognition` |
| HTTP | `http` |
| Charts | `fl_chart` |
| Photos | `image_picker`, `path_provider` |
| Backup | `file_picker`, `share_plus` |
| Preferences | `shared_preferences` |

## Project structure

```
lib/
  main.dart                 App entry: opens the DB, theme, router
  core/                     Providers, router, theme
  domain/                   Models, enums, filters, countries, flavour wheel
  data/
    coffee_repository.dart  All SQL queries and writes
    db/                     Schema and filter → SQL translation
    remote/                 Coffee DB clients
    backup_service.dart     JSON export / import
    photo_storage.dart      Bag photos in app storage
  features/
    library/                List, search bar, filters
    detail/                 Coffee sheet, machine settings, purchases
    edit/                   Add / edit form
    wishlist/               Coffees saved to buy later
    you/                    Account header and headline stats
    recipes/  equipment/    Recipes and brewing gear
    scanner/  lookup/  settings/  stats/
test/                       Repository, filter, backup and parser tests
```

## Getting started

Requirements: Flutter 3.38+ (Dart 3.10+), Android SDK, a device or emulator with Android 6.0+ (API 23).

```bash
flutter pub get
flutter run --flavor dev --dart-define-from-file=env/dev.json  # on a connected Android device
flutter test                                                  # unit and widget tests
flutter build apk --flavor prod                               # release APK in build/app/outputs/flutter-apk/
```

### Flavors and Firebase

Android builds need a flavor:

| Flavor | Package | Backend | App Check |
| --- | --- | --- | --- |
| `dev` | `com.polrecasens.remembrew.dev` (installs next to the real app) | `remembrew-dev` | debug token |
| `prod` | `com.polrecasens.remembrew` | `remembrew-prod` | Play Integrity (only passes once installed from Google Play) |

For `dev`, copy `env/dev.example.json` to `env/dev.json` (gitignored), put in a UUID of your own and register it in Firebase → App Check → Apps → the `.dev` app → *Manage debug tokens*. The `google-services.json` files under `android/app/src/<flavor>/` are public configuration and are committed. Builds without a flavor (tests, the Windows preview) use no Firebase and no account.

With a flavor an account is required (email and password, or Google). Each account has its own database (`remembrew_<uid>.db`) and photo folder on the phone; the library from before accounts goes to the first account that signs in (`lib/data/library_files.dart`). Signing out keeps the files; deleting the account removes them. Tests never reach Firebase: they use `test/auth/fake_auth_service.dart`.

## CI and releases

**CI** ([.github/workflows/ci.yml](../.github/workflows/ci.yml)) runs on every pull request and push to `main`:

- `checks`: `flutter analyze --fatal-infos`, `flutter test --coverage` and line-coverage floors per folder ([ci/check_coverage.dart](../ci/check_coverage.dart): `lib/domain` and `lib/data` 90 %, `lib/features` towards 80 %, all of `lib` too; the script says when a minimum can be raised, and a minimum is never lowered). Actions are pinned by commit SHA and Dependabot keeps them and the pub packages up to date.
- `build-debug`: builds a debug APK to catch Gradle/manifest breakage.

Run the same checks locally:

```sh
flutter analyze --fatal-infos
flutter test --coverage
dart run ci/check_coverage.dart
```

**Merging is blocked when CI fails** through a ruleset on `main` (GitHub → Settings → Rules → Rulesets → New branch ruleset): enforcement *Active*, no bypass list, target the default branch, and enable *Restrict deletions*, *Block force pushes*, *Require a pull request before merging* and *Require status checks to pass* (add `checks` and `build-debug`, tick *Require branches to be up to date*).

**Releases** ([.github/workflows/release.yml](../.github/workflows/release.yml)): pushing a tag `vX.Y.Z` re-runs CI, checks the tag matches `version:` in `pubspec.yaml`, builds a signed APK and App Bundle and publishes a GitHub Release whose notes list the commits since the previous tag, grouped into New, Improvements, Fixes and Maintenance ([ci/release_notes.sh](../ci/release_notes.sh)). Tags with a suffix (`v1.2.0-rc.1`) become pre-releases.

1. Bump `version:` in `pubspec.yaml` in a PR and merge it.
2. `git tag v1.2.0 && git push origin v1.2.0`

Signing uses an upload keystore kept out of git (`*.jks` and `key.properties` are ignored). Create it once and **back it up** — losing it means updates can no longer install over the old app:

```sh
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

For local signed builds, put it in `android/app/` and create `android/key.properties` with `storeFile=upload-keystore.jks`, `storePassword`, `keyAlias` and `keyPassword`. Without that file release builds use the debug key. For CI add these repository secrets (Settings → Secrets and variables → Actions):

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | the keystore as base64 (`[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks"))` in PowerShell) |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password |
| `ANDROID_KEY_ALIAS` | `upload` |
| `ANDROID_KEY_PASSWORD` | key password |

