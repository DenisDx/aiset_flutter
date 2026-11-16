/// Bootstrap: the source decision and the initial load of
/// `SPEC.md` amendment 11 (slice 2E-c2).
///
/// The app creates the runtime from explicit bootstrap
/// parameters — mode, document id, the CONSTRUCTED adapter,
/// the principal, the descriptor, an optional seed — and only
/// then touches storage. Amendment 11 is unambiguous about the
/// order, and STO-06 makes it an acceptance criterion: the app
/// must know which adapter to use before it can load the main
/// config, so nothing here may read the document in
/// order to decide where to read the document from.
///
/// The order [AisetBootstrap.run] executes:
///
/// 1. **Decide the source from the parameters.** The typed mode,
///    the adapter it names, the document id, the seed policy and the
///    descriptor are validated and the service is bound. A
///    parameter problem is [AisetBootstrapOutcome.invalidParameters]
///    and NO storage call has happened — the seed policy
///    is data, never a callback that could peek at the document
///    before the decision is made.
/// 2. **Probe-read** the chosen source exactly once through the
///    normal pipeline load. The outcome classes stay
///    distinct as amendment 11 demands:
///    present-valid, present-invalid, absent, forbidden,
///    unavailable ([AisetStorageOutcome]).
/// 3. **Seed only on a CONFIRMED absence** — and even then the
///    write goes through the port's `createIfAbsent`, so two
///    racing first launches converge instead of overwriting each
///    other. An invalid, unavailable or forbidden read never
///    authorizes a seed (STO-05). A confirmed absence with no
///    seed starts the session empty without writing a
///    byte ([AisetBootstrapOutcome.startedEmpty]): the reported
///    snapshot is the clearly labeled in-memory
///    placeholder (`loadedFrom: 'empty'`, an empty revision, and
///    `invalidOnDisk: false` — an absent source is not an invalid
///    one, finding R2-08), delivered through the same
///    authorization projection as every other snapshot surface
///    (finding R2-03b).
/// 4. **An invalid current source follows the backup/LKG rule**
///    (amendment 11, LKG-01): the app-wired
///    [AisetLastKnownGoodLoader] seam is consulted ONLY when the
///    chosen adapter's capabilities promise `loadLkg`; a
///    fallback NEVER overwrites the invalid source, the
///    recovery is reported to the host
///    ([AisetBootstrapOutcome.recoveredFromLkg]) and is explicitly
///    distinct from a plain [AisetBootstrapOutcome.loaded]. No
///    valid backup is `NO_VALID_BACKUP`, never an empty
///    success.
/// 5. **An unavailable source is surfaced as unavailable** —
///    never as absent, never seeded over, with no write attempted
///    (a fake transport counting the calls proves it).
/// 6. **A valid document is registered** with an [AisetService] and
///    loaded through the normal pipeline; the session handle
///    ([AisetBootstrapSession]) is the same service and snapshot the
///    editor works with afterwards. The bootstrap implements no
///    pipeline logic of its own: it consumes
///    `AisetService.register`/`load`/`reread`.
///
/// The adapters stay the construction points: [AisetBootstrap]
/// never builds a file, browser, or network backend itself —
/// it receives an already-constructed [AisetStorage] through a
/// typed [AisetBootstrapSource] and only wires, registers and
/// initial-loads.
///
/// Related: `packages/aiset_storage_host` (the `host_api` adapter
/// pair an [AisetBootstrapSourceHostApi] carries), the io
/// adapter's backup chain (whose `loadLkg` a host wires as the
/// seam), `packages/aiset_remote` (whose `aiset_service` profile
/// refuses `createIfAbsent` with `UNSUPPORTED_CAPABILITY` and
/// cannot tell an absent document from an unreadable one — the
/// A45 finding).
///
/// On that profile a first run never reaches the
/// refusal: the read of an absent document answers the same
/// `STORAGE_ERROR` an unreadable one does, so it classifies
/// UNAVAILABLE and the run ends [AisetBootstrapOutcome.failed]
/// with ZERO `createIfAbsent` calls — never a blind write.
/// [AisetBootstrapOutcome.firstRunBlocked] stays the documented
/// outcome for a source that DOES confirm absence and then
/// refuses the conditional create with `UNSUPPORTED_CAPABILITY`:
/// a host without an atomic create (`AisetHostOptionalCreate`)
/// and any adapter phrased the same way.
library;

import '../descriptor/descriptor.dart';
import '../errors/errors.dart';
import '../json5/json5.dart';
import '../resolver/resolver.dart';
import '../revision/revision.dart';
import '../subscription/subscription.dart';
import '../validator/validator.dart';
import '../pipeline/pipeline.dart';

part 'source.dart';
part 'params.dart';
part 'result.dart';
part 'run.dart';
