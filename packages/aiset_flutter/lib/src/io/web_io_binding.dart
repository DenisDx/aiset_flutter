/// The DOM-free half of the ui-r4a web default Export sink / Import
/// reader (`proposal_ui_update1.md` §9, resolution `C1`).
///
/// The split is deliberate and it is what makes this layer testable:
///  * [AisetWebIoChannel] is the narrow capability the two defaults are
///    written against — "hand the browser bytes to download" and "ask
///    the browser for a text file". Its only real implementation is
///    `web_io_html.dart`, the `package:web` binding layer that can only
///    compile for a browser target and is therefore proven by
///    `dart compile js` of `web/compile_smoke.dart`, never by a VM test.
///  * [webExportSink] and [webImportReader] are the DECISION logic: how a
///    request maps onto the channel, and what each channel answer means in
///    terms of the host-seam contract ([AisetSinkOutcome] /
///    [AisetImportSourceResult], the IO-06 cancel, the
///    refusal-vs-cancel boundary). They import no browser API at all,
///    so they run — and are pinned — on the VM against a fake channel.
///
/// Nothing here opens a file, resolves a path or stores a
/// document-derived copy: the names it passes around are
/// LABELS (§D1/§D2), which is §9's "the library owns no host
/// IO" posture, kept intact by the seam types it returns.
library;

import '../widgets/export_panel.dart'
    show AisetExportRequest, AisetExportSink, AisetSinkOutcome;
import '../widgets/import_panel.dart'
    show AisetImportSourceReader, AisetImportSourceResult;

/// The stable code the export sink reports when this platform context has no
/// browser to download through.
///
/// It is a HOST-side code by §D2's definition (the panel paints it verbatim
/// beside `exportRefused`, next to the core's own codes), so it names the
/// failing layer instead of pretending to be a pipeline error.
const String kWebIoUnavailableCode = 'WEB_IO_UNAVAILABLE';

/// The prefix of the code the export sink reports when the browser refused or
/// failed the download; the sink appends the platform error's own type, e.g.
/// `WEB_DOWNLOAD_FAILED_DomException`. The seam carries no message channel, and
/// a type name that survives a release build is more useful
/// than nothing at all.
const String kWebIoDownloadFailureCode = 'WEB_DOWNLOAD_FAILED_';

/// The capability pair the two web defaults are written against.
///
/// Implementations must keep the contract of each member EXACTLY: the sink and
/// the reader turn those contracts into the seam semantics the panels
/// render, and a member that lies (returning a successful download it did not
/// start, or answering `null` for a failed read) turns a user-visible
/// outcome into a fiction.
abstract interface class AisetWebIoChannel {
  /// Whether this context can perform a browser download or open a browser
  /// file picker at all.
  ///
  /// `false` is a platform fact, never a user choice: the sink then
  /// reports [kWebIoUnavailableCode] and the reader THROWS, because
  /// "nothing happened" and "the user cancelled" are different answers
  /// (`SPEC.md` IO-06 reserves the cancel for an actual cancel).
  bool get available;

  /// Hands [text] to the browser as one file download suggested as
  /// [fileName].
  ///
  /// [fileName] is a LABEL (a `null` one simply sets no suggestion); the
  /// channel resolves and stores nothing. Throws when the copy could not be
  /// handed over; returning normally means the browser accepted the
  /// download, which is all this seam can honestly claim.
  void download({required String text, String? fileName});

  /// Opens the platform file picker and reads the chosen file as UTF-8 text.
  ///
  /// Returns `null` when the user dismissed the picker without choosing — the
  /// IO-06 cancel — and an [AisetWebIoPicked] whose
  /// [AisetWebIoPicked.fileName] is the chosen file's own name, never a
  /// path. Throws when a file was chosen but could not be read: a read
  /// failure is a refusal, not a cancel.
  Future<AisetWebIoPicked?> pickText();
}

/// One file the [AisetWebIoChannel.pickText] picker returned: its text and
/// its name, both read-only labels.
final class AisetWebIoPicked {
  /// Describes one chosen file.
  const AisetWebIoPicked({required this.text, required this.fileName});

  /// The file's UTF-8 text, verbatim. It is what the core parses and
  /// merges; this layer never inspects, repairs or re-encodes it.
  final String text;

  /// The chosen file's name (`''` when the platform reports none).
  final String fileName;
}

/// The web default [AisetExportSink] over [channel]
/// (`proposal_ui_update1.md` §9, `C1`).
///
/// The mapping is the honest one §D2 asks for: a channel that accepted the
/// copy is `AisetSinkOutcome(success: true)`; an unavailable platform or a
/// thrown platform failure is a FAILURE outcome carrying a stable code of its
/// own; and the sink NEVER answers `null` — a browser download has no
/// user-cancel step, so answering `null` here would invent one.
AisetExportSink webExportSink(AisetWebIoChannel channel) =>
    (AisetExportRequest request) => _runExport(channel, request);

Future<AisetSinkOutcome?> _runExport(
  AisetWebIoChannel channel,
  AisetExportRequest request,
) async {
  if (!channel.available) {
    // No browser to download through: a refusal that names its own
    // layer, never a success and never a cancel. A user has to be able to
    // tell "the web default is not available here" apart from a copy that
    // was written.
    return const AisetSinkOutcome(
        success: false, failureCode: kWebIoUnavailableCode);
  }
  try {
    channel.download(text: request.text, fileName: request.suggestedName);
    return const AisetSinkOutcome(success: true);
  } on Object catch (error) {
    // The browser refused or the DOM path failed. The platform error's
    // type is the only stable detail a seam without a message channel
    // can carry, and it is enough to tell a blocked download apart from a
    // missing object URL.
    return AisetSinkOutcome(
      success: false,
      failureCode: '$kWebIoDownloadFailureCode${error.runtimeType}',
    );
  }
}

/// The web default [AisetImportSourceReader] over [channel]
/// (`proposal_ui_update1.md` §9, `C1`).
///
/// It preserves both seam contracts exactly: the platform's `null` answer is
/// passed through unchanged as the IO-06 cancel (the panel then closes itself
/// and touches nothing); a chosen file becomes an [AisetImportSourceResult]
/// whose `displayName` is the file's own name, or no label at all when the
/// platform reports an empty one (§D1: the library never
/// synthesizes a path); and any platform failure PROPAGATES, so the panel paints
/// its §D0 refusal rung rather than silently reporting a cancel.
AisetImportSourceReader webImportReader(AisetWebIoChannel channel) =>
    () => _readSource(channel);

Future<AisetImportSourceResult?> _readSource(AisetWebIoChannel channel) async {
  if (!channel.available) {
    // "This context has no picker" is a read FAILURE, and the seam has
    // exactly one channel for that: throwing, which the Import panel renders as
    // its refusal line. Returning `null` would tell the user they cancelled a
    // dialog that was never shown.
    throw UnsupportedError(
      'the web default Import reader found no browser file picker in this '
      'context: the conditional import resolved to a binding layer without a '
      'usable document.',
    );
  }
  final AisetWebIoPicked? picked = await channel.pickText();
  if (picked == null) return null; // IO-06: the user dismissed the picker.
  return AisetImportSourceResult(
    text: picked.text,
    displayName: picked.fileName.isEmpty ? null : picked.fileName,
  );
}
