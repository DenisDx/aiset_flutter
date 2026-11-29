/// The runtime seam of `examples/showcase` for targets with
/// NEITHER `dart:io` NOR `dart:js_interop` (stage-4 slice 4g).
///
/// This is the DEFAULT of the conditional export in
/// `runtime_source.dart`: it is compiled where neither the native
/// variant nor the web variant resolves — a target
/// with neither a native file nor browser localStorage for this
/// example to demonstrate. A browser build does NOT get this
/// file: it gets the real `web_local_storage` adapter from
/// `runtime_source_web.dart`.
///
/// It imports no platform code at all, so the example still compiles
/// for an unknown target — and what it does there is DECLINE
/// honestly: this build has none of the local backends this
/// example connects (`SPEC.md` amendment 10's `local`
/// modes), and faking persistence with `memory` storage would misrepresent
/// what the operational showcase actually demonstrates. `SPEC.md`
/// 24a requires standalone runs on SUPPORTED platforms, and an
/// arbitrary target without a local backend is not one of them; README.md
/// spells out which backend answers where.
library;

import 'dart:async' show FutureOr;

import 'runtime_types.dart';

/// Declines: this build has no local storage this example
/// demonstrates to offer.
FutureOr<RuntimeSource> openRuntimeSource() => const RuntimeUnavailable(
      reason: 'This build target offers neither a native file system '
          '(local/native-file mode) nor a browser localStorage '
          '(local/web_local_storage mode), and showcase demonstrates '
          'exactly those two local storage modes plus their host seams. '
          'Run the example on a native Flutter target or in a browser '
          '(see README.md).',
    );
