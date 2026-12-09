/// The host-environment minimum shared by `AisetEditor` and
/// the 3e-ii shells (`SPEC.md` amendments 16 and 20): the
/// direction/media-metrics injection and the chrome-localization
/// guarantee, in one place so the editor and the shells cannot
/// drift apart.
///
/// Everything here is the code slice 3e-i established in
/// `aiset_editor.dart`, moved as-is; DECISION(l10n-ancestor)
/// keeps its full statement in the editor's library doc. The
/// library is package-internal by location:
/// `lib/aiset_flutter.dart` exports the shells and the editor, not
/// this file — a host composes the public widgets, it does not call
/// the plumbing.
library;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import 'chrome_presentation.dart' show AisetOverlayHost;
import 'theme_resolve.dart' show withFallbackTheme;

/// The locale resolution order of the
/// chrome and the shells (`SPEC.md` amendment 20):
///
///  * a nearest scope's explicit locale (a host
///    `Localizations`/`MaterialApp` locale) when one exists;
///  * else the [explicit] host parameter — the shells
///    pass the controller's `locale` here;
///  * else the first platform locale matching a shipped
///    language of [AppLocalizations.supportedLocales];
///  * else the `en` template.
///
/// The result is CLAMPED to a shipped language by
/// [clampToShipped] — the amendment-40 fallback rule — so a
/// lookup against it never throws. [clampToShipped] is
/// public-to-the-package so `AisetSettingsApp` can hand
/// MaterialApp a supported (clamped) locale instead of tripping the
/// framework's forced-locale assertion.
Locale resolveChromeLocale(BuildContext context, {Locale? explicit}) {
  final host = Localizations.maybeLocaleOf(context);
  if (host != null) return clampToShipped(host);
  if (explicit != null) return clampToShipped(explicit);
  return clampToShipped(_platformLocale(context));
}

