#!/usr/bin/env bash
# Android Development tools for Gratux. Everything it downloads lives in $ADEV_HOME.
set -u -o pipefail
ROOT=${ADEV_HOME:-$HOME/.android-dev}
PREFIX=${PREFIX:-/usr}
OURS=$ROOT/packages          # pkg packages this tool installed (only these may be removed)
REPO=https://dl.google.com/android/repository
GRADLE=9.9.4 AGP=9.5.3 KOTLIN=2.5.0
TERMUX_REPO=https://packages.termux.dev/apt/termux-main
die() { echo "ERROR: $*" >&2; exit 1; }
PM=$(command -v gtx || command -v pkg) # Gratux's package manager; same commands as pkg
# The Java that builds use: 21 unless the user chose another with "adev java <version>".
JAVA_VERSION=$(cat "$ROOT/java-version" 2>/dev/null || echo 21)
jvm() { echo "$PREFIX/lib/jvm/java-$1-openjdk"; }
mkdir -p "$ROOT/dl" || die "cannot create $ROOT"

IDS="jdk jdk-25 device-tools aapt2 gradle platform-37 build-tools-36 platform-36 platform-34 aidl ssh adb cache"
kind() { case $1 in jdk-25|platform-36|platform-34|aidl|ssh|adb|cache) echo optional ;; *) echo core ;; esac; }
title() { case $1 in
    jdk) echo "Java 21 (JDK)" ;; jdk-25) echo "Java 25 (JDK, newest LTS)" ;; device-tools) echo "aapt, aapt2, zipalign, unzip" ;;
    gradle) echo "Gradle $GRADLE" ;; aapt2) echo "aapt2 for Android 35+ (from Termux)" ;;
    platform-37) echo "Android 17 SDK platform (API 37.1)" ;; build-tools-36) echo "Android build tools 36" ;; platform-36) echo "Android 16 SDK platform (API 36, Capacitor)" ;; platform-34) echo "Android 14 SDK platform (API 34)" ;;
    ssh) echo "SSH client (remote build)" ;;
    adb) echo "adb (other devices)" ;; aidl) echo "AIDL compiler (projects with .aidl files)" ;; cache) echo "Gradle cache (faster rebuilds)" ;; esac; }
size() { case $1 in gradle) echo "about 140 MB download" ;; aapt2) echo "size set by upstream packages" ;; platform-37) echo "about 65 MB download" ;; platform-34) echo "60 MB download" ;; platform-36) echo "about 66 MB download" ;;
    build-tools-36) echo "about 60 MB download" ;; cache) echo "grows with builds" ;; *) echo "size shown by pkg" ;; esac; }
source_of() { case $1 in
    gradle) echo "https://services.gradle.org/distributions/gradle-$GRADLE-bin.zip" ;;
    platform-34) echo "$REPO/platform-34-ext7_r03.zip" ;;
    platform-37) echo "$REPO/platform-37.1_r01.zip" ;;
    platform-36) echo "$REPO/platform-36_r02.zip" ;;
    build-tools-36) echo "$REPO/build-tools_r36_linux.zip" ;;
    aapt2) echo "$TERMUX_REPO" ;;
    cache) echo "Maven Central and Google Maven, during builds" ;;
    *) echo "Gratux package repository: $(packages "$1")" ;; esac; }
packages() { case $1 in jdk) echo openjdk-21 ;; jdk-25) echo openjdk-25 ;; device-tools) echo "aapt aapt2 unzip" ;;
    aidl) echo aidl ;; ssh) echo openssh ;; adb) echo android-tools ;; esac; }
dir_of() { case $1 in gradle) echo "$ROOT/gradle-$GRADLE" ;; aapt2) echo "$ROOT/aapt2" ;;
    platform-37) echo "$ROOT/sdk/platforms/android-37.1" ;; build-tools-36) echo "$ROOT/sdk/build-tools/36.0.0" ;; platform-36) echo "$ROOT/sdk/platforms/android-36" ;; platform-34) echo "$ROOT/sdk/platforms/android-34" ;; cache) echo "$ROOT/gradle-home" ;; esac; }

present() { case $1 in
    jdk) [ -x "$(jvm 21)/bin/java" ] ;; jdk-25) [ -x "$(jvm 25)/bin/java" ] ;;
    device-tools) command -v aapt >/dev/null && command -v aapt2 >/dev/null && command -v zipalign >/dev/null && command -v unzip >/dev/null ;;
    aidl) command -v aidl >/dev/null ;; ssh) command -v ssh >/dev/null ;; adb) command -v adb >/dev/null ;;
    aapt2) [ -x "$ROOT/aapt2/aapt2" ] && "$ROOT/aapt2/aapt2" version >/dev/null 2>&1 ;;
    *) [ -d "$(dir_of "$1")" ] ;; esac; }

known() { case " $IDS " in *" $1 "*) ;; *) die "unknown component: $1" ;; esac; }

