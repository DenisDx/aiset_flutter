/// The real browser IO bindings: the ui-r4a web default Export sink and
/// Import reader over `dart:js_interop` + `package:web`
/// (`proposal_ui_update1.md` §9, resolution `C1`).
///
/// Compiled only for a browser build — the conditional export in
/// `web_io_facade.dart`. This file is the type-checked proof, verified by
/// `dart compile js` of `web/compile_smoke.dart`, that the
/// whole browser layer is correct against the modern
/// `dart:js_interop` + `package:web` APIs (never legacy `dart:html`).
///
/// What each default actually does, and the platform fact it rests on:
///
///  * [createWebExportSink] writes the copy as an in-memory
///   [web.Blob], hands it to [web.URL.createObjectURL], and clicks a
///   detached `<a download>` for it. That is the browser's own save path —
///   the one a "Save link as…" uses — so the PLATFORM decides the
///   destination (a Downloads folder or the browser's own prompt) and
///   this library resolves no path and keeps no copy of the text beyond
///   the click. The object URL is released on a LATER task, never
///   on the turn that issued the click: releasing it before the browser
///   picks the URL up would cancel the download the sink has just reported
///   as written.
///  * [createWebImportReader] attaches a hidden `<input type="file">`,
///   clicks it, and awaits the `change` or `cancel` event. The chosen file
///   is read with [web.File.text], i.e. as UTF-8, which is what the core's
///   JSON5 parser expects. A dismissal is passed up as the
///   IO-06 user cancel; a file that cannot be read THROWS, so the Import
///   panel paints its refusal rung rather than claiming a cancel the user
///   never performed.
///
/// TODO(web-io-picker-dismissal): [web.HTMLInputElement.oncancel] is the
/// platform's only "the user dismissed the dialog" signal and it is not
/// universal. Where it never fires, this reader stays pending: the panel
/// keeps its `reading` line, the owner's Close affordance still works, and
/// the panel's generation guard makes any late reply harmless — so the
/// failure mode is a busy panel, never a wrong outcome. A
/// focus-return fallback needs a platform probe this slice has no
/// budget for.
///
/// Both defaults ARE the seam types they replace: an [AisetExportSink]
/// answers the typed [AisetSinkOutcome]; an [AisetImportSourceReader] answers
/// [AisetImportSourceResult] or `null`. The decision logic lives in
/// `web_io_binding.dart`, so [AisetWebIoChannel] can be swapped for a fake
/// in the VM test and only the `package:web` calls below stay
/// compile-proven.
library;

import 'dart:async' show Completer, unawaited;
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../widgets/export_panel.dart' show AisetExportSink;
import '../widgets/import_panel.dart' show AisetImportSourceReader;
import 'web_io_binding.dart';

/// This is a browser build: the web default engages where the host
/// supplies no seam (`proposal_ui_update1.md` §9, `C1`).
const bool webIoSupported = true;

/// The MIME type a downloaded copy is handed to the browser with. JSON5
/// source text has no registered type of its own, so the nearest honest one
/// plus the suggested `.json5` name.
const String _mimeType = 'text/plain;charset=utf-8';

/// The `accept` attribute of the Import picker: the extensions a settings
/// document is conventionally stored under, plus the two generic types that
/// still let a user pick a file whose name this library did not create.
const String _accept = '.json5,.json,application/json,text/plain';

/// The browser-download export sink.
///
/// [channel] is injectable for tests of the decision logic; a browser build
/// that passes nothing gets the real [_WebIoChannel].
AisetExportSink createWebExportSink({AisetWebIoChannel? channel}) =>
    webExportSink(channel ?? const _WebIoChannel());

/// The browser file-picker import reader.
///
/// [channel] is injectable for tests of the decision logic; a browser build
/// that passes nothing gets the real [_WebIoChannel].
AisetImportSourceReader createWebImportReader({AisetWebIoChannel? channel}) =>
    webImportReader(channel ?? const _WebIoChannel());

