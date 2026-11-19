// The style-integration tests of `examples/basic_editor`
// (`SPEC_.md` amendment 47, stage-4 slice S4d).
//
// They pin the EXAMPLE's own glue, not the library's token
// parser (`aiset_flutter`'s `style_tokens_test` does that):
//
//  * the shipped `assets/style.json5` parses clean and moves the
//    theme off the library defaults;
//  * the shipped settings `theme` section validates against the
//    extended descriptor through the real bootstrap;
//  * the host-decided precedence, key by key: a settings token
//    beats the style document, a token settings does not
//    carry keeps the document's value;
//  * amendment 47's lenient-and-honest path: a malformed token
//    value is REPORTED and the underlying style keeps its way, and a
//    section that is not an object is reported too;
//  * the settings-driven round trip on screen: a live Apply of the
//    `theme` section restyles the running shell;
//  * amendment 48's painted round trip: the resolved theme is
//    projected into the installed `ThemeData`'s own `colorScheme`,
//    not only into the `AisetTheme` extension.
//
// Like `smoke_test.dart` the assets are read with `dart:io`
// from the package root — byte-for-byte what `rootBundle` ships,
// without the fake-async cold-load pitfall recorded in that file.
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:basic_editor/main.dart';
import 'package:basic_editor/runtime_types.dart';
import 'package:basic_editor/settings_connection.dart';
import 'package:basic_editor/style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// One of the example's tracked assets.
String asset(String name) => File('assets/$name').readAsStringSync();

/// A snapshot whose EFFECTIVE tree is [effective], for
/// driving the glue's second input without a storage round trip.
///
/// Only the trees matter to `resolveStyle`; the revisions and
/// provenance are placeholders because nothing here writes.
AisetSnapshot snapshotWith(Map<String, Object?> effective) =>
    AisetSnapshot(
      documentId: kSettingsDocumentId,
      sourceText: '{}',
      storedTree: effective,
      effectiveTree: effective,
      activeTree: effective,
      provenance: const <String, Provenance>{},
      sourceRevision: 'test',
      descriptorRevision: 'test',
      activeRevision: 'test',
      layersRevision: 'test',
      resolverRevision: 'test',
      registryRevision: 'test',
      loadedFrom: 'memory',
    );

/// The example's own shipped values, so a change to
/// an asset fails a test instead of quietly changing the demo.
const Color _fileAccent = Color(0xFF336699);
const Color _settingsAccent = Color(0xFF7A3FA0);
const Color _filePage = Color(0xFFFBF9F4);
const Color _fileText = Color(0xFF101820);
const Color _fileBorder = Color(0xFF7A828C);
const Color _fileError = Color(0xFF8E1B14);

