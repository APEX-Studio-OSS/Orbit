# Orbit by APEX Studio — Architecture

[Windows development setup](#windows-development-setup) · [Test boundaries](#test-boundaries) · [Product guide](product.md)

## Workspace and Android entry points

[The Flutter entry point](../lib/main.dart) registers the bundled notices, requests Android’s no-backup directory and prepares the launch artwork. A new process starts in SQL mode with a fresh chat UUID. A blank chat needs no catalog row.

[Workspace](../lib/app/workspace.dart) coordinates the active database, editor, navigation, lifecycle and serialized draft saves. A database switch carries the chat ID and previous target. The worker reads the requested schema before changing the selection. Generation and request checks keep late replies from replacing a newer editor. Navigation flushes pending edits. The SQL text, caret and intended database travel together.

[MainActivity](../android/app/src/main/kotlin/com/orbit/apex/MainActivity.kt) hosts the Flutter channel. The launcher activity and the **Start Chat** [Quick Settings tile](https://developer.android.com/develop/ui/views/quicksettings-tiles) are exported. The tile service requires Android’s `BIND_QUICK_SETTINGS_TILE` permission. The service issues a short-lived, single-use token in the same process. The activity checks the token and lock state before opening a chat. A warm launch uses the same save checks as the pencil. Launch extras cannot supply SQL or file paths.

The [main manifest](../android/app/src/main/AndroidManifest.xml) declares no permissions. The debug and profile overlays request Internet access for tooling. Only the debug source set selects `ProbeApplication` for clipboard and photo checks. The [backup](../android/app/src/main/res/xml/backup.xml) and [transfer](../android/app/src/main/res/xml/transfer.xml) rules exclude app data.

## Personal data and external actions

- The [photo picker](https://developer.android.com/reference/android/content/Intent#EXTRA_LOCAL_ONLY) requests a local image through `ACTION_OPEN_DOCUMENT`. Android checks the content URI and image type, reads up to 8 MiB off the UI thread and rejects images above 64 megapixels or 16,000 pixels on a side. [AvatarDecoder](../android/app/src/main/kotlin/com/orbit/apex/AvatarDecoder.kt) downsamples and applies EXIF orientation. Flutter crops a 320 × 320 PNG and stores it in the catalog as base64. The result must still belong to the current sheet and workspace. Profile updates change only the submitted fields.
- [PrivateClipboard](../lib/app/private_clipboard.dart) routes outgoing text through Android, which marks the clip sensitive. Copied text is still on the system clipboard.
- **About** reads the installed app’s version name and build code from Android. The only effect of `ORBIT_INTERNAL_REVIEW` in Settings is a test tooltip. For a website request Flutter sends a key. Android looks it up in [OrbitDestinations](../android/app/src/main/kotlin/com/orbit/apex/OrbitDestinations.kt) and sends the fixed HTTPS address to a browser. The [fallback](../lib/features/settings/settings.dart) offers the link if dispatch fails. Successful dispatch cannot establish that a page is live. The privacy, help and terms pages have no bundled text.

## Data ownership and migration

[The catalog](../lib/data/catalog.dart) stores database registrations, chat state, attempts, preferences and daily activity in `catalog.db`. Each practice database has a UUID-based filename and its own identity, revision and commit receipts. Display names never determine paths. The catalog is never attached to a practice database.

Only creation of a fresh catalog reserves a `firstTarget` UUID. Before the first database exists, [an in-memory database](../lib/data/first_target.dart) with the same initial schema supports reads and first-write planning. Drafts use the reserved ID and `firstLayout` holds the diagram. Creating Workspace or naming the first database consumes the reservation. The `file_job` protocol records the staged file and checks its identity before publication. Migration, missing files and deliberate deletion do not create a new reservation.

The v1 to v2 upgrade adds base revisions and file operations. The [v2 to v3 migration](../lib/data/migration.dart) checks catalog integrity and available database receipts, preserves attempt row IDs and separates chat drafts from diagram layout. It does not recreate a missing practice file. SQLite’s rollback journal protects the transaction. Saved sample attempts remain accessible. An existing reset marker can finish previously requested work before the catalog opens.

An attempt records the operation, outcome and local day. Activity totals are backfilled during migration. Eligible completions count once, either when recorded or when a pending receipt resolves. Rollbacks and sample attempts are excluded. The chart covers 52 weeks while all-time statistics use the full activity table.

## Chats, drafts and deletion

The database owns diagram positions, camera, page and scroll state. Each chat can span databases. Its active SQL draft and the inactive entries in `parkedSql` retain their selections. Design stores sparse edits, unfinished fields and up to 32 undo steps per table. An approval expires when the relevant draft, session or revision changes.

[Chat actions](../lib/data/chat_actions.dart) check the saved snapshot under the catalog writer lock. Pending writes block deletion. A rename only changes the manual title. Deletion removes the conversation and its attempts while preserving practice files, receipts and activity totals. With **Keep Unfinished Designs** enabled, Orbit assigns each retained design a new owner and stores it in a `kept:` preference. The sidebar shows the draft for its original database. Opening it moves it into a separate chat without restoring the deleted SQL or title.

[Database management](../lib/data/directory.dart) measures the database and its exact `-wal`, `-shm` and `-journal` companions. It excludes duplicate file identities and leaves unstable measurements unavailable. Table counts use a separate read-only schema check. Archiving leaves the file registered.

Permanent deletion can leave read-only history and drafts. [Removing private copies](../lib/data/private_copies.dart) rechecks the confirmed scope, removes the selected database’s entries and preserves work for other databases. Empty chats close. Surviving chats get a new save token. [Workspace recovery](../lib/app/orphan_recovery.dart) blocks obsolete saves during removal and reloads the surviving chat or a fresh one.

## SQLite connections and limits

Each [worker job](../lib/engine/worker.dart) runs in an isolate and closes its connections on exit. The repository owns cancellation bytes until jobs finish. [The native adapter](../lib/engine/native.dart) checks SQLite 3.55.0, installs authorization and progress callbacks, sets limits and detects read-only storage. Existing practice databases open without creation. Writable connections require the expected identity, defensive mode, trusted schema disabled and foreign keys enabled.

[The SQL policy](../lib/engine/policy.dart) checks [supported statements](product.md#sql-limits), token boundaries and top-level filters. SQLite parses the statement, checks the tail and authorizes resolved reads, writes and functions. Internal tables are hidden. The [six local commands](product.md#local-commands) use catalog actions. Error guidance can suggest a visible identifier without running a correction.

| Resource | Limit |
| --- | --- |
| SQL and values | 32 KiB per statement, 128 KiB SQLite length limit |
| Guarded execution | Progress callback every 1,000 VM instructions with a four-second budget and a cancellation check |
| Preparation | 64 result columns, expression depth 40, 8 compound terms, 50,000 VM operations and 128 parameters |
| Query snapshot | 100 rows or 64 KiB of JSON-encoded row data. A first row over the limit produces an explicit message. |
| Pagination | 20 attempts per history page and 16 stored rows per Design page |
| Storage | 2,048 pages per practice database and 32,768 catalog pages. At 4 KiB per page these are 8 MiB and 128 MiB. Journals, staging and checkpoints need additional space. |

## How writes recover

1. **Plan the change.** [The store](../lib/data/store.dart) uses a SQLite backup in memory to evaluate the request. The comparison digest binds the attempt, chat, database, revision, SQL, bindings and outcome. Filtered changes include fingerprints of affected values. Schema changes also cover visible definitions and typed rows.
2. **Check the impact.** The planner supplies the loss information for any confirmation. A switch, edit or departure from the foreground can invalidate the request. Changes that need a checkpoint use `VACUUM INTO` and verify the copy before proceeding.
3. **Commit the practice database.** Under the writer lock, recheck the target and revision. Record the pending attempt and base revision in the catalog. Repeat the plan and compare its digest. Commit the mutation, revision increment and matching receipt in one SQLite transaction.
4. **Reconcile the catalog.** A matching receipt completes the history entry and advances only the matching draft. A verified interruption before commit leaves the draft available and earns no activity credit. Conflicting evidence blocks continuation. Orbit never replays an uncertain write automatically.
5. **Retire the checkpoint.** [Storage recovery](../lib/data/storage.dart) checks for unresolved work, sidecars, identity and receipt continuity before deleting a verified checkpoint. A divergent chain or unavailable file must be investigated with its journals intact.

## Design transactions

[The visual planner](../lib/engine/visual_review.dart) checks the draft token, table schema, database revision and original row fingerprints. It maps sparse edits by field identity and renames the table last. Each stored-row change needs all non-null parts of a verified key and must affect exactly one row. Partial, expression and incompatible indexes cannot identify rows. A failed check stops the batch.

Simple additions and renames can use `ALTER TABLE`. A [protected rebuild](../lib/engine/restructure.dart) copies a supported table within the transaction, checks conversions, compares typed values and row identities, and verifies integrity and foreign keys. Unsupported dependencies, unsafe conversions and unmatched parents stop planning. Older chats can contain linked SQL. Running such a draft requires its recorded source and Design state to match. Current Design edits go through **Create Table** or **Save**.

## Windows development setup

Open the Flutter project at the repository root on Windows x64. [pubspec.yaml](../pubspec.yaml) identifies the Dart package as `orbit` and the source version as `1.0.0+13`. The [Android app module](../android/app/build.gradle.kts) uses `com.orbit.apex` for both the application ID and namespace.

| Component | Project configuration |
| --- | --- |
| Flutter and Dart | Flutter stable 3.44.8 at the revision in [.metadata](../.metadata), Dart 3.12.2 |
| Android Studio | Bundled JBR for Gradle, Java and Kotlin targeting JVM 17 |
| Android SDK | Platform and Build Tools 36, compile and target API 36, minimum API 24 |
| Android NDK | 28.2.13676358 |
| Build tools | [Gradle wrapper 9.1.0](../android/gradle/wrapper/gradle-wrapper.properties), [Android Gradle Plugin 9.0.1 and Kotlin 2.3.20](../android/settings.gradle.kts) |

Set `ANDROID_HOME` to the SDK directory. Use the checked-in wrapper, [Gradle lockfile](../android/app/gradle.lockfile) and [verification metadata](../android/gradle/verification-metadata.xml). Run the [dependency and host checks](../README.md#windows-development-setup) from the project root. With a populated cache, use `flutter pub get --offline --enforce-lockfile` for the first step. Initial setup and Android sync may download packages, SDK components, Gradle, plugins and Android dependencies.

### Native SQLite

A complete checkout includes four pinned SQLite 3.55.0 libraries in [.orbit-tmp/native](../.orbit-tmp/native/). No separate download or rebuild is needed.

- The Dart `sqlite3` hook uses `source: system`. Windows x64 tests load `sqlite3.dll` from the native directory.
- On Android, the hook loads `orbit_sqlite`. Only the JNI directory is added to the app module’s native source set. Gradle checks the exact list of `jni/<abi>/liborbit_sqlite.so` files for `arm64-v8a`, `armeabi-v7a` and `x86_64` and verifies each [SHA-256 pin](../android/gradle/orbit-native.properties).

Restore missing or changed files from a trusted checkout. For a deliberate rebuild, use the pinned NDK and PowerShell 7 with `[System.Security.Cryptography.SHA3_256]::IsSupported` returning `True`. Run `pwsh -File ./tool/sqlite.ps1 -Rebuild` from the root.

The [rebuild script](../tool/sqlite.ps1) downloads missing `sqlite-dll-win-x64-3550000.zip` and `sqlite-amalgamation-3550000.zip` archives, verifies their SHA3-256 digests and checks the DLL, amalgamation and Android outputs against the SHA-256 pins. Stop on a mismatch. Keep downloaded archives and extraction directories out of Git.

### Prepare Build 13 in Android Studio

1. After host checks, run `flutter build apk --release --config-only` from the root. This prepares release plugin registration and local version properties without assembling an APK. Keep pub enabled so Flutter excludes development plugins such as `integration_test`. Repeat after a version change or after regenerating development plugins.
2. Before syncing the `android` module, check the SDK paths in the untracked `android/local.properties`. Confirm `flutter.versionName=1.0.0` and `flutter.versionCode=13`. Dependency setup alone does not set them. Direct Gradle builds default to `1.0` and `1` if the properties are missing.
3. Use the `:app` release variant and `lib/main.dart`. Leave `ORBIT_INTERNAL_REVIEW` unset. The repository supplies no release key or debug signing fallback.

APEX Studio signs locally through **Build → Generate Signed Bundle / APK**. Keep keys, credentials and private paths out of Git.

| Distribution | Signing identity |
| --- | --- |
| Google Play | Sign the Android App Bundle (`.aab`) with the upload key. Google Play signs delivered APKs with the app signing key. |
| GitHub | Sign the APK with the permanent APK signing key used for the [original Build 12 release](../README.md#install-and-update). Never substitute the upload key. |

Before distribution, verify the package, version, merged manifest, permissions, signature and native library packaging, including 16 KB alignment. Test on an Android device and check the website destinations.

## Artwork and notices

The checkout includes the launcher densities, adaptive and themed icons, tile, launch frames and Flutter artwork. [The identity generator](../tool/identity.ps1) needs the separately supplied `Orbit-Approved.png` and `Orbit-Monochrome.png` originals. Building from the finished assets does not require those originals.

[Licenses](../lib/features/settings/notices.dart) reads Flutter’s license registry and supplemental notices on demand. The list sorts by package and keeps distinct notice bodies selectable. [The version script](../tool/notice_versions.ps1) maps the Dart lockfile, SDK versions, SQLite Core and Android release runtime coordinates to [versions.json](../assets/notices/versions.json). SQLite Core is distinct from the `sqlite3` Dart binding. The supplemental texts cover the Dart SDK, Material Icons, Roboto and Android dependencies.

Flutter and Dart use BSD-style licenses. The MIT-licensed `sqlite3` 3.5.2 and `uuid` 4.7.0 packages provide SQLite bindings and identifiers. Orbit uses `ffi` 2.2.0 for native memory and `crypto` 3.0.8 for SHA-256. Both use BSD 3-Clause. [SQLite Core](https://sqlite.org/download.html) is in the public domain. The [Dart lockfile](../pubspec.lock) records the resolved package versions.

## Test boundaries

The [host fixture suite](../test/fixtures_test.dart) reads the synthetic [School seed](../test/fixtures/school.sql) and [SQL cases](../test/fixtures/orbit-sql.json) directly. It ignores the historical seed path in the JSON. To run a focused subset of the [full host checks](../README.md#windows-development-setup), use the following command.

```powershell
flutter test --no-pub `
  test/fixtures_test.dart `
  test/foundation_destination_test.dart `
  test/fix9_access_test.dart `
  test/fix9_surfaces_test.dart
```

The [Android integration entry point](../integration_test/orbit_test.dart) takes `ORBIT_SEED` as base64 of the SQL file and `ORBIT_CASES` as base64 of the gzipped JSON via Dart defines. The separate [interruption harness](../integration_test/interruption.dart) also takes `ORBIT_SEED`. Test helpers and these entry points sit outside the production import graph.

[Android fixtures](../tool/review/fixtures/) exercise gestures and text ranges, provide a rotation control and inspect browser intents without visiting a page. They are separate from the app source sets. The [notice route test](../tool/review/notice_routes_test.dart) needs the `BUNDLE_NOTICES` environment variable pointing to a gzip-compressed Flutter `NOTICES.Z` file.

## Upstream references

- Android and Flutter document [release builds](https://docs.flutter.dev/deployment/android), [backup exclusions](https://developer.android.com/identity/data/autobackup) and [page-size alignment](https://developer.android.com/guide/practices/page-sizes).
- SQLite documents [transactions](https://sqlite.org/lang_transaction.html), [backup](https://sqlite.org/backup.html), [authorization](https://sqlite.org/c3ref/set_authorizer.html), [schema changes](https://sqlite.org/lang_altertable.html) and [extended result codes](https://sqlite.org/rescode.html).
