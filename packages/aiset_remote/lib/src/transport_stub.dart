/// The non-`dart:io` variant of the platform HTTP transport.
///
/// A build for the browser resolves the conditional
/// export in `facade.dart` to this file instead of
/// `transport_io.dart`, because `dart:io` does not exist there.
/// Using it is a configuration error — asking for the
/// native transport on a platform that has no native
/// sockets — and it fails loudly rather than pretending to
/// send. A browser host implements `RemoteTransport` over
/// `XMLHttpRequest`/`fetch` itself and injects that; keeping the
/// seam platform-free is exactly why the profiles
/// depend on the interface and not on `dart:io`.
library;

import 'remote_transport.dart';

/// Not available on this platform; see the library doc.
RemoteTransport createPlatformHttpTransport({required String endpoint}) {
  throw UnsupportedError(
    'The dart:io HTTP transport is not available in a browser build: this is '
    'the non-io variant of the aiset_remote transport leaf. Compile for '
    'the VM/native side, or implement RemoteTransport over the '
    'platform fetch API and inject it. (endpoint: $endpoint)',
  );
}