# Any other SDK platform or build tools a project asks for: "platform:35", "build-tools:35.0.0".
sdk_package() { # <kind:version>
    local kind=${1%%:*} v=${1#*:} path dir xml=$ROOT/dl/repository.xml url sum
    [[ $v =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "bad SDK version: $v"
    case $kind in platform) path="platforms;android-$v" dir=$ROOT/sdk/platforms/android-$v ;;
        build-tools) path="build-tools;$v" dir=$ROOT/sdk/build-tools/$v ;; *) die "unknown SDK package: $1" ;; esac
    [ -d "$dir" ] && { echo "$path: already available"; return; }
    command -v unzip >/dev/null || die "install device-tools first"
    curl -fsSL --retry 5 -o "$xml" "$REPO/repository2-3.xml" || die "cannot read Google's SDK list"
    read -r url sum < <(awk -v want="path=\"$path\"" '
        index($0,"<remotePackage ") {on=index($0,want)>0}
        !on {next}
        /<archive>/ {u="";c="";h=""}
        match($0,/<checksum[^>]*>[0-9a-f]+/) {c=substr($0,RSTART,RLENGTH); sub(/.*>/,"",c)}
        match($0,/<url>[^<]+/) {u=substr($0,RSTART+5,RLENGTH-5)}
        match($0,/<host-os>[a-z]+/) {h=substr($0,RSTART+9,RLENGTH-9)}
        /<\/archive>/ {if (h=="" || h=="linux") {print u, c; exit}}' "$xml")
    [[ $url =~ ^[A-Za-z0-9._-]+\.zip$ && $sum =~ ^[0-9a-f]{40}$ ]] || die "Google has no package $path"
    download "$REPO/$url" sdk-package.zip sha1sum "$sum"
    unpack sdk-package.zip "$dir"
    echo "Installed: $path"
}

# The compileSdk values written in a project (build files and version catalog).
project_sdks() { # <project>
    { grep -rhoE '\bcompileSdk(Version)?[ =(]+[0-9]+|\brelease\([0-9]+' --include='*.gradle' --include='*.gradle.kts' "$1"
      grep -hiE '^compile-?sdk[A-Za-z_-]* *=' "$1/gradle/libs.versions.toml" 2>/dev/null; } | grep -oE '[0-9]+' | sort -un
}

# Says before a build what an Android Studio project needs and this device lacks.
check_needs() { # <project>
    local v missing=()
    grep -rqE 'externalNativeBuild|ndkVersion' --include='*.gradle' --include='*.gradle.kts' "$1" &&
        die "this project has native (NDK) code, which cannot be built on the phone; build it on a server over SSH"
    for v in $(project_sdks "$1"); do
        compgen -G "$ROOT/sdk/platforms/android-$v" >/dev/null || compgen -G "$ROOT/sdk/platforms/android-$v.*" >/dev/null || missing+=("adev install platform:$v")
    done
    [ ${#missing[@]} -eq 0 ] || die "this project needs more SDK parts. Run: ${missing[*]/%/;}"
}

# ---- dependencies of a module (default: app). Only add and remove change the build file. ----
module_file() { # <project> <module>
    local f
    for f in "$1/$2/build.gradle.kts" "$1/$2/build.gradle"; do [ -f "$f" ] && { echo "$f"; return; }; done
    die "no build file for module $2"
}
latest_of() { # <group> <artifact>: newest stable version on Google Maven or Maven Central
    local path=${1//.//}/$2/maven-metadata.xml base v
    for base in https://dl.google.com/dl/android/maven2 https://repo1.maven.org/maven2; do
        v=$(curl -fsSL --max-time 30 "$base/$path" 2>/dev/null | grep -oE '<version>[^<]+' | cut -d'>' -f2 |
            grep -viE 'alpha|beta|rc|snapshot|-m[0-9]|dev|eap|preview' | sort -V | tail -1)
        [ -n "$v" ] && { echo "$v"; return; }
    done
    return 1
}
deps() { # <project> list|outdated|search <words>|add <group:artifact[:version]>|remove <group:artifact> [module]
    local p=$1 act=${2:-list} arg=${3:-} module=${4:-app} f g a v line new
    case $act in list|outdated) module=${3:-app} ;; esac
    if [ "$act" = search ]; then
        [[ $arg =~ ^[A-Za-z0-9._:-]+$ ]] || die "search with one word"
        curl -fsSL --max-time 30 "https://search.maven.org/solrsearch/select?q=$arg&rows=15&wt=json" |
            grep -oE '"id":"[^"]+","g":"[^"]+","a":"[^"]+","latestVersion":"[^"]+"' | sed 's/"id":"\([^"]*\)".*"latestVersion":"\([^"]*\)"/\1:\2/' || die "nothing found (searches Maven Central; add AndroidX by its full name)"
        return
    fi
    f=$(module_file "$p" "$module") || exit 1
    case $act in
        list) grep -E '^\s*[A-Za-z]*([Ii]mplementation|api|compileOnly|runtimeOnly|ksp|kapt)\b' "$f" | sed 's/^ *//' || echo "no dependencies" ;;
        outdated)
            grep -oE "[\"'][A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+:[0-9][A-Za-z0-9_.-]*[\"']" "$f" | tr -d "\"'" | while IFS=: read -r g a v; do
                new=$(latest_of "$g" "$a") || continue
                [ "$new" != "$v" ] && [ "$(printf '%s\n' "$v" "$new" | sort -V | tail -1)" = "$new" ] && echo "$g:$a $v -> $new"
            done; echo "== checked (versions from a catalog or BOM are not listed)" ;;
        add)
            [[ $arg =~ ^[A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+(:[A-Za-z0-9_.+-]+)?$ ]] || die "give group:artifact or group:artifact:version"
            IFS=: read -r g a v <<<"$arg"
            [ -n "$v" ] || v=$(latest_of "$g" "$a") || die "not found: $g:$a"
            grep -qE "[\"']$g:$a[:\"']" "$f" && die "$g:$a is already there; remove it first"
            case $f in *.kts) line="    implementation(\"$g:$a:$v\")" ;; *) line="    implementation \"$g:$a:$v\"" ;; esac
            if grep -qE '^dependencies[[:space:]]*\{[[:space:]]*$' "$f"; then
                awk -v l="$line" '{print} !d && /^dependencies[[:space:]]*\{[[:space:]]*$/ {print l; d=1}' "$f" >"$f.new" && mv "$f.new" "$f"
            else printf '\ndependencies {\n%s\n}\n' "$line" >>"$f"; fi
            echo "Added $g:$a:$v to $module. It downloads at the next build." ;;
        remove)
            [[ $arg =~ ^[A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+$ ]] || die "give group:artifact"
            grep -qE "[\"']$arg[:\"']" "$f" || die "$arg is not written directly in $module (a version catalog entry is edited in gradle/libs.versions.toml)"
            sed -i "/^[[:space:]]*[A-Za-z]*\([ (]\)[\"']${arg//./\\.}[:\"']/d" "$f"
            echo "Removed $arg from $module" ;;
        *) die "deps: list, outdated, search, add or remove" ;;
    esac
}

