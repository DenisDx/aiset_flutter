/// Small shared helpers of the two remote profiles.
library;

import 'dart:convert';

/// The number of UTF-8 bytes [text] encodes to. The
/// port's size bound is enforced over the encoded bytes
/// (`SPEC.md` amendment 26: "document or body up to 8 MiB"),
/// the same reading as `aiset_storage_io`.
int utf8Length(String text) => utf8.encode(text).length;

/// The UTF-8 bytes of [text], leading U+FEFF included as the three
/// BOM bytes (Dart's `utf8.encode` emits them for the character —
/// verified on this SDK — so the BOM survives the same
/// encode/decode pair the io adapter documents).
List<int> utf8Bytes(String text) => utf8.encode(text);

/// Whether [text] contains a lone (unpaired) surrogate code
/// unit. Such text cannot round-trip UTF-8 unchanged
/// (`utf8.encode` replaces a lone surrogate with U+FFFD), so a
/// durable adapter must refuse it rather than hash bytes that
/// differ from what it can hand back — the established
/// DECISION(unpaired-surrogates) reading of `aiset_storage_web`'s
/// envelope codec.
bool hasUnpairedSurrogate(String text) {
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      final next = i + 1 < units.length ? units[i + 1] : 0;
      if (next < 0xDC00 || next > 0xDFFF) return true;
      i++; // Consume the valid low surrogate.
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}
