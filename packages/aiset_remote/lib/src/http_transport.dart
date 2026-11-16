/// The public `createAisetHttpTransport` entry point.
///
/// A thin wrapper that keeps the conditional-export
/// machinery (`facade.dart`) out of the barrel:
/// the VM/native builds get the `dart:io` transport
/// from `transport_io.dart`, a browser build gets the loud
/// stub from `transport_stub.dart`. See the DECISION(transport-seam)
/// note in `remote_transport.dart`.
library;

import 'facade.dart';
import 'remote_transport.dart';

/// The platform HTTP transport for the full base [endpoint] of
/// a backend, e.g. `https://settings.example.internal/api/settings`.
///
/// The endpoint is bootstrap configuration (`SPEC.md` amendment 11):
/// it must be known before the first read, which is why it is
/// a constructor parameter here and never read
/// from the document itself.
RemoteTransport createAisetHttpTransport({required String endpoint}) =>
    createPlatformHttpTransport(endpoint: endpoint);
