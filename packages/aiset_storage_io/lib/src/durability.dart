/// The durability seam of the native-file adapter.
///
/// `SPEC.md` amendment 11 promises that a committed write
/// leaves no half-state behind after a power loss. The
/// atomic-rename half of that promise was always kept (`dart:io`
/// gives a same-directory rename); the storage half was not, because
/// `dart:io` has no `fsync`. This file closes that gap with OUR
/// mechanism rather than the baseline's (`SPEC_.md` 30/32: the
/// compatibility obligation is the file format and behavior
/// surface, everything beneath it is free).
///
/// Verified facts about `dart:io`, established by executed
/// probes on Dart 3.13.7 and the reason for the shape of this seam:
///
/// * `RandomAccessFile` has NO `fd` getter in its public interface —
///   `File.openSync()` hands out the private
///   `_RandomAccessFile`, which does have `int get fd`
///   (`sdk/lib/io/file_impl.dart`). Reaching it means `(raf as dynamic).fd`,
///   i.e. dispatching on an SDK-internal class name: it works on
///   the VM today and breaks the moment the SDK renames the
///   implementation, and it does not work at all in a web-compiled
///   variant. The adapter therefore does NOT try to hand a descriptor to
///   [AisetDurability].
/// * An open descriptor is not needed at all. `fsync` flushes the
///   inode (and, for a directory, its entry list), and an inode is named by
///   its path: `open(path, O_RDONLY)` + `fsync(fd)` + `close(fd)`
///   synchronizes the very same file the caller just wrote, and
///   the same call on a directory path synchronizes the parent entry
///   that the rename landed in (both verified against a real tmpfs). The seam
///   is consequently path-based, which also keeps it usable when
///   the writer never had a descriptor to begin with.
/// * `dart:ffi` reaches libc without any package: `DynamicLibrary.process()`
///   resolves `open`, `fsync`, `close`, `malloc` and `free` on
///   Linux (all verified by an executed probe). The `Allocator`
///   interface is in `dart:ffi`, but the `calloc`/`malloc` instances
///   are NOT — they ship in `package:ffi`, which this package
///   must not depend on. Hence the binding set resolves libc
///   `malloc`/`free` itself and the code never names
///   `calloc`. `DynamicLibrary.open` additionally takes a
///   NON-NULLABLE `String` on this SDK, so the `dlsym(RTLD_DEFAULT, …)` trick
///   of `open(null)` is not reachable through the public API;
///   `process()` is the handle used here.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

/// What one durability step actually achieved.
///
/// The adapter turns this into a capability statement
/// (`AisetStorageCapabilities.note`), so a host — and a
/// test — can see whether the write was really pushed to the
/// storage device or only handed to the OS. Reporting the degradation is the
/// point of the enum: a silently flush-only `fsync` would be a lie about
/// a safety property.
enum AisetDurabilityMode {
  /// The bytes were pushed to the storage device through a real
  /// `fsync` (POSIX libc over `dart:ffi`).
  fsynced('fsynced'),

  /// Only the user-space buffer was flushed; nothing proves the bytes
  /// reached the device. A flush is not a no-op — it is what `dart:io`
  /// can do on its own — but it is not durability, so this mode is reported
  /// whenever the real sync is unavailable or was refused.
  flushOnly('flush_only'),

  /// Neither was achieved: the file the step names does not exist at that
  /// path any more, or the sync call itself failed. The caller decides
  /// whether that is a failed write (a file sync) or noise (a directory sync).
  failed('failed');

  const AisetDurabilityMode(this.label);

  /// The stable wire/audit spelling.
  final String label;
}

/// The outcome of one durability step: what was done and what was learned
/// doing it.
final class AisetDurabilityResult {
  /// Creates an outcome; [detail] carries the OS message for a
  /// [AisetDurabilityMode.failed] step and the reason for a degradation.
  const AisetDurabilityResult(this.mode, {this.detail});