# id|kind|state|title|size|source
list() {
    local id state
    for id in $IDS; do
        state=missing
        if present "$id"; then
            state=installed
            if [ -n "$(packages "$id")" ] && ! grep -qs "^$id " "$OURS"; then state=reused; fi
        fi
        echo "$id|$(kind "$id")|$state|$(title "$id")|$(size "$id")|$(source_of "$id")"
    done
    echo "free|$(df -Pk "$ROOT" | awk 'NR==2 {print int($4/1024)}')"
}

# download <url> <file> <sha1sum|sha256sum> <expected>; resumes after an interruption
download() {
    local out=$ROOT/dl/$2
    echo "$4  $out" | "$3" -c - >/dev/null 2>&1 && return
    echo "Downloading $1"
    curl -fL --retry 5 -C - -o "$out" "$1" || die "download stopped; run install again to resume"
    echo "$4  $out" | "$3" -c - >/dev/null || { rm -f "$out"; die "checksum mismatch, file removed"; }
}

unpack() { # <zip> <destination>: a failed run leaves nothing half installed
    local tmp=$ROOT/tmp
    rm -rf "$tmp" && mkdir -p "$tmp" "$(dirname "$2")"
    unzip -q "$ROOT/dl/$1" -d "$tmp" || die "extraction failed"
    mv "$tmp"/* "$2" && rm -rf "$tmp" "$ROOT/dl/$1"
}

# Upstream Termux aapt2 and its libraries, unpacked privately; installed packages are not touched.
# Checksums come from the repository index fetched over HTTPS (its signature is not verified).
install_aapt2() {
    local tmp=$ROOT/aapt2.tmp arch p file sum usr
    case $(uname -m) in aarch64) arch=aarch64 ;; x86_64) arch=x86_64 ;; arm*) arch=arm ;; *) die "unsupported CPU" ;; esac
    rm -rf "$tmp" && mkdir -p "$tmp/root"
    curl -fsSL --retry 5 -o "$tmp/Packages" "$TERMUX_REPO/dists/stable/main/binary-$arch/Packages" || die "cannot read the package index"
    for p in aapt2 aapt libprotobuf abseil-cpp fmt libc++ libexpat libpng libzopfli zlib; do
        file=$(awk -v p="$p" '$1=="Package:"{on=($2==p)} on && $1=="Filename:"{print $2; exit}' "$tmp/Packages")
        sum=$(awk -v p="$p" '$1=="Package:"{on=($2==p)} on && $1=="SHA256:"{print $2; exit}' "$tmp/Packages")
        [ -n "$file" ] && [ -n "$sum" ] || die "package missing upstream: $p"
        download "$TERMUX_REPO/$file" "$p.deb" sha256sum "$sum"
        dpkg-deb -x "$ROOT/dl/$p.deb" "$tmp/root" || die "extraction failed: $p"
        rm -f "$ROOT/dl/$p.deb"
    done
    usr=$ROOT/aapt2/root/data/data/com.termux/files/usr
    printf '#!/system/bin/sh\nLD_LIBRARY_PATH="%s/lib" exec "%s/bin/aapt2" "$@"\n' "$usr" "$usr" >"$tmp/aapt2"
    chmod +x "$tmp/aapt2"
    rm -rf "$ROOT/aapt2" && mv "$tmp" "$ROOT/aapt2"
}

# The downloaded zip has no package.xml, and AGP does not find a minor-version platform without it.
platform_xml() {
    cat >"$(dir_of platform-37)/package.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<ns2:repository xmlns:ns2="http://schemas.android.com/repository/android/common/02" xmlns:ns6="http://schemas.android.com/sdk/android/repo/repository2/04">
<localPackage path="platforms;android-37.1" obsolete="false">
<type-details xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="ns6:platformDetailsType"><api-level>37.1</api-level><codename></codename><extension-level>23</extension-level><base-extension>true</base-extension><layoutlib api="15"/></type-details>
<revision><major>1</major></revision>
<display-name>Android SDK Platform 37.1</display-name>
</localPackage>
</ns2:repository>
XML
}

install() {
    case $1 in platform:*|build-tools:*) sdk_package "$1"; return ;; esac
    known "$1"
    [ "$1" = cache ] && die "the cache fills itself during builds"
    if present "$1"; then echo "$(title "$1"): already available"; return; fi
    if [ -n "$(packages "$1")" ]; then
        local p
        for p in $(packages "$1"); do
            dpkg -s "$p" >/dev/null 2>&1 && continue
            "$PM" install -y "$p" || die "gtx could not install $p"
            echo "$1 $p" >>"$OURS"
        done
    else
        command -v unzip >/dev/null || die "install device-tools first"
        case $1 in
            aapt2) install_aapt2 ;;
            platform-37) download "$(source_of "$1")" platform37.zip sha1sum 62aeba1ec09c2b1fdf888e79549daf678fa0d75f; unpack platform37.zip "$(dir_of "$1")"; platform_xml ;;
            build-tools-36) download "$(source_of "$1")" build-tools36.zip sha1sum b0b6376977657e8ad9b969bacf4093601da2c6fb; unpack build-tools36.zip "$(dir_of "$1")" ;;
            gradle) download "$(source_of "$1")" gradle.zip sha256sum b2e9488498a2495d12f499d55c9a16fc48b1961ef051d384e13276e333de9f9b; unpack gradle.zip "$(dir_of "$1")" ;;
            platform-36) download "$(source_of "$1")" platform36.zip sha1sum 2c1a80dd4d9f7d0e6dd336ec603d9b5c55a6f576; unpack platform36.zip "$(dir_of "$1")" ;;
            platform-34) download "$(source_of "$1")" platform.zip sha1sum 1f2e9478d6a7601425ceaa553311dc43191f103d; unpack platform.zip "$(dir_of "$1")" ;;
        esac
    fi
    present "$1" || die "installed but not working: $1"
    echo "Installed: $(title "$1")"
}

# For the uninstall dialog: only what this extension may remove.
cleanup_list() {
    local id
    for id in $IDS; do
        present "$id" || continue
        if [ -n "$(packages "$id")" ] && ! grep -qs "^$id " "$OURS"; then continue; fi
        echo "$id|$(title "$id")|$(size "$id")"
    done
}

cleanup() {
    local id order="" failed=0
    # Reverse install order, so a tool goes before what it depends on.
    for id in $IDS; do case " $* " in *" $id "*) order="$id $order" ;; esac; done
    for id in $order; do (remove "$id") || failed=1; done
    return $failed
}

remove() {
    known "$1"
    if [ -n "$(packages "$1")" ]; then
        grep -qs "^$1 " "$OURS" || die "$(title "$1") was not installed by this extension, so it stays"
        local p
        # dpkg -r refuses while another package needs it; that package then stays.
        for p in $(awk -v id="$1" '$1==id {print $2}' "$OURS"); do
            if dpkg -r "$p"; then grep -v "^$1 $p\$" "$OURS" >"$OURS.tmp"; mv "$OURS.tmp" "$OURS"
            else echo "Kept $p (something else needs it)"; fi
        done
    else
        rm -rf -- "$(dir_of "$1")"
        echo "Removed: $(title "$1")"
    fi
}

install_core() { local id; for id in device-tools jdk aapt2 gradle platform-37 build-tools-36; do install "$id"; done; }

need_node() { command -v npm >/dev/null 2>&1 || die "Node.js is needed: gtx install nodejs-lts"; }

# com.example.<project name>, so two projects never fight over one installed app.
app_id() { # <project directory>
    local n
    n=$(basename "$1" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_')
    case $n in ""|[0-9_]*) n=app$n ;; esac
    case $n in abstract|assert|boolean|break|byte|case|catch|char|class|const|continue|default|do|double|else|enum|extends|final|finally|float|for|goto|if|implements|import|instanceof|int|interface|long|native|new|package|private|protected|public|return|short|static|strictfp|super|switch|synchronized|this|throw|throws|transient|try|void|volatile|while|true|false|null|as|fun|in|is|object|typealias|typeof|val|var|when) n=${n}app ;; esac
    echo "com.example.$n"
}

# The package the user typed: at least two dot-separated names that Java and Kotlin accept.
check_package() {
    local part
    [[ $1 =~ ^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$ ]] || die "package name must look like com.yourname.app: $1"
    for part in ${1//./ }; do
        case $part in abstract|assert|boolean|break|byte|case|catch|char|class|const|continue|default|do|double|else|enum|extends|final|finally|float|for|goto|if|implements|import|instanceof|int|interface|long|native|new|package|private|protected|public|return|short|static|strictfp|super|switch|synchronized|this|throw|throws|transient|try|void|volatile|while|true|false|null|as|fun|in|is|object|typealias|typeof|val|var|when) die "package name cannot use the reserved word \"$part\"" ;; esac
    done
}

new_capacitor() { # web app in an Android shell; Java only, so it builds on the phone
    need_node
    mkdir -p "$1/www" && cd "$1" || die "cannot create $1"
    printf '{ "name": "app", "version": "1.0.0", "private": true }\n' >package.json
    printf '<!doctype html>\n<meta name="viewport" content="width=device-width,initial-scale=1">\n<h1>Hello from Gratux</h1>\n' >www/index.html
    npm install --no-audit --no-fund @capacitor/core@8 @capacitor/android@8 && npm install --no-audit --no-fund -D @capacitor/cli@8 || die "npm install failed"
    npx cap init App "$2" --web-dir www && npx cap add android || die "Capacitor could not create the Android project"
    # Capacitor's Gradle plugin defaults to build tools 35; this extension installs 36. Only the new project is changed.
    printf '\nsubprojects { afterEvaluate { if (it.hasProperty("android")) { it.android.buildToolsVersion = "36.0.0" } } }\n' >>android/build.gradle
    echo "Created capacitor project in $1"
}

new_expo() {
    need_node
    npx --yes create-expo-app@latest "$1" --template blank || die "could not create the React Native project"
    echo "Created react-native project in $1. Run it with: cd $1 && npx expo start (open it in Expo Go)"
}

new_flutter() {
    command -v flutter >/dev/null 2>&1 || die "Flutter is not available on this phone. Open an SSH folder on a server that has Flutter and run there: flutter create <name>"
    flutter create "$1"
}

use_java() { # [21|25]; without a version, shows the one in use
    case ${1:-} in
        "") echo "Builds use Java $JAVA_VERSION" ;;
        21|25) [ -x "$(jvm "$1")/bin/java" ] || die "install it first: adev install $([ "$1" = 21 ] && echo jdk || echo jdk-$1)"
            echo "$1" >"$ROOT/java-version"; echo "Builds now use Java $1" ;;
        *) die "Java 21 or 25" ;;
    esac
}

new_project() { # <directory> <compose|views|java|capacitor|react-native|flutter> [package]
    local p=$1 type=${2:-compose} pkg=${3:-}
    [ -e "$p" ] && die "$p already exists"
    [ -n "$pkg" ] || pkg=$(app_id "$p")
    check_package "$pkg"
    case $type in
        java|compose|views) ;;
        capacitor) new_capacitor "$p" "$pkg"; return ;;
        react-native|expo) new_expo "$p"; return ;;
        flutter) new_flutter "$p"; return ;;
        *) die "type must be compose, views, java, capacitor, react-native or flutter" ;;
    esac
    local id label
    id=$pkg
    label=$(basename "$p" | tr -d '<>&"@?\\'\'); label=${label:-My App}
    local src=$p/app/src/main/java/${id//.//}
    mkdir -p "$src"
    cat >"$p/settings.gradle" <<EOF
pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = "app"
include ":app"
EOF
    printf 'org.gradle.jvmargs=-Xmx1280m\nandroid.useAndroidX=true\n' >"$p/gradle.properties"
    cat >"$p/app/src/main/AndroidManifest.xml" <<EOF
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="$label">
        <activity android:name=".MainActivity" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF
    local plugins='id "com.android.application"' extra=''
    local root="id \"com.android.application\" version \"$AGP\" apply false"
    if [ "$type" = compose ]; then
        plugins+='; id "org.jetbrains.kotlin.plugin.compose"'
        root+="
    id \"org.jetbrains.kotlin.plugin.compose\" version \"$KOTLIN\" apply false"
        extra='    buildFeatures { compose true }
}
dependencies {
    implementation platform("androidx.compose:compose-bom:2026.12.00")
    implementation "androidx.compose.material3:material3"
    implementation "androidx.activity:activity-compose:1.13.1"'
        cat >"$src/MainActivity.kt" <<EOF
package $id

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.Text

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { Text("Hello from Gratux") }
    }
}
EOF
    elif [ "$type" = views ]; then
        # AGP 9 compiles Kotlin itself; the screen is an XML layout.
        mkdir -p "$p/app/src/main/res/layout"
        cat >"$src/MainActivity.kt" <<EOF
package $id

import android.app.Activity
import android.os.Bundle

class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
    }
}
EOF
        cat >"$p/app/src/main/res/layout/activity_main.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:gravity="center"
    android:orientation="vertical">

    <TextView
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:text="Hello from Gratux" />
</LinearLayout>
EOF
    else
        printf 'package %s;\npublic class MainActivity extends android.app.Activity {}\n' "$id" >"$src/MainActivity.java"
    fi
    printf 'plugins {\n    %s\n}\n' "$root" >"$p/build.gradle"
    cat >"$p/app/build.gradle" <<EOF
plugins { $plugins }
android {
    namespace "$id"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig { applicationId "$id"; minSdk 26; targetSdk 37; versionCode 1; versionName "1.0" }
    compileOptions { sourceCompatibility JavaVersion.VERSION_17; targetCompatibility JavaVersion.VERSION_17 }
$extra
}
EOF
    echo "Created $type project in $p"
}

check_project() { [ -f "$1/settings.gradle" ] || [ -f "$1/settings.gradle.kts" ] || die "not a Gradle project: $1"; }
check_task() { [[ $1 =~ ^[A-Za-z:][A-Za-z0-9:_-]*$ ]] || die "bad task name: $1"; }

build() { # <project> [task]; the project's own files are never changed
    local p=$1 task=${2:-assembleDebug} id missing=()
    if [ -f "$p/pubspec.yaml" ]; then
        command -v flutter >/dev/null 2>&1 || die "Flutter is not available on this device; build this project on a server over SSH"
        (cd "$p" && flutter build apk --debug); return
    fi
    if [ ! -f "$p/settings.gradle" ] && [ -f "$p/package.json" ]; then
        if ls "$p"/capacitor.config.* >/dev/null 2>&1; then
            (cd "$p" && npx cap sync android) || die "cap sync failed"
            p=$p/android
        elif grep -q '"react-native"' "$p/package.json"; then
            die "React Native native builds need the Android NDK, which does not run on the phone. Use 'npx expo start' with Expo Go, or build on a server over SSH"
        fi
    fi
    check_project "$p"; check_task "$task"
    for id in device-tools aapt2 platform-37 build-tools-36; do present "$id" || missing+=("$id"); done
    [ -f "$p/gradlew" ] || present gradle || missing+=(gradle)
    [ ${#missing[@]} -eq 0 ] || die "install first: ${missing[*]}"
    [ -f "$(dir_of platform-37)/package.xml" ] || platform_xml
    check_needs "$p"
    local sdk_dir
    sdk_dir=$(sed -n 's/^sdk\.dir=//p' "$p/local.properties" 2>/dev/null)
    [ -z "$sdk_dir" ] || [ "$sdk_dir" = "$ROOT/sdk" ] || die "local.properties points to $sdk_dir; remove that line to build here"
    local t real
    local bt
    for bt in "$ROOT"/sdk/build-tools/*/; do
        for t in aapt zipalign aidl; do real=$(command -v $t) && ln -sf "$real" "$bt$t"; done
        ln -sf "$ROOT/aapt2/aapt2" "${bt}aapt2"
    done
    [ -x "$(jvm "$JAVA_VERSION")/bin/java" ] || die "Java $JAVA_VERSION is not installed; run: adev java 21"
    export JAVA_HOME=$(jvm "$JAVA_VERSION") ANDROID_HOME=$ROOT/sdk ANDROID_SDK_ROOT=$ROOT/sdk
    export ANDROID_USER_HOME=$ROOT/android-user GRADLE_USER_HOME=$ROOT/gradle-home
    mkdir -p "$PREFIX/tmp" || die "cannot create $PREFIX/tmp"   # Java's temp folder; may be missing
    local run=("$ROOT/gradle-$GRADLE/bin/gradle")
    [ -f "$p/gradlew" ] && run=("$p/gradlew")
    SECONDS=0
    # Android kills the whole app when a build takes too much memory, so small phones build slower.
    local heap=1280m workers=() ram
    ram=$(awk '/^MemTotal/ {print int($2/1024)}' /proc/meminfo)
    [ "${ram:-8000}" -lt 5000 ] && heap=1024m workers=(--max-workers=2 --no-parallel)
    sh "${run[@]}" -p "$p" "$task" --console=plain "${workers[@]}" \
        -Dorg.gradle.jvmargs=-Xmx"${ADEV_HEAP:-$heap}" \
        -Pandroid.aapt2FromMavenOverride="$ROOT/aapt2/aapt2" \
        -Pandroid.builder.sdkDownload=false \
        -Pkotlin.compiler.execution.strategy=in-process
    local rc=$?
    echo "== build exit $rc after ${SECONDS}s"
    [ $rc -eq 0 ] && find "$p" -path '*/build/outputs/*' \( -name '*.apk' -o -name '*.aab' \)
    return $rc
}

