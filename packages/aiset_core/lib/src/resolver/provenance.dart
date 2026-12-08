part of 'resolver.dart';

/// Where an effective value came from (`SPEC.md` amendment 6).
enum ProvenanceKind {
  /// The value is stored in the document itself.
  file('file'),

  /// The value was supplied by a variable layer.
  environment('environment'),

  /// The value was materialized from the descriptor default.
  defaultValue('default'),

  /// The value came from a mounted layer rather than the document.
  layer('layer');

  const ProvenanceKind(this.label);

  /// The name recorded and sent on the wire.
  final String label;
}

/// Provenance of one effective value, keyed by its pointer in the
/// document.
///
/// A provenance entry names variables and layers, never values, so a
/// secret can be described without being disclosed
/// (`SPEC.md` amendments 6 and 26, SEC-01).
final class Provenance {
  /// Creates a provenance entry.
  const Provenance({
    required this.kind,
    this.variable,
    this.variables,
    this.source,
    this.layer,
  });

  /// The kind of origin.
  final ProvenanceKind kind;

  /// The variable that contributed, for a single-reference value.
  final String? variable;

  /// Every contributing reference, in the order they appear in the text,
  /// each as `{name, source}`.
  ///
  /// Present only when a value was built from MORE THAN ONE reference:
  /// a single-reference entry keeps the `{variable, source?}`
  /// shape the other implementation and the tree consumers already
  /// produce. A repeated variable contributes one entry per
  /// occurrence — `${V}/${V}` names `V` twice — because the list records
  /// the references, not the distinct names. Recording
  /// only the last contributor would attribute an override to the
  /// environment (`SPEC_.md` amendment 38, report A22; the
  /// per-occurrence shape with the record-level `source` is the
  /// emission rule aiset 0.1.1 fixed and this product
  /// adopted — `SPEC_.md` "adopted engine semantics", decision C7h).
  final List<Map<String, Object?>>? variables;

  /// The supplying layer. For a multi-reference value it is the
  /// highest-precedence source among the contributors and is always
  /// present; for a single reference it is omitted when it is the plain
  /// environment, as the baseline's own entry shape does.
  final VariableSource? source;

  /// The owning layer, for a value that came from a mounted layer.
  final String? layer;

  /// Provenance for a value stored in the document.
  const Provenance.file()
      : kind = ProvenanceKind.file,
        variable = null,
        variables = null,
        source = null,
        layer = null;

  /// Provenance for a materialized descriptor default.
  const Provenance.defaulted()
      : kind = ProvenanceKind.defaultValue,
        variable = null,
        variables = null,
        source = null,
        layer = null;

  /// Provenance for one resolved variable.
  Provenance.environment(String name, VariableSource from)
      : kind = ProvenanceKind.environment,
        variable = name,
        variables = null,
        source = from == VariableSource.environment ? null : from,
        layer = null;

  /// Provenance for a text value built from several references.
  ///
  /// [contributors] holds every reference in the order it appears in the
  /// text — repeats included — and [highestPrecedence]
  /// is the strongest layer among them; the pair is the emission rule
  /// of aiset 0.1.1's `_record_contributors`, which this product adopted
  /// (`SPEC_.md` "adopted engine semantics", decision C7h).
  Provenance.fromContributors(
    List<({String name, VariableSource source})> contributors,
    VariableSource highestPrecedence,
  )   : kind = ProvenanceKind.environment,
        variable = null,
        variables = List.unmodifiable([
            for (final c in contributors) {'name': c.name, 'source': c.source.label},
          ]),
        source = highestPrecedence,
        layer = null;

  /// The recorded shape: the keys the tree and the HTTP envelope carry.
  ///
  /// A single-reference value carries `variable`; a
  /// multi-reference value carries `variables` as `{name, source}`
  /// records plus the level `source`. The two are
  /// mutually exclusive, exactly as the baseline's
  /// `_record_contributors` emits them (`SPEC_.md`
  /// "adopted engine semantics", decision C7h).
  Map<String, Object?> toMap() => {
        'kind': kind.label,
        if (variable != null) 'variable': variable,
        if (variables != null) 'variables': variables,
        if (source != null) 'source': source!.label,
        if (layer != null) 'layer': layer,
      };

  @override
  String toString() => 'Provenance(${toMap()})';
}