  /// The achieved mode.
  final AisetDurabilityMode mode;

  /// A short, values-free explanation for `failed` and for a degradation from
  /// [AisetDurabilityMode.fsynced]; `null` when the step simply worked.
  final String? detail;

  @override
  String toString() =>
      'AisetDurabilityResult(${mode.label}${detail == null ? '' : ', $detail'})';
}

/// The durability seam: the two storage-level syncs a committed write
/// performs, expressed so a host can substitute them and a test can observe
/// their ORDER.
///
/// A real implementation must be cheap, must never throw for a
/// reason it can report, and must not depend on the caller holding the file
/// open — see [AisetPosixFfiDurability] for the shipped one. The seam
/// exists for the same reason the lock is injectable in the host
/// tests: the adapter's promise is about a SEQUENCE of effects
/// (write, flush, sync file, rename, sync directory), and a sequence is what a
/// fake can prove without simulating a power cut.
abstract interface class AisetDurability {
  /// What this implementation guarantees it can actually achieve on
  /// this platform, reported without touching a file.
  ///
  /// The adapter publishes it in `AisetStorageCapabilities.note`, so a
  /// host sees whether its writes are device-durable or
  /// buffer-flushed — the amendment-11 rule that a missing
  /// capability is stated, never imitated. An injected fake answers
  /// honestly for itself: a recorder that only notes the call
  /// reports [AisetDurabilityMode.flushOnly], which is why the
  /// note changes with the seam.
  AisetDurabilityMode get guaranteedMode;

  /// Whether the platform even offers a path-based directory sync.
  /// Windows has no `fsync` on a directory handle and `FILE_FLAG_WRITE_THROUGH`
  /// does not flush a pending rename either, so on Windows the honest
  /// answer is `false` and the adapter says so in its capabilities
  /// instead of pretending.
  static bool get directorySyncSupported => !Platform.isWindows;

  /// Whether [defaultInstance] performs a real `fsync` on this platform.
  static bool get defaultIsFsync => AisetPosixFfiDurability.isSupported;

  /// The implementation the adapter uses when no seam is
  /// injected.
  static AisetDurability get defaultInstance =>
      AisetPosixFfiDurability.instance;

  /// Synchronizes the file (or directory) currently at [path] to
  /// the storage device.
  ///
  /// [path] is a snapshot of where the bytes were just written — on the atomic
  /// path it is the TEMPORARY name, which the rename turns into the document.
  /// The implementation opens it fresh by path, so it must never
  /// require the writer's descriptor. A final
  /// path component that is itself a symlink must not be
  /// followed: syncing the inode on the other end would sync the wrong
  /// file while reporting success. Intermediate components are a
  /// different matter and are resolved normally — see
  /// [AisetDurability.syncDirectory] for why the parent
  /// directory must.
  ///
  /// Returns what was achieved; a step that could not run reports
  /// [AisetDurabilityMode.failed] rather than throwing. Throwing is reserved for
  /// an injected implementation that wants to prove the adapter
  /// survives a mid-commit durability crash — the adapter treats a
  /// throwing [syncFile] exactly like a `failed` one.
  AisetDurabilityResult syncFile(String path);

  /// Best-effort synchronizes the DIRECTORY containing [path], which is what
  /// makes a just-renamed entry itself durable.
  ///
  /// Best effort means the adapter never turns a committed write
  /// into a failed one because of this call: a refusal, a
  /// `failed` result and a thrown error are all recorded and
  /// dropped. [path] is the directory path, not the file's.
  AisetDurabilityResult syncDirectory(String path);
}