# Makes a folder, ZIP or Git URL ready to open; the last line is PROJECT=<folder>.
import_project() {
    local src=$1 base=$HOME/AndroidProjects name dest found
    [ -n "$src" ] || die "give a folder, a .zip file or a Git URL"
    if [ -d "$src" ]; then
        dest=$(cd "$src" && pwd)
    else
        name=$(basename "${src%/}"); name=${name%.zip}; name=${name%.git}; name=${name##*:}
        name=$(printf %s "$name" | tr -c 'A-Za-z0-9._-' _)
        case $name in ''|.*) die "cannot make a folder name from: $src" ;; esac
        dest=$base/$name
        [ -e "$dest" ] && die "$dest already exists; open that folder or rename it"
        mkdir -p "$base"
        case $src in
            https://*|ssh://*|git@*)
                command -v git >/dev/null || die "install git first: gtx install git"
                GIT_TERMINAL_PROMPT=0 git clone --depth 1 -- "$src" "$dest" || die "git clone failed" ;;
            *.zip)
                [ -f "$src" ] || die "no such file: $src"
                command -v unzip >/dev/null || die "install unzip first"
                unzip -q "$src" -d "$dest" || { rm -rf -- "$dest"; die "could not unzip"; } ;;
            *) die "not a folder, .zip file or Git URL: $src" ;;
        esac
        # A PC's SDK path would stop the build. Only this new copy is changed.
        find "$dest" -maxdepth 4 -name local.properties -exec sed -i 's/^sdk\.dir=/#sdk.dir=/' {} +
    fi
    # Flutter, React Native and Capacitor projects open at their own root.
    if [ -f "$dest/pubspec.yaml" ] || [ -f "$dest/package.json" ]; then echo "PROJECT=$dest"; return; fi
    found=$(find "$dest" -maxdepth 3 \( -name settings.gradle -o -name settings.gradle.kts \) -printf '%d %h\n' | sort -n | head -1 | cut -d' ' -f2-)
    [ -n "$found" ] || die "no settings.gradle found in $dest"
    echo "PROJECT=$found"
}

