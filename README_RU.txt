VEKTOR — установка фирменной Android-иконки

В архиве находятся:
- assets/vektor_icon.svg — исходный векторный знак;
- assets/vektor_icon.png — готовая иконка приложения;
- assets/vektor_icon_foreground.png — передний слой adaptive icon;
- scripts/prepare_icon.py — генератор PNG для CI;
- pubspec.yaml — версия текущего pubspec.yaml с flutter_launcher_icons;
- .github/workflows/build.yml — workflow, который генерирует иконку и собирает APK.

Как применить в GitHub с телефона:
1. Откройте репозиторий Mark2848388/VectorFlutter.
2. Загрузите папки assets/ и scripts/ в корень репозитория, сохранив структуру.
3. Замените корневой pubspec.yaml файлом из архива.
4. Замените .github/workflows/build.yml файлом из архива.
5. Откройте Actions и запустите Build Vektor (или дождитесь запуска после commit).
6. После успешной сборки скачайте artifact vektor-apk.

Важно:
- Иконка генерируется автоматически при каждой Android-сборке; вручную редактировать android/mipmap не нужно.
- Веб-сборка не меняется.
- Прямую запись в GitHub заблокировала интеграция (HTTP 403), поэтому подготовлен пакет для загрузки.
