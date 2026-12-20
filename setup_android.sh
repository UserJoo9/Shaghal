#!/usr/bin/env bash
# يولّد مشروع أندرويد (محتاج Flutter + Android SDK + JDK 17). من جوّه فولدر الريبو:
#   chmod +x setup_android.sh && ./setup_android.sh
#   cd app && flutter run                          # على جهاز/محاكي
#   cd app && flutter build apk --release --split-per-abi
# في الـ CI بنستخدم ci_android.sh (بيجرّب release ثم release بدون shrink ثم debug).
set -euo pipefail

flutter create --platforms=android --project-name shaghal --org com.yalkhodary app
rm -rf app/test
cp -R lib/. app/lib/
mkdir -p app/assets/icon
cp assets/icon/icon.png app/assets/icon/icon.png
cp flutter_launcher_icons_android.yaml app/flutter_launcher_icons.yaml
cd app

# media_kit_libs_android_video بدل media_kit_libs_ios_video
flutter pub add flutter_riverpod media_kit media_kit_video media_kit_libs_android_video path_provider path file_picker:^10.0.0 audio_service audio_session audio_metadata_reader youtube_explode_dart:^3.1.0 webview_flutter:^4.14.0 dio:^5.11.1 app_links:^7.2.2 ffmpeg_kit_flutter_new:^5.0.0 permission_handler

# liquid_design متعدّلة جوّه الريبو. على أندرويد بتشتغل بالـ fallback (blur شفاف).
flutter pub add 'liquid_design:{"path":"../packages/liquid_design"}'

# حزمة video_thumbnail الأصلية بتكسر Gradle 9 (jcenter)، فبنستخدم بديل بالـ FFmpeg بنفس الاسم والـ API
flutter pub add 'video_thumbnail:{"path":"../packages/video_thumbnail_android"}'

flutter pub add --dev flutter_launcher_icons
dart run flutter_launcher_icons

# المانيفست (صلاحيات + خدمة التشغيل + استقبال المشاركة) و MainActivity
cp ../android_templates/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
find android/app/src/main -name 'MainActivity.*' -delete
KT_DIR=android/app/src/main/kotlin/com/yalkhodary/shaghal
mkdir -p "$KT_DIR"
cp ../android_templates/MainActivity.kt "$KT_DIR/MainActivity.kt"

# minSdk 24 + توقيع release اختياري
python3 ../android_templates/patch_gradle.py

flutter pub get
flutter analyze || true
echo "جاهز. شغّل: cd app && flutter run   (أو flutter build apk --release --split-per-abi)"
