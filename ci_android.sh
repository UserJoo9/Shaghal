#!/usr/bin/env bash
# بيبني APK أندرويد في GitHub Actions ويجرّب ٣ طرق ورا بعض لحد ما واحدة تنجح:
#   1) release عادي   2) release بدون تصغير الكود (--no-shrink)   3) debug (أضمن، بس أتقل)
# ملخص الأخطاء بيتكتب في صفحة Summary بتاعة التشغيلة، والـ APK في dist/
set -uo pipefail

ORIG_JAVA_HOME="${JAVA_HOME:-}"
ORIG_PATH="$PATH"
ROOT="$(pwd)"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
mkdir -p dist

summarize() {  # $1 = ملف اللوج ، $2 = اسم المحاولة
  {
    echo "### ❌ فشلت المحاولة: $2"
    echo '```'
    awk '/What went wrong/{c=14} c>0{print; c--}' "$1" | head -30 | cut -c1-260
    echo '--- أسطر خطأ ---'
    grep -E "^[[:space:]]*e: |error:|Execution failed|Duplicate class|Missing class|Unresolved reference|Namespace not specified|More than one file|Manifest merger" "$1" | head -25 | cut -c1-260
    echo '```'
  } >> "$SUMMARY"
}

# فحص lint بتاع release (lintVital*) بيقع على JDK 17 (List.removeLast محتاجة Java 21)
# وملوش لازمة في بناء APK. بنستخدم JDK 21 لو موجود، وبنعطّل lintVital بملف init.
INIT_DIR="${GRADLE_USER_HOME:-$HOME/.gradle}/init.d"
INIT_FILE="$INIT_DIR/shaghal-nolint.gradle"

use_jdk21() {
  if [ -n "${JAVA_HOME_21_X64:-}" ] && [ -x "$JAVA_HOME_21_X64/bin/java" ]; then
    export JAVA_HOME="$JAVA_HOME_21_X64"
    export PATH="$JAVA_HOME/bin:$ORIG_PATH"
    echo "بنستخدم JDK 21: $JAVA_HOME"
  else
    echo "JDK 21 مش موجود، هنكمّل بالـ JDK الحالي"
  fi
}
use_orig_jdk() {
  if [ -n "$ORIG_JAVA_HOME" ]; then export JAVA_HOME="$ORIG_JAVA_HOME"; else unset JAVA_HOME; fi
  export PATH="$ORIG_PATH"
}
lint_off() {
  mkdir -p "$INIT_DIR"
  cat > "$INIT_FILE" <<'EOG'
allprojects {
    tasks.configureEach { task ->
        if (task.name.startsWith("lintVital")) {
            task.enabled = false
        }
    }
}
EOG
}
lint_on() { rm -f "$INIT_FILE"; }

# توقيع release بمفتاحك (اختياري): لو الـ Secrets دي موجودة بيتوقّع بيه الـ APK، وبكده تقدر
# تحدّث التطبيق فوق النسخة القديمة. من غيرها بيتوقّع بمفتاح debug بيتغيّر مع كل بناء.
#   ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD
if [ -n "${ANDROID_KEYSTORE_BASE64:-}" ]; then
  export SHAGHAL_SIGNING=1
fi

if ! ./setup_android.sh; then
  { echo "### ❌ فشل إعداد المشروع (setup_android.sh)"; } >> "$SUMMARY"
  exit 1
fi
cd app

if [ "${SHAGHAL_SIGNING:-0}" = "1" ]; then
  KS="${RUNNER_TEMP:-/tmp}/shaghal.jks"
  echo "$ANDROID_KEYSTORE_BASE64" | base64 -d > "$KS"
  printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=%s\nstoreFile=%s\n' \
    "${ANDROID_KEYSTORE_PASSWORD:-}" "${ANDROID_KEY_PASSWORD:-}" "${ANDROID_KEY_ALIAS:-}" "$KS" \
    > android/key.properties
  echo "بنوقّع بالمفتاح اللي إنت ضفته."
fi

build() {  # $1 = اسم المحاولة ، الباقي = أعلام flutter build apk
  local name="$1"; shift
  echo "::group::flutter build apk ($name)"
  flutter build apk "$@" -v > "$ROOT/build-$name.log" 2>&1
  local rc=$?
  tail -n 4 "$ROOT/build-$name.log"
  echo "::endgroup::"
  if [ $rc -ne 0 ]; then
    summarize "$ROOT/build-$name.log" "$name"
    # نطبع الخطأ في اللوج كمان
    awk '/What went wrong/{c=14} c>0{print; c--}' "$ROOT/build-$name.log" | head -30 | cut -c1-260
  fi
  return $rc
}

KIND=""
use_jdk21
lint_off
if build release --release --split-per-abi; then
  KIND="release"
elif build release-noshrink --release --split-per-abi --no-shrink; then
  KIND="release (بدون تصغير الكود)"
else
  # الطريقة المجرّبة (debug): بنرجع للإعدادات الأصلية من غير أي تعديلات
  lint_on
  use_orig_jdk
  if build debug --debug --target-platform android-arm64; then
    KIND="debug (نسخة تجريبية أتقل، بس بتشتغل)"
  fi
fi

if [ -z "$KIND" ]; then
  { echo; echo "**كل المحاولات فشلت.** ابعت صورة من هذه الصفحة."; } >> "$SUMMARY"
  exit 1
fi

OUT=build/app/outputs/flutter-apk
for f in "$OUT"/*.apk; do
  [ -f "$f" ] || continue
  b="$(basename "$f" .apk)"; b="${b#app-}"; b="${b%-release}"
  cp "$f" "$ROOT/dist/Shaghal-$b.apk"
done

{
  echo "## ✅ تم بناء التطبيق ($KIND)"
  echo
  echo "نزّل **Shaghal-apk** من قسم Artifacts تحت، وثبّت:"
  echo '- الأغلب: `Shaghal-arm64-v8a.apk` (أو `Shaghal-debug.apk` لو ده اللي طلع)'
  echo
  echo '```'
  ls -lh "$ROOT/dist"
  echo '```'
} >> "$SUMMARY"
ls -lh "$ROOT/dist"
exit 0
