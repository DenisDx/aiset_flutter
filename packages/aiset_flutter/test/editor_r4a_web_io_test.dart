import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart'
    show
        AisetEditor,
        AisetEditorController,
        AisetEditorPanel,
        AisetExportRequest,
        AisetExportSink,
        AisetImportSourceReader,
        AisetImportSourceResult,
        AisetSinkOutcome;
// The ui-r4a facade is deliberately NOT exported from the barrel (a host
// gets the browser default by wiring NO seam), so a test of the default's
// own internals names it by path — the same posture
// `editor_ui3_export_test.dart` takes toward `export_panel.dart`.
import 'package:aiset_flutter/src/io/web_io_binding.dart'
    show
        AisetWebIoChannel,
        AisetWebIoPicked,
        kWebIoDownloadFailureCode,
        kWebIoUnavailableCode,
        webExportSink,
        webImportReader;
import 'package:aiset_flutter/src/io/web_io_facade.dart'
    show createWebExportSink, createWebImportReader, webIoSupported;
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/export_panel.dart' show ExportPanel;
import 'package:aiset_flutter/src/widgets/import_panel.dart' show ImportPanel;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// ui-r4a (`proposal_ui_update1.md` §9 + resolution `C1`): a web host's
// BUILT-IN Export sink / Import reader behind the conditional-import
// facade, with the host seams still the contract and a host-supplied
// seam always winning.
//
// WHAT IS PROVEN HERE, AND WHAT IS NOT — the honesty boundary of the round:
//
//  * PROVEN ON THE VM: the two seam contracts of the default, i.e. the
//    DECISION logic of `web_io_binding.dart`, driven through the injectable
//    [AisetWebIoChannel] (success / unavailable / platform throw on the
//    export side; IO-06 dismiss / chosen text + file name / empty name /
//    read failure on the import side); the VM (stub) variant of the facade;
//    and the editor's engagement rule.
//  * NOT PROVEN HERE: the `package:web` calls of `web_io_html.dart` (the
//    `Blob` + object-URL + `<a download>` click, the deferred release, the
//    hidden `<input type="file">` and the `File.text()` read). They cannot
//    run on the VM. They are proven TYPE-CORRECT by the `dart compile js`
//    smoke of `web/compile_smoke.dart`, and no case in this file pretends
//    to exercise them.
//
// WHY THE ENGAGEMENT CASES HAVE TEETH ON THE VM. `webIoSupported` is `false`
// in this build and the stub factory THROWS [UnsupportedError]. So
// "the host seam won" and "no seam on the VM stays a disabled §D0
// entry" are both observable as the ABSENCE OF A THROW: flipping the
// `??` order, or engaging the default without consulting the flag, turns a
// green run red instead of passing silently.
//
// NO `package:flutter/material.dart` IMPORT APPEARS HERE — that library is
// itself `@Deprecated` in the pinned SDK and this package's analyzer budget
// is exactly 26. The `Tools…` entries are addressed through
// `test_utils/tools_menu.dart`, i.e. by the seam's stable per-command key.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The text the export cases hand over; distinctive so a
  /// swap of request and channel answer cannot pass.
  const String kCopy = '{ ui: { volume: 1 } } // r4a';

  // -- fakes -------------------------------------------------------------------

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  /// Sets the viewport. A bare `MediaQueryData` zeroes `size` and caps every
  /// panel to 0 px, which is the trap the suite family documents.
  void stage(WidgetTester tester, {Size size = const Size(1280, 2400)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// A request shaped exactly like the one `ExportPanel` builds: the text,
  /// the `<documentId>.json5` label and the two amendment-45 flags.
  AisetExportRequest request({
    String text = kCopy,
    String? suggestedName = 'cfg.json5',
  }) =>
      AisetExportRequest(
        text: text,
        suggestedName: suggestedName,
        secretStripped: true,
        verbatimWithSecrets: false,
      );

  /// The service + controller over [document], as the sibling Export/Import
  /// suites build them.
  Future<AisetEditorController> controllerFor({
    String document = kSixLeafDocument,
    Future<AisetStoredDocument> Function()? lastKnownGood,
  }) async {
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: lastKnownGood == null
            ? AisetMemoryStorage(initialText: document)
            : _LkgStorage(AisetMemoryStorage(initialText: document)),
        descriptorSource: kRenderDescriptor,
        lastKnownGood: lastKnownGood,
      ));
    return AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
  }

  // -- the VM variant of the facade ---------------------------------

  group('the facade on the VM resolves to the stub (§9 point 4)', () {
    test('R4A-STUB-01: merely importing the facade does not throw, and '
        'the flag says this platform has no browser implementation', () {
      // Reading the flag IS the whole "is a default even available
      // here" question the editor asks, and it must be answerable without
      // a throw: a library that crashed on import would take every VM
      // test and every desktop host down with it.
      expect(webIoSupported, isFalse,
          reason: 'a VM build resolves the conditional import to '
              'web_io_stub.dart, which has no browser to download through');
    });

    test('R4A-STUB-02: USING a web default on the VM throws '
        'UnsupportedError, and the message names the browser-build remedy '
        '(never a silent no-op)', () {
      // A stub that returned a no-op sink would claim a working
      // default on every platform while writing nothing.
      final messages = <String>[];
      for (final create in <void Function()>[
        () => createWebExportSink(),
        () => createWebImportReader(),
      ]) {
        UnsupportedError? error;
        try {
          create();
        } on UnsupportedError catch (caught) {
          error = caught;
        }
        // A different exception type escapes into the
        // harness as a red case; reaching `expect` with null
        // means the stub handed out a default it cannot honour.
        expect(error, isNotNull,
            reason: 'asking a VM build for a browser download is a '
                'configuration error, and it must fail loudly');
        messages.add(error!.message!);
      }
      for (final message in messages) {
        expect(message, contains('only available in a browser build'),
            reason: 'the honest reason: this is the VM variant');
        expect(message, contains('flutter build web'),
            reason: 'the remedy, in the precedent\'s words: compile for the '
                'Web so the conditional import resolves to the real bindings');
        expect(message, contains('web_io_facade.dart'),
            reason: 'and it points at THIS package\'s facade rather than '
                'being a copy-pasted message');
      }
    });

    test('R4A-STUB-03: an injected channel does NOT rescue the VM stub — the '
        'refusal is the platform, not the binding layer', () {
      // `web_io_stub.dart` ignores the parameter and throws, so
      // `web_io_html.dart` stays the only implementation of the real
      // channel and a VM run can never look like a browser.
      expect(() => createWebExportSink(channel: _FakeChannel()),
          throwsUnsupportedError);
      expect(() => createWebImportReader(channel: _FakeChannel()),
          throwsUnsupportedError);
    });
  });

  // -- the default's seam contracts, against the injectable channel --------

  group('the web default Export sink answers the seam contract', () {
    test('R4A-SINK-01: an available browser writes the copy and answers '
        'success — with the request text and the suggested label forwarded '
        'verbatim', () async {
      final channel = _FakeChannel();
      final req = request();
      // Naming the typedef is itself a contract check: a default that
      // stopped being an `AisetExportSink` would not compile.
      final AisetExportSink sink = webExportSink(channel);

      final AisetSinkOutcome? outcome = await sink(req);

      expect(outcome, isNotNull,
          reason: 'a browser download has no user-cancel step, so the sink '
              'must never answer `null`: that would invent an IO-06 cancel');
      expect(outcome!.success, isTrue,
          reason: 'the browser accepted the copy — the honest success the '
              'panel paints as `exportDone`');
      expect(outcome.failureCode, isNull,
          reason: 'a success carries no failure code');
      expect(channel.downloadCalls, 1,
          reason: 'exactly one write per request');
      expect(channel.downloadedText, kCopy,
          reason: 'the bytes the core produced are the bytes handed over');
      expect(channel.downloadedName, 'cfg.json5',
          reason: '§D2: `suggestedName` is forwarded as the browser\'s label');
    });

    test('R4A-SINK-02: an absent suggestion stays absent — the default '
        'synthesizes no file name of its own', () async {
      final channel = _FakeChannel();

      await webExportSink(channel)(request(suggestedName: null));

      expect(channel.downloadedName, isNull,
          reason: 'the label is a suggestion; with none the browser names the '
              'copy and the library does not guess');
      expect(channel.downloadedText, kCopy,
          reason: 'the copy itself is still written — a missing label '
              'is not a refusal');
    });

    test('R4A-SINK-03: a context with no browser refuses with its own stable '
        'code and never invokes the write', () async {
      final channel = _FakeChannel(available: false);

      final AisetSinkOutcome? outcome = await webExportSink(channel)(request());

      expect(outcome, isNotNull, reason: 'a refusal is an answer, not a cancel');
      expect(outcome!.success, isFalse,
          reason: 'nothing was written; reporting success here is exactly the '
              'fake outcome §D0 forbids');
      expect(outcome.failureCode, kWebIoUnavailableCode,
          reason: 'the refusal names its own layer, so a user can tell "no '
              'browser here" apart from a core code');
      expect(channel.downloadCalls, 0,
          reason: 'the availability check precedes any write attempt');
    });

    test('R4A-SINK-04: a browser that throws during the click is a typed '
        'failure, never a swallowed success', () async {
      final channel = _FakeChannel(downloadError: const _BlockedDownload());

      final AisetSinkOutcome? outcome = await webExportSink(channel)(request());

      expect(outcome!.success, isFalse,
          reason: 'the platform said no, so the panel must paint `exportRefused`');
      expect(outcome.failureCode,
          '$kWebIoDownloadFailureCode${const _BlockedDownload().runtimeType}',
          reason: 'the seam carries no message channel, so the code keeps the '
              'platform error\'s own type as its detail');
      expect(channel.downloadCalls, 1,
          reason: 'the attempt really reached the channel before failing');
    });
  });

  group('the web default Import reader answers the seam contract', () {
    test('R4A-READ-01: the browser dismisses the picker => `null`, i.e. the '
        'IO-06 cancel, with nothing invented around it', () async {
      final channel = _FakeChannel.dismissed();

      final AisetImportSourceReader reader = webImportReader(channel);
      expect(await reader(), isNull,
          reason: 'the platform cancel is passed through unchanged: the panel '
              'reports the cancel by closing and touches no state');
      expect(channel.pickCalls, 1,
          reason: 'and the cancel came from a real picker, not from skipping it');
    });

    test('R4A-READ-02: a chosen file becomes the source with its OWN name as '
        'the review label', () async {
      const text = '{ ui: { volume: 3 } } // picked';
      final channel = _FakeChannel(
          picked:
              const AisetWebIoPicked(text: text, fileName: 'backup.json5'));

      final AisetImportSourceResult? picked = await webImportReader(channel)();

      expect(picked, isNotNull, reason: 'a file was chosen: this is not a cancel');
      expect(picked!.text, text,
          reason: 'the verbatim file text is what the core parses and merges');
      expect(picked.displayName, 'backup.json5',
          reason: '§D1: `displayName` is the chosen file\'s own name, which is '
              'what the review\'s `import-source` row paints');
    });

    test('R4A-READ-03: a platform that reports no name yields NO label row '
        'rather than a synthesized one', () async {
      final channel = _FakeChannel(
          picked: const AisetWebIoPicked(text: '{ a: 1 }', fileName: ''));

      final AisetImportSourceResult? picked = await webImportReader(channel)();

      expect(picked, isNotNull, reason: 'a file was still chosen');
      expect(picked!.text, '{ a: 1 }');
      expect(picked.displayName, isNull,
          reason: '§D1: the library displays no path and never manufactures a '
              'label the platform did not give it');
    });

    test('R4A-READ-04: a file that cannot be read PROPAGATES — a read failure '
        'must not be laundered into a user cancel', () async {
      final channel = _FakeChannel(pickError: const _ReadRefused());

      // The distinction is the whole point: a `null` answer makes the
      // panel close silently as a cancel, while a THROW is what the panel
      // renders as its §D0 refusal rung.
      await expectLater(
          webImportReader(channel)(), throwsA(isA<_ReadRefused>()));
    });

    test('R4A-READ-05: a context with no picker throws rather than answering '
        'a cancel it never offered', () async {
      final channel = _FakeChannel(available: false);

      await expectLater(
        webImportReader(channel)(),
        throwsA(isA<UnsupportedError>().having((error) => error.message,
            'message', contains('no browser file picker'))),
        reason: 'returning `null` here would tell the user they dismissed a '
            'dialog that was never shown — IO-06 is for real cancels',
      );
      expect(channel.pickCalls, 0, reason: 'the check precedes the picker');
    });
  });

  // -- the engagement rule at the editor level -------------------------------

  group('the editor engages the default only where a browser exists '
      '(§9 points 5 and 6)', () {
    testWidgets('R4A-ENGAGE-01: a host-supplied sink receives the call and the '
        'web default is never constructed (host wins)', (tester) async {
      stage(tester);
      final ctrl = await controllerFor();
      final seen = <AisetExportRequest>[];
      await tester.pumpWidget(AisetEditor(
        controller: ctrl,
        exportSink: (AisetExportRequest req) async {
          seen.add(req);
          return const AisetSinkOutcome(success: true);
        },
      ));
      await settle(tester);

      await ToolsMenu.openAndTap(tester, 'operations-export');
      await settle(tester);
      expect(key('export-panel'), findsOneWidget,
          reason: 'precondition: the seam presented the Export body');

      await tester.ensureVisible(key('export-confirm-button'));
      await tester.tap(key('export-confirm-button'), warnIfMissed: false);
      await settle(tester);

      expect(seen.length, 1, reason: 'exactly one call went out');
      expect(seen.single.suggestedName, 'cfg.json5',
          reason: 'the panel built the request as §D2 says, and the HOST saw it');
      expect(textOf(tester, 'export-outcome-headline'),
          AisetEditorStrings.exportDone,
          reason: 'the host\'s success answer is what paints');
      // THE LOAD-BEARING ASSERTION OF THIS ROUND. On the VM the stub
      // factory throws, so had the editor consulted the web default at all
      // instead of taking the host seam, the pump above would carry an
      // `UnsupportedError`.
      expect(tester.takeException(), isNull,
          reason: 'the web default was never constructed for a host that '
              'supplied its own sink');
    });

    testWidgets('R4A-ENGAGE-02: a host-supplied reader receives the read and '
        'the web default is never constructed', (tester) async {
      stage(tester);
      final ctrl = await controllerFor();
      final calls = <int>[];
      await tester.pumpWidget(AisetEditor(
        controller: ctrl,
        importReader: () async {
          calls.add(0);
          return const AisetImportSourceResult(
            text: kSixLeafDocument,
            displayName: 'host-pick.json5',
          );
        },
      ));
      await settle(tester);

      await ToolsMenu.openAndTap(tester, 'operations-import');
      await settle(tester);

      expect(calls.length, 1,
          reason: 'the panel\'s §D1 open-time read went to the host seam');
      expect(textOf(tester, 'import-source'),
          '${AisetEditorStrings.importSourceLabel}: host-pick.json5',
          reason: 'the host\'s label reached the review row verbatim');
      expect(tester.takeException(), isNull,
          reason: 'no web default was constructed while a host reader exists');
    });

    testWidgets('R4A-ENGAGE-03 (the point-5 regression gate): on the VM, no '
        'seam still means the DISABLED §D0 entry with its honest hint — the '
        'web default does not engage here', (tester) async {
      stage(tester);
      final ctrl = await controllerFor();
      await tester.pumpWidget(AisetEditor(controller: ctrl));
      await settle(tester);

      await ToolsMenu.open(tester);
      expect(ToolsMenu.list(), findsOneWidget, reason: 'the menu opened');
      expect(ToolsMenu.entryEnabled(tester, 'operations-export'), isFalse,
          reason: 'the VM stub reports no browser implementation, so there is '
              'nothing for a default to engage INTO');
      expect(ToolsMenu.entrySemantics(tester, 'operations-export'),
          AisetEditorStrings.hintExportDisabled,
          reason: 'and the entry says so with its disabled hint (§40) instead '
              'of offering a command that cannot write');
      expect(ToolsMenu.entryEnabled(tester, 'operations-import'), isFalse,
          reason: 'the same rule for the import reader');
      expect(ToolsMenu.entrySemantics(tester, 'operations-import'),
          AisetEditorStrings.hintImportDisabled);

      // A disabled entry holds no callback, so tapping it must mount
      // nothing: an entry that engaged the default would open a panel whose
      // seam is the throwing stub.
      await ToolsMenu.tapEntry(tester, 'operations-export');
      await settle(tester);
      expect(key('export-panel'), findsNothing,
          reason: 'no seam on the VM means no Export panel, exactly as before '
              'ui-r4a');
      expect(tester.takeException(), isNull,
          reason: 'and nothing reached the stub factory that throws');
    });

    testWidgets('R4A-ENGAGE-04: the §D4 LKG hand-off still beats an engaged '
        'reader on the VM — the mount rule survived the `_importReader` '
        'extraction', (tester) async {
      // ui-r4a moved the import mount condition from `widget.importReader` to
      // the engaged [_importReader]. On the VM the two are the same object,
      // and this case pins that the no-seam hand-off path — the ONLY way a
      // desktop host without a picker reaches Import — still opens and
      // still shows the recovered copy rather than a disabled entry.
      stage(tester);
      // The recovered copy is a VALID document for
      // [kRenderDescriptor]: the core answers the `recovered` rung only for a
      // copy it can load, and any other rung withholds
      // `lkg-use-as-import` entirely (§D4) — which would make this
      // case assert about nothing.
      final ctrl = await controllerFor(
        lastKnownGood: () async => const AisetStoredDocument(
          sourceText: '''
{
  ui: { volume: 0, voice: null, sound: false },
  api: { token: "other-token", host: "" },
  pinned: "fixed",
  locked: "as-shipped",
  must: 1,
  tags: ["alpha"],
  profiles: { p1: 2 },
  extra: "lkg-r4a",
}
''',
          revision: 'sha256:r4a-token-abcd1234',
          loadedFrom: 'lkg',
        ),
      );
      await tester.pumpWidget(AisetEditor(controller: ctrl));
      await settle(tester);

      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(key('lkg-panel'), findsOneWidget,
          reason: '§D4: the LKG command needs no host seam');
      await tester.ensureVisible(key('lkg-use-as-import'));
      await tester.tap(key('lkg-use-as-import'), warnIfMissed: false);
      await settle(tester);

      expect(key('import-panel'), findsOneWidget,
          reason: 'the recovered copy opened the Import review even though NO '
              'reader is engaged on this platform');
      expect(textOf(tester, 'import-source'),
          contains('${AisetEditorStrings.importSourceLabel}: last-known-good'),
          reason: 'and the source row names the recovered copy, not a file');
      expect(tester.takeException(), isNull,
          reason: 'the hand-off never reaches the stub factory');
    });
  });

  // -- the IO-06 cancel contract, at the panel the default feeds ---

  group('the seam cancel contract a web host inherits', () {
    testWidgets('R4A-CANCEL-01: an export sink answering `null` is the IO-06 '
        'cancel — no outcome line at all, and no state touched (the export '
        'ladder had no case for this rung before ui-r4a)',
        (tester) async {
      stage(tester);
      final ctrl = await controllerFor();
      final revision = ctrl.snapshot!.sourceRevision;
      var closed = 0;
      await tester.pumpWidget(ensureHostBasics(AisetEditorPanel(
        titleText: AisetEditorStrings.exportTitle,
        visible: true,
        body: ExportPanel(controller: ctrl, sink: (_) async => null),
        onClose: () => closed++,
      )));
      await settle(tester);

      await tester.ensureVisible(key('export-confirm-button'));
      await tester.tap(key('export-confirm-button'), warnIfMissed: false);
      await settle(tester);

      expect(key('export-outcome'), findsNothing,
          reason: 'IO-06: a cancelled save wrote nothing, so not even '
              '`exportDone` may render');
      expect(key('export-busy'), findsNothing,
          reason: 'the run settled on the cancel instead of hanging');
      expect(closed, 0,
          reason: 'the EXPORT cancel does not close the panel: unlike a '
              'cancelled read there is no source to tear down');
      expect(ctrl.snapshot!.sourceRevision, revision,
          reason: 'a cancel touches neither the revision nor the draft');
      expect(ctrl.stagedOperations, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('R4A-CANCEL-02: a reader answering `null` closes the panel and '
        'paints no refusal (the cancel channel the browser default '
        'must keep; UI4a-01 pins the same contract for a host)',
        (tester) async {
      stage(tester);
      final ctrl = await controllerFor();
      final revision = ctrl.snapshot!.sourceRevision;
      var closes = 0;
      await tester.pumpWidget(ensureHostBasics(AisetEditorPanel(
        titleText: AisetEditorStrings.importTitle,
        visible: true,
        body: ImportPanel(
          controller: ctrl,
          reader: () async => null, // The IO-06 answer.
          onClose: () => closes++,
        ),
        onClose: () => closes++,
      )));
      await settle(tester);

      expect(closes, 1,
          reason: 'the panel reports a cancel by asking its owner to close, '
              'exactly once');
      expect(key('import-panel'), findsNothing,
          reason: 'and the cancel leaves no body behind');
      expect(key('import-reading'), findsNothing,
          reason: 'the reading phase ended instead of waiting on a '
              'reply that already came');
      expect(ctrl.snapshot!.sourceRevision, revision,
          reason: 'a cancel is not an error and not a change');
      expect(tester.takeException(), isNull);
    });
  });
}

/// The channel double: records what a default asked for and answers what the
/// case configured. Every member keeps the documented contract of
/// [AisetWebIoChannel] — the cases are the proof that [webExportSink] and
/// [webImportReader] READ that contract honestly.
class _FakeChannel implements AisetWebIoChannel {
  /// Creates a working channel whose picker answers [picked].
  _FakeChannel({
    this.available = true,
    this.picked,
    this.downloadError,
    this.pickError,
  });

  /// The IO-06 dismiss: the picker was closed without choosing a file, so
  /// [pickText] answers `null`. It is its own constructor because writing
  /// `picked: null` explicitly is the analyzer's
  /// `avoid_redundant_argument_values`.
  _FakeChannel.dismissed()
      : available = true,
        picked = null,
        downloadError = null,
        pickError = null;

  @override
  final bool available;

  /// The answer of [pickText]; `null` is the IO-06 dismiss.
  final AisetWebIoPicked? picked;

  /// Thrown by [download] instead of completing it.
  final Object? downloadError;

  /// Thrown by [pickText] instead of answering it.
  final Object? pickError;

  String? downloadedText;
  String? downloadedName;
  int downloadCalls = 0;
  int pickCalls = 0;

  @override
  void download({required String text, String? fileName}) {
    downloadCalls++;
    downloadedText = text;
    downloadedName = fileName;
    final Object? error = downloadError;
    if (error != null) throw error;
  }

  @override
  Future<AisetWebIoPicked?> pickText() async {
    pickCalls++;
    final Object? error = pickError;
    if (error != null) throw error;
    return picked;
  }
}

/// The platform failure double of R4A-SINK-04: a browser that refused the
/// download (its type name is what the outcome code carries).
class _BlockedDownload implements Exception {
  const _BlockedDownload();
}

/// The platform failure double of R4A-READ-04: a chosen file the browser
/// could not read.
class _ReadRefused implements Exception {
  const _ReadRefused();
}

/// The storage double that declares the LKG capability, copied in
/// shape from `editor_r4b_seam_panels_test.dart`'s `_LkgStorage` and for the
/// same reason: `AisetMemoryStorage` declares `loadLkg: false`, so amendment
/// 11's capability honesty would make the LKG panel answer `unavailable`
/// WITHOUT consulting the seam — and R4A-ENGAGE-04 would then be
/// asserting about an empty panel.
final class _LkgStorage implements AisetStorage {
  /// Wraps [inner] and claims the backup/LKG capabilities.
  _LkgStorage(this.inner);

  final AisetMemoryStorage inner;

  @override
  AisetStorageCapabilities get capabilities => AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: true,
        history: false,
        loadLkg: true,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'r4a test wrapper: the LKG seam is wired; no slots are kept',
      );

  @override
  Future<AisetStoredDocument> read() => inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) =>
      inner.compareAndSwap(
          expectedRevision: expectedRevision, sourceText: sourceText);

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      inner.createIfAbsent(sourceText);
}
