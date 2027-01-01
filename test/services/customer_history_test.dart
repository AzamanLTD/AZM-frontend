import 'dart:convert';
import 'dart:io';

import 'package:azaman/services/direct_history.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _owner = '401';
const _shop = 'private-shop-code';
const _text = 'customer private message';

CustomerText _line(int i, {int? second, String? text, bool? mine}) => (
  id: 'private-line-$i',
  text: text ?? '$_text $i',
  mine: mine ?? i.isOdd,
  at: DateTime.utc(2026, 12, 26, 1, 12, second ?? i),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late Database db;
  late DirectHistory history;

  Future<void> open() async {
    db = await databaseFactoryFfi.openDatabase('${directory.path}/history.db');
    history = DirectHistory(database: db);
  }

  Future<void> restart() async {
    await db.close();
    await open();
  }

  Future<List<CustomerText>> read() =>
      history.restoreCustomerTexts(_owner, _shop);

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('customer-history-');
    await open();
  });

  tearDown(() async {
    if (db.isOpen) await db.close();
    await directory.delete(recursive: true);
  });

  test(
    'older customer texts page by stable cursor across equal timestamps and restart',
    () async {
      final all = [for (var i = 0; i < 114; i++) _line(i, second: i ~/ 60)];
      await history.saveCustomerTexts(_owner, _shop, all);
      await restart();
      final newest = await read();
      final middle = await history.restoreCustomerTexts(
        _owner,
        _shop,
        before: newest.first.id,
      );
      final oldest = await history.restoreCustomerTexts(
        _owner,
        _shop,
        before: middle.first.id,
      );
      expect([...oldest, ...middle, ...newest], all);
      expect(
        await history.restoreCustomerTexts(
          _owner,
          _shop,
          before: 'no such row',
        ),
        isEmpty,
      );
      expect(
        await history.restoreCustomerTexts(
          _owner,
          _shop,
          before: oldest.first.id,
        ),
        isEmpty,
      );
    },
  );

  test(
    'the latest fifty encrypted customer texts reopen, oldest first',
    () async {
      final all = [for (var n = 0; n < 55; n++) _line(n)];
      await history.saveCustomerTexts(_owner, _shop, all);
      await restart();
      final file = latin1.decode(await File(db.path).readAsBytes());
      for (final value in [_text, _shop, 'private-line-5']) {
        expect(file, isNot(contains(value)));
      }
      expect(await history.restoreCustomerTexts('other', _shop), isEmpty);
      expect(await history.restoreCustomerTexts(_owner, 'other'), isEmpty);
      expect(await history.savedConversations(_owner), isEmpty);
      expect(await history.savedGroups(_owner), isEmpty);
      final rows = await read();
      expect(rows.map((m) => m.id), all.skip(5).map((m) => m.id));
      expect(rows.first.mine, isTrue);
      expect(rows.last.mine, isFalse);
      expect(rows.first.at.toUtc(), all[5].at);
      expect((await history.deviceUsage(_owner))?.messages, 55);
    },
  );

  test(
    'unchanged refresh avoids rewrites but edits and removals reconcile',
    () async {
      final all = [_line(1), _line(2), _line(3)];
      await history.saveCustomerTexts(_owner, _shop, all);
      final before = await db.query('customer_texts', orderBy: 'stamp');
      await restart();
      await history.saveCustomerTexts(_owner, _shop, all);
      expect(await db.query('customer_texts', orderBy: 'stamp'), before);
      await history.saveCustomerTexts(_owner, _shop, [
        _line(1),
        _line(3, text: 'updated', mine: false),
      ]);
      final after = await db.query('customer_texts', orderBy: 'stamp');
      expect(after.first, before.first);
      expect(after.last['payload'], isNot(equals(before.last['payload'])));
      final rows = await read();
      expect(rows.map((m) => m.text), ['$_text 1', 'updated']);
      expect(rows.last.mine, isFalse);
      await history.saveCustomerTexts(_owner, _shop, []);
      expect(await read(), isEmpty);
    },
  );

  test(
    'equal timestamps preserve server order across append and retry',
    () async {
      final all = [for (var i = 0; i < 5; i++) _line(i, second: 1)];
      await history.saveCustomerTexts(_owner, _shop, all.take(2).toList());
      await history.saveCustomerTexts(
        _owner,
        _shop,
        all.skip(2).toList(),
        append: true,
      );
      await history.saveCustomerTexts(_owner, _shop, [all[2]], append: true);
      await restart();
      expect((await read()).map((m) => m.id), all.map((m) => m.id));
      await history.saveCustomerTexts(_owner, _shop, all.reversed.toList());
      expect((await read()).map((m) => m.id), all.reversed.map((m) => m.id));
    },
  );

  test('invalid snapshots cannot erase a good conversation', () async {
    await history.saveCustomerTexts(_owner, _shop, [_line(1)]);
    await history.saveCustomerTexts(_owner, _shop, [_line(2, text: ' ')]);
    await history.saveCustomerTexts(_owner, _shop, [_line(2), _line(2)]);
    expect((await read()).single.id, _line(1).id);
  });

  test(
    'replacing a shop payload does not substitute its contents and a refresh repairs damage',
    () async {
      await history.saveCustomerTexts(_owner, _shop, [_line(1)]);
      await history.saveCustomerTexts(_owner, 'other', [
        _line(1, text: 'elsewhere'),
      ]);
      final encrypted = await db.query('customer_texts', orderBy: 'rowid');
      await db.update(
        'customer_texts',
        {'payload': encrypted.last['payload']},
        where: 'thread=?',
        whereArgs: [encrypted.first['thread']],
      );
      expect(await read(), isEmpty);
      await history.saveCustomerTexts(_owner, _shop, [_line(1)]);
      expect((await read()).single.text, '$_text 1');
      expect(
        (await history.restoreCustomerTexts(_owner, 'other')).single.text,
        'elsewhere',
      );
    },
  );

  test(
    'revocation cancels reads while unrelated shops remain until sign-out',
    () async {
      await history.saveCustomerTexts(_owner, _shop, [_line(1)]);
      await history.saveCustomerTexts(_owner, 'other', [_line(1)]);
      final removing = read();
      await history.forgetCustomerTexts(_owner, _shop);
      expect(await removing, isEmpty);
      await restart();
      expect(await read(), isEmpty);
      expect(await history.restoreCustomerTexts(_owner, 'other'), hasLength(1));
      final clearing = history.restoreCustomerTexts(_owner, 'other');
      await history.clear();
      expect(await clearing, isEmpty);
      expect(await db.query('customer_texts'), isEmpty);
    },
  );
}
