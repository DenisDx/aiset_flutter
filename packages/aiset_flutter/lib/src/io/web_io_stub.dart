/// The VM/non-browser variant of the web IO bindings facade.
///
/// A build compiled for a browser resolves the conditional export
/// in `web_io_facade.dart` to `web_io_html.dart` instead; this file exists
/// so the package resolves, analyzes and its seam logic tests on the
/// VM, where no browser download and no browser file picker
/// exist. [webIoSupported] is `false` here, which is how the
/// editor knows NOT to engage a default that cannot work: on this
/// platform a host that wants Export/Import supplies the
/// `AisetExportSink`/`AisetImportSourceReader` seam, and without one the
/// command stays the honest disabled entry of §D0.
///
/// Importing this library is harmless; USING a web default is a
/// configuration error — asking a VM build for a browser download —
/// and it fails loudly rather than pretending to write a file.
library;

import '../widgets/export_panel.dart' show AisetExportSink;
import '../widgets/import_panel.dart' show AisetImportSourceReader;
import 'web_io_binding.dart' show AisetWebIoChannel;

/// This platform has no browser to hand a download or open a picker
/// through, so the web default cannot engage and the host
/// seams stay the only source of those commands.
const bool webIoSupported = false;

/// Unavailable outside a browser; see the library doc.
Never _notAWebIo(String what) {
  throw UnsupportedError(
    '$what is only available in a browser build: this is the VM variant of '
    'the aiset_flutter web IO bindings. Compile the app for the Web '
    '(dart compile js / dart2js, or `flutter build web`) so the conditional '
    'import in `lib/src/io/web_io_facade.dart` resolves to the real '
    'bindings.',
  );
}

/// The browser-download export sink. Throws [UnsupportedError]
/// on this platform.
AisetExportSink createWebExportSink({AisetWebIoChannel? channel}) =>
    _notAWebIo('the web default Export sink');

/// The browser file-picker import reader. Throws [UnsupportedError]
/// on this platform.
AisetImportSourceReader createWebImportReader({AisetWebIoChannel? channel}) =>
    _notAWebIo('the web default Import reader');
