// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// “Load a roll” (other makes' cameras, desktop/sources.py load_roll): the film and up to 36 of the card's
// photos that no roll holds; they are developed in the order they were shot, with the film's white balance.
// The roll gets the next free number and a folder of its own; nothing on the card changes.
import 'package:material_ui/material_ui.dart';

import '../../domain/manual_rolls.dart';
import '../../domain/models.dart';
import '../format.dart';
import '../l10n.dart';
import '../media/thumb.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/film_box.dart';
import '../widgets/icons.dart';
import 'film_sheet.dart';
import 'sheet.dart';

/// True when a roll was loaded.
Future<bool?> openLoadRoll(BuildContext context) => showSheet<bool>(context, (context) => const LoadRollSheet(), maxHeight: .95);

class LoadRollSheet extends StatefulWidget {
  const LoadRollSheet({super.key});

  @override
  State<LoadRollSheet> createState() => _LoadRollSheetState();
}

class _LoadRollSheetState extends State<LoadRollSheet> {
  String? _film;
  final Set<String> _picked = {};
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final photos = c.scan?.unrolled ?? const <UnrolledPhoto>[];
    final film = _film == null ? null : c.films[_film!];
    Future<void> go() async {
      final nav = Navigator.of(context);
      setState(() => _loading = true);
      try {
        final n = await c.loadRoll(_film!, [for (final p in photos) if (_picked.contains(p.path)) p.path]);
        u.ui.phoneRoll = c.manualRoll(n)?.key;
        u.ui.focus = null;
        u.ui.toast(l.loadRollDone(three(n)));
        if (nav.canPop()) nav.pop(true);
      } catch (_) {
        u.ui.toast(l.loadRollFailed);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetHead(title: l.loadRollTitle),
          const SizedBox(height: 10),
          Text(l.loadRollLede, style: const TextStyle(fontSize: 13.5, height: 1.5, color: C.soft)),
          const SizedBox(height: 12),
          if (film != null)
            FilmBox(
              key: const ValueKey('load-film'),
              film: film,
              filmKey: film.key,
              top: film.brand.isEmpty ? l.boxKindOwn.toUpperCase() : film.brand.toUpperCase(),
              exposures: _picked.isEmpty ? null : _picked.length,
              height: 96,
              onTap: () => _chooseFilm(context),
            )
          else
            PageButton(key: const ValueKey('load-film'), onTap: () => _chooseFilm(context), child: Text(l.loadRollFilm)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text(l.loadRollPhotos(_picked.length, maxManualFrames).toUpperCase(), style: T.kicker)),
            TextButton(
              onPressed: () => setState(() {
                _picked
                  ..clear()
                  ..addAll(photos.take(maxManualFrames).map((p) => p.path));
              }),
              child: Text(l.all, style: const TextStyle(color: C.accentHi)),
            ),
            TextButton(onPressed: () => setState(_picked.clear), child: Text(l.none, style: const TextStyle(color: C.accentHi))),
          ]),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 120, childAspectRatio: 1.2, crossAxisSpacing: 6, mainAxisSpacing: 6),
              itemCount: photos.length,
              itemBuilder: (context, i) {
                final p = photos[i];
                final on = _picked.contains(p.path);
                return Semantics(
                  button: true,
                  checked: on,
                  label: p.name,
                  child: GestureDetector(
                    key: ValueKey('unrolled-${p.name}'),
                    onTap: () => setState(() {
                      if (on) {
                        _picked.remove(p.path);
                      } else if (_picked.length < maxManualFrames) {
                        _picked.add(p.path);
                      } else {
                        u.ui.toast(l.loadRollMax);
                      }
                    }),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: on ? C.accent : Colors.transparent, width: 2),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(fit: StackFit.expand, children: [
                            const ColoredBox(color: Color(0xFF2A2422)),
                            PrintThumb(CardFile(p.path)),
                            Positioned(
                              left: 4,
                              top: 4,
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: on ? C.accent : const Color(0x8C0A0505),
                                  borderRadius: BorderRadius.circular(5),
                                  border: on ? null : Border.all(color: const Color(0xFF8C6F68), width: 1.5),
                                ),
                                alignment: Alignment.center,
                                child: on ? tickIcon() : null,
                              ),
                            ),
                          ]),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.mono(9, color: C.muted)),
                      ),
                    ]),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          MainButton(
            _film == null ? l.chooseAFilm : l.loadRollGo(_picked.length),
            key: const ValueKey('load-go'),
            onTap: _film == null || _picked.isEmpty || _loading ? null : go,
          ),
        ]),
      ),
    );
  }

  Future<void> _chooseFilm(BuildContext context) async {
    final k = await chooseFilm(context, title: context.l10n.loadRollFilm, initial: _film);
    if (k != null && mounted) setState(() => _film = k);
  }
}
