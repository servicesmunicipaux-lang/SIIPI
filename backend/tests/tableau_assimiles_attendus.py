#!/usr/bin/env python3
"""Témoin indépendant du tableau de bord des assimilés (jalon G, lot G7b).

Il ne lit que le jeu fictif (tests/donnees/tableau-assimiles-fictif.json), le jour de
Tunis, l'historique de la part nationale des assimilés et le seuil d'échantillon en
vigueur (deux paramètres nationaux, que la campagne lit en base et passe ici : le témoin
ne les suppose pas ; le jeu est bâti pour un seuil de 5 à 10, que la campagne contrôle
avant de bâtir), et la méthode décidée (décision du 23/11/2026, propositions G7 n° 8 à
10, les corrections de conception C1 à C27, les décisions de relecture D1 à D7) — jamais
le code testé.

    python3 tableau_assimiles_attendus.py jeu.json AAAA-MM-JJ PARTS SEUIL [--avant-annulees]

PARTS : les valeurs en vigueur (non retirées) de part_assimiles_proxy, en JSON
[["AAAA-MM-JJ", "valeur"], …] ; chaque période lit la part en vigueur à SA date de
référence (la plus récente date d'effet au plus tard ce jour-là ; aucune : pas de proxy).
--avant-annulees : l'état avant que la campagne n'ait posé les levées « annulees » du
jeu (la commune E n'a alors aucune levée : registre des levées non tenu).

LA MÉTHODE
  * Date de référence d'une période : sa fin, bornée à aujourd'hui. Une inscription
    compte au jour de Tunis de son heure d'inscription.
  * Établissements (en-tête) : inscrits au plus tard ce jour-là ; recensés = ouverts ce
    jour-là (une période de fermeture couvre [fermé le, rouvert le[) = actifs + à
    vérifier + fermés depuis (statut d'aujourd'hui) ; conventionnés = couverts ce
    jour-là par une convention signée ou résiliée (fin effective : la veille de la
    résiliation) ou par une ligne du registre ; « convention expirée » = recensé, non
    couvert, avec une convention SIGNÉE (non résiliée) finie avant ce jour.
  * Conventionnement par catégorie (M2-2 réparti) : sur [début, fin bornée], la cible
    est faite des actifs inscrits au plus tard à la fin et des actifs ou « à vérifier »
    couverts au moins un jour de la période ; les conventionnés sont ces derniers.
  * Levées : un jour prévoit, en septièmes, la somme des levées par semaine des termes
    du jour (ceux du dernier avenant qui a pris effet, sinon d'origine), 0 s'il est
    fermé ou non desservi, rien hors de la période effective. Par mois de
    [début, min(fin, veille)] ∩ période effective : prévues = Σ septièmes / 7 au 0,1 ;
    réalisées = levées validées ; jours fermés ; jours sans desserte (ouverts) ; les
    semaines (lundi–dimanche) dont le lundi est dans l'intervalle, les sept jours dans
    la période effective, au plus tard la veille, desservis et ouverts, et le registre
    des levées de la commune tenu dès le lundi, sont jugées : « en_dessous » si l'une a
    7 × réalisées < Σ septièmes, sinon « conforme ». Le registre des levées de la
    commune est tenu à un jour si une levée, tout statut (validée, proposée, annulée),
    est datée au plus tard ce jour-là. Chaque mois se juge à sa propre fin, bornée à
    min(fin, veille) : non tenu, ses réalisées, son écart, ses réalisées des semaines
    et son verdict sont None (les prévues restent). Le drapeau de la période
    (levees_registre_tenu) se juge à min(fin, veille), ce jour rendu en
    levees_jusqu_au.
  * Conventions en vigueur : celles qui ont un jour effectif dans [début, référence].
  * Tonnage estimé : par convention qui a un jour effectif dans [début, référence],
    chaque levée validée de la période × volume de son flux dans les termes du jour /
    1000 × densité de la catégorie (la plus récente en vigueur) ; au 0,1 ; rien s'il
    manque un volume ou une densité. Total : la somme des conventions qui ont des
    levées, seulement si aucune ne manque de rien ; sinon la raison.
  * Gisement : par (catégorie, unité), le ratio kg/jour/unité de la dernière campagne
    close au seuil (clôture, en jour de Tunis, au plus tard à la référence ; la plus
    récente par heure de clôture ; quartiles par interpolation
    linéaire, gardés au millionième) × la somme des valeurs d'échelle des établissements
    recensés de l'unité, hors « à vérifier » ; au 0,1. La commune : l'échantillonnage si
    toutes les catégories recensées l'ont sans un seul établissement non compté, sinon
    le proxy (ménagers × part / (100 − part), la part en vigueur à la date de référence
    de la période, ménagers = Σ jours de production × population, saisonnière en
    saison), sinon rien.
  * Manquements : registre tenu si un constat (annulés compris) est daté au plus tard à
    la référence ; par mois et par type, hors annulés : nombre, levés (levée au plus
    tard à la référence), classés (classement au plus tard à la référence).
  * Avis : (a) desservi aujourd'hui, ouvert, sans convention en vigueur : avant le
    début d'une convention signée ; sinon sous le registre ; sinon sans rien ; jamais
    s'il est en (d). (b) une convention en vigueur aujourd'hui dont les semaines jugées
    parmi les quatre dernières complètes — chacune seulement si le registre des levées
    de la commune était tenu dès son lundi, la règle du tableau — ont moins de levées
    que prévu. (c) brouillon
    sans grille au début ; instruite dont la grille au début n'est plus la sienne.
    (d) signée expirée, sans renouvellement ni convention après elle, toujours desservie.
"""
import calendar
import datetime as dt
import json
import re
import sys
from decimal import ROUND_HALF_UP, Decimal

