/// The shared fixtures for the bootstrap tests: one small
/// descriptor, the documents that are valid and
/// invalid for it, and a run builder.
///
/// The descriptor is deliberately two fields wide — enough
/// for a `type` violation to make a document
/// present-but-invalid (`SPEC.md` amendment 11's
/// invalid half of the read table) without the test file
/// reading like a descriptor fixture.
library;

import 'package:aiset_core/aiset_core.dart';

/// The descriptor the bootstrap scenarios validate against.
const String kBootstrapDescriptor =
    '{ descriptor_version: "1.0", root: { type: "object", children: {'
    ' volume: { type: "int" }, voice: { type: "string" } } } }';

/// A document [kBootstrapDescriptor] accepts.
const String kValidDocument = '{ volume: 3, voice: "amy" }';

/// A document that PARSES and is then REJECTED by the
/// descriptor: the `present_invalid` class of the amendment-11
/// read table. It is present, so no seed may be
/// written over it (STO-05).
const String kDescriptorInvalidDocument = '{ volume: "loud", voice: "amy" }';

/// [kBootstrapDescriptor] with both fields REQUIRED, so that the empty
/// source `'{}'` is genuinely rejected by the validator while every
/// document above stays valid for it. The startedEmpty placeholder must
/// report an ABSENT document even under this descriptor
/// (finding R2-08), which a descriptor with no required
/// field cannot show at all: there the builder reports nothing to suppress.
const String kRequiredDescriptor =
    '{ descriptor_version: "1.0", root: { type: "object", children: {'
    ' volume: { type: "int", required: true },'
    ' voice: { type: "string", required: true } } } }';

/// The seed text a first run offers.
const String kSeedDocument = '{ volume: 1, voice: "bo" }';

/// The fully-permitted principal of a local demo.
Principal get kBootstrapPrincipal => Principal.demo();

/// An opaque adapter token that is not a `sha256:` digest, so a
/// test can tell the host's token from a locally computed
/// revision.
const String kOpaqueRevision = 'host-row-7';

/// Runs the bootstrap over [source] with the shared fixtures.
///
/// Only the parameters a scenario needs are named; everything else is
/// the documented default.
Future<AisetBootstrapResult> runBootstrap(
  AisetBootstrapSource source, {
  String documentId = 'cfg',
  Principal? principal,
  String? seedText,
  AisetSeedPolicy seedPolicy = const AisetSeedPolicy(),
  AisetLastKnownGoodLoader? lastKnownGood,
  AisetService? service,
  AuditSink? audit,
  bool allowSingleWriterStorage = false,
  String descriptorSource = kBootstrapDescriptor,
}) {
  return AisetBootstrap(
    source: source,
    documentId: documentId,
    principal: principal ?? kBootstrapPrincipal,
    descriptorSource: descriptorSource,
    seedText: seedText,
    seedPolicy: seedPolicy,
    lastKnownGood: lastKnownGood,
    service: service,
    audit: audit,
    allowSingleWriterStorage: allowSingleWriterStorage,
  ).run();
}

/// The events of one audit sink, as `(name, payload)`.
typedef AuditLog = List<(String, Map<String, Object?>)>;

/// A fresh sink plus the log it fills.
({AuditSink sink, AuditLog events}) auditSink() {
  final events = <(String, Map<String, Object?>)>[];
  return (
    sink: (name, payload) => events.add((name, payload)),
    events: events,
  );
}
