// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// An own profile, made or changed (the owner's decisions of 12.12.2026): its name, its base (a stock film,
// never changed itself), optionally an own LUT (.cube) with its input encoding, its box's colours, and how it
// differs from the base: grain size and strength, halation, softness, the white balance (the base's, or in
// kelvin), or no grain. No ISO slider: the box shows the base's speed. An own LUT is weighed against the
// phone's free memory: a warning when it is close, a refusal with the reason when it does not fit.
import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../../domain/profiles.dart';
import '../dialogs/modal.dart';
import '../l10n.dart';
import '../platform/system.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';
import '../widgets/film_box.dart';
import '../widgets/icons.dart';
import '../widgets/similar_to.dart';
import 'film_sheet.dart';
import 'sheet.dart';

/// Opens [p] to change it, or a new profile when null.
Future<void> openProfile(BuildContext context, FilmProfile? p) {
  final u = Ui.read(context);
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Ui(
      c: u.c,
      ui: u.ui,
      child: ListenableBuilder(listenable: Listenable.merge([u.c, u.ui]), builder: (_, _) => ProfileScreen(p)),
    ),
  ));
}

class ProfileScreen extends StatefulWidget {
  final FilmProfile? profile;
  const ProfileScreen(this.profile, {super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late FilmProfile _p;
  late final TextEditingController _name;

  /// A .cube file picked and checked, not taken in yet (on “Save”).
  String? _cube;

  /// What the memory check says of the LUT (a warning shown under it).
  LutFit _fit = LutFit.fits;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    final c = Ui.read(context).c;
    _p = widget.profile ??
        FilmProfile(id: c.newProfileId(), name: '', base: c.films.films.isNotEmpty ? c.films.films.first.key : 'portra400');
    _name = TextEditingController(text: _p.name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(FilmProfile p) => setState(() => _p = p);

  String _lutError(AppLocalizations l, Map<String, dynamic> info) {
    final line = (info['line'] as num?)?.toInt() ?? 0;
    final why = switch (info['error']) {
      'open' => l.lutErrOpen,
      'too_big' || 'no_memory' => l.lutErrTooBig,
      'input' => l.lutErrInput,
      _ => l.lutErrFormat,
    };
    return line > 0 ? l.lutErrLine(why, line) : why;
  }

  Future<void> _check(String cube, String input) async {
    final u = Ui.read(context);
    final l = context.l10n;
    setState(() => _checking = true);
    final (:info, :fit) = await u.c.checkLut(cube, input);
    if (!mounted) return;
    setState(() => _checking = false);
    if (info['ok'] != true) {
      u.ui.toast(_lutError(l, info), duration: const Duration(seconds: 6));
      return;
    }
    if (fit == LutFit.tooBig) {
      // refused with the reason: the table would not fit the memory free now
      u.ui.toast(l.lutTooBigForPhone(_mb((info['bytes'] as num?)?.toInt() ?? 0)), duration: const Duration(seconds: 8));
      return;
    }
    setState(() {
      _cube = cube;
      _fit = fit;
      _p = _p.copyWith(lutInput: input, lutSize: (info['size'] as num?)?.toInt(), lutBytes: (info['bytes'] as num?)?.toInt());
    });
  }

  static String _mb(int bytes) => '${(bytes / 1e6).round()} MB';

  Future<void> _pickLut() async {
    final path = await SystemBridge.pickFile();
    if (path == null || !mounted) return;
    await _check(path, _p.lutInput);
  }

  Future<void> _save() async {
    final u = Ui.read(context);
    final l = context.l10n;
    final name = _name.text.trim();
    if (name.isEmpty) {
      u.ui.toast(l.profileNeedsName);
      return;
    }
    final nav = Navigator.of(context);
    await u.c.saveProfile(_p.copyWith(name: name), cube: _cube);
    u.ui.toast(l.profileSaved(name));
    if (nav.canPop()) nav.pop();
  }

  Future<void> _delete() async {
    final u = Ui.read(context);
    final l = context.l10n;
    final p = widget.profile;
    if (p == null) return;
    final nav = Navigator.of(context);
    final go = await showModal<bool>(
      context,
      title: l.profileDeleteTitle(p.name),
      body: (context, _) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(l.profileDeleteBody)),
      actions: (context, _) => [
        Btn(l.cancel, kind: BtnKind.ghost, small: true, onPressed: () => Navigator.of(context).pop(false)),
        Btn(l.profileDelete, kind: BtnKind.danger, small: true, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (go != true) return;
    await u.c.deleteProfile(p);
    if (nav.canPop()) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final base = c.films.byKey[_p.base];
    final film = base == null ? null : _p.copyWith(name: _name.text.trim().isEmpty ? l.newProfileName : _name.text.trim()).asFilm(base);
    final colors = BoxColors(Color(_p.lid), Color(_p.ink), Color(_p.band), Color(_p.bandInk));
    Widget kick(String t) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 8), child: Text(t.toUpperCase(), style: T.kicker));
    String times(double v) => '×${v.toStringAsFixed(2).replaceAll('.', l.decimalMark)}';
    Widget slider(String key, String title, double v, (double, double) r, ValueChanged<double> f, {bool on = true}) => Opacity(
          opacity: on ? 1 : .4,
          child: Row(children: [
            Expanded(flex: 4, child: Text(title, style: const TextStyle(fontSize: 14))),
            Expanded(
              flex: 6,
              child: Slider(
                key: ValueKey(key),
                value: v.clamp(r.$1, r.$2),
                min: r.$1,
                max: r.$2,
                divisions: ((r.$2 - r.$1) * 20).round(),
                onChanged: on ? (x) => f((x * 20).round() / 20) : null,
              ),
            ),
            SizedBox(width: 52, child: Text(times(v), textAlign: TextAlign.right, style: T.mono(13, color: C.ink))),
          ]),
        );
    final cube = _cube ?? _p.lut;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.rule))),
            child: Row(children: [
              IconButton(tooltip: l.back, onPressed: () => Navigator.of(context).maybePop(), icon: backIcon()),
              const SizedBox(width: 4),
              Expanded(child: Text(widget.profile == null ? l.newProfileTitle : l.profileTitle, style: T.h(22))),
              OutlineButton(l.save, key: const ValueKey('profile-save'), filled: true, onTap: _checking ? null : _save),
              const SizedBox(width: 8),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 30), children: [
              if (film != null)
                FilmBox(film: film, filmKey: film.key, top: l.boxKindOwn.toUpperCase(), colors: colors, exposures: null),
              kick(l.profileName),
              TextField(
                key: const ValueKey('profile-name'),
                controller: _name,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 15, color: C.ink),
                cursorColor: C.accent,
                decoration: InputDecoration(
                  hintText: l.newProfileName,
                  hintStyle: const TextStyle(color: C.faint),
                  filled: true,
                  fillColor: C.card,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.line)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.accent)),
                ),
              ),
              kick(l.profileBase),
              Text(l.profileBaseSub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
              const SizedBox(height: 10),
              SheetRow(
                rowKey: const ValueKey('profile-base'),
                title: base == null ? _p.base : likeFilm(l, base),
                sub: base == null ? null : bandText(l, base),
                trailing: Text(l.change, style: const TextStyle(color: C.accentHi, fontSize: 13)),
                onTap: () async {
                  final k = await chooseFilm(context, title: l.profileBase, initial: _p.base);
                  if (k == null) return;
                  // a profile is built on a stock film: another profile gives its own base
                  final stock = FilmProfile.isProfile(k) ? c.profile(k)?.base : k;
                  if (stock != null) _set(_p.copyWith(base: stock));
                },
              ),
              kick(l.profileLut),
              Text(l.profileLutSub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
              const SizedBox(height: 10),
              SheetRow(
                rowKey: const ValueKey('profile-lut'),
                title: cube == null ? l.profileNoLut : cube.split('/').last,
                sub: cube == null ? l.profileNoLutSub : l.profileLutSize(_p.lutSize ?? 0, _mb(_p.lutBytes ?? 0)),
                trailing: _checking ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null,
                onTap: _checking ? null : _pickLut,
              ),
              if (cube != null) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final i in FilmProfile.lutInputs)
                    ChoiceChip(
                      label: Text(lutInputName(l, i)),
                      selected: _p.lutInput == i,
                      onSelected: (_) => _cube != null ? _check(_cube!, i) : _set(_p.copyWith(lutInput: i)),
                    ),
                ]),
                if (_fit == LutFit.tight)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(l.lutTight(_mb(_p.lutBytes ?? 0)), key: const ValueKey('lut-tight'), style: const TextStyle(fontSize: 13, color: C.noteInk, height: 1.45)),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _cube = null;
                      _fit = LutFit.fits;
                      _p = _p.copyWith(clearLut: true);
                    }),
                    child: Text(l.profileRemoveLut, style: const TextStyle(color: C.accentHi)),
                  ),
                ),
              ],
              kick(l.profileBox),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final b in boxPalette)
                  Semantics(
                    button: true,
                    selected: b.lid.toARGB32() == _p.lid && b.band.toARGB32() == _p.band,
                    child: GestureDetector(
                      onTap: () => _set(_p.copyWith(lid: b.lid.toARGB32(), ink: b.ink.toARGB32(), band: b.band.toARGB32(), bandInk: b.bandInk.toARGB32())),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: b.lid,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: b.lid.toARGB32() == _p.lid && b.band.toARGB32() == _p.band ? C.accent : C.line, width: 2),
                        ),
                        alignment: Alignment.bottomCenter,
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(height: 8, color: b.band),
                      ),
                    ),
                  ),
              ]),
              kick(l.profileLook),
              Text(l.profileLookSub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: Text(l.noGrain, style: const TextStyle(fontSize: 14))),
                Switch(
                  key: const ValueKey('no-grain'),
                  value: _p.noGrain,
                  activeTrackColor: C.accent,
                  onChanged: (v) => _set(_p.copyWith(noGrain: v)),
                ),
              ]),
              slider('grain-size', l.grainSize, _p.grainSize, FilmProfile.sizeRange, (v) => _set(_p.copyWith(grainSize: v)), on: !_p.noGrain),
              slider('grain-amount', l.grainAmount, _p.grainAmount, FilmProfile.amountRange, (v) => _set(_p.copyWith(grainAmount: v)),
                  on: !_p.noGrain),
              slider('halation', l.halation, _p.halation, FilmProfile.halationRange, (v) => _set(_p.copyWith(halation: v))),
              slider('softness', l.softness, _p.softness, FilmProfile.softnessRange, (v) => _set(_p.copyWith(softness: v))),
              Row(children: [
                Expanded(child: Text(l.whiteBalanceAsBase, style: const TextStyle(fontSize: 14))),
                Switch(
                  key: const ValueKey('wb-base'),
                  value: _p.kelvin == null,
                  activeTrackColor: C.accent,
                  onChanged: (v) => _set(v ? _p.copyWith(clearKelvin: true) : _p.copyWith(kelvin: _baseKelvin(base))),
                ),
              ]),
              if (_p.kelvin != null)
                Row(children: [
                  Expanded(flex: 4, child: Text(l.whiteBalance, style: const TextStyle(fontSize: 14))),
                  Expanded(
                    flex: 6,
                    child: Slider(
                      key: const ValueKey('kelvin'),
                      value: _p.kelvin!.toDouble(),
                      min: FilmProfile.kelvinRange.$1.toDouble(),
                      max: FilmProfile.kelvinRange.$2.toDouble(),
                      divisions: (FilmProfile.kelvinRange.$2 - FilmProfile.kelvinRange.$1) ~/ 100,
                      onChanged: (x) => _set(_p.copyWith(kelvin: (x / 100).round() * 100)),
                    ),
                  ),
                  SizedBox(width: 60, child: Text('${_p.kelvin} K', textAlign: TextAlign.right, style: T.mono(13, color: C.ink))),
                ]),
              const SizedBox(height: 8),
              Text(l.profileNoIso, style: const TextStyle(fontSize: 12.5, color: C.muted, height: 1.45)),
              if (widget.profile != null) ...[
                const SizedBox(height: 24),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey('profile-delete'),
                    onPressed: _delete,
                    child: Text(l.profileDelete, style: const TextStyle(color: C.accentHi, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  /// The base film's white balance (films.json "kelvin"), the slider's start.
  static int _baseKelvin(Film? base) {
    final k = base?.raw['kelvin'];
    return k is num ? (k / 100).round() * 100 : 5500;
  }
}

/// A LUT's input encoding in words.
String lutInputName(AppLocalizations l, String input) => switch (input) {
      'logc3' => 'ARRI LogC3',
      'slog3' => 'S-Log3 / S-Gamut3.Cine',
      'slog3sg3' => 'S-Log3 / S-Gamut3',
      'cineon' => 'Cineon',
      'rec709' => 'Rec. 709',
      'linear' => l.lutLinear,
      _ => 'sRGB',
    };