UN = dt.timedelta(days=1)

# Les constats des avis, tels que la décision les écrit (le témoin ne lit pas le SQL).
CONSTATS = {
    'a1': 'Établissement desservi sans convention en vigueur : ses levées ne peuvent pas être enregistrées.',
    'a2': "Établissement desservi sous une convention du registre d'avant le jalon G, sans termes : ses levées ne peuvent pas être enregistrées.",
    'a3': "Établissement desservi avant le début de sa convention signée : ses levées ne peuvent pas être enregistrées d'ici là.",
    'c1': 'Convention à instruire sans grille tarifaire approuvée en vigueur à sa date de début.',
    'c2': "Convention instruite dont la grille tarifaire ne s'applique plus à sa date de début : elle ne pourra pas être signée.",
    'd': "Convention expirée sans renouvellement ; l'établissement est toujours desservi.",
}


def q(x, pas):
    return None if x is None else Decimal(x).quantize(Decimal(pas), ROUND_HALF_UP)


def texte(x):
    """Un nombre écrit sans zéro inutile (« 4.3 », « 120 »), ou None."""
    if x is None:
        return None
    d = Decimal(str(x)).normalize()
    return format(d, 'f')


class Jeu:
    def __init__(self, chemin, jour, parts, seuil):
        self.j = json.load(open(chemin, encoding='utf-8'))
        # L'historique de la part, pas la part du jour : une période passée lit celle de
        # sa date de référence. Appliquer la part du jour à toutes les périodes faisait
        # échouer la campagne, sans nommer la cause, pendant les quatorze mois qui suivent
        # une révision de la FNCT.
        self.parts = sorted((dt.date.fromisoformat(d), Decimal(v)) for d, v in json.loads(parts))
        self.seuil = int(Decimal(seuil))
        self.J = dt.date.fromisoformat(jour)
        J = self.J
        self.ancres = {
            'J': J,
            'L0': J - (J.isoweekday() - 1) * UN,
            'M0': J.replace(day=1),
            'MPREC': (J.replace(day=1) - UN).replace(day=1),
            'Y': J.replace(month=1, day=1),
            'GRILLE': dt.date(J.year - 3, 1, 1),
            'M4L': self._mois(lambda d: sum(1 for k in range(calendar.monthrange(d.year, d.month)[1])
                                            if (d + k * UN).isoweekday() == 1) == 4),
            'MSAM': self._mois(lambda d: d.isoweekday() == 6),
        }

    def _mois(self, voulu):
        d = (self.J - 7 * UN).replace(day=1)
        for _ in range(60):
            fin = d.replace(day=calendar.monthrange(d.year, d.month)[1])
            if fin <= self.J - 7 * UN and voulu(d):
                return d
            d = (d - UN).replace(day=1)
        raise SystemExit('ancre introuvable')

    def date(self, expr):
        if expr is None:
            return None
        m = re.fullmatch(r'([A-Z0-9]+)([+-]\d+)?', expr)
        return self.ancres[m.group(1)] + int(m.group(2) or 0) * UN

    def part_au(self, ref):
        """La part en vigueur ce jour-là : la plus récente date d'effet au plus tard à ref."""
        en_vigueur = [v for d, v in self.parts if d <= ref]
        return en_vigueur[-1] if en_vigueur else None