void main() {
  final styleText = asset('style.json5');

  test('the shipped style document parses clean and restyles away from '
      'the library defaults', () {
    final parsed = parseStyleDocument(styleText);
    expect(parsed.problem, '', reason: 'the asset must be readable');
    final tokens = AisetStyleTokens.fromMap(parsed.map!);
    expect(tokens.diagnostics, isEmpty,
        reason: 'every key of the shipped document is in the vocabulary');
    expect(tokens.colors.keys, containsAll(<String>[
      'accentColor',
      'backgroundColor',
      'errorColor',
      'textColor',
      'borderColor',
    ]));

    final theme = tokens.applyTo();
    expect(theme, isNot(equals(AisetTheme.fallback)));
    // The spot-check amendment 47 names, plus the roles the
    // redesign shipped: none of them keeps its default value.
    expect(theme.colors.accent, _fileAccent);
    expect(theme.colors.shellBackground, _filePage);
    expect(theme.colors.fieldText, _fileText);
    expect(theme.colors.border, _fileBorder);
    expect(theme.colors.error, _fileError);
    expect(theme.radii.chip, 10);
    expect(theme.radii.button, 10);
    // A role the document does not name keeps the shipped
    // value: the merge is per TOKEN, never per facet.
    expect(theme.colors.secondaryText, AisetTheme.fallback.colors.secondaryText);
  });

  test('the settings `theme` section validates against the extended '
      'descriptor through the real bootstrap', () async {
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(AisetMemoryStorage(absent: true)),
      documentId: kSettingsDocumentId,
      principal: Principal.demo(),
      descriptorSource: asset('settings_descriptor.json5'),
      seedText: asset('settings.json5'),
    ).run();
    expect(result.outcome, AisetBootstrapOutcome.seeded,
        reason: '${result.summary} ${result.failure ?? ''}');
    expect(result.isUsable, isTrue);
    final snapshot = result.session!.snapshot;
    expect(snapshot.invalidOnDisk, isFalse, reason: snapshot.invalidReason);
    expect(snapshot.issues.where((issue) => issue.severity == AisetSeverity.error),
        isEmpty,
        reason: '${snapshot.issues.map((i) => '${i.rule} at ${i.path}')}');

    // The section reads back as a token map with EXACTLY the stored
    // keys: the descriptor declares them without defaults, so a
    // key the user never stores stays absent and cannot
    // outrank the style document.
    final section = settingsStyleSection(snapshot);
    expect(section.presentButNotObject, isFalse);
    expect(section.map!.keys.toSet(),
        <Object?>{'accentColor', 'fontSize', 'density'});
    expect(section.map!['accentColor'], '#7A3FA0');
    expect(section.map!['fontSize'], 16);
    expect(section.map!['density'], 'compact');
  });

  test('precedence: a settings token beats the style document, and a key '
      'settings does not carry keeps the document\'s value', () {
    final resolved = resolveStyle(
      styleText: styleText,
      snapshot: snapshotWith(<String, Object?>{
        'theme': <String, Object?>{
          'accentColor': '#7A3FA0',
          'fontSize': 16,
          'density': 'compact',
        },
      }),
    );
    expect(resolved.diagnostics, isEmpty);
    // Overridden by the user's settings.
    expect(resolved.theme.colors.accent, _settingsAccent);
    expect(resolved.theme.density.rowVertical, 2.0,
        reason: 'density: compact from settings, not comfortable '
            'from the file');
    // The settings' base size scales every sized
    // role: the field role's shipped 14 moves to 16.
    expect(resolved.theme.typography.field.fontSize, 16);
    expect(resolved.theme.typography.label.fontSize, 11 * 16 / 14);
    // Left alone by the user, so the document governs.
    expect(resolved.theme.colors.shellBackground, _filePage);
    expect(resolved.theme.colors.fieldText, _fileText);
    expect(resolved.theme.colors.border, _fileBorder);
    expect(resolved.theme.colors.error, _fileError);
    expect(resolved.theme.radii.button, 10);
    // And a role none of the two inputs names is still the library's.
    expect(resolved.theme.colors.disabledText,
        AisetTheme.fallback.colors.disabledText);
  });

  test('with no settings section at all the style document is the whole '
      'style', () {
    final withoutSection = resolveStyle(
      styleText: styleText,
      snapshot: snapshotWith(<String, Object?>{'player': <String, Object?>{}}),
    );
    expect(withoutSection.diagnostics, isEmpty);
    expect(withoutSection.theme.colors.accent, _fileAccent,
        reason: 'the file value applies when the settings key is absent');
    expect(withoutSection.theme.density.rowVertical, 4.0);

    // A document with no session is the same answer built from the file.
    final withoutSnapshot = resolveStyle(styleText: styleText, snapshot: null);
    expect(withoutSnapshot.theme, equals(withoutSection.theme));
  });

  test('a malformed token value is reported and the underlying style keeps '
      'its way', () {
    final resolved = resolveStyle(
      styleText: styleText,
      snapshot: snapshotWith(<String, Object?>{
        'theme': <String, Object?>{
          'accentColor': 'oops',
          'fontSize': -1,
          'madeUpToken': '#111111',
        },
      }),
    );
    // Nothing applied, and nothing invented: the file's accent and
    // the file's font size and density are still what the shell
    // gets. (The file's `fontSize: 15` scales the field role
    // from its shipped 14 by 15/14, i.e. to 15.)
    expect(resolved.theme.colors.accent, _fileAccent);
    expect(resolved.theme.radii.button, 10);
    expect(resolved.theme.typography.field.fontSize, 15.0);
    expect(resolved.theme.density.rowVertical, 4.0);

    // Amendment 47's honest reporting, through the parser's own words.
    expect(resolved.diagnostics, containsAll(<String>[
      "invalid hex for accentColor: 'oops'",
      'fontSize must be a positive number',
      'unknown key ignored: madeUpToken',
    ]));
  });

  test('a settings `theme` that is not an object is reported, not ignored',
      () {
    final resolved = resolveStyle(
      styleText: styleText,
      snapshot: snapshotWith(<String, Object?>{'theme': 5}),
    );
    expect(resolved.theme.colors.accent, _fileAccent,
        reason: 'the style document keeps its values');
    expect(resolved.diagnostics,
        contains('the "/theme" settings section is not an object; '
            'the style document keeps its values'));
  });

  test('a style document that is not readable at all yields the defaults '
      'and says so', () {
    final resolved = resolveStyle(
      styleText: '{ accentColor: "#12',
      snapshot: snapshotWith(<String, Object?>{
        'theme': <String, Object?>{'accentColor': '#7A3FA0'},
      }),
    );
    expect(resolved.theme, isNot(equals(AisetTheme.fallback)),
        reason: 'the user section still applies over the defaults');
    expect(resolved.theme.colors.accent, _settingsAccent);
    // The shipped defaults for everything the broken file named.
    expect(resolved.theme.colors.shellBackground,
        AisetTheme.fallback.colors.shellBackground);
    expect(resolved.theme.radii.button,
        AisetTheme.fallback.radii.button);
    expect(resolved.diagnostics, hasLength(1));
    expect(resolved.diagnostics.single, startsWith('style document was not read:'));
  });

  testWidgets('a live Apply of the theme section restyles the running shell',
      (tester) async {
    final store = AisetMemoryStorage(absent: true);
    final bootstrap = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(store),
      documentId: kSettingsDocumentId,
      principal: Principal.demo(),
      descriptorSource: asset('settings_descriptor.json5'),
      seedText: asset('settings.json5'),
    ).run();
    final session = bootstrap.session!;

    await tester.pumpWidget(BasicEditorApp(
      connection: RuntimeConnection.connected(
        session,
        capabilities: bootstrap.capabilities,
        runtimeDescription: 'memory://style-integration'),
      style: StyleDocument(text: styleText),
    ));
    await tester.pump();
    // The theme animation the shell runs when its theme
    // changes is Material's own; settle it so every
    // assertion below reads the TARGET tokens.
    await tester.pump(const Duration(milliseconds: 400));

    // The controller the app built for itself — the host owns it
    // (amendment 18) and the page renders it, so this is the
    // one whose Apply must move the theme.
    // T-91d2a: structural re-pin only. The host is now a real
    // MaterialApp embedding AisetSettingsPage (design decision D1);
    // the page exposes the SAME public controller slot the
    // opt-in AisetSettingsApp did, so nothing behavioral
    // moves.
    final controller =
        tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage))
            .controller;

    AisetTheme installedTheme() => AisetTheme.of(
        tester.element(find.byKey(const ValueKey<String>('aiset-settings-page'))));

    // First run: the seed's own settings values win over
    // the document, the document wins over the defaults.
    expect(installedTheme().colors.accent, _settingsAccent);
    expect(installedTheme().colors.shellBackground, _filePage);
    expect(installedTheme().density.rowVertical, 2.0);

    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/theme/accentColor',
        valueText: '"#008080"'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied,
        reason: '${applied.failure}');
    expect(store.text, contains('#008080'));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(installedTheme().colors.accent, const Color(0xFF008080),
        reason: 'Apply re-derived the theme through the controller '
            'listener, with no restart');
    // Everything the user did not touch stays as the
    // document set it.
    expect(installedTheme().colors.shellBackground, _filePage);
    expect(installedTheme().typography.field.fontSize, 16);
  });

  testWidgets('a live Apply of the accent projects into the installed '
      'ThemeData colorScheme, not only into the extension theme',
      (tester) async {
    final bootstrap = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(AisetMemoryStorage(absent: true)),
      documentId: kSettingsDocumentId,
      principal: Principal.demo(),
      descriptorSource: asset('settings_descriptor.json5'),
      seedText: asset('settings.json5'),
    ).run();

    await tester.pumpWidget(BasicEditorApp(
      connection: RuntimeConnection.connected(
        bootstrap.session!,
        capabilities: bootstrap.capabilities,
        runtimeDescription: 'memory://style-projection'),
      style: StyleDocument(text: styleText),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final page = find.byKey(const ValueKey<String>('aiset-settings-page'));
    ThemeData installed() => Theme.of(tester.element(page));
    AisetTheme extensionTheme() => AisetTheme.of(tester.element(page));

    // The host's painted roles come from the standard
    // `Theme.of(context).colorScheme`, i.e. from the SAME resolved
    // `AisetTheme` the extension carries — amendment 48's round
    // trip. This fails against the pre-fix
    // `themeDataWith(ThemeData.fallback(), ...)`, whose scheme is
    // Material's own baseline and never moves with Apply.
    // T-91d2a: structural re-pin only, same reason as the
    // other test in this file: the host embeds
    // AisetSettingsPage (D1) and the page carries the controller.
    final controller =
        tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage))
            .controller;
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/theme/accentColor',
        valueText: '"#008080"'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied,
        reason: '${applied.failure}');

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // The newly applied accent reaches the projected scheme.
    expect(installed().colorScheme.primary, const Color(0xFF008080));
    expect(installed().colorScheme.primary, extensionTheme().colors.accent,
        reason: 'scheme and extension are projected from one theme');
    // A role the settings never touch keeps the STYLE
    // FILE's value in the scheme too, which a hardcoded
    // fallback scheme cannot produce.
    expect(installed().colorScheme.onSurface, _fileText);
    expect(installed().colorScheme.onSurface,
        extensionTheme().colors.fieldText);
  });
}
