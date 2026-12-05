import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rewind/core/i18n.dart';
import 'package:rewind/data/models.dart';

void main() {
  test('every static translation key used in lib/ exists in both BM and EN', () {
    final re = RegExp(r"""\bs\('([a-zA-Z0-9_.]+)'\)""");
    final keys = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      keys.addAll(re.allMatches(f.readAsStringSync()).map((m) => m[1]!));
    }
    // dynamic key families
    for (final f in ScentFamily.values) { keys.add('family.${f.name}'); }
    for (final p in PaymentStatus.values) { keys.add('status.pay.${p.name}'); }
    for (final p in FulfillmentStatus.values) { keys.add('status.ful.${p.name}'); }
    for (final o in ['newest', 'priceAsc', 'priceDesc']) { keys.add('shop.sort.$o'); }
    keys.addAll(['checkout.t0', 'checkout.t1', 'checkout.t2']);
    const s = Strings('ms');
    final missing = keys.where((k) => !s.has(k)).toList()..sort();
    expect(missing, isEmpty, reason: 'missing in BM/EN: $missing');
  });

  test('EN and MS have identical key sets', () {
    final src = File('lib/core/i18n.dart').readAsStringSync();
    final ms = RegExp(r"'([a-zA-Z0-9_.]+)':").allMatches(src.split('const _en')[0]).map((m) => m[1]!).toSet();
    final en = RegExp(r"'([a-zA-Z0-9_.]+)':").allMatches(src.split('const _en')[1]).map((m) => m[1]!).toSet();
    expect(ms.difference(en), isEmpty);
    expect(en.difference(ms), isEmpty);
  });
}