/// The shipped [AisetDurability]: `fsync` through `dart:ffi`, with
/// no Flutter dependency, no plugin and no pub dependency beyond the
/// SDK (libc symbols and `malloc`/`free` from
/// `DynamicLibrary.process()`, no `package:ffi`).
///
/// Each step re-opens the target by path (`O_RDONLY`), syncs it, and
/// closes it. Neither step mutates anything, so calling them on a file
/// the caller has already renamed away is harmless, and an unavailable
/// step degrades to [AisetDurabilityMode.flushOnly] with a
/// [AisetDurabilityResult.detail] that says why instead of claiming
/// durability it did not obtain.
///
/// The two steps differ in ONE flag, deliberately: the
/// candidate is opened with `O_NOFOLLOW` (its predictable temp name is
/// an attack surface), the parent directory is opened WITHOUT it,
/// because `O_NOFOLLOW` on a symlinked directory is `ELOOP` and a
/// symlinked data directory is a supported deployment — see
/// [syncDirectory].
///
/// What this does NOT promise: it does not sync the parent of a
/// directory the adapter created during this write (only the
/// directory holding the rename), and on a filesystem mounted with
/// `sync=never`-style barriers a device cache can still be a
/// battery-backed lie. Both are the standard limits of `fsync`, not of this
/// implementation.
final class AisetPosixFfiDurability implements AisetDurability {
  /// Creates an independent instance; [instance] is the
  /// shared one the adapter uses.
  AisetPosixFfiDurability() : _bindings = _PosixSyncBindings.tryResolve();

  /// The shared instance: symbol resolution happens once.
  static final AisetPosixFfiDurability instance = AisetPosixFfiDurability();

  @override
  AisetDurabilityMode get guaranteedMode => _bindings == null
      ? AisetDurabilityMode.flushOnly
      : AisetDurabilityMode.fsynced;

  /// Whether this platform can perform the FFI syncs: POSIX (a `/`-separator
  /// filesystem where the C path encoding below is the one `dart:io` uses)
  /// and a libc exposing `open`, `fsync`, `close`, `malloc` and `free`.
  ///
  /// False on Windows and where the symbols are missing;
  /// the adapter then reports [AisetDurabilityMode.flushOnly] in its
  /// capabilities rather than failing writes.
  static bool get isSupported =>
      instance.guaranteedMode == AisetDurabilityMode.fsynced;

  final _PosixSyncBindings? _bindings;

  @override
  AisetDurabilityResult syncFile(String path) =>
      // The candidate the adapter just created. Its LAST path
      // component must not be a symlink: the temp name is
      // predictable, and without `O_NOFOLLOW` a symlink planted there
      // would make this step sync some OTHER inode while
      // reporting that the candidate reached storage — a durability
      // promise about the wrong file. Refusing turns that case
      // into a refused commit, and the cleanup removes the symlink
      // rather than its target.
      //
      // This is the durability half of that hazard only:
      // `dart:io`'s own `FileMode.write` still FOLLOWS a planted
      // symlink and writes through it (verified by executed
      // probe). Closing that needs the temp created with
      // `O_NOFOLLOW` too, which `dart:io` cannot express; see
      // the finding recorded with slice 2E-d.
      //
      // The normal case is unaffected: a file this same
      // call opened for writing microseconds ago is never a symlink.
      _syncPath(path, directory: false, noFollow: true);

  @override
  AisetDurabilityResult syncDirectory(String path) =>
      // The parent directory IS followed when it is itself
      // a symlink, and this is not an oversight: `open`
      // with `O_NOFOLLOW` on a symlinked directory answers `ELOOP`,
      // verified by executed probe, while the entries the rename
      // changed live in the directory the symlink points
      // at. Symlinked data directories are an ordinary
      // deployment the adapter explicitly allows
      // (`AisetNativeFileSettings.symlinksAllowed` defaults to true), so
      // refusing here would silently drop the rename's
      // durability for a legitimate configuration.
      // `fsync` neither writes nor truncates, so following costs
      // at worst one wasted syscall and cannot damage a
      // document.
      _syncPath(path, directory: true, noFollow: false);

