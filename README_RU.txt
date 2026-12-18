VEKTOR — исправленный проект (Android + Web)

Что изменено:
- Android workflow создаёт полноценную платформу Flutter Android (Embedding v2), затем генерирует фирменную иконку и собирает release APK.
- Web workflow создаёт Web runner, добавляет SQLite WASM + worker, собирает сайт с base-href /VectorFlutter/ и публикует его через GitHub Pages.
- Для Web включён sqflite_common_ffi_web: база SQLite хранится в IndexedDB браузера.
- Локальная база знаний Vektor сохраняется через SharedPreferences, без dart:io.
- ZIP-экспорт использует XFile и Share Plus, без dart:io и временных файлов.
- Android и Web используют существующий оригинальный знак assets/vektor_icon.svg. Он не заменён другой картинкой.

КАК УСТАНОВИТЬ В GITHUB С ТЕЛЕФОНА:
1. Распакуйте архив.
2. Загрузите содержимое папки VectorFlutter-main в корень репозитория Mark2848388/VectorFlutter, заменив одноимённые файлы и папки.
3. Проверьте Settings → Pages → Build and deployment → Source: GitHub Actions.
4. Откройте Actions. Дождитесь завершения задач Android APK, Flutter Web и Publish GitHub Pages.
5. APK скачивается в успешном запуске Actions → Android APK → Artifacts → Vektor-Android-APK.
6. Веб-сайт: https://mark2848388.github.io/VectorFlutter/

ВАЖНО:
- Архив включает полный набор исходников проекта и workflow. Android runner генерируется Flutter SDK прямо в CI, поскольку в исходном ZIP присутствовал только AndroidManifest.xml, а Gradle wrapper, Gradle-конфигурация и MainActivity отсутствовали.
- В текущей среде Flutter SDK не установлен, поэтому локально запустить flutter analyze/build здесь не удалось. Реальная проверка компиляции будет выполнена GitHub Actions после загрузки.
- API-ключи Groq/OpenRouter должны оставаться только в Cloudflare Worker Secrets. Не добавляйте их в Flutter assets или исходники.

ИЗМЕНЕНИЯ (исправление ошибок анализатора и сборки):
- Исправлена ошибка List<int> -> Uint8List при экспорте ZIP.
- Убраны лишние импорты и обращения к notifyListeners() снаружи контроллера.
- RadioListTile переведён на RadioGroup (старые groupValue/onChanged устарели).
- В release-APK добавляется разрешение INTERNET (в манифесте по умолчанию его нет — облако не работало бы).
- Иконка приложения теперь из assets/vektor_icon.png (загруженный знак), генерация из SVG убрана.
- Удалены неиспользуемые зависимости (file_picker, permission_handler, url_launcher и др.).
