import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'answer.dart';

/// AI answers saved on the phone, so asking the same thing again shows the
/// saved answer at once instead of calling the model.
///
/// A saved answer is reused only while the evidence is the same: the key
/// holds the asked window and how many signals it had.
class AnswerCache {
  static final _mem = <String, Answer>{};
  static bool _loaded = false;
  static const _max = 80;

  /// "What did I do on 5 Dec?" and "what did i do on 5 dec" are one question.
  static String norm(String q) => q.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}:]+', unicode: true), ' ').trim();

  static Future<File?> _file() async {
    if (kIsWeb) return null;
    try {
      return File('${(await getApplicationDocumentsDirectory()).path}/answers.json');
    } catch (_) {
      return null;
    }
  }

  static Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (f == null || !await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      j.forEach((k, v) => _mem[k] = Answer.fromJson(v as Map<String, dynamic>));
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      final f = await _file();
      await f?.writeAsString(jsonEncode({for (final e in _mem.entries) e.key: e.value.toJson()}));
    } catch (_) {}
  }

  static Future<Answer?> get(String key) async {
    await _load();
    return _mem[key];
  }

  static Future<void> put(String key, Answer a) async {
    await _load();
    _mem.remove(key);
    _mem[key] = a;
    while (_mem.length > _max) {
      _mem.remove(_mem.keys.first);
    }
    await _save();
  }

  static Future<void> clear() async {
    _mem.clear();
    _loaded = true;
    final f = await _file();
    try {
      if (f != null && await f.exists()) await f.writeAsString('{}');
    } catch (_) {}
  }

  /// For tests.
  @visibleForTesting
  static void resetForTest() {
    _mem.clear();
    _loaded = true;
  }
}
