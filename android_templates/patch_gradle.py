#!/usr/bin/env python3
"""يعدّل gradle بتاع app/android بعد flutter create:
1) minSdk = 29 (أندرويد 10 فما فوق؛ ffmpeg_kit محتاج 24 على الأقل).
2) توقيع release من android/key.properties، وده بيتفعّل بس لو SHAGHAL_SIGNING=1
   (الـ workflow بيحطها لما تضيف Secrets التوقيع). غير كده build.gradle.kts بيفضل
   زي ما flutter create عامله (توقيع debug).
شغّله من جوّه فولدر app.
"""
import os
import pathlib
import re
import sys

MIN_SDK = 29  # أندرويد 10+

app_dir = pathlib.Path("android/app")
kts = app_dir / "build.gradle.kts"
groovy = app_dir / "build.gradle"

if kts.exists():
    path, is_kts = kts, True
elif groovy.exists():
    path, is_kts = groovy, False
else:
    sys.exit("patch_gradle: ما لقيتش android/app/build.gradle(.kts)")

s = path.read_text(encoding="utf-8")

# ---- 1) minSdk ----
if is_kts:
    s, n = re.subn(r"minSdk\s*=\s*[^\n]+", f"minSdk = {MIN_SDK}", s)
else:
    s, n = re.subn(r"minSdkVersion\s+[^\n]+", f"minSdkVersion {MIN_SDK}", s)
if n == 0:
    sys.exit("patch_gradle: ما لقيتش سطر minSdk، عدّله يدويًا إلى 29")
print(f"patch_gradle: minSdk -> {MIN_SDK}")

# ---- 1b) compileSdk ----
# permission_handler_android الجديدة بتطلب compileSdk 37 أو أحدث، وقالب Flutter بيستخدم 36.
# maxOf بيخلّي القيمة 37 على الأقل ولو Flutter رفعها لاحقًا يفضل الأعلى.
MIN_COMPILE_SDK = 37
if is_kts:
    s, n2 = re.subn(
        r"compileSdk\s*=\s*[^\n]+",
        f"compileSdk = maxOf(flutter.compileSdkVersion, {MIN_COMPILE_SDK})",
        s,
    )
else:
    s, n2 = re.subn(
        r"compileSdkVersion\s+[^\n]+",
        f"compileSdkVersion Math.max(flutter.compileSdkVersion, {MIN_COMPILE_SDK})",
        s,
    )
if n2 == 0:
    sys.exit("patch_gradle: ما لقيتش سطر compileSdk، عدّله يدويًا إلى 37")
print(f"patch_gradle: compileSdk -> max(flutter, {MIN_COMPILE_SDK})")

# ---- 2) توقيع اختياري ----
if os.environ.get("SHAGHAL_SIGNING") != "1":
    print("patch_gradle: من غير توقيع release (debug)")
elif is_kts:
    if "keystoreProperties" not in s:
        header = (
            "val keystoreProperties = Properties()\n"
            'val keystorePropertiesFile = rootProject.file("key.properties")\n'
            "if (keystorePropertiesFile.exists()) {\n"
            "    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }\n"
            "}\n\n"
        )
        signing = (
            "    signingConfigs {\n"
            '        create("release") {\n'
            "            if (keystorePropertiesFile.exists()) {\n"
            '                keyAlias = keystoreProperties["keyAlias"] as String\n'
            '                keyPassword = keystoreProperties["keyPassword"] as String\n'
            '                storeFile = file(keystoreProperties["storeFile"] as String)\n'
            '                storePassword = keystoreProperties["storePassword"] as String\n'
            "            }\n"
            "        }\n"
            "    }\n\n"
        )
        s, a = re.subn(r"(?m)^android\s*\{", lambda m: header + m.group(0), s, count=1)
        s = "import java.util.Properties\n\n" + s
        s, b = re.subn(r"(?m)^(\s*)buildTypes\s*\{", lambda m: signing + m.group(0), s, count=1)
        s, c = re.subn(
            r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
            'signingConfig = if (keystorePropertiesFile.exists()) '
            'signingConfigs.getByName("release") else signingConfigs.getByName("debug")',
            s,
        )
        if not (a and b and c):
            print("patch_gradle: تحذير: ما قدرتش أضيف التوقيع الاختياري (الـ APK هيتوقّع بـ debug)")
        else:
            print("patch_gradle: توقيع release اختياري من key.properties")
else:
    print("patch_gradle: build.gradle (Groovy): تخطّيت التوقيع الاختياري")

path.write_text(s, encoding="utf-8")