def bornes_periode(jeu, commune, nom):
    J = jeu.J
    # Une période à bornes libres (« L0-63 » à « J ») : la base se lit alors directement,
    # l'API ne prenant que des mois et des années.
    libres = jeu.j.get('periodes_libres', {}).get(commune, {})
    if nom in libres:
        debut, fin = (jeu.date(x) for x in libres[nom])
        return f'{debut.isoformat()}..{fin.isoformat()}', debut, fin
    if nom == 'ANNEE':
        a = J.year
        return f'{a}', dt.date(a, 1, 1), dt.date(a, 12, 31)
    d = {'MOIS': J, 'PREC': jeu.ancres['MPREC'], 'M4L': jeu.ancres['M4L'], 'MSAM': jeu.ancres['MSAM'],
         'K': jeu.date(jeu.j['periode_K'])}[nom]
    debut = d.replace(day=1)
    fin = d.replace(day=calendar.monthrange(d.year, d.month)[1])
    return debut.strftime('%Y-%m'), debut, fin


def jours(a, b):
    d = a
    while d <= b:
        yield d
        d += UN


def main(chemin, jour, parts, seuil, avant_annulees):
    jeu = Jeu(chemin, jour, parts, seuil)
    j = jeu.j
    J = jeu.J
    D = jeu.date

    # --- Les faits, en dates -----------------------------------------------------------
    etabs = {}
    for e in j['etablissements']:
        if 'cree_tunis' in e:
            cree = D(e['cree_tunis'][0])
        else:
            cree = D(j['cree_par_defaut'])
        f = e.get('fermeture')
        etabs[e['cle']] = dict(e, cree=cree, statut_courant=e.get('statut', 'actif'),
                               ferme_du=D(f['du']) if f else None, ferme_au=D(f['au']) if f and f['au'] else None)
    for e in etabs.values():
        # Le statut d'aujourd'hui : fermé si la fermeture court encore.
        if e['ferme_du'] is not None and e['ferme_au'] is None:
            e['statut_courant'] = 'ferme'

    def ferme(cle, jour_):
        e = etabs[cle]
        return e['ferme_du'] is not None and e['ferme_du'] <= jour_ and (e['ferme_au'] is None or jour_ < e['ferme_au'])

    dessertes = {d['etab']: (D(d['debut']), D(d['fin'])) for d in j['dessertes']}

    def desservi(cle, jour_):
        if cle not in dessertes:
            return False
        a, b = dessertes[cle]
        return a <= jour_ and (b is None or jour_ <= b)

    conventions = []
    for c in j['conventions']:
        debut, fin = D(c['debut']), D(c['fin'])
        resil = D(c.get('resiliation'))
        fin_eff = min(fin, resil - UN) if resil else fin
        conventions.append(dict(c, debut_d=debut, fin_d=fin, resil=resil, fin_eff=fin_eff,
                                avenants_d=[dict(a, effet_d=D(a['effet'])) for a in c.get('avenants', [])]))
    signees = [c for c in conventions if c['statut'] in ('signee', 'resiliee')
               and (c['resil'] is None or c['resil'] > c['debut_d'])]
    registre = [dict(r, debut_d=D(r['debut']), fin_d=D(r['fin'])) for r in j['registre']]

    def termes(c, jour_):
        if c['statut'] not in ('signee', 'resiliee') or not (c['debut_d'] <= jour_ <= c['fin_eff']):
            return []
        av = [a for a in c['avenants_d'] if a['effet_d'] <= jour_]
        return max(av, key=lambda a: a['effet_d'])['lignes'] if av else c['lignes']

    # Les levées validées, et les proposées (jamais comptées).
    levees = []
    for c in conventions:
        for r in c.get('levees', []):
            if 'jours' in r:
                dates = [D(x) for x in r['jours']]
            else:
                sauf = [(D(a), D(b)) for a, b in r.get('sauf', [])]
                dates = [d for d in jours(D(r['du']), D(r['au']))
                         if d.isoweekday() in r['isodow'] and not any(a <= d <= b for a, b in sauf)]
            for d in dates:
                if c['debut_d'] <= d <= min(c['fin_eff'], J):
                    levees.append({'cv': c['cle'], 'jour': d, 'flux': r['flux']})

    # Toutes les levées saisies, tout statut : elles disent si le registre est tenu. Les
    # proposées du jeu, et ses annulées (validées puis annulées), ne sont pas réalisées ;
    # les annulées ne sont posées qu'après l'état « avant ».
    saisies = [(etabs[c['etab']]['commune'], x['jour']) for c in conventions for x in levees if x['cv'] == c['cle']]
    for c in conventions:
        saisies += [(etabs[c['etab']]['commune'], D(p['jour'])) for p in c.get('proposees', [])]
        if not avant_annulees:
            saisies += [(etabs[c['etab']]['commune'], D(p['jour'])) for p in c.get('annulees', [])]

    def registre_tenu(commune, jusqu_au):
        return any(k == commune and d <= jusqu_au for k, d in saisies)

    def realisees(cv, jour_):
        return sum(1 for x in levees if x['cv'] == cv and x['jour'] == jour_)

    def septiemes(c, jour_):
        if not (c['debut_d'] <= jour_ <= c['fin_eff']):
            return None
        if ferme(c['etab'], jour_) or not desservi(c['etab'], jour_):
            return 0
        return sum(l['lps'] for l in termes(c, jour_))

    def couvert(cle, jour_):
        if any(c['etab'] == cle and c['debut_d'] <= jour_ <= c['fin_eff'] for c in signees):
            return True
        return any(r['etab'] == cle and r['debut_d'] <= jour_ and (r['fin_d'] is None or jour_ <= r['fin_d']) for r in registre)

    def couvert_periode(cle, a, b):
        if any(c['etab'] == cle and c['debut_d'] <= b and c['fin_eff'] >= a for c in signees):
            return True
        return any(r['etab'] == cle and r['debut_d'] <= b and (r['fin_d'] is None or r['fin_d'] >= a) for r in registre)

    # --- Les campagnes : les ratios kg/jour/unité au seuil ---------------------------------
    def quantile(v, p):
        v = sorted(v)
        h = (len(v) - 1) * p
        bas = int(h)
        haut = min(bas + 1, len(v) - 1)
        return v[bas] + (h - bas) * (v[haut] - v[bas])

    ratios_campagnes = []
    for cp in sorted(j['campagnes'], key=lambda x: x['ordre']):
        groupes = {}
        for p in cp['pesees']:
            e = etabs[p['etab']]
            if e['unite'] is None:
                continue
            groupes.setdefault((e['categorie'], e['unite']), []).append(p['poids'] / p['duree'] / e['valeur'])
        for (cat, u), v in groupes.items():
            if len(v) >= jeu.seuil:
                # La clôture : « close_tunis » (jour, heure de Tunis) quand le jeu la fixe,
                # sinon le passage de la campagne (aujourd'hui, après toute heure fixée).
                close = (D(cp['close_tunis'][0]), cp['close_tunis'][1]) if 'close_tunis' in cp else (J, '24:00')
                ratios_campagnes.append({'campagne': cp['cle'], 'commune': cp['commune'], 'ordre': cp['ordre'], 'close': close,
                                         'categorie': cat, 'unite': u, 'n': len(v),
                                         'q1': q(Decimal(repr(quantile(v, 0.25))), '0.000001'),
                                         'mediane': q(Decimal(repr(quantile(v, 0.5))), '0.000001'),
                                         'q3': q(Decimal(repr(quantile(v, 0.75))), '0.000001')})

    def ratio(commune, cat, unite, ref):
        # Une clôture compte au jour de Tunis de son heure ; la plus récente l'emporte (celles
        # du passage sont closes dans l'ordre du jeu).
        cands = [r for r in ratios_campagnes if r['commune'] == commune and r['categorie'] == cat and r['unite'] == unite
                 and r['close'][0] <= ref]
        return max(cands, key=lambda r: (r['close'], r['ordre'])) if cands else None

    densites = [dict(d, effet_d=D(d['effet'])) for d in j['densites']]

    def densite(commune, cat, jour_):
        c = [d for d in densites if d['commune'] == commune and d['categorie'] == cat and d['effet_d'] <= jour_]
        return max(c, key=lambda d: d['effet_d']) if c else None

    constats = [dict(k, date_d=D(k['date']), leve_d=D(k.get('leve_le')), classe_d=J if k['statut'] == 'classe' else None)
                for k in j['constats']]

    # --- Une période ---------------------------------------------------------------------
    def periode(commune, nom):
        libelle, debut, fin = bornes_periode(jeu, commune, nom)
        ref = min(fin, J)
        mes = [e for e in etabs.values() if e['commune'] == commune]

        # En-tête
        inscrits = [e for e in mes if e['cree'] <= ref]
        if inscrits:
            ouverts = [e for e in inscrits if not ferme(e['cle'], ref)]
            entete = {
                'inscrits': len(inscrits), 'recenses': len(ouverts),
                'actifs': sum(e['statut_courant'] == 'actif' for e in ouverts),
                'a_verifier': sum(e['statut_courant'] == 'a_verifier' for e in ouverts),
                'fermes_depuis': sum(e['statut_courant'] == 'ferme' for e in ouverts),
                'conventionnes': sum(couvert(e['cle'], ref) for e in ouverts),
                'convention_expiree': sum(1 for e in ouverts if not couvert(e['cle'], ref) and any(
                    c['etab'] == e['cle'] and c['statut'] == 'signee' and c['fin_d'] < ref for c in conventions)),
            }
        else:
            entete = None

        # Conventionnement
        cats = {}
        for e in mes:
            if e['cree'] > ref:
                continue
            sous = e['statut_courant'] in ('actif', 'a_verifier') and couvert_periode(e['cle'], debut, ref)
            if e['statut_courant'] == 'actif' or sous:
                x = cats.setdefault(e['categorie'], [0, 0, 0])
                x[0] += 1
                if sous:
                    x[1] += 1
                    x[2] += e['statut_courant'] == 'a_verifier'
        conventionnement = sorted([[k, v[0], v[1], v[2], texte(q(Decimal(v[1]) / Decimal(v[0]), '0.000001'))]
                                   for k, v in cats.items()], key=lambda r: str(r[0]))

        # Levées
        lignes_levees = []
        d_lev = min(fin, J - UN)
        tenu = registre_tenu(commune, d_lev)
        for c in signees:
            if etabs[c['etab']]['commune'] != commune:
                continue
            lo, hi = max(debut, c['debut_d']), min(d_lev, c['fin_eff'])
            if lo > hi:
                continue
            haut = min(hi + 6 * UN, c['fin_eff'], J - UN)
            par_jour = {d: (septiemes(c, d), ferme(c['etab'], d), desservi(c['etab'], d), realisees(c['cle'], d))
                        for d in jours(lo, haut)}
            mois = {}
            for d in jours(lo, hi):
                s, f, dv, r = par_jour[d]
                m = mois.setdefault(d.strftime('%Y-%m'), {'s': 0, 'r': 0, 'f': 0, 'sd': 0, 'sem': []})
                m['s'] += s
                m['r'] += r
                m['f'] += f
                m['sd'] += (not f) and (not dv)
            for d in jours(lo, hi):
                if d.isoweekday() != 1:
                    continue
                semaine = [par_jour.get(d + k * UN) for k in range(7)]
                if any(x is None or x[0] is None or not x[2] or x[1] for x in semaine):
                    continue
                # Le registre tenu dès le lundi : la règle de l'avis de fréquence.
                if not registre_tenu(commune, d):
                    continue
                mois[d.strftime('%Y-%m')]['sem'].append((sum(x[0] for x in semaine), sum(x[3] for x in semaine)))
            for m, v in mois.items():
                # Chaque mois à sa propre fin, bornée au dernier jour compté : un mois rend
                # dans une période longue ce qu'il rend demandé seul.
                a, mo = map(int, m.split('-'))
                tenu_m = registre_tenu(commune, min(dt.date(a, mo, calendar.monthrange(a, mo)[1]), d_lev))
                n = len(v['sem'])
                ss = sum(s for s, _ in v['sem'])
                rs = sum(r for _, r in v['sem'])
                verdict = None
                if n and tenu_m:
                    verdict = 'en_dessous' if any(7 * r < s for s, r in v['sem']) else 'conforme'
                lignes_levees.append([c['cle'], m, texte(q(Decimal(v['s']) / 7, '0.1')), v['r'] if tenu_m else None,
                                      texte(q(v['r'] - Decimal(v['s']) / 7, '0.1')) if tenu_m else None, v['f'], v['sd'], n,
                                      texte(q(Decimal(ss) / 7, '0.1')) if n else None, rs if n and tenu_m else None, verdict])
        lignes_levees.sort()

        # Tonnage
        tonnage_cv = []
        for c in signees:
            if etabs[c['etab']]['commune'] != commune or not (c['debut_d'] <= ref and c['fin_eff'] >= debut):
                continue
            les = [x for x in levees if x['cv'] == c['cle'] and debut <= x['jour'] <= ref]
            sv = sd = 0
            mn = mx = Decimal(0)
            for x in les:
                vol = next((l.get('volume') for l in termes(c, x['jour']) if l['flux'] == x['flux']), None)
                dens = densite(commune, etabs[c['etab']]['categorie'], x['jour'])
                sv += vol is None
                sd += dens is None
                if vol is not None and dens is not None:
                    mn += Decimal(vol) / 1000 * Decimal(dens['min'])
                    mx += Decimal(vol) / 1000 * Decimal(dens['max'])
            complet = les and sv == 0 and sd == 0
            tonnage_cv.append([c['cle'], len(les), sv, sd, texte(q(mn, '0.1')) if complet else None,
                               texte(q(mx, '0.1')) if complet else None])
        tonnage_cv.sort()
        if not tonnage_cv or sum(t[1] for t in tonnage_cv) == 0:
            tot = {'levees_total': sum(t[1] for t in tonnage_cv) if tonnage_cv else None,
                   'sans_volume': sum(t[2] for t in tonnage_cv) if tonnage_cv else None,
                   'sans_densite': sum(t[3] for t in tonnage_cv) if tonnage_cv else None,
                   'raison': 'aucune_levee', 'total_kg_min': None, 'total_kg_max': None}
        else:
            manque = sum(t[2] + t[3] for t in tonnage_cv) > 0
            tot = {'levees_total': sum(t[1] for t in tonnage_cv), 'sans_volume': sum(t[2] for t in tonnage_cv),
                   'sans_densite': sum(t[3] for t in tonnage_cv), 'raison': 'donnees_manquantes' if manque else None,
                   'total_kg_min': None if manque else texte(sum(Decimal(t[4]) for t in tonnage_cv if t[1] > 0)),
                   'total_kg_max': None if manque else texte(sum(Decimal(t[5]) for t in tonnage_cv if t[1] > 0))}
        tonnage = dict(tot, conventions=tonnage_cv)

        # Gisement
        recenses = [e for e in mes if e['cree'] <= ref and not ferme(e['cle'], ref)]
        comptables = [e for e in recenses if e['statut_courant'] != 'a_verifier']
        par_cat = {}
        for e in comptables:
            par_cat.setdefault(e['categorie'], []).append(e)
        categories = []
        option3 = bool(par_cat)
        som = [Decimal(0), Decimal(0), Decimal(0)]
        for cat, es in par_cat.items():
            unites = {}
            sans = autre = 0
            for e in es:
                if e['valeur'] is None:
                    sans += 1
                    continue
                r = ratio(commune, cat, e['unite'], ref)
                if r is None:
                    autre += 1
                    continue
                unites.setdefault(e['unite'], {'r': r, 'n': 0, 'v': Decimal(0)})
                unites[e['unite']]['n'] += 1
                unites[e['unite']]['v'] += Decimal(e['valeur'])
            comptes = sum(u['n'] for u in unites.values())
            lu = []
            cm = [Decimal(0), Decimal(0), Decimal(0)]
            for u, x in sorted(unites.items()):
                vals = [x['v'] * x['r']['mediane'], x['v'] * x['r']['q1'], x['v'] * x['r']['q3']]
                cm = [a + b for a, b in zip(cm, vals)]
                lu.append([u, x['n'], texte(x['v']), texte(q(vals[0], '0.1')), texte(q(vals[1], '0.1')),
                           texte(q(vals[2], '0.1')), x['r']['campagne']])
            som = [a + b for a, b in zip(som, cm)]
            a_verif = sum(1 for e in recenses if e['statut_courant'] == 'a_verifier' and e['categorie'] == cat)
            option3 = option3 and comptes > 0 and sans == 0 and autre == 0
            categories.append([cat, 'echantillonnage' if comptes else None, bool(comptes and (sans + autre)), len(es), comptes,
                               texte(q(cm[0], '0.1')) if comptes else None, texte(q(cm[1], '0.1')) if comptes else None,
                               texte(q(cm[2], '0.1')) if comptes else None, sans, autre, a_verif, lu])
        categories.sort(key=lambda r: str(r[0]))
        pc = j['communes'][commune]
        proxy = None
        # La part en vigueur à la date de référence de CETTE période ; sans part en
        # vigueur ce jour-là, pas de proxy (« non renseigné »), comme sans production.
        part = jeu.part_au(ref)
        if pc.get('production') and pc.get('population') and part is not None:
            menager = Decimal(0)
            en_saison = 0
            for d in jours(debut, ref):
                saison = 'saisonniere' in pc and pc['saison'][0] <= d.month <= pc['saison'][1]
                en_saison += saison
                menager += Decimal(str(pc['production'])) * Decimal(pc['saisonniere'] if saison else pc['population'])
            assimile = menager * part / (100 - part)
            n = (ref - debut).days + 1
            proxy = {'kg_jour': texte(q(assimile / n, '0.1')), 't_periode': texte(q(assimile / 1000, '0.001')), 'jours': n,
                     'menager_kg': texte(menager), 'part_pct': texte(part), 'population': texte(pc['population']),
                     'jours_en_saison': en_saison if 'saisonniere' in pc else None}
        n_comptes = sum(c[4] for c in categories)
        if option3:
            commune_g = {'option': 'echantillonnage', 'kg_jour': texte(q(som[0], '0.1')),
                         'kg_jour_min': texte(q(som[1], '0.1')), 'kg_jour_max': texte(q(som[2], '0.1'))}
        elif proxy:
            commune_g = {'option': 'proxy', 'kg_jour': proxy['kg_jour'], 'kg_jour_min': None, 'kg_jour_max': None}
        else:
            commune_g = {'option': None, 'kg_jour': None, 'kg_jour_min': None, 'kg_jour_max': None}
        commune_g.update({'etablissements': len(comptables), 'comptes': n_comptes,
                          'non_comptes_sans_echelle': sum(c[8] for c in categories),
                          'non_comptes_autre_unite': sum(c[9] for c in categories),
                          'a_verifier_non_comptes': sum(1 for e in recenses if e['statut_courant'] == 'a_verifier'),
                          'proxy': proxy})

        # Manquements
        mien = [k for k in constats if k['commune'] == commune]
        if any(k['date_d'] <= ref for k in mien):
            grp = {}
            for k in mien:
                if k['statut'] == 'annule' or not (debut <= k['date_d'] <= ref):
                    continue
                g = grp.setdefault((k['date_d'].strftime('%Y-%m'), k['type']), [0, 0, 0])
                g[0] += 1
                g[1] += k['statut'] == 'leve' and k['leve_d'] <= ref
                g[2] += k['statut'] == 'classe' and k['classe_d'] <= ref
            manquements = sorted([[m, t, *v] for (m, t), v in grp.items()])
            annules = sum(1 for k in mien if k['statut'] == 'annule' and debut <= k['date_d'] <= ref)
        else:
            manquements, annules = None, None

        return {'periode': libelle, 'debut': debut.isoformat(), 'fin': fin.isoformat(), 'date_reference': ref.isoformat(),
                'etablissements': entete,
                'conventionnement': conventionnement, 'levees': lignes_levees, 'tonnage': tonnage,
                'levees_registre_tenu': tenu, 'levees_jusqu_au': d_lev.isoformat(), 'conventions_en_vigueur': len(tonnage_cv),
                'gisement': {'categories': categories, 'commune': commune_g},
                'manquements': manquements, 'manquements_annules': annules}

    # --- Les avis d'aujourd'hui ----------------------------------------------------------
    def avis(commune):
        sortie = []
        mes = {k: e for k, e in etabs.items() if e['commune'] == commune}
        vivants = [k for k in mes if desservi(k, J) and not ferme(k, J)]

        def en_vigueur(cle):
            return next((c for c in signees if c['etab'] == cle and c['debut_d'] <= J <= c['fin_eff']), None)

        expirees = {}
        for c in conventions:
            if c['etab'] in vivants and c['statut'] == 'signee' and c['fin_d'] < J \
               and not any(n['etab'] == c['etab'] and n['debut_d'] > c['fin_d'] for n in conventions) \
               and en_vigueur(c['etab']) is None:
                if c['etab'] not in expirees or c['fin_d'] > expirees[c['etab']]['fin_d']:
                    expirees[c['etab']] = c
        for k in vivants:
            if en_vigueur(k) is not None or k in expirees:
                continue
            a_venir = sorted([c for c in conventions if c['etab'] == k and c['statut'] == 'signee' and c['debut_d'] > J],
                             key=lambda c: c['debut_d'])
            if a_venir:
                sortie.append(['avertissement', 'conventions', k, a_venir[0]['cle'], CONSTATS['a3']])
            elif any(r['etab'] == k and r['debut_d'] <= J and (r['fin_d'] is None or J <= r['fin_d']) for r in registre):
                sortie.append(['avertissement', 'conventions', k, k, CONSTATS['a2']])
            else:
                sortie.append(['avertissement', 'conventions', k, k, CONSTATS['a1']])
        L0 = jeu.ancres['L0']
        for c in signees:
            if etabs[c['etab']]['commune'] != commune or en_vigueur(c['etab']) is not c:
                continue
            s_tot = r_tot = n = 0
            for k in range(4):
                lundi = L0 - (28 - 7 * k) * UN
                semaine = [(septiemes(c, lundi + i * UN), desservi(c['etab'], lundi + i * UN),
                            ferme(c['etab'], lundi + i * UN), realisees(c['cle'], lundi + i * UN)) for i in range(7)]
                if any(s is None or not dv or f for s, dv, f, _ in semaine):
                    continue
                # Une semaine d'avant la première levée de la commune n'est pas jugée :
                # le registre doit être tenu dès son lundi (la règle du tableau).
                if not registre_tenu(commune, lundi):
                    continue
                n += 1
                s_tot += sum(x[0] for x in semaine)
                r_tot += sum(x[3] for x in semaine)
            if n and 7 * r_tot < s_tot:
                prevues = texte(q(Decimal(s_tot) / 7, '0.1')).replace('.', ',')
                sortie.append(['information', 'levees', c['etab'], c['cle'],
                               f'{r_tot} levée(s) validée(s) sur {n} semaine(s) complète(s), pour {prevues} prévue(s) par la convention.'])
        grilles = [(D(g['effet']), D(g['fin'])) for g in j['grilles'] if g['commune'] == commune]

        def grille(jour_):
            return 'G1' if any(a <= jour_ and (b is None or jour_ < b) for a, b in grilles) else None
        for c in conventions:
            if etabs[c['etab']]['commune'] != commune:
                continue
            if c['statut'] == 'brouillon' and grille(c['debut_d']) is None:
                sortie.append(['avertissement', 'conventions', c['etab'], c['cle'], CONSTATS['c1']])
            if c['statut'] == 'instruite' and grille(c['debut_d']) != 'G1':
                sortie.append(['avertissement', 'conventions', c['etab'], c['cle'], CONSTATS['c2']])
        for k, c in expirees.items():
            sortie.append(['avertissement', 'conventions', k, c['cle'], CONSTATS['d']])
        return sorted(sortie)

    # La fenêtre de la convention échue il y a 40 jours : les bureaux de A sous convention
    # (M2-2 réparti) de J-45 à J, puis de J-39 à J. Calculés ici plutôt qu'écrits en dur :
    # une autre convention du jeu (lv, bornée par MSAM) peut finir dans la même fenêtre.
    def bureaux_sous_convention(depuis):
        a = J - depuis * UN
        return sum(1 for e in etabs.values() if e['commune'] == 'A' and e['categorie'] == 'bureau' and e['cree'] <= J
                   and e['statut_courant'] in ('actif', 'a_verifier') and couvert_periode(e['cle'], a, J))

    resultat = {'jour': J.isoformat(), 'ancres': {k: v.isoformat() for k, v in jeu.ancres.items()}, 'communes': {},
                'bureaux_a': {'45': bureaux_sous_convention(45), '39': bureaux_sous_convention(39)}}
    for commune, noms in j['periodes'].items():
        # Les périodes de l'API (mois, année), puis celles à bornes libres, lues en base.
        noms = list(noms) + list(j.get('periodes_libres', {}).get(commune, {}))
        resultat['communes'][commune] = {'periodes': {nom: periode(commune, nom) for nom in noms}, 'avis': avis(commune)}
    json.dump(resultat, sys.stdout, ensure_ascii=False, sort_keys=True)


if __name__ == '__main__':
    if len(sys.argv) not in (5, 6) or (len(sys.argv) == 6 and sys.argv[5] != '--avant-annulees'):
        raise SystemExit('usage : tableau_assimiles_attendus.py jeu.json AAAA-MM-JJ PARTS SEUIL [--avant-annulees]')
    main(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], len(sys.argv) == 6)
