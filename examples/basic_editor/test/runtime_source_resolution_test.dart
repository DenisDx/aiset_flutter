// T-91d2d: the resolution order of the native runtime
// directory (`runtime_source_io.dart`), verified on the VM.
//
// The order is: (1) the compile-time
// `--dart-define=AISET_RUNTIME_DIR` value, (2)
// `aiset_runtime` under the documents directory the platform reports
// (in production: `path_provider`), (3) `aiset_runtime`
// under the process working directory.
//
// `flutter test` runs on the VM, where `path_provider` has
// no implementation and the platform call throws
// `MissingPluginException`; that is precisely the shape the tier
// seam models with an injected resolver answering `null`. Tier (1)
// and tier (2) are pinned through the seam's `configured` /
// `resolver` parameters (the real define is compile-time and
// cannot be set per test); the end-to-end test reads the REAL
// production path and therefore passes both with and
// without the define on the test command line.
import 'dart:io';

// Imported DIRECTLY, not through the conditional export in
// `runtime_source.dart`: this analysis context resolves that export to
// the declining stub, and only the io variant carries the resolver seam
// under test. These tests run on the VM, where `dart:io` is available.
import 'package:basic_editor/runtime_source_io.dart';
import 'package:basic_editor/runtime_types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

  group('the native runtime directory resolution order (T-91d2d)', () {
    test('tier 1: a non-empty define wins even when the '
        'platform would answer', () async {
      final (directory, resolvedBy) = await resolveRuntimeDirectory(
        configured: '/custom/dir',
        resolver: () async => '/documents',
        fallbackDirectory: '/the/cwd',
      );
      expect(directory, '/custom/dir');
      expect(resolvedBy, 'dart-define AISET_RUNTIME_DIR');
    });

    test('tier 2: the documents directory the platform reports '
        'is joined with aiset_runtime', () async {
      // This is what an Android build now gets by default, with
      // no `--dart-define`: the app's own (writable) documents
      // directory answered by `path_provider`.
      final (directory, resolvedBy) = await resolveRuntimeDirectory(
        configured: '',
        resolver: () async => '/data/user/0/com.example.app/files',
        fallbackDirectory: '/the/cwd',
      );
      expect(directory, '/data/user/0/com.example.app/files/aiset_runtime');
      expect(resolvedBy, 'path_provider documents directory');
    });

    test('tier 3: a platform that answers nothing falls through '
        'to the working directory', () async {
      // `null` is what the production resolver reports after
      // catching the plugin's `MissingPluginException` (the VM case),
      // a `PlatformException` or any other failure; an empty path is
      // treated the same way.
      final nullAnswer = await resolveRuntimeDirectory(
        configured: '',
        resolver: () async => null,
        fallbackDirectory: '/the/cwd',
      );
      expect(nullAnswer.$1, '/the/cwd/aiset_runtime');
      expect(nullAnswer.$2, 'working directory fallback');

      final emptyAnswer = await resolveRuntimeDirectory(
        configured: '',
        resolver: () async => '',
        fallbackDirectory: '/the/cwd',
      );
      expect(emptyAnswer.$1, '/the/cwd/aiset_runtime');
    });

    test('the production seam on the VM resolves end to end: '
        'the define when it is set, otherwise the working '
        'directory fallback (path_provider cannot answer here)',
        () async {
      // No injected resolver: this exercises the REAL
      // `path_provider` call, which fails on the VM with
      // `MissingPluginException`, and the REAL compile-time
      // define. The expected value therefore mirrors
      // what the build under test actually defines —
      // the gate runs this suite both ways.
      const configured = String.fromEnvironment('AISET_RUNTIME_DIR');
      final source = await openRuntimeSource();
      expect(source, isA<RuntimeFileSource>(),
          reason: 'the VM resolves the conditional seam to the io variant');
      final expectedParent = configured.isNotEmpty
          ? configured
          : '${Directory.current.path}/aiset_runtime';
      expect((source as RuntimeFileSource).path,
          '$expectedParent/settings.json5');
    });
  });
}
