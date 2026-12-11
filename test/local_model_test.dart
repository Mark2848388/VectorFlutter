import 'package:flutter_test/flutter_test.dart';
import 'package:vektor/core/local_model.dart';

void main() {
  test('Local model learns and retrieves', () async {
    final m = LocalVektorModel();
    expect(m.size, 0);

    m.teach('столица Франции', 'Париж');
    expect(m.size, 1);

    final r = await m.generate('какая столица Франции?');
    expect(r.source, anyOf('memory', 'rule', 'fallback'));
    // Should prefer memory when similarity is high enough
    expect(r.reply.toLowerCase().contains('париж') || r.source == 'memory', true);
  });

  test('Teach command parsing', () {
    final m = LocalVektorModel();
    final ok = m.tryLearnFromCommand('Запомни: 2+2 → 4');
    expect(ok, true);
    expect(m.size, 1);
  });

  test('Greeting works', () {
    final m = LocalVektorModel();
    final g = m.greeting();
    expect(g.isNotEmpty, true);
  });
}
