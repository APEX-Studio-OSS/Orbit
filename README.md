<img align="right" src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="88" height="88" alt="Orbit">

# Orbit by APEX Studio

Practice SQL offline on Android. Run a query in **SQL chat** and see the result beneath it. Switch to **Design** to explore relationships and edit rows in the same SQLite database. No account or server is required.

**[Orbit on the APEX Store](https://apexstudiooss.com/store/orbit/)** · [Help & Support](https://apexstudiooss.com/store/orbit/support/) · [Privacy Policy](https://apexstudiooss.com/store/orbit/privacy/) · [Terms & Conditions](https://apexstudiooss.com/store/orbit/terms/)

## Download Orbit for Android

Orbit requires Android 7.0 or later (API 24+).

**[Check availability on Google Play](https://play.google.com/store/apps/details?id=com.orbit.apex)**

Availability depends on your account and the rollout stage. During closed testing, sign in with the Google account you used to join the test.

**Manual installation from GitHub**

Download the [APK](https://github.com/APEX-Studio-OSS/Orbit/releases/download/v1.0.0/Orbit-v1.0.0.apk) and its [SHA-256 checksum](https://github.com/APEX-Studio-OSS/Orbit/releases/download/v1.0.0/Orbit-v1.0.0.sha256) from the official [Orbit v1.0.0 release](https://github.com/APEX-Studio-OSS/Orbit/releases/tag/v1.0.0) (**Build 12**, 24 December 2026).

Install only if the APK’s SHA-256 hash matches the value in `Orbit-v1.0.0.sha256`. On Windows, open PowerShell in the download folder and run the following command.

```powershell
Get-FileHash -Algorithm SHA256 .\Orbit-v1.0.0.apk
```

Use the same source for updates. If Android blocks an update, [contact support](mailto:support@apexstudiooss.com) before uninstalling Orbit or clearing storage. **Either action can erase your only copy of the data.**

## Try SQL chat and Design

On a fresh install, Orbit creates a database called **Workspace** when you save your first table. To name the database yourself, open **Databases** in the sidebar and tap **+** before you start.

In SQL chat, enter one statement at a time and tap **Run** after each one.

```sql
CREATE TABLE books (id INTEGER PRIMARY KEY, title TEXT);
INSERT INTO books VALUES (1, 'The Moon');
SELECT title FROM books WHERE id = 1;
```

The last query returns **The Moon**. Switch to **Design** and open **books → Rows**. Expand the row, edit the title and tap **Save**. Run the same `SELECT` again to see the new title. The earlier result stays in the chat as a snapshot.

- Use **New Table** to define columns, keys and relationships, then **Create Table** to save. Editing a stored row requires a primary key or a suitable unique key.
- Undo or redo pending changes in Design before saving them.
- Search chats by title or SQL, resume a draft or review local guidance after a query fails.
- Switch between databases or archive a database to hide it from the active list.
- Review daily or weekly practice in **Settings → Activity**.

The [product guide](docs/product.md) covers row editing, keyboard shortcuts, deletion choices and [six local commands](docs/product.md#local-commands), including `SHOW TABLES;` and `DESCRIBE books;`.

## SQL limits

Orbit supports a subset of SQLite. Run one statement at a time, up to **32 KiB** of UTF-8 text.

| Task | Supported SQL |
| --- | --- |
| Read rows | `SELECT` |
| Add a row | `INSERT INTO … VALUES` or `INSERT INTO … DEFAULT VALUES`, one row at a time |
| Change or remove rows | `UPDATE` and `DELETE` require a top-level `WHERE` clause |
| Change the schema | `CREATE TABLE`, `ALTER TABLE` with `ADD` or `RENAME`, and `DROP TABLE` |

Each database supports up to **32 tables** with **32 columns** each. A result preview holds up to **100 rows** or **64 KiB** of JSON-encoded row data, whichever comes first. Filter the rows or select fewer columns to narrow the result.

Scripts, user-managed transactions, attached databases, pragmas, triggers, custom indexes and binary results are unsupported. The [architecture guide](docs/architecture.md#sqlite-connections-and-limits) lists execution and storage limits.

## Privacy and data loss

Orbit stores databases, chats, drafts, result snapshots, activity and optional profile details in Android’s private app storage. Each practice database has its own SQLite file. A separate local catalog keeps track of your chats and work across databases.

**Clearing storage, uninstalling Orbit or losing your device can erase your only copy.** Orbit excludes app data from Android backup and device transfer. There is no cloud sync or backup export. APEX Studio has no server copy to restore.

Deleting a chat leaves saved database changes in place. Before some schema changes, Orbit saves an [internal checkpoint](docs/architecture.md#how-writes-recover). You cannot use these checkpoints to restore deleted work.

Use fictional data for practice. The photo picker requests a local image and Orbit saves a cropped copy, leaving the original untouched. Copied text goes to the system clipboard.

The studio credit, privacy policy, help and terms open fixed HTTPS links in an external browser. The pages require internet access. If the browser cannot open, use **Copy Link**. License notices are available offline.

## Support and maintenance

For help, email [support@apexstudiooss.com](mailto:support@apexstudiooss.com). Include the version and build shown in **Settings → About**, your Android version and your device model.

APEX Studio maintains Orbit and publishes official releases. We welcome [bug reports and feature requests](CONTRIBUTING.md). We do not accept external pull requests or patches. [Report security concerns privately](SECURITY.md) and keep private queries, database files, credentials and personal details out of public issues.

Orbit’s original source and documentation are licensed under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for third-party attribution.

[Changelog](CHANGELOG.md) · [Architecture](docs/architecture.md) · [Repository privacy policy](PRIVACY.md) · [Code of conduct](CODE_OF_CONDUCT.md)

## Windows development setup

Open the directory containing [pubspec.yaml](pubspec.yaml) as the Flutter project. The source version is **1.0.0+13 (Build 13)**. The Dart package is `orbit`. The Android application ID and namespace are both `com.orbit.apex`.

| Component | Project configuration |
| --- | --- |
| Flutter and Dart | Flutter stable 3.44.8 at the revision in [.metadata](.metadata), Dart 3.12.2 |
| Android Studio | Bundled JBR for Gradle, Java and Kotlin targeting JVM 17 |
| Android SDK | Platform and Build Tools 36, compile and target API 36, minimum API 24 |
| Android NDK | 28.2.13676358 |
| Build tools | Gradle 9.1.0, Android Gradle Plugin 9.0.1, Kotlin 2.3.20 |

Set `ANDROID_HOME` to the Android SDK. Use the checked-in Gradle wrapper, dependency locks and verification metadata. From the project root, run `flutter pub get --enforce-lockfile`. With a populated cache, use `flutter pub get --offline --enforce-lockfile`. First-time setup and Android sync may download SDK artifacts, packages, Gradle, plugins and Android dependencies.

### Native SQLite

The checkout includes four pinned SQLite 3.55.0 libraries under `.orbit-tmp/native/`. A complete checkout needs no SQLite download or rebuild.

- Windows x64 host tests load `sqlite3.dll` from that directory.
- Android uses `jni/<abi>/liborbit_sqlite.so` for `arm64-v8a`, `armeabi-v7a` and `x86_64`. Gradle checks the exact JNI file list and each SHA-256 against the [native pins](android/gradle/orbit-native.properties) before building.

If an input is missing or changed, first recover the pinned files from a trusted checkout. For a deliberate rebuild on Windows x64, use PowerShell 7 with `[System.Security.Cryptography.SHA3_256]::IsSupported` returning `True`, `ANDROID_HOME` and the pinned NDK. Run `pwsh -File ./tool/sqlite.ps1 -Rebuild` from the root.

The [rebuild script](tool/sqlite.ps1) downloads missing `sqlite-dll-win-x64-3550000.zip` and `sqlite-amalgamation-3550000.zip` archives from SQLite, checks their digests and verifies the source and binaries. Stop on a mismatch. Keep downloaded archives and temporary extraction directories out of source control.

### Host checks

After dependency setup, run these checks from the root with the Windows DLL in place.

```powershell
flutter analyze --no-pub
flutter test --no-pub test/fixtures_test.dart test/foundation_destination_test.dart test/fix9_access_test.dart test/fix9_surfaces_test.dart
```

The [School seed](test/fixtures/school.sql) and [SQL cases](test/fixtures/orbit-sql.json) are synthetic. See [test boundaries](docs/architecture.md#test-boundaries) for device tests and the separate [notice route test](tool/review/notice_routes_test.dart).

### Prepare Build 13 in Android Studio

1. After host checks, run `flutter build apk --release --config-only` from the root. This prepares release plugin registration and local version properties without assembling an APK. Keep pub enabled so Flutter filters out development plugins such as `integration_test`. Repeat after changing the version or regenerating development plugins.
2. Before syncing the `android` module, check the SDK locations in the untracked `android/local.properties`. Confirm `flutter.versionName=1.0.0` and `flutter.versionCode=13`. Dependency setup alone does not set them. A direct Gradle build defaults to `1.0` and `1` if they are absent.
3. Use the `:app` release variant and `lib/main.dart`. Leave `ORBIT_INTERNAL_REVIEW` unset. The project supplies no release key or debug signing fallback. APEX Studio signs locally through **Build → Generate Signed Bundle / APK**. Keep signing material, private paths and credentials out of the repository.

| Distribution | Artifact and signing key |
| --- | --- |
| Google Play | Sign the Android App Bundle (`.aab`) with the **Google Play upload key**. Google Play verifies the upload and uses the app signing key to sign the APKs it delivers. |
| Direct GitHub download | Sign the APK with the **permanent APK signing key** used for the original GitHub release. Keep that signing identity for updates. Never substitute the upload key. |

Before distribution, verify the final package, version, merged manifest, permissions, signature and native library packaging, including 16 KB alignment. Test on an Android device and check the website destinations.
