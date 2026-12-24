# Only versions of packages actually encountered by the license reader
# are displayed. Gradle artifacts retain their full resolved coordinates.
$ErrorActionPreference='Stop'
$versions=[ordered]@{}
foreach($line in Get-Content pubspec.lock){
 if($line -match '^  (\w+):$'){$name=$Matches[1]}
 if($line -match '^    version: "([^"]+)"' -and $Matches[1] -ne '0.0.0'){$versions[$name]=$Matches[1]}
}
$tools=flutter --version --machine|ConvertFrom-Json
$versions['Flutter']=$tools.frameworkVersion
$versions['Dart SDK']=$tools.dartSdkVersion
$versions['SQLite Core']='3.55.0'
$native=[ordered]@{}
foreach($line in Get-Content android/app/gradle.lockfile){
 if($line -match '^(.+:[^:]+):([^=]+)=.*releaseRuntimeClasspath'){$native[$Matches[1]]=$Matches[2]}
}
if($native.Count -lt 40 -or !$versions['sqlite3']){throw 'Incomplete dependency resolution'}
@{packages=$versions;native=$native}|ConvertTo-Json |Set-Content assets/notices/versions.json -Encoding utf8NoBOM
