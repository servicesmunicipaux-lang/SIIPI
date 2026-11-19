/// Le journal du service de trace : une mesure par ligne (JSON), écrite par
/// `ServiceTrace.kt` au moment même où le récepteur la donne, que
/// l'application soit vivante ou non.
///
/// C'est ce qui tient F4.9 : si Android tue l'application pendant la tournée,
/// le service continue d'écrire ; à sa réouverture, l'application relit le
/// journal et garde ce qu'elle n'avait pas encore (même tri, mêmes rangs).
library;

import 'dart:convert';

import 'point_trace.dart';
import 'source_trace.dart';

/// Lit le journal d'une collecte. Une ligne illisible — la dernière, coupée
/// par un arrêt brutal pendant son écriture — est ignorée, jamais devinée.
/// Les mesures sont rendues dans l'ordre de leur numéro, une seule fois.
List<PositionTrace> lireJournal(String contenu, {required String collecteId, int apresSeq = 0}) {
  final parSeq = <int, PositionTrace>{};
  for (final ligne in const LineSplitter().convert(contenu)) {
    if (ligne.trim().isEmpty) continue;
    Object? brut;
    try {
      brut = jsonDecode(ligne);
    } on FormatException {
      continue;
    }
    final p = PositionTrace.lire(brut);
    if (p == null || p.collecteId != collecteId || p.seq <= apresSeq) continue;
    parSeq.putIfAbsent(p.seq, () => p);
  }
  final seqs = parSeq.keys.toList()..sort();
  return [for (final s in seqs) parSeq[s]!];
}

/// Les événements du journal d'une collecte (panne du GPS, retour, mise en
/// charge), dans l'ordre où le service les a écrits. Une ligne illisible est
/// ignorée, comme pour les mesures.
List<EvenementTrace> lireEvenementsJournal(String contenu, {required String collecteId}) {
  final resultat = <EvenementTrace>[];
  for (final ligne in const LineSplitter().convert(contenu)) {
    if (ligne.trim().isEmpty) continue;
    Object? brut;
    try {
      brut = jsonDecode(ligne);
    } on FormatException {
      continue;
    }
    final e = EvenementTrace.lire(brut);
    if (e != null && e.collecteId == collecteId) resultat.add(e);
  }
  return resultat;
}
