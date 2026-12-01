import 'package:flutter/foundation.dart';

import 'campus_data.dart';
import 'device_store.dart';

typedef CampusUpdate = CampusData Function(CampusData);

class CampusSession extends ChangeNotifier {
  CampusSession(this._store, this._data);

  final CampusStore _store;
  CampusData _data;
  Future<void> _pending = Future.value();
  bool _closed = false;

  CampusData get data => _data;

  Future<void> update(CampusUpdate change) {
    final next = _pending.then((_) async {
      final updated = change(_data);
      if (identical(updated, _data)) return;
      await _store.save(updated);
      _data = updated;
      if (!_closed) notifyListeners();
    });
    _pending = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
