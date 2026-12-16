from pathlib import Path

root = Path(__file__).resolve().parents[1]
chat_path = root / "lib/ui/screens/chat_screen.dart"
main_path = root / "lib/main.dart"

chat = chat_path.read_text(encoding="utf-8")
chat = chat.replace("import '../../services/vektor_service.dart';\n", "")
chat = chat.replace(
    "      ctrl.service.messages.add(msg);\n      ctrl.notifyListeners();",
    "      ctrl.addLocalMessage(msg);",
)
chat_path.write_text(chat, encoding="utf-8")

main = main_path.read_text(encoding="utf-8")
marker = "  Future<void> send(String text) async {"
method = (
    "  void addLocalMessage(dynamic message) {\n"
    "    service.messages.add(message);\n"
    "    notifyListeners();\n"
    "  }\n\n"
)
if "void addLocalMessage(dynamic message)" not in main:
    if marker not in main:
        raise SystemExit("Не найден VektorController.send() в lib/main.dart")
    main = main.replace(marker, method + marker, 1)
main_path.write_text(main, encoding="utf-8")

print("Analyzer fixes applied.")