newest_apk() {
    local apk
    apk=$(find "$1" -path '*/build/*' -name '*.apk' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
    [ -n "$apk" ] || die "no APK yet, build first"
    echo "$apk"
}

# Opens Android's installer where the Gratux build allows it, else falls back to Downloads.
install_apk() { # <project>
    local apk
    apk=$(newest_apk "$1") || exit 1
    if [ "${GRATUX_APK_INSTALL:-}" != 1 ]; then
        echo "This Gratux build cannot install APKs directly."
        export_apk "$1"
        return
    fi
    termux-share -a view -d -c application/vnd.android.package-archive "$apk" || die "could not open the installer"
    echo "Installer opened. The first time, allow Gratux to install apps, then tap Install."
}

export_apk() { # copies the newest APK to Downloads, where the user can tap it to install
    local apk
    apk=$(newest_apk "$1") || exit 1
    local out=$HOME/storage/downloads
    [ -d "$out" ] || die "no storage access: run 'termux-setup-storage' once"
    cp "$apk" "$out/$(basename "$(cd "$1" && pwd)")-$(basename "$apk")" || die "cannot write to Downloads"
    echo "Saved to Downloads/$(basename "$(cd "$1" && pwd)")-$(basename "$apk"). Open it in your Files app to install."
}

# ---- backup: one file in Downloads, which stays when Gratux is uninstalled ----
BACKUP=${ADEV_BACKUP:-$HOME/storage/downloads/gratux-android-tools.tar}

# The given packages and everything installed that they depend on.
closure() {
    local queue=("$@") seen=" " p
    while [ ${#queue[@]} -gt 0 ]; do
        p=${queue[0]}; queue=("${queue[@]:1}")
        case $seen in *" $p "*) continue ;; esac
        dpkg -s "$p" >/dev/null 2>&1 || continue
        seen+="$p "; echo "$p"
        queue+=($(dpkg-query -W -f='${Pre-Depends},${Depends}' "$p" | tr ',' '\n' | sed 's/|.*//; s/([^)]*)//; s/:any//; s/ //g'))
    done
}

backup() {
    local debs=$ROOT/debs id p v f wanted=() parts=() missed=()
    [ -d "$(dirname "$BACKUP")" ] || die "no storage access: run 'termux-setup-storage' once"
    for id in $IDS; do [ -n "$(packages "$id")" ] && present "$id" && wanted+=($(packages "$id")); done
    [ ${#wanted[@]} -gt 0 ] || [ -d "$ROOT/gradle-$GRADLE" ] || [ -d "$ROOT/sdk" ] || die "nothing installed yet, nothing to back up"
    mkdir -p "$debs"
    for p in $(closure "${wanted[@]}"); do
        v=$(dpkg-query -W -f='${Version}' "$p")
        f="${p}_${v//:/%3a}_*.deb"   # apt's cache writes the epoch ':' as %3a
        compgen -G "$debs/${p}_${v}_*.deb" >/dev/null && continue
        compgen -G "$debs/$f" >/dev/null && continue
        rm -f "$debs/${p}"_*.deb
        if compgen -G "$PREFIX/var/cache/apt/archives/$f" >/dev/null; then cp "$PREFIX/var/cache/apt/archives/"$f "$debs/"
        else echo "Fetching package $p for the backup"; (cd "$debs" && apt-get download "$p" >/dev/null) || missed+=("$p"); fi
    done
    [ -x "$ROOT/gradle-$GRADLE/bin/gradle" ] && JAVA_HOME=$(jvm "$JAVA_VERSION") GRADLE_USER_HOME=$ROOT/gradle-home sh "$ROOT/gradle-$GRADLE/bin/gradle" --stop >/dev/null 2>&1
    for p in "gradle-$GRADLE" aapt2 sdk gradle-home debs packages; do [ -e "$ROOT/$p" ] && parts+=("$p"); done
    echo "Writing $BACKUP"
    tar -C "$ROOT" --exclude=gradle-home/daemon -cf "$BACKUP.part" "${parts[@]}" || { rm -f "$BACKUP.part"; die "backup failed (is there enough free space?)"; }
    mv "$BACKUP.part" "$BACKUP"
    sha256sum "$BACKUP" | cut -d' ' -f1 >"$BACKUP.sha256"
    [ ${#missed[@]} -eq 0 ] || echo "Not in the backup, will need a download: ${missed[*]}"
    echo "Backup ready: $(du -h "$BACKUP" | cut -f1)"
}

restore() {
    local tmp=$ROOT/restore d p f need=()
    [ -f "$BACKUP" ] || die "no backup at $BACKUP"
    [ "$(sha256sum "$BACKUP" | cut -d' ' -f1)" = "$(cat "$BACKUP.sha256" 2>/dev/null)" ] || die "backup is damaged (checksum does not match)"
    tar -tf "$BACKUP" | grep -qE '^/|(^|/)\.\.(/|$)' && die "backup has unsafe paths"
    rm -rf "$tmp" && mkdir -p "$tmp" && tar -C "$tmp" -xf "$BACKUP" || die "extraction failed"
    # Only fills in what is missing; nothing present is overwritten.
    for d in "gradle-$GRADLE" aapt2 sdk/platforms/android-34 sdk/platforms/android-36 sdk/platforms/android-37.1 sdk/build-tools/34.0.0 sdk/build-tools/36.0.0 sdk/licenses gradle-home debs; do
        [ -e "$tmp/$d" ] && [ ! -e "$ROOT/$d" ] && mkdir -p "$(dirname "$ROOT/$d")" && mv "$tmp/$d" "$ROOT/$d" && echo "Restored $d"
    done
    for f in "$tmp"/debs/*.deb "$ROOT"/debs/*.deb; do
        [ -f "$f" ] || continue
        p=$(dpkg-deb -f "$f" Package)
        dpkg -s "$p" >/dev/null 2>&1 || need+=("$f")
    done
    if [ ${#need[@]} -gt 0 ]; then dpkg -i "${need[@]}" || die "some packages did not install"; fi
    # Keep the record of what this extension installed, so Remove still works.
    if [ -f "$tmp/packages" ]; then sort -u "$tmp/packages" $([ -f "$OURS" ] && echo "$OURS") >"$OURS.tmp" && mv "$OURS.tmp" "$OURS"; fi
    rm -rf "$tmp"
    echo "Restore finished"
}

# Builds on another machine that has a JDK and the Android SDK. Needs key based SSH login.
remote() { # <user@host> <project> [task]
    local host=$1 p=$2 task=${3:-assembleDebug}
    [[ $host =~ ^[A-Za-z0-9_][A-Za-z0-9_.@-]*$ ]] || die "bad SSH host: $host"
    check_project "$p"; check_task "$task"
    local ssh=${ADEV_SSH:-ssh} dir rc
    command -v "$ssh" >/dev/null || die "install the SSH client first"
    dir=$($ssh "$host" 'mktemp -d') || die "cannot connect to $host"
    [[ $dir =~ ^/[A-Za-z0-9._/-]+$ ]] || die "unexpected reply from server"
    echo "Uploading project (signing keys and local.properties stay here)"
    tar -C "$p" --exclude=./build --exclude='*/build' --exclude=.gradle --exclude=.git \
        --exclude=local.properties --exclude='*.jks' --exclude='*.keystore' -czf - . |
        $ssh "$host" "tar -xzf - -C '$dir'" || die "upload failed"
    $ssh "$host" "export PATH=\"\$HOME/.gratux/bin:\$PATH\"; export ANDROID_HOME=\"\${ANDROID_HOME:-\$HOME/Android/Sdk}\"; cd '$dir' && if [ -f gradlew ]; then sh gradlew $task; else gradle $task; fi"
    rc=$?
    if [ $rc -eq 0 ]; then
        mkdir -p "$p/build/remote-apk"
        $ssh "$host" "cd '$dir' && find . -path '*/build/outputs/*' \\( -name '*.apk' -o -name '*.aab' \\) | tar -czf - -T -" |
            tar -xzf - -C "$p/build/remote-apk" || rc=1
        find "$p/build/remote-apk" -type f
    fi
    $ssh "$host" "rm -rf -- '$dir'"
    echo "== remote build exit $rc"
    return $rc
}

cmd=${1:-list}; shift || true
case $cmd in
    list) list ;;
    install) install "$1" ;;
    install-core) install_core ;;
    remove) remove "$1" ;;
    cleanup-list) cleanup_list ;;
    cleanup) cleanup "$@" ;;
    java) use_java "${1:-}" ;;
    deps) deps "$@" ;;
    new) new_project "$1" "${2:-compose}" "${3:-}" ;;
    build) build "$1" "${2:-}" ;;
    import) import_project "${1:-}" ;;
    export) export_apk "$1" ;;
    backup) backup ;;
    restore) restore ;;
    install-apk) install_apk "$1" ;;
    remote) remote "$1" "$2" "${3:-}" ;;
    *) die "usage: adev list|install <id>|install-core|remove <id>|java [21|25]|deps <dir> list|outdated|search|add|remove|new <dir> <compose|views|java|capacitor|react-native|flutter>|build <dir> [task]|install-apk <dir>|export <dir>|backup|restore|remote <user@host> <dir> [task]" ;;
esac