  /// Opens [path] read-only and fsyncs it. [directory] and [noFollow]
  /// shape the call and the reported operation name only —
  /// `open(2)` on a directory yields a descriptor `fsync(2)`
  /// accepts.
  AisetDurabilityResult _syncPath(
    String path, {
    required bool directory,
    required bool noFollow,
  }) {
    final bindings = _bindings;
    final operation = directory ? 'directory sync' : 'file sync';
    if (bindings == null) {
      return const AisetDurabilityResult(
        AisetDurabilityMode.flushOnly,
        detail: 'fsync is unavailable on this platform; the buffer was flushed only',
      );
    }
    final cPath = bindings.toCString(path);
    if (cPath == null) {
      return AisetDurabilityResult(
        AisetDurabilityMode.failed,
        detail: '$operation: the path cannot be encoded as a C string: $path',
      );
    }
    // O_RDONLY is 0, and O_NOFOLLOW is the only other bit
    // this ever sets; a raw integer flag word means no allocator and no
    // struct is needed.
    final fd = bindings.open(cPath.pointer, noFollow ? bindings.oNoFollow : 0);
    bindings.freeCString(cPath);
    if (fd < 0) {
      final code = bindings.errno();
      return AisetDurabilityResult(
        AisetDurabilityMode.failed,
        detail: '$operation: open failed (errno $code) for $path',
      );
    }
    final rc = bindings.fsync(fd);
    // errno MUST be read before close():
    // close(2) may itself set errno and would
    // otherwise report the wrong code for the fsync failure.
    final errnoAfterFsync = rc == 0 ? 0 : bindings.errno();
    // close() is not optional: a leaked descriptor per committed write
    // exhausts the process's fd table. Its result is irrelevant to the
    // durability question, so it is not reported.
    bindings.close(fd);
    if (rc != 0) {
      return AisetDurabilityResult(
        AisetDurabilityMode.failed,
        detail: '$operation: fsync failed (errno $errnoAfterFsync) for $path',
      );
    }
    return const AisetDurabilityResult(AisetDurabilityMode.fsynced);
  }
}

/// One C string allocated on the native heap, plus nothing else: the
/// allocator that owns it is the binding set that made it, and
/// [freeCString] is the only correct way to release it.
final class _CString {
  _CString(this.pointer);

  final Pointer<Uint8> pointer;
}

/// The libc symbols [AisetPosixFfiDurability] needs, resolved lazily and
/// cached by [AisetPosixFfiDurability._bindings].
///
/// Resolution is best-effort: a missing symbol means the whole binding
/// set is unavailable (`null`), because a half-resolved set could
/// sync a file and then be unable to close its descriptor.
final class _PosixSyncBindings {
  _PosixSyncBindings._(this._libc)
    : open = _libc.lookupFunction<_OpenNative, _OpenDart>('open'),
      fsync = _libc.lookupFunction<_FsyncNative, _FsyncDart>('fsync'),
      close = _libc.lookupFunction<_CloseNative, _CloseDart>('close'),
      malloc = _libc.lookupFunction<_MallocNative, _MallocDart>('malloc'),
      free = _libc.lookupFunction<_FreeNative, _FreeDart>('free'),
      _errno = _tryLookupErrno(_libc);

  static _PosixSyncBindings? tryResolve() {
    if (!_posixPlatform) return null;
    try {
      final libc = DynamicLibrary.process();
      // The handle must outlive the lookups: the fields below are
      // raw function pointers, and closing (or collecting) the
      // library would invalidate them, so the process handle is
      // kept in [_libc]. `fsync` is the symbol whose absence
      // actually matters; anything else missing makes a
      // constructor throw, which is the same answer.
      if (!libc.providesSymbol('fsync')) return null;
      return _PosixSyncBindings._(libc);
    } on Object {
      return null;
    }
  }

  /// Whether paths are C strings in the platform's locale
  /// encoding, which is the only encoding this seam implements. The
  /// check is the path separator: `dart:io` uses it wherever it uses byte
  /// paths, and Windows (`\`, UTF-16 `_wopen`) is excluded by the same test
  /// that excludes its non-`fsync`able directories.
  static bool get _posixPlatform => Platform.pathSeparator == '/';

