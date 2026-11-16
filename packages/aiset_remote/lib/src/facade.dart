/// The conditional-export facade for the platform HTTP transport.
///
/// Same pattern as `aiset_storage_web/lib/src/bindings/facade.dart`:
/// the VM and native builds resolve [createPlatformHttpTransport] to
/// the `dart:io` implementation in `transport_io.dart`; a browser
/// build resolves it to `transport_stub.dart`, which fails loudly
/// because `dart:io` does not exist there. The package itself
/// therefore compiles everywhere and its logic tests on the
/// VM through the injected `RemoteTransport` seam.
library;

export 'transport_stub.dart'
    if (dart.library.io) 'transport_io.dart'
    show createPlatformHttpTransport;