/// The editor chrome resources for [context].
///
/// The lookup is deliberately TOTAL and POSITION-INDEPENDENT:
/// a [Localizations] ancestor that carries the chrome wins
/// verbatim (a host-provided scope, or the scope
/// [ensureHostBasics] injects — every row/panel widget reads through
/// its own `build` and so sits BELOW it); otherwise
/// `lookupAppLocalizations(resolveChromeLocale(context))`
/// answers. The second branch is what the state-level command
/// messages (`_validate`/`_apply`/`_reload`/`_reveal`) get: their
/// `State.context` sits ABOVE the scope the editor injects, and it
/// resolves the SAME locale and resources — [resolveChromeLocale]
/// reads the nearest scope's locale (which an injected
/// override keeps) and the clamp matches what
/// [_AisetChromeDelegate] loaded, while the bare case falls to the
/// platform locale or the `en` template exactly as the injected
/// scope does.
AppLocalizations chromeOf(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(resolveChromeLocale(context));

/// The inherited widgets the render tree needs before it can lay
/// out, paint and LOCALIZE text at all — a direction, the media
/// metrics, the chrome [Localizations] scope and a MATERIAL THEME —
/// added ONLY where the host tree provides them not. None of them
/// is a MaterialApp or a router; the theme step is CONDITIONAL
/// (a host `Theme` always wins — see below), so amendment 16's
/// "Embedded widgets MUST NOT create a mandatory MaterialApp,
/// router or global theme" holds: every check is conditional
/// and a host with its own ancestors keeps full control.
///
/// [DefaultTextStyle] is deliberately NOT injected: [Text] resolves
/// it itself and falls back on its own, so an injected style would
/// only risk shadowing the host's. The token layer itself
/// (`src/theme/aiset_theme.dart`) needs no ancestor either —
/// `AisetTheme.of` falls back on its own. The THEME injection this
/// slice adds exists for the other half of the paint:
/// since T-91c2 (ruling R5) the widgets resolve standard text
/// colors from `Theme.of(context).colorScheme`, and a bare tree's
/// `Theme.of` answers Material's PRIVATE framework-default
/// `ThemeData` (it does not throw — verified against the SDK —
/// but its scheme is Material's own baseline, which
/// would silently restyle a bare host's text away from the
/// shipped tokens). [withFallbackTheme] injects the shipped
/// `AisetTheme.defaultLight.toThemeData()` ONLY where no theme
/// ancestor exists, so the bare tree keeps the shipped pixels;
/// a host theme (a `MaterialApp`'s included) always wins
/// because the injection is conditional. See
/// `theme_resolve.dart`'s library doc for the resolution model.
///
/// [explicitLocale] is the explicit host PARAMETER of amendment
/// 20's locale order — the shells pass the controller's `locale`
/// through [parseControllerLocale]. It biases ONLY the
/// scope THIS helper injects for the BARE case: a host
/// scope that already carries the chrome (or a host locale an
/// injected override keeps) still wins, so calling this under a
/// full host tree changes nothing.
Widget ensureHostBasics(Widget child, {Locale? explicitLocale}) {
  return Builder(
    builder: (context) {
      // `proposal_ui_update1.md` §2 (ui-r2a): the ONE presentation
      // theatre, installed INNERMOST — around the child and
      // therefore UNDER every conditional injection below. Two
      // reasons it must sit here and not around the whole
      // result:
      //
      //  * the SDK's `_Theater` (the `Overlay`'s render object) calls
      //    `Directionality.of` on its OWN ancestor, so a theatre above
      //    the direction injection throws in the bare case it
      //    exists for;
      //  * a surface the seam installs inherits exactly the
      //    ancestors the tree body has: the injected
      //    direction, media metrics, fallback theme and chrome scope, so
      //    `chromeOf`/`AisetPaint` resolve identically inside and outside
      //    a panel.
      //
      // The box is a transparent pass-through (`AisetOverlayHost`'s doc
      // carries the constraint/baseline proof), and the
      // centered, width-capped `_formColumn` of the editor stays
      // INSIDE it, so the theatre cannot move the form's left edge.
      Widget result = AisetOverlayHost(child: child);
      if (Directionality.maybeOf(context) == null) {
        result = Directionality(textDirection: TextDirection.ltr, child: result);
      }
      if (MediaQuery.maybeOf(context) == null) {
        result = MediaQuery(data: MediaQueryData.fromView(View.of(context)), child: result);
      }
      result = withFallbackTheme(context, result);
      return _ensureChrome(context, result, explicitLocale: explicitLocale);
    },
  );
}

/// The chrome-ancestor branch of [ensureHostBasics];
/// DECISION(l10n-ancestor) in `aiset_editor.dart`.
///
///  * a host scope that already carries the chrome — use it
///    verbatim, the host's MaterialApp locale flows in;
///  * a host scope WITHOUT the chrome — [Localizations.override]
///    adds ONLY the chrome delegate for this
///    subtree, keeping the host locale and every other
///    ancestor delegate (the merge the override factory
///    documents);
///  * no scope at all (the amendment-16 bare tree) — inject
///    a scope of the editor's own for the resolved chrome
///    locale. The public [Localizations] constructor ASSERTS a
///    [WidgetsLocalizations] delegate in the list, hence
///    [DefaultWidgetsLocalizations.delegate] rides along.
///
/// Both injected branches use [_AisetChromeDelegate] (claims
/// every locale, clamps to a shipped resource — the
/// plain generated delegate would load NOTHING for an unshipped
/// host locale and THROW out of `lookupAppLocalizations` for an
/// unshipped platform locale). Its load is synchronous, so the chrome
/// exists on the FIRST pumped frame.
///
/// The injected scope provides its own [Directionality] (the
/// framework's locale→direction rule), so its child re-states the
/// AMBIENT direction — the host's when one exists, else the LTR the
/// [ensureHostBasics] fallback already gives a bare tree — and
/// the chrome injection changes NO direction behavior of the
/// amendment-16 minimum.
///
/// A host that supplies the GENERATED `AppLocalizations.delegate`
/// itself (the standard gen-l10n integration) is honored verbatim:
/// this sees the chrome type in the host scope and injects
/// nothing.
Widget _ensureChrome(BuildContext context, Widget child,
    {Locale? explicitLocale}) {
  if (AppLocalizations.of(context) != null) return child;
  if (Localizations.maybeLocaleOf(context) != null) {
    return Localizations.override(
      context: context,
      delegates: const <LocalizationsDelegate<dynamic>>[
        _AisetChromeDelegate(),
      ],
      child: child,
    );
  }
  final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
  return Localizations(
    locale: resolveChromeLocale(context, explicit: explicitLocale),
    delegates: const <LocalizationsDelegate<dynamic>>[
      _AisetChromeDelegate(),
      DefaultWidgetsLocalizations.delegate,
    ],
    child: Directionality(textDirection: direction, child: child),
  );
}

const Locale _kTemplateLocale = Locale('en');

/// The first platform locale whose language matches a shipped
/// resource ([AppLocalizations.supportedLocales]), else the `en`
/// template. The platform step of [resolveChromeLocale].
Locale _platformLocale(BuildContext context) {
  final supported = AppLocalizations.supportedLocales;
  for (final locale in View.of(context).platformDispatcher.locales) {
    for (final candidate in supported) {
      if (candidate.languageCode != locale.languageCode) continue;
      if (candidate.countryCode != null &&
          candidate.countryCode != locale.countryCode) {
        continue;
      }
      if (candidate.scriptCode != null &&
          candidate.scriptCode != locale.scriptCode) {
        continue;
      }
      return candidate;
    }
  }
  return _kTemplateLocale;
}

/// The [AisetEditorController.locale] text as a
/// [Locale], or `null` for "the controller names no locale"
/// (the locale-unaware controller and a null value keep the
/// ordinary host → platform → template order).
///
/// The controller's locale is a BCP-47 tag (`SPEC_.md`
/// amendments 41/43/46) in any of the shapes a descriptor
/// carries it in — `-` or `_` separators, `en-US`, `zh-Hans-CN`,
/// `sr-RS-Latn` — so this parser splits the subtags
/// leniently (the amendment-43 "parsed leniently" rule) rather
/// than assuming one separator or three fields. A
/// degenerate tag (no usable language subtag) is
/// `null`, NOT a guess: the caller falls through to the
/// next step of the order.
Locale? parseControllerLocale(String? tag) {
  if (tag == null) return null;
  // A language region/script may use either separator; `und`
  // is the "no language" code and names nothing.
  final parts = tag.trim().split(RegExp(r'[-_]'));
  final language = parts.isNotEmpty ? parts[0].trim() : '';
  if (language.isEmpty || language == 'und') return null;
  String? script;
  String? country;
  for (final part in parts.skip(1)) {
    if (part.length == 4) {
      script ??= _capitalize(part); // a script subtag, e.g. `Hans`
    } else if (part.length == 2) {
      country ??= part.toUpperCase(); // a region subtag, e.g. `US`
    }
  }
  return Locale.fromSubtags(
    languageCode: language.toLowerCase(),
    scriptCode: script,
    countryCode: country,
  );
}

String _capitalize(String value) =>
    value.isEmpty ? value : value[0].toUpperCase() + value.substring(1).toLowerCase();

/// The shipped-resource clamp of a requested locale: a supported
/// locale (exact or same-language — the delegate's own lookup
/// then applies its per-locale rules), otherwise the `en`
/// template. The [AppLocalizations] constructor accepts any locale
/// name; it is the `lookupAppLocalizations` switch that throws on
/// an unknown language, so the clamp is what makes the
/// fallback total.
Locale clampToShipped(Locale locale) {
  for (final supported in AppLocalizations.supportedLocales) {
    if (supported == locale) return supported;
  }
  for (final supported in AppLocalizations.supportedLocales) {
    if (supported.languageCode == locale.languageCode) return supported;
  }
  return _kTemplateLocale;
}

/// The chrome delegate the editor and the shells inject: the
/// generated lookup, but CLAIMING every locale and clamping an
/// unshipped one to a shipped resource.
///
/// The generated `_AppLocalizationsDelegate` is `isSupported` only for
/// shipped languages — under the plain delegate a host whose scope
/// says `Locale('de')` would silently get NO `AppLocalizations` at
/// all, and an unshipped PLATFORM locale would make the injected
/// scope throw out of `lookupAppLocalizations`. This wrapper makes
/// both cases answer with the clamped resource instead, which is
/// amendment 40's "requested locale unavailable → fall back to
/// English" rule; the REPORTING half of that rule (the UI saying
/// content is shown in another language + the library
/// diagnostic) is the amendment-40 locale-fallback feature,
/// explicitly not the localization-machinery slice.
///
/// Loading is synchronous because every generated
/// `lookupAppLocalizations` instance is, so the chrome exists on the
/// FIRST pumped frame — the bare-render contract amendment 16 keeps
/// testable.
class _AisetChromeDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AisetChromeDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(
        lookupAppLocalizations(clampToShipped(locale)));
  }

  @override
  bool shouldReload(_AisetChromeDelegate old) => false;
}