/// The DOM-free failure of the download path: a document
/// that cannot host the anchor has no way to start a download.
/// [webExportSink] reports it as a refusal, never as a fake success.
final class _WebIoUnavailable implements Exception {
  const _WebIoUnavailable(this.detail);

  final String detail;

  @override
  String toString() => 'the browser download path is unavailable: $detail';
}

/// The real `package:web` channel: the two platform capabilities the
/// defaults are written against, and nothing else.
final class _WebIoChannel implements AisetWebIoChannel {
  /// The channel reads no state at construction, so it is `const` and
  /// the factories can hand it out cheaply.
  const _WebIoChannel();

  /// A download needs a document to attach its anchor to and a picker
  /// needs one to attach its input to. Outside a document context (a
  /// worker, or a page torn down mid-call) both are unavailable, and that
  /// is reported as a platform fact rather than as a success or a
  /// cancel.
  @override
  bool get available => web.document.body != null;

  @override
  void download({required String text, String? fileName}) {
    final body = _requireBody();
    final blob = web.Blob(
      <JSAny>[text.toJS].toJS,
      web.BlobPropertyBag(type: _mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..style.display = 'none';
    // The suggestion is a LABEL (§D2): a missing or empty one sets no
    // `download` value and the browser names the copy itself.
    if (fileName != null && fileName.isNotEmpty) anchor.download = fileName;
    body.appendChild(anchor);
    try {
      anchor.click();
    } on Object {
      // The click threw: nothing will be downloaded, so release the URL
      // here instead of scheduling a cleanup for a failed request.
      web.URL.revokeObjectURL(url);
      rethrow;
    }
    // The release is deferred to a LATER TASK, not this
    // microtask: the browser picks the object URL up while processing the
    // click's own task, so releasing it on the current turn can cancel the
    // download that was just reported as written.
    web.window.setTimeout(
      (() {
        anchor.remove();
        web.URL.revokeObjectURL(url);
      }).toJS,
      null,
      0,
    );
  }

  @override
  Future<AisetWebIoPicked?> pickText() {
    final body = _requireBody();
    final settled = Completer<AisetWebIoPicked?>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = _accept
      ..multiple = false
      ..style.display = 'none';
    // The two handlers are exactly the seam's two non-trivial
    // answers, so they must not overwrite each other: `onchange`
    // reads, `oncancel` is the IO-06 cancel, and both are idempotent
    // through the [Completer] guard.
    input.onchange =
        ((web.Event _) => unawaited(_readChosen(input, settled))).toJS;
    input.oncancel = ((web.Event _) {
      if (!settled.isCompleted) settled.complete(null);
    }).toJS;
    body.appendChild(input);
    input.click();
    // The node leaves the document whichever way the read ends. A reply
    // that races the panel's close is made harmless by the panel's own
    // generation guard, not by keeping the node alive.
    return settled.future.whenComplete(() => input.remove());
  }

  /// Resolves [settled] from the input's chosen file, or reports the
  /// failure by completing it with an error.
  ///
  /// An empty `FileList` is a dismiss, i.e. the IO-06 cancel, because no
  /// copy was picked; a file whose text cannot be read is a refusal and
  /// never a cancel.
  Future<void> _readChosen(
      web.HTMLInputElement input, Completer<AisetWebIoPicked?> settled) async {
    if (settled.isCompleted) return;
    final files = input.files;
    final file = files == null || files.length == 0 ? null : files.item(0);
    if (file == null) {
      settled.complete(null); // Nothing chosen: the IO-06 cancel.
      return;
    }
    try {
      final jsText = await file.text().toDart;
      settled.complete(
          AisetWebIoPicked(text: jsText.toDart, fileName: file.name));
    } on Object catch (error) {
      settled.completeError(error);
    }
  }

  web.HTMLElement _requireBody() {
    final body = web.document.body;
    if (body == null) {
      throw const _WebIoUnavailable('this document has no body');
    }
    return body;
  }
}
