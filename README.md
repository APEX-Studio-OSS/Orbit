# Orbit by APEX Studio

Orbit is an offline SQL practice app for Android 7.0 and later (API 24+). Write a query in a chat, inspect the result, then switch to **Design** to see how the tables fit together. Both views work on the same local SQLite database. No account or server is required.

[Orbit product page](https://apexstudiooss.com/store/orbit/) · [Privacy Policy](https://apexstudiooss.com/store/orbit/privacy/) · [Help and Support](https://apexstudiooss.com/store/orbit/support/) · [Terms and Conditions](https://apexstudiooss.com/store/orbit/terms/)

## Download Orbit for Android

APEX Studio released [Orbit v1.0.0 (build 12)](https://github.com/APEX-Studio-OSS/Orbit/releases/tag/v1.0.0) on 24 December 2026.

Download the [Android APK](https://github.com/APEX-Studio-OSS/Orbit/releases/download/v1.0.0/Orbit-v1.0.0.apk) and its [SHA-256 checksum](https://github.com/APEX-Studio-OSS/Orbit/releases/download/v1.0.0/Orbit-v1.0.0.sha256) from the official GitHub release. Before installing, verify that the SHA-256 hash of `Orbit-v1.0.0.apk` matches the value in `Orbit-v1.0.0.sha256`.

## Run your first query

On a fresh install, run each statement separately with **Run**.

```sql
CREATE TABLE books (id INTEGER PRIMARY KEY, title TEXT);
INSERT INTO books VALUES (1, 'The Moon');
SELECT title FROM books WHERE id = 1;
```

Creating the first table creates **Workspace** unless you name a database first. In **Design**, use **New Table** to define columns, keys and relationships. **Create Table** saves a new definition. **Save** applies pending edits to an existing table. Search chats to revisit snapshots and drafts, manage databases from the sidebar and review daily or weekly activity in Settings.

The [product guide](docs/product.md) explains the six local commands, row editing and deletion choices. The [architecture guide](docs/architecture.md) covers SQL limits, storage and recovery. See the [changelog](CHANGELOG.md) for release notes.

## SQL limits

Orbit accepts one supported statement at a time, up to 32 KiB. Use `SELECT`, `CREATE TABLE`, single-row `INSERT … VALUES`, `UPDATE`, `DELETE`, `ALTER TABLE` with `ADD` or `RENAME`, or `DROP TABLE`. Updates and deletes need a top-level `WHERE`. Scripts, user transactions, attachments, pragmas, triggers, custom indexes and binary results are unsupported.

Each database supports up to 32 tables with 32 columns each. A query snapshot holds at most 100 rows or 64 KiB of encoded row data, whichever comes first. Narrow the query to see a smaller result.

## Privacy and data loss

Orbit keeps databases, chat history, drafts, result snapshots, activity and optional profile details in private app storage. The Android backup and transfer rules exclude this data. There is no cloud sync or user backup export. Clearing storage, uninstalling Orbit or losing the device can erase the only copy.

The photo picker requests a local image. Orbit saves a cropped copy and leaves the original alone. Text you copy goes to the system clipboard. The studio credit, privacy policy, help and terms open fixed HTTPS addresses in an external browser. If launch fails, **Copy Link** gives you the address. License notices are available offline.

## Windows development setup

Open this directory, the one containing [pubspec.yaml](pubspec.yaml), as the Flutter project. The package is `orbit`. The Android application ID and namespace are `com.orbit.apex`.

| Component | Project configuration |
| --- | --- |
| Flutter and Dart | Flutter stable 3.44.8 at the revision in [.metadata](.metadata), Dart 3.12.2 |
| Android Studio | Use its bundled JBR with the Gradle wrapper. Java and Kotlin target JVM 17. |
| Android SDK | Platform and Build Tools 36, compile and target API 36, minimum API 24 |
| Android NDK | 28.2.13676358 |
| Build tools | Gradle 9.1.0, Android Gradle Plugin 9.0.1, Kotlin 2.3.20 |

Use the checked-in wrapper, dependency locks and Gradle verification metadata. Set `ANDROID_HOME` to the Android SDK. From the project root, run `flutter pub get --enforce-lockfile`. With a populated cache, use `flutter pub get --offline --enforce-lockfile`. First-time setup and Android sync may download Flutter artifacts, Dart packages, the Gradle distribution, plugins and Android dependencies. The installed app can run offline.

### Native SQLite

Keep the four SQLite 3.55.0 libraries under `.orbit-tmp/native/` in the checkout. A complete checkout needs no SQLite download or rebuild.

- Windows x64 host tests load `sqlite3.dll` directly from that directory.
- Android reads `jni/<abi>/liborbit_sqlite.so` for `arm64-v8a`, `armeabi-v7a` and `x86_64`. Gradle checks the exact JNI file list and each SHA-256 against [the native pins](android/gradle/orbit-native.properties) before building.

If an input is missing or changed, first recover the pinned files from a trusted checkout. For a deliberate rebuild on Windows x64, use PowerShell 7 with `[System.Security.Cryptography.SHA3_256]::IsSupported` returning `True`, `ANDROID_HOME` and the pinned NDK. From the root, run `pwsh -File ./tool/sqlite.ps1 -Rebuild`. The [script](tool/sqlite.ps1) downloads missing `sqlite-dll-win-x64-3550000.zip` and `sqlite-amalgamation-3550000.zip` archives from SQLite, checks their digests and verifies the source and binaries. Stop on a mismatch. Keep downloaded archives and temporary extraction directories out of source control.

### Host checks

From the project root after dependency setup, run these checks with the Windows DLL in place.

```powershell
flutter analyze --no-pub
flutter test --no-pub test/fixtures_test.dart test/foundation_destination_test.dart test/fix9_access_test.dart test/fix9_surfaces_test.dart
```

The [School seed](test/fixtures/school.sql) and [SQL cases](test/fixtures/orbit-sql.json) are synthetic. Device tests and the separate [notice route test](tool/review/notice_routes_test.dart) have additional inputs described in [test boundaries](docs/architecture.md#test-boundaries).

### Manual Android Studio release

1. After dependency setup and host tests, run `flutter build apk --release --config-only` from the root. This prepares release plugin registration and local version properties without assembling an APK. Keep pub enabled so Flutter filters out development plugins such as `integration_test`. Repeat it after changing the version or regenerating development plugins.
2. Before syncing the `android` module, check the SDK paths in the untracked `android/local.properties`. For `1.0.0+12` in `pubspec.yaml`, confirm `flutter.versionName=1.0.0` and `flutter.versionCode=12`. A direct Gradle build defaults to `1.0` and `1` if these are absent. Dependency setup alone does not set them.
3. Use the `:app` release variant and `lib/main.dart`. Leave `ORBIT_INTERNAL_REVIEW` unset. The project supplies no release key or debug signing fallback. The owner supplies signing details locally through Android Studio’s **Generate Signed Bundle / APK** wizard.
4. Check the final package, version, merged manifest and permissions, signature and native library packaging, including 16 KB alignment. Test the release on a phone and verify the website destinations before distribution.

## Maintenance and security

APEX Studio maintains Orbit. External pull requests are not accepted. Keep suspected vulnerabilities, reproduction details, credentials, personal data and database files out of public issues and discussions. Follow the [security policy](SECURITY.md) to report a vulnerability privately.