  // Kept alive on purpose: the looked-up functions are raw
  // pointers into this library, and dropping the handle would
  // make them dangle. There is no read of it, hence no use to see.
  // ignore: unused_field
  final DynamicLibrary _libc;

  /// `O_NOFOLLOW` is platform-specific (Linux/Android `0x20000`,
  /// the BSDs/macOS/iOS `0x0100`) and the name may be absent from the
  /// exported symbol set, so it is derived from [Platform.operatingSystem]
  /// rather than looked up.
  int get oNoFollow => switch (Platform.operatingSystem) {
    'macos' || 'ios' => 0x0100,
    _ => 0x20000,
  };

  final _OpenDart open;
  final _FsyncDart fsync;
  final _CloseDart close;
  final _MallocDart malloc;
  final _FreeDart free;
  final _ErrnoDart? _errno;

  /// The current thread's `errno`, or 0 when the platform does
  /// not expose it as a function (musl inlines it). Only used to build
  /// a human-readable detail, never for control flow.
  int errno() {
    final location = _errno;
    if (location == null) return 0;
    final pointer = location();
    return pointer.address == 0 ? 0 : pointer.value;
  }

  /// Encodes [value] as a NUL-terminated C string on the native heap.
  ///
  /// `utf8.encode` is deliberately the SAME codec
  /// `dart:io` uses for a path, which matters for the one input a
  /// hand-written encoder gets wrong: a lone surrogate. `dart:io`
  /// writes such a name to disk as U+FFFD (verified by executed probe), and
  /// `utf8.encode` produces exactly those bytes — so the
  /// path this seam opens is the inode `dart:io`
  /// actually created. A strict UTF-8 encoder would instead reject the
  /// string, and the commit would be refused for a document the runtime
  /// had just written happily.
  ///
  /// The one thing that CANNOT be handed to `open` is an
  /// embedded NUL, and `dart:io` could not have created such a file either;
  /// it is reported rather than silently truncating the path
  /// (which would open a DIFFERENT, shorter path).
  _CString? toCString(String value) {
    if (value.codeUnits.contains(0)) return null;
    final units = utf8.encode(value);
    final bytes = Uint8List(units.length + 1)..setAll(0, units);
    final pointer = malloc(bytes.length);
    if (pointer.address == 0) return null;
    pointer.asTypedList(bytes.length).setAll(0, bytes);
    return _CString(pointer);
  }

  /// Releases a [toCString] allocation. The name mirrors the allocator so the
  /// pairing reads at the call site.
  void freeCString(_CString value) => free(value.pointer);
}

typedef _OpenNative = Int32 Function(Pointer<Uint8> path, Int32 flags);
typedef _OpenDart = int Function(Pointer<Uint8> path, int flags);
typedef _FsyncNative = Int32 Function(Int32 fd);
typedef _FsyncDart = int Function(int fd);
typedef _CloseNative = Int32 Function(Int32 fd);
typedef _CloseDart = int Function(int fd);
typedef _MallocNative = Pointer<Uint8> Function(Size size);
typedef _MallocDart = Pointer<Uint8> Function(int size);
typedef _FreeNative = Void Function(Pointer<Uint8> pointer);
typedef _FreeDart = void Function(Pointer<Uint8> pointer);
typedef _ErrnoNative = Pointer<Int32> Function();
typedef _ErrnoDart = Pointer<Int32> Function();

/// `__errno_location` is glibc-specific; a missing symbol is not a
/// reason to lose `fsync`, it only costs the numeric detail in an error
/// message.
_PosixErrnoLookup _tryLookupErrno(DynamicLibrary libc) {
  try {
    return libc.lookupFunction<_ErrnoNative, _ErrnoDart>('__errno_location');
  } on Object {
    return null;
  }
}

typedef _PosixErrnoLookup = _ErrnoDart?;
