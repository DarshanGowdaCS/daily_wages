// Starts the reference backend in /server on a free port for end-to-end tests.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/http_backend.dart';

late Process _node;
late String _base;

void stopBackend() => _node.kill();

String get backendUrl => _base;

Future<void> startBackend({int ttl = 120}) async {
  _node = await Process.start(
    'node',
    ['../server/server.js'],
    environment: {'PORT': '0', 'REQUEST_TTL_SECONDS': '$ttl'},
  );
  final ready = Completer<String>();
  // Listening for the whole run also keeps the pipe drained.
  _node.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
    l,
  ) {
    if (!ready.isCompleted && l.contains('http://')) ready.complete(l);
  });
  final line = await ready.future.timeout(const Duration(seconds: 10));
  _base = line.substring(line.indexOf('http://'));
  _node.stderr.drain<void>();
}

BackendClient backendClient(String? token) =>
    BackendClient(baseUrl: _base, bearerToken: () async => token);

Future<void> until(
  bool Function() test, {
  Duration limit = const Duration(seconds: 6),
}) async {
  final end = DateTime.now().add(limit);
  while (!test()) {
    if (DateTime.now().isAfter(end)) fail('condition not reached in time');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
