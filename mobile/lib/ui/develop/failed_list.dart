// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What went wrong in a develop run (main.js shows the errors in the window): each failed frame with the
// reason, and what was skipped. Under the darkroom's timer and on “Lights on”.
import 'package:material_ui/material_ui.dart';

import '../../domain/develop_queue.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import 'dev_session.dart';

class FailedList extends StatelessWidget {
  final DevSession session;

  /// Under the safelight (red tones) or with the lights on.
  final bool dark;

  /// Only what was skipped (the failed frames are shown on their own, with “Again”).
  final bool infosOnly;
  const FailedList(this.session, {super.key, this.dark = false, this.infosOnly = false});

  @override
  Widget build(BuildContext context) {
    final fails = infosOnly ? <FrameDone>[] : session.failures.toList();
    final infos = session.infos;
    if (fails.isEmpty && infos.isEmpty) return const SizedBox.shrink();
    final l = context.l10n;
    final head = dark ? C.darkKicker : const Color(0xFFFF8C7A);
    final text = dark ? C.darkSub : C.muted;
    return Container(
      key: const ValueKey('failed-list'),
      constraints: const BoxConstraints(maxHeight: 220),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: dark ? const Color(0x33000000) : const Color(0x1AE0442F),
        border: Border.all(color: dark ? const Color(0x553A1D17) : const Color(0x55E0442F)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (fails.isNotEmpty) ...[
            Text(l.failedFrames(fails.length), style: T.kicker.copyWith(color: head)),
            const SizedBox(height: 6),
            for (final f in fails)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: '${l.frameNo(two(f.frame.no))} · ${f.frame.name}: ',
                        style: TextStyle(fontWeight: FontWeight.w700, color: dark ? C.darkHi : C.ink)),
                    TextSpan(text: failureText(l, f)),
                  ]),
                  style: TextStyle(color: text, fontSize: 13),
                ),
              ),
          ],
          if (infos.isNotEmpty) ...[
            if (fails.isNotEmpty) const SizedBox(height: 6),
            for (final i in infos)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(developInfoText(l, i), style: TextStyle(color: text, fontSize: 12.5)),
              ),
          ],
        ]),
      ),
    );
  }
}

/// The reason without Dart's "Exception: " wrapping; a RAW the card no longer has, in words.
String failureText(AppLocalizations l, FrameDone f) {
  if (f.errorCode == 'not_found') return l.rawNotOnCard;
  final t = (f.error ?? '').trim().replaceFirst(RegExp(r'^(Exception|StorageException|FileSystemException): '), '');
  return t.isEmpty ? l.unknownError : t;
}
