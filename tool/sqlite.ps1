param([switch]$Rebuild)

# Use the upstream amalgamation. The default Dart package builds omit both
# SQLITE_AUTHORIZATION and SQLITE_PROGRESS_CALLBACK functionality.
$ErrorActionPreference = 'Stop'
$work = Join-Path $PSScriptRoot '../.orbit-tmp/native'
New-Item -ItemType Directory -Path $work -Force | Out-Null
$fresh=Join-Path $work ("verified-"+[guid]::NewGuid().ToString('N'))
function Get-SqliteArchive($name, $digest) {
    $file = Join-Path $work "$name-3550000.zip"
    if (!(Test-Path $file)) {
        Invoke-WebRequest "https://www.sqlite.org/2026/$name-3550000.zip" -OutFile $file
    }
    $actual = [Convert]::ToHexString([Security.Cryptography.SHA3_256]::HashData([IO.File]::ReadAllBytes($file)))
    if ($actual -ne $digest) { throw 'Upstream SQLite digest mismatch' }
    # Never trust the extraction left by a previous run.
    [IO.Compression.ZipFile]::ExtractToDirectory($file,$fresh)
}
Get-SqliteArchive sqlite-dll-win-x64 5f7a30b2c16df8173222e9f2d32713ee894c0b8bc71e378d5880043ed3820a14
Get-SqliteArchive sqlite-amalgamation d1ae05ff834bde94ce8d795034d3727ea12fae09711b96703539ba580b824214
$pins=Get-Content "$PSScriptRoot/../android/gradle/orbit-native.properties" -Raw|ConvertFrom-StringData
function Assert-OrbitInput($file,$key) {
    if(!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-FileHash -LiteralPath $file).Hash -ne $pins[$key]){throw "Unrecognized SQLite input for $key"}
}
Assert-OrbitInput "$fresh/sqlite3.dll" host
Assert-OrbitInput "$fresh/sqlite-amalgamation-3550000/sqlite3.c" amalgamation
if(!(Test-Path "$work/sqlite3.dll") -or $Rebuild){Copy-Item "$fresh/sqlite3.dll" "$work/sqlite3.dll" -Force}
Assert-OrbitInput "$work/sqlite3.dll" host
$clang = Join-Path $env:ANDROID_HOME 'ndk/28.2.13676358/toolchains/llvm/prebuilt/windows-x86_64/bin/clang.exe'
$targets = @{'x86_64'='x86_64';'arm64-v8a'='aarch64';'armeabi-v7a'='armv7a'}
foreach ($abi in $targets.Keys) {
    $dir = Join-Path $work "jni/$abi"
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $so = Join-Path $dir 'liborbit_sqlite.so'
    if (!$Rebuild -and (Test-Path $so)) {Assert-OrbitInput $so $abi;continue}
    $triple = if ($abi -eq 'armeabi-v7a') {'armv7a-linux-androideabi24'} else {"$($targets[$abi])-linux-android24"}
    & $clang "--target=$triple" -shared -fPIC -O2 -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_TEMP_STORE=2 -DSQLITE_DQS=0 -DSQLITE_ENABLE_SESSION -DSQLITE_ENABLE_PREUPDATE_HOOK '-Wl,-z,max-page-size=16384,-z,relro,-z,now,-z,noexecstack,-soname,liborbit_sqlite.so' "-ffile-prefix-map=$fresh=." "$fresh/sqlite-amalgamation-3550000/sqlite3.c" -lm -o "$fresh/$abi.so"
    if ($LASTEXITCODE) {throw "SQLite compilation failed for $abi"}
    Assert-OrbitInput "$fresh/$abi.so" $abi
    Move-Item -LiteralPath "$fresh/$abi.so" -Destination $so -Force
}
