#!/usr/bin/env bash
# =============================================================================
# v0.15.100 — jalon G, lot G7b : le tableau de bord des assimilés, leur gisement,
# les avis de « À vérifier » (décision du 23 novembre 2026, propositions G7 n° 8 à
# 10 ; migration 108).
#
# Elle commence par ce qui est REFUSÉ :
#   - le tableau lu par un prestataire ou un citoyen (403), par le directeur d'une
#     autre commune (introuvable), sans commune pour la FNCT, pour une période mal
#     formée, ou qui commence après aujourd'hui (400) ; aucune route n'écrit ; les
#     fonctions internes de 108 ne sont pas accordées à l'application ;
#   - une commune sans établissement ni production : en-tête, manquements et
#     gisement « non renseignés » (null), jamais 0 ;
#   - une commune dont personne ne saisit les levées (E, avant sa première levée) :
#     réalisées, écart et verdict « non renseignés » (null), aucun avis de fréquence ;
#     une seule levée saisie, même annulée, et ses conventions sans levée montrent 0
#     réalisée, « en dessous », et reçoivent l'avis ;
#   - une commune dont la première levée est récente (F, première levée à L0-10) : un
#     mois d'avant elle reste « non renseigné » dans une période longue comme demandé
#     seul, et une semaine d'avant elle n'est jugée ni au tableau ni pour l'avis de
#     fréquence (le registre se juge à la fin de chaque mois et au lundi de chaque
#     semaine) ; une levée datée d'aujourd'hui est comptée au tonnage, pas au tableau
#     des levées, qui s'arrête à la veille (levees_jusqu_au) ;
#   - une période de l'an 0000, ou d'avant 2000 : 400, jamais une erreur du serveur.
# Puis le jeu fictif (tests/donnees/tableau-assimiles-fictif.json), bâti comme une
# commune le bâtirait — établissements, campagnes de pesée closes, grille, densité,
# dessertes, conventions signées, avenant, résiliation, levées validées et
# proposées, fermeture datée, constats —, et chaque chiffre du tableau, période par
# période, comparé au témoin indépendant (tests/tableau_assimiles_attendus.py, qui ne
# lit que le jeu, le jour, l'historique de la part et le seuil) : en-tête, M2-2 par
# catégorie (dont la somme est M2-2), levées prévues et réalisées, tonnage estimé,
# gisement WaCT (échantillonnage, proxy ou rien ; chaque période lit la part en
# vigueur à sa date de référence, la campagne en datant une du 1er du mois),
# manquements. Les avis des assimilés, une seule fois chacun, en arabe, et muets sans
# contexte. Le proxy sans part en vigueur (transaction annulée). La frontière de
# minuit à Tunis sous trois fuseaux, pour une inscription et pour une clôture de
# campagne. Base réelle intacte ; tables nationales rendues ligne entière.
#
#   docker compose exec -T api npm run test:tableau-assimiles
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
JEU=tests/donnees/tableau-assimiles-fictif.json
pass=0; fail=0
T=$(mktemp -d)
A=test_tab_a; B=test_tab_b; C=test_tab_c; D=test_tab_d; E=test_tab_e; F=test_tab_f
ESSAI="'$A','$B','$C','$D','$E','$F'"

chk() {
  if [ "$2" = "$3" ]; then printf '  \033[32m✓\033[0m %s\n' "$1"; pass=$((pass+1))
  else printf '  \033[31m✗\033[0m %s  (attendu %s, obtenu %s)\n' "$1" "$2" "$3"; fail=$((fail+1)); fi
}
sql() { $PSQL -c "$1" 2>&1 | tr -d ' '; }
tok() {
  curl -s -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"email\":\"$1\",\"password\":\"$2\"}" | python3 -c "import sys,json;print(json.load(sys.stdin).get('token',''))" 2>/dev/null
}
appel() { # méthode chemin jeton [corps] — code HTTP, corps dans $T/r.json
  curl -s -o "$T/r.json" -w '%{http_code}' -X "$1" "$API$2" ${3:+-H "Authorization: Bearer $3"} \
    -H 'Content-Type: application/json' ${4:+-d "$4"}
}
val() { python3 -c "import json;d=json.load(open('$T/r.json'));print($1)" 2>/dev/null || echo erreur; }
vu() { # rôle utilisateur commune expression [fuseau] — ce que le compte voit en base
  $PSQL -c "BEGIN; SELECT set_config('app.role', '$1', true), set_config('app.user_id', '$2', true), set_config('app.commune_id', '$3', true);
            ${5:+SET LOCAL TIME ZONE '$5';} SET LOCAL ROLE siipi_app; SELECT 'vu:' || ($4); ROLLBACK;" 2>&1 | grep -oE '^vu:.*' | cut -d: -f2-
}

. tests/outils/communes_essai.sh
. tests/outils/comptes_temporaires.sh
. tests/outils/base_reelle.sh
. tests/outils/tables_nationales.sh
. tests/outils/convention_signee.sh
COMMUNES_ESSAI="$ESSAI"
. tests/outils/communes_reelles.sh
nettoyer() {
  effacer_conventions_essai "$ESSAI"
  effacer_communes_essai "$ESSAI"
  retirer_comptes_temporaires
}
nettoyer
# Deux tables nationales sont touchées : les flux de test (listes nationales) et le
# délai de saisie des constats, allongé le temps de la campagne pour dater des
# constats d'il y a deux mois (valeurs datées des paramètres nationaux). Les densités
# des assimilés (nationales et communales dans une seule table) sont gardées aussi :
# le tonnage du témoin suppose qu'aucune densité nationale ne s'y glisse. Elles sont
# gardées avant le premier geste et rendues ligne entière en partant.
garder_tables_nationales elements_listes_nationales valeurs_parametres_nationaux densites_assimiles
trap 'rendre_tables_nationales; nettoyer; rm -rf "$T" "$TABLES_NATIONALES_DIR"' EXIT
releve_base_reelle
releve_communes_reelles

commune_essai "$A" "TEST commune A du tableau des assimilés"
commune_essai "$B" "TEST commune B du tableau des assimilés"
commune_essai "$C" "TEST commune C du tableau des assimilés"
commune_essai "$D" "TEST commune D du tableau des assimilés"
commune_essai "$E" "TEST commune E du tableau des assimilés"
commune_essai "$F" "TEST commune F du tableau des assimilés"
compte_temporaire admin_commune "$A" "Directeur A du tableau"; T_A=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_A=$COMPTE_ID
compte_temporaire admin_commune "$B" "Directeur B du tableau"; T_B=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_B=$COMPTE_ID
compte_temporaire admin_commune "$C" "Directeur C du tableau"; T_C=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_C=$COMPTE_ID
compte_temporaire admin_commune "$D" "Directeur D du tableau"; T_D=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_D=$COMPTE_ID
compte_temporaire admin_commune "$E" "Directeur E du tableau"; T_E=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_E=$COMPTE_ID
compte_temporaire admin_commune "$F" "Directeur F du tableau"; T_F=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_F=$COMPTE_ID
compte_temporaire super_admin_fnct "" "FNCT du tableau"; T_FNCT=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_FNCT=$COMPTE_ID
compte_temporaire gestionnaire_prestataire "$A" "Prestataire du tableau"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP"); ID_P=$COMPTE_ID
compte_temporaire citoyen "$A" "Citoyen du tableau"; T_CIT=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
[ -n "$T_A" ] && [ -n "$T_B" ] && [ -n "$T_C" ] && [ -n "$T_D" ] && [ -n "$T_E" ] && [ -n "$T_F" ] && [ -n "$T_FNCT" ] && [ -n "$T_P" ] && [ -n "$T_CIT" ] \
  || { echo "API injoignable sur $API, ou compte temporaire refusé" >&2; exit 1; }

JOUR=$(sql "SELECT app.jour_tunis()")
ANNEE=${JOUR:0:4}; MOIS=${JOUR:0:7}
MOIS_FUTUR=$(sql "SELECT to_char(app.jour_tunis() + 40, 'YYYY-MM')")
tableau() { # commune période jeton — code ; corps dans $T/r.json
  appel GET "/assimiles/tableau?communeId=$1${2:+&periode=$2}" "$3"
}

# La part nationale des assimilés : une valeur TEST datée du 1er du mois en cours,
# différente de celle qui vaut la veille, posée dans la table nationale gardée (rendue
# ligne entière en partant). Le mois en cours et l'année lisent alors la nouvelle ; le
# mois précédent et les mois d'avant, l'ancienne. Le témoin, qui reçoit l'historique,
# attend pour chaque période la part en vigueur à SA date de référence : une base qui
# lirait la part du jour pour toutes les périodes échouerait ici, au lieu de passer tant
# que la part n'a jamais changé. Une valeur déjà datée de ce jour-là empêche de poser la
# sienne (une par date) : la campagne s'arrête en le nommant ; elle ne retire pas une
# donnée de la FNCT.
M0=$(sql "SELECT date_trunc('month', app.jour_tunis()::timestamp)::date")
PART_VEILLE=$(sql "SELECT valeur_nombre FROM app.parametre_national('part_assimiles_proxy', DATE '$M0' - 1)")
DEJA_M0=$(sql "SELECT count(*) FROM valeurs_parametres_nationaux WHERE code = 'part_assimiles_proxy' AND date_effet = DATE '$M0' AND retire_le IS NULL")
chk "aucune part des assimilés n'est déjà datée du 1er du mois en cours ($M0) : la campagne y pose la sienne" 0 "$DEJA_M0"
[ "$DEJA_M0" = 0 ] || { echo "Une part des assimilés est déjà datée du $M0 : la campagne ne peut pas y poser la sienne ; elle s'arrête." >&2; exit 1; }
# 35, ou 40 si la part de la veille vaut 35 : différente d'elle, et de la part « future »
# de la section 6 (50), qui ne prouverait plus rien si elle valait la part du jour.
PART_TEST=$(sql "SELECT CASE WHEN (SELECT valeur_nombre FROM app.parametre_national('part_assimiles_proxy', DATE '$M0' - 1)) IS DISTINCT FROM 35 THEN 35 ELSE 40 END")
sql "INSERT INTO valeurs_parametres_nationaux (code, date_effet, valeur_nombre, provisoire, reference)
     VALUES ('part_assimiles_proxy', DATE '$M0', $PART_TEST, true, 'TEST campagne du tableau : part du mois en cours')" >/dev/null
# Les deux paramètres nationaux que le calcul emploie, lus en base et passés au témoin, qui
# ne les suppose pas. Le jeu est bâti pour un seuil de 5 à 10, contrôlé ci-dessous : la
# campagne s'arrête sinon. Absents, le témoin refuse de calculer, et la campagne échoue.
PART=$(sql "SELECT valeur_nombre FROM app.parametre_national('part_assimiles_proxy', app.jour_tunis())")
PARTS=$(sql "SELECT COALESCE(jsonb_agg(jsonb_build_array(date_effet, valeur_nombre::text) ORDER BY date_effet), '[]'::jsonb)
             FROM valeurs_parametres_nationaux WHERE code = 'part_assimiles_proxy' AND retire_le IS NULL")
SEUIL=$(sql "SELECT valeur_nombre FROM app.parametre_national('seuil_echantillon_pesee', app.jour_tunis())")
chk "la part nationale des assimilés et le seuil d'échantillon sont fixés aujourd'hui (le témoin les reçoit) ; la part du jour est celle que la campagne a datée du 1er, différente de celle de la veille" "1|1|1|1" \
  "$(python3 -c "import sys;from decimal import Decimal as D;print(int(D(sys.argv[1]) > 0))" "$PART" 2>/dev/null)|$(python3 -c "import sys;from decimal import Decimal as D;print(int(D(sys.argv[1]) > 0))" "$SEUIL" 2>/dev/null)|$(python3 -c "import sys;from decimal import Decimal as D;print(int(D(sys.argv[1]) == D(sys.argv[2])))" "$PART" "$PART_TEST" 2>/dev/null)|$(python3 -c "import sys;from decimal import Decimal as D;print(int(sys.argv[2] == '' or D(sys.argv[1]) != D(sys.argv[2])))" "$PART" "$PART_VEILLE" 2>/dev/null)"
# Le seuil d'échantillon : le témoin le reçoit, mais le jeu est bâti pour certains seuils
# (« groupes_sous_le_seuil » : la campagne B pèse 4 cafés ; tout autre groupe en pèse
# 10). Les bornes se calculent sur le jeu. Hors d'elles, ni les cas A/B ni la frontière de
# minuit des clôtures (C26) ne seraient bâtis, et des contrôles nommés accuseraient le
# code d'un fait du jeu : la campagne s'arrête en le nommant.
BORNES_SEUIL=$(python3 - "$JEU" <<'PY'
import json, sys
j = json.load(open(sys.argv[1], encoding='utf-8'))
unite = {e['cle']: (e['categorie'], e['unite']) for e in j['etablissements'] if e['unite']}
groupes = {}
for cp in j['campagnes']:
    for p in cp['pesees']:
        if p['etab'] in unite:
            groupes.setdefault((cp['cle'], *unite[p['etab']]), set()).add(p['etab'])
sous = [len(groupes.pop(tuple(g))) for g in j['groupes_sous_le_seuil']]
print(max(sous) + 1, min(len(v) for v in groupes.values()))
PY
)
read -r SEUIL_MIN SEUIL_MAX <<< "$BORNES_SEUIL"
SEUIL_OK=$(python3 -c "import sys;from decimal import Decimal as D;print(int(D(sys.argv[2]) <= D(sys.argv[1]) <= D(sys.argv[3])))" "$SEUIL" "${SEUIL_MIN:-x}" "${SEUIL_MAX:-x}" 2>/dev/null)
chk "le seuil d'échantillon en vigueur ($SEUIL) est l'un de ceux pour lesquels le jeu est bâti ($SEUIL_MIN à $SEUIL_MAX : la campagne B pèse 4 cafés, sous le seuil ; tout autre groupe en pèse 10)" 1 "$SEUIL_OK"
[ "$SEUIL_OK" = 1 ] || { echo "Le seuil d'échantillon en vigueur ($SEUIL) sort de ce pour quoi le jeu est bâti ($SEUIL_MIN à $SEUIL_MAX) : les cas A/B et la frontière de minuit des clôtures ne seraient pas bâtis ; la campagne s'arrête." >&2; exit 1; }
# Le tonnage se replie sur une densité NATIONALE sans densité de la commune : le jeu n'en
# veut aucune pour ses catégories, sinon chaque tonnage comparé serait faux pour une raison
# étrangère au lot. La campagne s'arrête en le nommant (elle ne retire pas une donnée de la FNCT).
DENSITES_NAT=$(sql "SELECT count(*) FROM densites_assimiles WHERE commune_id IS NULL AND retire_le IS NULL
                     AND categorie_activite IN ($(python3 -c "import json;print(','.join(sorted({\"'\" + e['categorie'] + \"'\" for e in json.load(open('$JEU', encoding='utf-8'))['etablissements']})))"))")
chk "aucune densité nationale en vigueur pour une catégorie du jeu (le tonnage du témoin n'en suppose aucune)" 0 "$DENSITES_NAT"
[ "$DENSITES_NAT" = 0 ] || { echo "Une densité nationale couvre une catégorie du jeu : le tonnage attendu serait faux ; la campagne s'arrête." >&2; exit 1; }

# Le témoin : il ne lit que le jeu, le jour, l'historique de la part et le seuil.
python3 tests/tableau_assimiles_attendus.py "$JEU" "$JOUR" "$PARTS" "$SEUIL" > "$T/attendus.json" \
  && python3 tests/tableau_assimiles_attendus.py "$JEU" "$JOUR" "$PARTS" "$SEUIL" --avant-annulees > "$T/attendus_avant.json" \
  || { echo "Le témoin n'a pas pu calculer les valeurs attendues" >&2; exit 1; }
ancre() { python3 -c "import json;print(json.load(open('$T/attendus.json'))['ancres']['$1'])"; }
chk "le témoin et la base comptent le même jour, le même lundi, le même mois et le même mois précédent" \
  "$JOUR|$(sql "SELECT app.jour_tunis() - (extract(isodow FROM app.jour_tunis())::int - 1)")|$(sql "SELECT date_trunc('month', app.jour_tunis()::timestamp)::date")|$(sql "SELECT (date_trunc('month', app.jour_tunis()::timestamp) - interval '1 month')::date")" \
  "$(ancre J)|$(ancre L0)|$(ancre M0)|$(ancre MPREC)"

# -----------------------------------------------------------------------------
echo
echo "1. Ce qui est refusé, et ce qui n'est pas renseigné"
chk "un prestataire de la commune : 403 ; un citoyen : 403" "403|403" \
  "$(tableau "$A" "$MOIS" "$T_P")|$(tableau "$A" "$MOIS" "$T_CIT")"
chk "le directeur de B, dans A : introuvable (404)" 404 "$(tableau "$A" "$MOIS" "$T_B")"
chk "une commune au nom illisible (octet nul) : introuvable (404), jamais 500" 404 "$(appel GET "/assimiles/tableau?communeId=abc%00" "$T_FNCT")"
chk "la FNCT, pour une commune qui n'existe pas : introuvable (404), pas un tableau « non renseigné »" 404 \
  "$(tableau "test_tab_inexistante" "$MOIS" "$T_FNCT")"
chk "la FNCT sans commune : 400, qui demande la commune" "400|1" \
  "$(appel GET "/assimiles/tableau?periode=$MOIS" "$T_FNCT")|$(val "1 if 'communeId' in d.get('error','') else 0")"
chk "une période mal formée (13e mois, texte) : 400, 400, qui dit le format" "400|400|1" \
  "$(tableau "$A" "$ANNEE-13" "$T_A")|$(tableau "$A" "mars" "$T_A")|$(val "1 if 'AAAA-MM' in json.dumps(d, ensure_ascii=False) else 0")"
# L'an 0000 passe le motif, et PostgreSQL le refuse au cast de la date (22008, pas d'année
# zéro) : sans la borne, la réponse était une erreur du serveur (500).
chk "l'an 0000 (année, mois), que le motif accepte et PostgreSQL refuse : 400, 400, qui dit « à partir de 2000 », pas une erreur du serveur" "400|400|1" \
  "$(tableau "$A" 0000 "$T_A")|$(tableau "$A" 0000-01 "$T_A")|$(val "1 if 'partir de 2000' in json.dumps(d, ensure_ascii=False) else 0")"
chk "la borne : décembre 1999, 400 ; janvier 2000, le premier mois admis, se lit (200)" "400|200" \
  "$(tableau "$A" 1999-12 "$T_A")|$(tableau "$A" 2000-01 "$T_A")"
chk "une période qui commence après aujourd'hui (mois, année) : 400, qui le dit" "400|400|1" \
  "$(tableau "$A" "$MOIS_FUTUR" "$T_A")|$(tableau "$A" "$((ANNEE + 1))" "$T_A")|$(val "1 if 'après aujourd' in d.get('error','') else 0")"
chk "aucune route n'écrit le tableau (POST, PUT : introuvables)" "404|404" \
  "$(appel POST "/assimiles/tableau?communeId=$A" "$T_A" '{}')|$(appel PUT "/assimiles/tableau?communeId=$A" "$T_A" '{}')"
chk "les fonctions internes de 108 ne sont pas accordées à l'application ; les lectures le sont" "false|false|false|true|true|true|true|true|true|true|true" \
  "$(sql "SELECT string_agg(has_function_privilege('siipi_app', f, 'EXECUTE')::text, '|' ORDER BY o)
            FROM (VALUES (1, 'app._jours_levees(uuid,date,date)'), (2, 'app._gisement_proxy(text,date,date)'),
                         (3, 'app._registre_levees_tenu(text,date)'),
                         (4, 'app.etablissements_assimiles(text,date,date)'), (5, 'app.conventionnement_par_categorie(text,date,date)'),
                         (6, 'app.levees_prevues_realisees(text,date,date)'), (7, 'app.etat_levees(text,date,date)'),
                         (8, 'app.etat_manquements(text,date,date)'),
                         (9, 'app.manquements_par_mois(text,date,date)'), (10, 'app.gisement_assimiles(text,date,date)'),
                         (11, 'app.incoherences_assimiles(text)')) AS x(o, f)")"
chk "toutes les fonctions de 108 (l'union réémise comprise), et le tonnage estimé de 106, sont sans compilation à la volée (jit = off)" 13   "$(sql "SELECT count(*) FROM pg_proc WHERE pronamespace = 'app'::regnamespace AND 'jit=off' = ANY (proconfig)
            AND proname IN ('etablissements_assimiles', 'conventionnement_par_categorie', '_jours_levees', 'levees_prevues_realisees',
                            '_registre_levees_tenu', 'etat_levees',
                            'etat_manquements', 'manquements_par_mois', '_gisement_proxy', 'gisement_assimiles',
                            'incoherences_assimiles', 'incoherences_commune', 'tonnage_estime_convention')")"
chk "une commune sans rien (A, avant le jeu) : en-tête null, M2-2 par catégorie vide, manquements null, gisement non renseigné, tonnage « aucune levée », registre des levées non tenu à la veille, aucune convention" \
  "200|None|[]|None|None|None|None|aucune_levee|None|False|$(sql "SELECT app.jour_tunis() - 1")|0" \
  "$(tableau "$A" "$MOIS" "$T_A")|$(val "d['etablissements']")|$(val "d['conventionnement']")|$(val "d['manquements']")|$(val "d['manquements_annules']")|$(val "d['gisement']['commune']['option']")|$(val "d['gisement']['commune']['kg_jour']")|$(val "d['tonnage']['raison']")|$(val "d['tonnage']['total_kg_min']")|$(val "d['levees_registre_tenu']")|$(val "d['levees_jusqu_au']")|$(val "d['conventions_en_vigueur']")"

# -----------------------------------------------------------------------------
echo
echo "2. Le jeu fictif, bâti comme une commune le bâtirait"
API="$API" PSQL="$PSQL" A="$A" B="$B" C="$C" D="$D" E="$E" F="$F" T_A="$T_A" T_D="$T_D" T_E="$T_E" T_F="$T_F" \
  ID_A="$ID_A" ID_D="$ID_D" ID_E="$ID_E" ID_F="$ID_F" ID_P="$ID_P" \
  python3 - "$JEU" "$T/attendus.json" "$T/ids.json" <<'PY'
import json, os, shlex, subprocess, sys, urllib.request, urllib.error, uuid, re, datetime as dt

jeu = json.load(open(sys.argv[1], encoding='utf-8'))
ancres = {k: dt.date.fromisoformat(v) for k, v in json.load(open(sys.argv[2], encoding='utf-8'))['ancres'].items()}
API = os.environ['API']
PSQL = shlex.split(os.environ['PSQL'])
COMMUNES = {k: os.environ[k] for k in 'ABCDEF'}
JETONS = {'A': os.environ['T_A'], 'D': os.environ['T_D'], 'E': os.environ['T_E'], 'F': os.environ['T_F']}
COMPTES = {'A': os.environ['ID_A'], 'D': os.environ['ID_D'], 'E': os.environ['ID_E'], 'F': os.environ['ID_F'], 'P': os.environ['ID_P']}
J = ancres['J']
ids = {'etabs': {}, 'conventions': {}, 'campagnes': {}, 'constats': {}, 'circuits': {}, 'grilles': {}}


def echec(message):
    print(f'Le jeu n\'a pas pu être bâti : {message}', file=sys.stderr)
    sys.exit(1)


def D(expr):
    if expr is None:
        return None
    m = re.fullmatch(r'([A-Z0-9]+)([+-]\d+)?', expr)
    return (ancres[m.group(1)] + dt.timedelta(days=int(m.group(2) or 0))).isoformat()


def sql(requete, contexte=None):
    if contexte:
        role, user, commune = contexte
        requete = (f"BEGIN; SELECT set_config('app.role', '{role}', true), set_config('app.user_id', '{user}', true), "
                   f"set_config('app.commune_id', '{commune}', true); SET LOCAL ROLE siipi_app; {requete}; COMMIT;")
    r = subprocess.run(PSQL + ['-v', 'ON_ERROR_STOP=1', '-c', requete], capture_output=True, text=True)
    if r.returncode != 0:
        echec(f'{requete[:200]} → {r.stderr.strip()[:400]}')
    return [l for l in r.stdout.splitlines() if l.strip()]


def appel(methode, chemin, jeton, corps=None, attendu=(200, 201)):
    req = urllib.request.Request(API + chemin, method=methode, data=None if corps is None else json.dumps(corps).encode(),
                                 headers={'Authorization': f'Bearer {jeton}', 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            code, texte = r.status, r.read().decode()
    except urllib.error.HTTPError as e:
        code, texte = e.code, e.read().decode()
    if code not in attendu:
        echec(f'{methode} {chemin} → {code} {texte[:400]}')
    return json.loads(texte) if texte else None


def xmin(table, i):
    return sql(f"SELECT xmin FROM {table} WHERE id = '{i}'")[0].strip()


# Les flux de test (liste nationale, gardée et rendue), le délai des constats allongé
# (valeur datée d'aujourd'hui, gardée et rendue), les paramètres communaux.
for code, f in jeu['flux'].items():
    sql(f"INSERT INTO elements_listes_nationales (liste, code, libelle_fr, libelle_ar, date_effet, dangereux, provisoire, reference) "
        f"SELECT 'flux_assimiles', '{code}', '{f['libelle_fr']}', '{f['libelle_ar']}', DATE '2000-01-01', false, true, 'TEST tableau' "
        f"WHERE NOT EXISTS (SELECT 1 FROM elements_listes_nationales WHERE liste = 'flux_assimiles' AND code = '{code}' AND retire_le IS NULL)")
sql(f"INSERT INTO valeurs_parametres_nationaux (code, date_effet, valeur_nombre, provisoire, reference) "
    f"VALUES ('delai_saisie_constat_assimile', DATE '{J}', {jeu['delai_constats_jours']}, true, 'TEST campagne du tableau')")
for k, p in jeu['communes'].items():
    if not p:
        continue
    saison = (p.get('saisonniere'), *p['saison']) if 'saisonniere' in p else (None, None, None)
    sql("INSERT INTO parametres_commune (commune_id, population_permanente, population_permanente_source, population_saisonniere, "
        "saison_debut_mois, saison_fin_mois, production_theorique_kg_hab_j, production_theorique_source) VALUES "
        f"('{COMMUNES[k]}', {p['population']}, '{p['population_source']}', {saison[0] or 'NULL'}, {saison[1] or 'NULL'}, "
        f"{saison[2] or 'NULL'}, {p['production']}, '{p['production_source']}')")

# Les établissements, inscrits par l'API ; « à vérifier » par le geste de statut ; puis
# leur date d'inscription ramenée à celle du jeu (seule la base la porte).
for e in jeu['etablissements']:
    corps = {'nom': f"TEST {e['cle']} du tableau", 'categorieActivite': e['categorie']}
    if e['unite']:
        corps.update(uniteEchelle=e['unite'], valeurEchelle=e['valeur'])
    r = appel('POST', f"/etablissements?communeId={COMMUNES[e['commune']]}", JETONS[e['commune']], corps)
    ids['etabs'][e['cle']] = r['id']
    if e.get('statut') == 'a_verifier':
        appel('POST', f"/etablissements/{r['id']}/statut", JETONS[e['commune']], {'statut': 'a_verifier', 'motif': 'TEST doublon probable'})
    if 'cree_tunis' in e:
        quand = f"(DATE '{D(e['cree_tunis'][0])}' + TIME '{e['cree_tunis'][1]}') AT TIME ZONE 'Africa/Tunis'"
    else:
        quand = f"(DATE '{D(jeu['cree_par_defaut'])}' + TIME '10:00') AT TIME ZONE 'Africa/Tunis'"
    sql(f"UPDATE commerces SET created_at = {quand} WHERE id = '{r['id']}'")
E = ids['etabs']

# Les grilles (toutes les catégories de départ), approuvées ; la densité des bureaux de A.
lignes = [{'categorie': c, 'mode': 'forfait_annuel', 'tarif': 100}
          for c in ['cafe', 'restaurant', 'hotel', 'superette', 'boulangerie', 'marche', 'bureau', 'ecole', 'atelier']]
for g in jeu['grilles']:
    k = g['commune']
    r = appel('POST', f"/grilles-tarifaires?communeId={COMMUNES[k]}", JETONS[k],
              {'intitule': f'TEST Grille du tableau {k}', 'referenceArrete': f'TEST-ARRETE-TAB-{k}', 'dateArrete': D(g['effet']),
               'dateEffet': D(g['effet']), 'lignes': lignes})
    ids['grilles'][k] = r['id']
    appel('POST', f"/grilles-tarifaires/{r['id']}/approbation", JETONS[k],
          {'dateApprobation': D(g['effet']), 'reference': 'TEST visa de la tutelle', 'version': xmin('grilles_tarifaires', r['id'])})
for d in jeu['densites']:
    appel('POST', f"/densites-assimiles?communeId={COMMUNES[d['commune']]}", JETONS[d['commune']],
          {'portee': 'commune', 'categorie': d['categorie'], 'densiteMin': d['min'], 'densiteMax': d['max'], 'source': 'defaut',
           'reference': 'TEST densité de la commune', 'dateEffet': D(d['effet'])})

# Dans chaque commune qui dessert, un circuit de tous les jours, un voyage, et son arrêt ;
# les dessertes, par l'API. Celui de A est confié au prestataire temporaire de A : c'est lui
# qui propose une levée depuis sa feuille.
COMMUNE_ETAB = {e['cle']: e['commune'] for e in jeu['etablissements']}
points = {}
for k in sorted({COMMUNE_ETAB[d['etab']] for d in jeu['dessertes']}):
    prestataire = f"'{COMPTES['P']}'" if k == 'A' else 'NULL'
    circuit = sql(f"INSERT INTO circuits (commune_id, nom, code, jours_passage, actif, date_debut, voyages_par_jour, prestataire_id) VALUES "
                  f"('{COMMUNES[k]}', 'TEST circuit du tableau {k}', 'TTAB{k}', ARRAY[1,2,3,4,5,6,7]::smallint[], true, DATE '{D('J-900')}', 1, "
                  f"{prestataire}) RETURNING id")[0]
    points[k] = sql(f"INSERT INTO points_collecte (circuit_id, commune_id, ordre, nom, type, geom) VALUES "
                    f"('{circuit}', '{COMMUNES[k]}', 1, 'TEST-arret-tableau-{k}', 'point_de_collecte', ST_SetSRID(ST_MakePoint(10.0, 36.0), 4326)) RETURNING id")[0]
    ids['circuits'][k] = circuit
for d in jeu['dessertes']:
    k = COMMUNE_ETAB[d['etab']]
    corps = {'commerceId': E[d['etab']], 'pointId': points[k], 'dateDebut': D(d['debut'])}
    if d['fin']:
        corps['dateFin'] = D(d['fin'])
    appel('POST', f"/dessertes?communeId={COMMUNES[k]}", JETONS[k], corps)

# Les conventions : rédigées, instruites, signées aujourd'hui (une convention passée
# se signe après coup) ; l'avenant ; la résiliation ; le brouillon et l'instruite.
def lignes_cv(ls):
    return [{'fluxCode': l['flux'], 'leveesParSemaine': l['lps'], **({'volumeLitres': l['volume']} if l.get('volume') else {})} for l in ls]


for c in jeu['conventions']:
    k = COMMUNE_ETAB[c['etab']]
    r = appel('POST', f"/conventions?communeId={COMMUNES[k]}", JETONS[k],
              {'commerceId': E[c['etab']], 'dateDebut': D(c['debut']), 'dateFin': D(c['fin']), 'lignes': lignes_cv(c['lignes'])})
    cid = r['id']
    ids['conventions'][c['cle']] = cid
    if c['statut'] == 'brouillon':
        continue
    appel('POST', f'/conventions/{cid}/instruire', JETONS[k], {'version': xmin('conventions_commerciales', cid)})
    if c['statut'] == 'instruite':
        continue
    appel('POST', f'/conventions/{cid}/signer', JETONS[k],
          {'version': xmin('conventions_commerciales', cid), 'dateSignature': J.isoformat(), 'referenceSignature': 'TEST signature du tableau'})
    for a in c.get('avenants', []):
        av = appel('POST', f'/conventions/{cid}/avenants', JETONS[k], {'dateEffet': D(a['effet']), 'lignes': lignes_cv(a['lignes'])})
        appel('POST', f"/conventions/avenants/{av['id']}/instruire", JETONS[k], {'version': xmin('avenants_convention', av['id'])})
        appel('POST', f"/conventions/avenants/{av['id']}/signer", JETONS[k],
              {'version': xmin('avenants_convention', av['id']), 'dateSignature': J.isoformat(), 'referenceSignature': 'TEST avenant du tableau'})
    if c['statut'] == 'resiliee':
        appel('POST', f'/conventions/{cid}/resilier', JETONS[k],
              {'version': xmin('conventions_commerciales', cid), 'dateResiliation': D(c['resiliation']),
               'motif': 'TEST fin anticipée', 'reference': 'TEST lettre de résiliation'})

# La ligne du registre d'avant le jalon G : aucun geste ne la crée plus (103 a fermé le
# registre), elle se pose comme 103 les a gardées — le déclencheur levé le temps de
# cette seule insertion, dans sa transaction, jamais pour une règle que la campagne éprouve.
for rg in jeu['registre']:
    sql("BEGIN; ALTER TABLE conventions_commerciales DISABLE TRIGGER trg_controler_convention; "
        f"INSERT INTO conventions_commerciales (commune_id, commerce_id, type, date_debut, date_fin, nature) VALUES "
        f"('{COMMUNES['A']}', '{E[rg['etab']]}', 'collecte', DATE '{D(rg['debut'])}', {('DATE ' + repr(D(rg['fin']))) if rg['fin'] else 'NULL'}, 'registre'); "
        "ALTER TABLE conventions_commerciales ENABLE TRIGGER trg_controler_convention; COMMIT;")

# Les fermetures datées : fermé, puis rouvert, la période corrigée par sa route.
for e in jeu['etablissements']:
    f = e.get('fermeture')
    if not f:
        continue
    jeton = JETONS[e['commune']]
    appel('POST', f"/etablissements/{E[e['cle']]}/statut", jeton, {'statut': 'ferme', 'date': D(f['du']), 'motif': 'TEST fermeture constatée'})
    if f['au']:
        appel('POST', f"/etablissements/{E[e['cle']]}/statut", jeton, {'statut': 'actif', 'motif': 'TEST réouverture constatée'})
        fid = sql(f"SELECT id FROM fermetures_commerces WHERE commerce_id = '{E[e['cle']]}' AND retiree_le IS NULL ORDER BY ferme_le DESC LIMIT 1")[0]
        appel('POST', f"/etablissements/{E[e['cle']]}/fermetures/{fid}/corriger", jeton,
              {'version': xmin('fermetures_commerces', fid), 'fermeLe': D(f['du']), 'rouvertLe': D(f['au']), 'motif': 'TEST date de réouverture'})

# Les levées : la saisie de la commune (validée d'emblée), sous le compte du directeur,
# et la proposition du prestataire depuis sa feuille, sous le sien — par la fonction de
# la base que la route emploie.
def jours(a, b):
    d = dt.date.fromisoformat(a)
    while d <= dt.date.fromisoformat(b):
        yield d
        d += dt.timedelta(days=1)


validees, proposees = {}, []
for c in jeu['conventions']:
    # Les levées validées de chaque commune, saisies par son directeur ; les proposées, par
    # le prestataire de A, le seul à qui un circuit est confié. Les seules levées de E (des
    # annulées) se posent plus loin, après l'état « registre non tenu ».
    k = COMMUNE_ETAB[c['etab']]
    if c.get('proposees'):
        assert k == 'A', c['cle']
    debut = dt.date.fromisoformat(D(c['debut']))
    fin = dt.date.fromisoformat(D(c['fin']))
    if c.get('resiliation'):
        fin = min(fin, dt.date.fromisoformat(D(c['resiliation'])) - dt.timedelta(days=1))
    for r in c.get('levees', []):
        if 'jours' in r:
            dates = [dt.date.fromisoformat(D(x)) for x in r['jours']]
        else:
            sauf = [(D(a), D(b)) for a, b in r.get('sauf', [])]
            dates = [d for d in jours(D(r['du']), D(r['au'])) if d.isoweekday() in r['isodow']
                     and not any(a <= d.isoformat() <= b for a, b in sauf)]
        for d in dates:
            if debut <= d <= min(fin, J):
                lot = validees.setdefault(k, [])
                lot.append({'n': len(lot) + 1, 'commerce': E[c['etab']], 'flux': r['flux'], 'jour': d.isoformat(),
                            'voyage': 1, 'circuit': ids['circuits'][k], 'cle': str(uuid.uuid4())})
    for p in c.get('proposees', []):
        proposees.append({'n': len(proposees) + 1, 'commerce': E[c['etab']], 'flux': p['flux'], 'jour': D(p['jour']),
                          'voyage': 1, 'circuit': ids['circuits']['A'], 'cle': str(uuid.uuid4())})
lots = [('portail', k, lot, ('admin_commune', COMPTES[k], COMMUNES[k])) for k, lot in sorted(validees.items())]
lots.append(('prestataire', 'A', proposees, ('gestionnaire_prestataire', COMPTES['P'], COMMUNES['A'])))
for source, k, lot, contexte in lots:
    corps = json.dumps(lot).replace("'", "''")
    sql(f"SELECT count(*) FROM app.enregistrer_levees('{COMMUNES[k]}', '{source}', '{corps}'::jsonb)", contexte)
ids['levees'] = {'validees': {k: len(lot) for k, lot in validees.items()}, 'proposees': len(proposees)}

# Les campagnes de pesée, closes dans l'ordre du jeu.
for cp in sorted(jeu['campagnes'], key=lambda x: x['ordre']):
    k = cp['commune']
    r = appel('POST', f"/campagnes-pesee?communeId={COMMUNES[k]}", JETONS[k],
              {'objet': 'etablissements', 'intitule': f"TEST Campagne {cp['cle']} du tableau", 'dateDebut': D(cp['debut']), 'dateFin': D(cp['fin'])})
    ids['campagnes'][cp['cle']] = r['id']
    appel('POST', f"/campagnes-pesee/{r['id']}/ouvrir", JETONS[k], {'version': xmin('campagnes_pesee', r['id'])})
    appel('POST', f"/campagnes-pesee/{r['id']}/pesees", JETONS[k],
          {'pesees': [{'commerceId': E[p['etab']], 'date': D(p['jour']), 'poidsKg': p['poids'], 'dureeJours': p['duree'],
                       'cle': str(uuid.uuid4())} for p in cp['pesees']]})
    if 'close_tunis' not in cp:
        appel('POST', f"/campagnes-pesee/{r['id']}/clore", JETONS[k], {'version': xmin('campagnes_pesee', r['id'])})
        continue
    # La frontière de minuit (C26) : une clôture à une heure de Tunis choisie, de part et
    # d'autre de la fin du mois précédent. C'est le geste de app.clore_campagne, rejoué tel
    # quel sous le contexte du directeur — le même calcul, la même transition « ouverte →
    # close », que le déclencheur de la campagne contrôle comme toute autre —, à ceci près
    # que l'heure n'est pas now(), qu'aucune instruction ne peut fixer. Aucun déclencheur levé.
    quand = f"(DATE '{D(cp['close_tunis'][0])}' + TIME '{cp['close_tunis'][1]}') AT TIME ZONE 'Africa/Tunis'"
    sql(f"BEGIN; SELECT set_config('app.role', 'admin_commune', true), set_config('app.user_id', '{COMPTES[k]}', true), "
        f"set_config('app.commune_id', '{COMMUNES[k]}', true); "
        f"SELECT app.calculer_campagne('{r['id']}', (SELECT valeur_nombre::int FROM app.parametre_national('seuil_echantillon_pesee', app.jour_tunis()))); "
        f"UPDATE campagnes_pesee SET statut = 'close', close_le = {quand}, close_par = '{COMPTES[k]}', "
        f"seuil_applique = (SELECT valeur_nombre::int FROM app.parametre_national('seuil_echantillon_pesee', app.jour_tunis())) "
        f"WHERE id = '{r['id']}' AND statut = 'ouverte'; COMMIT;")

# Les grilles closes après coup : la convention instruite pour une date d'après n'a plus sa grille.
for g in jeu['grilles']:
    if g['fin']:
        appel('POST', f"/grilles-tarifaires/{ids['grilles'][g['commune']]}/cloture", JETONS[g['commune']],
              {'dateFin': D(g['fin']), 'reference': 'TEST nouvel arrêté'})

# Les constats, et leurs gestes.
for k in jeu['constats']:
    jeton = JETONS[k['commune']]
    r = appel('POST', f"/constats-assimiles?communeId={COMMUNES[k['commune']]}", jeton,
              {'commerceId': E[k['etab']], 'dateConstat': D(k['date']), 'type': k['type']})
    ids['constats'][k['cle']] = r['id']
    v = xmin('constats_assimiles', r['id'])
    if k['statut'] == 'leve':
        appel('POST', f"/constats-assimiles/{r['id']}/lever", jeton, {'version': v, 'date': D(k['leve_le'])})
    elif k['statut'] == 'classe':
        appel('POST', f"/constats-assimiles/{r['id']}/classer", jeton, {'version': v, 'motif': 'TEST sans suite'})
    elif k['statut'] == 'annule':
        appel('POST', f"/constats-assimiles/{r['id']}/annuler", jeton, {'version': v, 'motif': 'TEST erreur de saisie'})

json.dump(ids, open(sys.argv[3], 'w', encoding='utf-8'))
PY
[ -s "$T/ids.json" ] || { echo "Le jeu fictif n'a pas pu être bâti" >&2; exit 1; }
idde() { python3 -c "import json;print(json.load(open('$T/ids.json'))['$1']['$2'])"; }
python3 - "$JEU" > "$T/nb.txt" <<'PY'
import json, sys
j = json.load(open(sys.argv[1], encoding='utf-8'))
print(*[sum(1 for e in j['etablissements'] if e['commune'] == k) for k in 'ADEF'],
      len(j['conventions']), len(j['constats']), len(j['campagnes']))
PY
read -r N_A N_D N_E N_FE N_CV N_K N_CP < "$T/nb.txt"
chk "le jeu est en base : établissements de A, D, E et F, conventions, constats, campagnes closes, des levées validées et une proposée, aucune levée dans E" \
  "$N_A|$N_D|$N_E|$N_FE|$N_CV|$N_K|$N_CP|1|0" \
  "$(sql "SELECT count(*) FROM commerces WHERE commune_id = '$A'")|$(sql "SELECT count(*) FROM commerces WHERE commune_id = '$D'")|$(sql "SELECT count(*) FROM commerces WHERE commune_id = '$E'")|$(sql "SELECT count(*) FROM commerces WHERE commune_id = '$F'")|$(sql "SELECT count(*) FROM conventions_commerciales WHERE commune_id IN ($ESSAI) AND nature = 'convention'")|$(sql "SELECT count(*) FROM constats_assimiles WHERE commune_id IN ($ESSAI)")|$(sql "SELECT count(*) FROM campagnes_pesee WHERE commune_id IN ($ESSAI) AND statut = 'close'")|$(sql "SELECT count(*) FROM levees WHERE commune_id = '$A' AND statut = 'proposee'")|$(sql "SELECT count(*) FROM levees WHERE commune_id = '$E'")"
# A, D (la levée d'aujourd'hui) et F (sa première levée à L0-10, puis deux autres) : chaque
# commune a les levées validées que le jeu lui donne, ni plus ni moins.
chk "les levées validées du jeu sont toutes en base, commune par commune (A, D, F)" \
  "$(python3 -c "import json;v=json.load(open('$T/ids.json'))['levees']['validees'];print('|'.join(str(v.get(k, 0)) for k in 'ADF'))")" \
  "$(sql "SELECT count(*) FROM levees WHERE commune_id = '$A' AND statut = 'validee'")|$(sql "SELECT count(*) FROM levees WHERE commune_id = '$D' AND statut = 'validee'")|$(sql "SELECT count(*) FROM levees WHERE commune_id = '$F' AND statut = 'validee'")"
chk "… dont, pour D, une seule, datée d'aujourd'hui, et pour F, trois, la première à L0-10 (bâties, pas espérées)" \
  "1|$(sql "SELECT app.jour_tunis()")|3|$(sql "SELECT app.jour_tunis() - (extract(isodow FROM app.jour_tunis())::int - 1) - 10")" \
  "$(sql "SELECT count(*) FROM levees WHERE commune_id = '$D'")|$(sql "SELECT min(date_levee) FROM levees WHERE commune_id = '$D'")|$(sql "SELECT count(*) FROM levees WHERE commune_id = '$F'")|$(sql "SELECT min(date_levee) FROM levees WHERE commune_id = '$F'")"
base_reelle_intacte "pendant la campagne"
communes_reelles_intactes "pendant la campagne"

# -----------------------------------------------------------------------------
echo
echo "3. Chaque chiffre du tableau, contre le témoin"
# La réponse de l'API, ramenée à la forme du témoin : les identifiants deviennent les
# clés du jeu, les nombres s'écrivent sans zéro inutile, le taux au millionième.
cat > "$T/normaliser.py" <<'PY'
import json, sys
from decimal import Decimal, ROUND_HALF_UP

ids = json.load(open(sys.argv[2], encoding='utf-8'))
cle_etab = {v: k for k, v in ids['etabs'].items()}
cle_cv = {v: k for k, v in ids['conventions'].items()}
cle_cp = {v: k for k, v in ids['campagnes'].items()}


def t(x):
    return None if x is None else format(Decimal(str(x)).normalize(), 'f')


def taux(x):
    return None if x is None else t(Decimal(str(x)).quantize(Decimal('0.000001'), ROUND_HALF_UP))


d = json.load(open(sys.argv[1], encoding='utf-8'))
e = d['etablissements']
g = d['gisement']['commune']
tn = d['tonnage']
sortie = {
    'periode': d['periode'], 'date_reference': d['date_reference'],
    'etablissements': None if e is None else {k: e[k] for k in ('inscrits', 'recenses', 'actifs', 'a_verifier', 'fermes_depuis',
                                                               'conventionnes', 'convention_expiree')},
    'conventionnement': sorted([[c['categorie'], c['cible'], c['conventionnes'], c['dont_a_verifier'], taux(c['taux'])]
                               for c in d['conventionnement']], key=lambda r: str(r[0])),
    'levees': sorted([[cle_cv[l['convention_id']], l['mois'], t(l['prevues']), l['realisees'], t(l['ecart']), l['jours_ferme'],
                       l['jours_sans_desserte'], l['semaines_jugees'], t(l['prevues_semaines']), l['realisees_semaines'], l['verdict']]
                      for l in d['levees']]),
    'tonnage': {'conventions': sorted([[cle_cv[c['convention_id']], c['levees'], c['sans_volume'], c['sans_densite'], t(c['kg_min']),
                                        t(c['kg_max'])] for c in tn['conventions']]),
                'levees_total': tn['levees_total'], 'sans_volume': tn['sans_volume'], 'sans_densite': tn['sans_densite'],
                'raison': tn['raison'], 'total_kg_min': t(tn['total_kg_min']), 'total_kg_max': t(tn['total_kg_max'])},
    'gisement': {
        'categories': sorted([[c['categorie'], c['option'], c['partielle'], c['etablissements'], c['comptes'], t(c['kg_jour']),
                               t(c['kg_jour_min']), t(c['kg_jour_max']), c['non_comptes_sans_echelle'], c['non_comptes_autre_unite'],
                               c['a_verifier_non_comptes'],
                               [[u['unite_echelle'], u['comptes'], t(u['valeur_echelle']), t(u['kg_jour']), t(u['kg_jour_min']),
                                 t(u['kg_jour_max']), cle_cp[u['campagne']['id']]] for u in c['unites']]]
                              for c in d['gisement']['categories']], key=lambda r: str(r[0])),
        'commune': None if g is None else {
            'option': g['option'], 'kg_jour': t(g['kg_jour']), 'kg_jour_min': t(g['kg_jour_min']), 'kg_jour_max': t(g['kg_jour_max']),
            'etablissements': g['etablissements'], 'comptes': g['comptes'], 'non_comptes_sans_echelle': g['non_comptes_sans_echelle'],
            'non_comptes_autre_unite': g['non_comptes_autre_unite'], 'a_verifier_non_comptes': g['a_verifier_non_comptes'],
            'proxy': None if g['proxy'] is None else {
                'kg_jour': t(g['proxy']['kg_jour']), 't_periode': t(g['proxy']['t_periode']), 'jours': g['proxy']['jours'],
                'menager_kg': t(g['proxy']['menager_kg']), 'part_pct': t(g['proxy']['part_pct']), 'population': t(g['proxy']['population']),
                'jours_en_saison': g['proxy']['jours_en_saison']}}},
    'manquements': None if d['manquements'] is None else sorted([[m['mois'], m['type'], m['nombre'], m['leves'], m['classes']]
                                                                 for m in d['manquements']]),
    'manquements_annules': d['manquements_annules'],
    'levees_registre_tenu': d['levees_registre_tenu'],
    'levees_jusqu_au': d['levees_jusqu_au'],
    'conventions_en_vigueur': d['conventions_en_vigueur'],
}
json.dump(sortie, sys.stdout, ensure_ascii=False, sort_keys=True)
PY
section() { # fichier-normalisé section — la section en JSON trié
  python3 -c "import json,sys;print(json.dumps(json.load(open(sys.argv[1]))[sys.argv[2]], ensure_ascii=False, sort_keys=True))" "$1" "$2"
}
attendu() { # commune période section [fichier du témoin]
  python3 -c "import json,sys;print(json.dumps(json.load(open(sys.argv[1]))['communes'][sys.argv[2]]['periodes'][sys.argv[3]][sys.argv[4]], ensure_ascii=False, sort_keys=True))" \
    "${4:-$T/attendus.json}" "$1" "$2" "$3"
}
SECTIONS="etablissements conventionnement levees levees_registre_tenu levees_jusqu_au conventions_en_vigueur tonnage gisement manquements manquements_annules"
periode_de() { # commune nom — la période du témoin (AAAA ou AAAA-MM)
  python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['communes'][sys.argv[2]]['periodes'][sys.argv[3]]['periode'])" "$T/attendus.json" "$1" "$2"
}
jeton_de() { case "$1" in A) echo "$T_A" ;; B) echo "$T_B" ;; C) echo "$T_C" ;; D) echo "$T_D" ;; E) echo "$T_E" ;; F) echo "$T_F" ;; esac; }
id_de() { case "$1" in A) echo "$A" ;; B) echo "$B" ;; C) echo "$C" ;; D) echo "$D" ;; E) echo "$E" ;; F) echo "$F" ;; esac; }
comparer() { # commune [fichier du témoin] [suffixe] — chaque période du jeu, chaque section, contre le témoin
  for nom in $(python3 -c "import json;print(' '.join(json.load(open('$JEU', encoding='utf-8'))['periodes']['$1']))"); do
    P=$(periode_de "$1" "$nom")
    code=$(tableau "$(id_de "$1")" "$P" "$(jeton_de "$1")")
    python3 "$T/normaliser.py" "$T/r.json" "$T/ids.json" > "$T/n_${1}_$nom${3:-}.json" 2>"$T/erreur.txt" || echo '{}' > "$T/n_${1}_$nom${3:-}.json"
    chk "$1${3:-}, $P ($nom) : le tableau se lit (200), daté du jour de référence du témoin" "200|$(attendu "$1" "$nom" date_reference "${2:-}")" \
      "$code|$(section "$T/n_${1}_$nom${3:-}.json" date_reference 2>/dev/null)"
    for s in $SECTIONS; do
      chk "$1${3:-}, $P : $s, comme le témoin" "$(attendu "$1" "$nom" "$s" "${2:-}")" "$(section "$T/n_${1}_$nom${3:-}.json" "$s" 2>/dev/null)"
    done
  done
}
# E se compare plus loin : avant puis après sa première levée.
for commune in A B C D F; do comparer "$commune"; done

# Quelques cas du jeu, nommés : le témoin les couvre déjà, ils se lisent ici en clair.
ligne() { # fichier convention — la ligne de levées de cette convention (une seule : le mois de la période)
  python3 -c "import json,sys;r=[l for l in json.load(open(sys.argv[1]))['levees'] if l[0] == sys.argv[2]];print('|'.join(str(x) for x in r[0][7:]) if len(r) == 1 else 'lignes:' + str(len(r)))" "$T/$1" "$2"
}
chk "le mois de quatre lundis, une levée par semaine : quatre semaines jugées, quatre levées, « conforme » (le prorata du mois n'en décide pas)" \
  "4|$(python3 -c "import json;print([l for l in json.load(open('$T/attendus.json'))['communes']['A']['periodes']['M4L']['levees'] if l[0]=='hebdo'][0][8])")|4|conforme" \
  "$(ligne n_A_M4L.json hebdo)"
chk "le mois qui commence un samedi, cinq levées du lundi au vendredi : « conforme », sans semaine à cheval jugée deux fois" "conforme" \
  "$(ligne n_A_MSAM.json lv | cut -d'|' -f4)"
chk "le constat levé après la fin de son mois : compté, pas « levé », dans ce mois-là" "1|0|0" \
  "$(python3 -c "import json;print('|'.join(str(x) for x in [m for m in json.load(open('$T/n_A_K.json'))['manquements'] if m[1] == 'depot_hors_conteneur'][0][2:]))")"
chk "D : un constat d'avant la période seul → [] et 0 annulé ; un constat annulé seul → [] et 1 ; B, sans constat : null et null" "[]|0|[]|1|None|None" \
  "$(python3 -c "import json;a=json.load(open('$T/n_D_PREC.json'));b=json.load(open('$T/n_D_MOIS.json'));c=json.load(open('$T/n_B_MOIS.json'));print('|'.join(str(x) for x in [a['manquements'], a['manquements_annules'], b['manquements'], b['manquements_annules'], c['manquements'], c['manquements_annules']]))")"
chk "le mois précédent : l'atelier fermé aujourd'hui y est recensé, « fermé depuis »" 1 \
  "$(python3 -c "import json;print(json.load(open('$T/n_A_PREC.json'))['etablissements']['fermes_depuis'])")"
chk "B : aucune convention, aucune levée → total du tonnage null, raison « aucune levée »" "None|aucune_levee" \
  "$(python3 -c "import json;t=json.load(open('$T/n_B_MOIS.json'))['tonnage'];print(f\"{t['total_kg_min']}|{t['raison']}\")")"
chk "A, ce mois : une levée sans densité (le restaurant) → total null, « données manquantes », et la convention le dit" "None|donnees_manquantes|1" \
  "$(python3 -c "import json;t=json.load(open('$T/n_A_MOIS.json'))['tonnage'];print(f\"{t['total_kg_min']}|{t['raison']}|{[c for c in t['conventions'] if c[0]=='resto'][0][3]}\")")"
chk "D, ce mois : la convention qui commence aujourd'hui n'a aucune ligne de levées (elles s'arrêtent à la veille), mais elle est en vigueur et au tonnage — l'écran ne peut pas dire « aucune convention »" \
  "[]|1|1" \
  "$(python3 -c "import json;d=json.load(open('$T/n_D_MOIS.json'));print('|'.join(str(x) for x in [d['levees'], d['conventions_en_vigueur'], sum(1 for c in d['tonnage']['conventions'] if c[0] == 'hotj')]))")"
chk "D, le mois précédent : aucune convention en vigueur, aucune ligne de levées" "[]|0" \
  "$(python3 -c "import json;d=json.load(open('$T/n_D_PREC.json'));print(f\"{d['levees']}|{d['conventions_en_vigueur']}\")")"
# Le tableau des levées s'arrête à la veille, le tonnage à la date de référence : le jour
# où s'arrête le tableau est rendu (levees_jusqu_au), et se compare ici à la base.
chk "levees_jusqu_au : la veille pour le mois en cours, le dernier jour du mois pour le mois précédent (A)" \
  "$(sql "SELECT app.jour_tunis() - 1")|$(sql "SELECT DATE '$M0' - 1")" \
  "$(section "$T/n_A_MOIS.json" levees_jusqu_au | tr -d '"')|$(section "$T/n_A_PREC.json" levees_jusqu_au | tr -d '"')"
chk "D, ce mois : sa seule levée, validée et datée d'aujourd'hui, est comptée au tonnage, mais ni au tableau des levées ni au registre du mois (non tenu à la veille)" \
  "False|$(sql "SELECT app.jour_tunis() - 1")|1|[]" \
  "$(python3 -c "import json;d=json.load(open('$T/n_D_MOIS.json'));print('|'.join(str(x) for x in [d['levees_registre_tenu'], d['levees_jusqu_au'], d['tonnage']['levees_total'], d['levees']]))")"
# L'écart entre le tonnage et les réalisées, toutes conventions de A, est fait des seules
# levées validées du jour : le 1er du mois (tableau vide) comme un autre jour.
chk "A, ce mois : la levée validée datée d'aujourd'hui (le restaurant) est comptée au tonnage, pas dans les réalisées — l'écart des deux est exactement les levées validées du jour" \
  "1|1" \
  "$(sql "SELECT count(*) FROM levees WHERE commune_id = '$A' AND statut = 'validee' AND date_levee = app.jour_tunis()")|$(python3 -c "import json;d=json.load(open('$T/n_A_MOIS.json'));print(sum(c[1] for c in d['tonnage']['conventions']) - sum(l[3] for l in d['levees']))")"

echo
echo "3 bis. Le registre des levées : non tenu, puis tenu (commune E)"
# E a deux conventions signées, desservies depuis neuf semaines, et personne n'y a jamais
# saisi une levée : leurs prévues se comptent, leurs réalisées sont « non renseignées ».
avis_de() { # commune (lettre) fichier de sortie — ses avis des domaines conventions et levées, ramenés aux clés du jeu
  appel GET "/communes/$(id_de "$1")/coherence" "$(jeton_de "$1")" >/dev/null
  python3 - "$T/r.json" "$T/ids.json" > "$2" <<'PY'
import json, sys
avis = json.load(open(sys.argv[1], encoding='utf-8'))
ids = json.load(open(sys.argv[2], encoding='utf-8'))
nom_vers_cle = {f'TEST {k} du tableau': k for k in ids['etabs']}
id_vers_cle = {v: k for k, v in list(ids['etabs'].items()) + list(ids['conventions'].items())}
json.dump(sorted([[a['gravite'], a['domaine'], nom_vers_cle.get(a['sujet'], a['sujet']), id_vers_cle.get(a['sujet_id'], a['sujet_id']), a['constat']]
                  for a in avis if a['domaine'] in ('conventions', 'levees')]), sys.stdout, ensure_ascii=False, sort_keys=True)
PY
}
avis_e() { avis_de E "$1"; }
avis_attendus() { # commune (lettre) [fichier du témoin]
  python3 -c "import json,sys;print(json.dumps(json.load(open(sys.argv[1]))['communes'][sys.argv[2]]['avis'], ensure_ascii=False, sort_keys=True))" "${2:-$T/attendus.json}" "$1"
}
avis_attendus_e() { avis_attendus E "$1"; }
comparer E "$T/attendus_avant.json" _avant
chk "E, avant toute levée : le témoin attend un registre non tenu, des prévues, des réalisées null (le cas est bâti, pas espéré)" "False|2|1" \
  "$(python3 -c "import json;p=json.load(open('$T/attendus_avant.json'))['communes']['E']['periodes']['PREC'];l=p['levees'];print(f\"{p['levees_registre_tenu']}|{len(l)}|{int(all(x[2] is not None and x[3] is None for x in l))}\")")"
chk "E, le mois précédent, registre non tenu : prévues rendues, réalisées, écart, réalisées des semaines et verdict null — jamais 0 ni « en dessous »" \
  "False|2|2|0" \
  "$(python3 -c "import json;d=json.load(open('$T/n_E_PREC_avant.json'));l=d['levees'];print('|'.join(str(x) for x in [d['levees_registre_tenu'], sum(1 for x in l if x[2] is not None and float(x[2]) > 0), sum(1 for x in l if x[3] is None and x[4] is None and x[9] is None and x[10] is None), sum(1 for x in l if x[3] == 0 or x[10] == 'en_dessous')]))")"
avis_e "$T/avis_e_avant.json"
chk "E, registre non tenu : les avis des assimilés sont ceux du témoin — aucun avis de fréquence" "$(avis_attendus_e "$T/attendus_avant.json")" "$(cat "$T/avis_e_avant.json")"
chk "… et l'avis de fréquence ne part pour aucune de ses deux conventions (la base, sans contexte de l'API)" "0" \
  "$(vu admin_commune "$ID_E" "$E" "(SELECT count(*) FROM app.incoherences_assimiles('$E') WHERE domaine = 'levees')::text")"

# Une seule levée saisie, puis annulée (erreur de saisie) : la commune tient son registre.
# Saisie au portail par le directeur de E, par la fonction que la route emploie, annulée par
# la sienne ; elle ne compte jamais comme réalisée.
LEV_E=$(python3 -c "
import json, uuid, datetime as dt
a = json.load(open('$T/attendus.json'))['ancres']
ids = json.load(open('$T/ids.json'))
j = json.load(open('$JEU', encoding='utf-8'))
c = [x for x in j['conventions'] if x.get('annulees')][0]
lignes = []
for n, p in enumerate(c['annulees'], 1):
    base, _, dec = p['jour'].partition('-')
    jour = dt.date.fromisoformat(a[base]) - dt.timedelta(days=int(dec or 0))
    lignes.append({'n': n, 'commerce': ids['etabs'][c['etab']], 'flux': p['flux'], 'jour': jour.isoformat(), 'voyage': 1,
                   'circuit': ids['circuits']['E'], 'cle': str(uuid.uuid4())})
print(json.dumps(lignes))")
$PSQL -v ON_ERROR_STOP=1 -c "BEGIN;
  SELECT set_config('app.role', 'admin_commune', true), set_config('app.user_id', '$ID_E', true), set_config('app.commune_id', '$E', true);
  SET LOCAL ROLE siipi_app;
  DO \$\$
  DECLARE v uuid;
  BEGIN
    FOR v IN SELECT id FROM app.enregistrer_levees('$E', 'portail', '$LEV_E'::jsonb) LOOP
      PERFORM app.annuler_levee(v, 'TEST erreur de saisie du tableau');
    END LOOP;
  END
  \$\$;
  COMMIT;" >/dev/null 2>"$T/erreur_levee_e.txt"
chk "E : une levée saisie puis annulée, aucune validée ni proposée" "1|0" \
  "$(sql "SELECT count(*) FROM levees WHERE commune_id = '$E' AND statut = 'annulee'")|$(sql "SELECT count(*) FROM levees WHERE commune_id = '$E' AND statut <> 'annulee'")"
comparer E
chk "E, le mois précédent, registre tenu par cette seule levée annulée : 0 réalisée, écart négatif, « en dessous », pour les deux conventions" \
  "True|2|2" \
  "$(python3 -c "import json;d=json.load(open('$T/n_E_PREC.json'));l=d['levees'];print('|'.join(str(x) for x in [d['levees_registre_tenu'], sum(1 for x in l if x[3] == 0 and float(x[4]) < 0), sum(1 for x in l if x[10] == 'en_dessous')]))")"
avis_e "$T/avis_e.json"
chk "E, registre tenu : les avis des assimilés sont ceux du témoin" "$(avis_attendus_e "$T/attendus.json")" "$(cat "$T/avis_e.json")"
chk "… un avis de fréquence pour chacune des deux conventions sans levée, « 0 levée(s) validée(s) »" "2|2" \
  "$(python3 -c "import json;a=json.load(open('$T/avis_e.json'));print(f\"{sum(1 for x in a if x[1] == 'levees' and x[3] in ('e1', 'e2'))}|{sum(1 for x in a if x[1] == 'levees' and x[4].startswith('0 levée(s) validée(s)'))}\")")"

echo
echo "3 ter. Le registre des levées mois par mois, semaine par semaine (commune F)"
# F a deux conventions desservies depuis L0-63 (un lundi), à 1 et 2 levées par semaine, et
# sa toute première levée à L0-10 (un vendredi). Le mois de L0-63 finit au plus tard à
# L0-33 : il est toujours entièrement d'avant la première levée, et il a toujours une
# semaine complète. Jugé une fois pour toute la période, le registre (tenu à la veille) y
# rendait « 0 réalisée, en dessous » ; demandé seul, le même mois rendait null. La période
# longue (L0-63 à aujourd'hui) se lit en base, l'API ne prenant que mois et années.
F_DEBUT=$(python3 -c "import json;print(json.load(open('$T/attendus.json'))['communes']['F']['periodes']['LONGUE']['debut'])")
F_FIN=$(python3 -c "import json;print(json.load(open('$T/attendus.json'))['communes']['F']['periodes']['LONGUE']['fin'])")
chk "la période longue de F va du lundi L0-63 à aujourd'hui (le témoin et la base comptent les mêmes jours)" \
  "$(sql "SELECT app.jour_tunis() - (extract(isodow FROM app.jour_tunis())::int - 1) - 63")|$JOUR|1" \
  "$F_DEBUT|$F_FIN|$(sql "SELECT extract(isodow FROM DATE '$F_DEBUT')")"
cat > "$T/lignes.py" <<'PY'
import json, sys
from decimal import Decimal
ids = json.load(open(sys.argv[1], encoding='utf-8'))
cle_cv = {v: k for k, v in ids['conventions'].items()}
t = lambda x: None if x is None else format(Decimal(str(x)).normalize(), 'f')
lignes = json.loads(sys.stdin.read())
print(json.dumps(sorted([[cle_cv[l['convention_id']], l['mois'], t(l['prevues']), l['realisees'], t(l['ecart']), l['jours_ferme'],
                          l['jours_sans_desserte'], l['semaines_jugees'], t(l['prevues_semaines']), l['realisees_semaines'], l['verdict']]
                         for l in lignes]), ensure_ascii=False, sort_keys=True))
PY
LONGUE_F=$(vu admin_commune "$ID_F" "$F" "(SELECT COALESCE(jsonb_agg(to_jsonb(l)), '[]'::jsonb)::text
             FROM app.levees_prevues_realisees('$F', DATE '$F_DEBUT', DATE '$F_FIN') l)" | python3 "$T/lignes.py" "$T/ids.json")
chk "F, de L0-63 à aujourd'hui (en base) : chaque ligne de levées, comme le témoin" "$(attendu F LONGUE levees)" "$LONGUE_F"
chk "… le drapeau de la période tenu, jugé à la veille, comme le témoin" \
  "$(attendu F LONGUE levees_registre_tenu | tr 'TF' 'tf')|$(attendu F LONGUE levees_jusqu_au | tr -d '"')" \
  "$(vu admin_commune "$ID_F" "$F" "(SELECT registre_tenu || '|' || date_reference FROM app.etat_levees('$F', DATE '$F_DEBUT', DATE '$F_FIN'))")"
chk "… chaque ligne est celle que rend son mois demandé seul, toutes colonnes ($(python3 -c "import json;print(len(json.load(open('$T/attendus.json'))['communes']['F']['periodes']['LONGUE']['levees']))") lignes au témoin)" \
  "$(python3 -c "import json;n=len(json.load(open('$T/attendus.json'))['communes']['F']['periodes']['LONGUE']['levees']);print(f'{n}|{n}')")" \
  "$(vu admin_commune "$ID_F" "$F" "(SELECT count(*) FILTER (WHERE to_jsonb(l) = to_jsonb(m)) || '|' || count(*)
       FROM app.levees_prevues_realisees('$F', DATE '$F_DEBUT', DATE '$F_FIN') l
       LEFT JOIN LATERAL (SELECT x.* FROM app.levees_prevues_realisees('$F', to_date(l.mois, 'YYYY-MM'),
                                           (to_date(l.mois, 'YYYY-MM') + interval '1 month')::date - 1) x
                           WHERE x.convention_id = l.convention_id AND x.mois = l.mois) m ON true)")"
chk "… au moins un mois non renseigné (réalisées, écart, réalisées des semaines, verdict null), au moins un mois aux réalisées comptées, sous un drapeau de période tenu" \
  "1|1|true" \
  "$(vu admin_commune "$ID_F" "$F" "(SELECT (count(*) FILTER (WHERE l.realisees IS NULL AND l.ecart IS NULL AND l.realisees_semaines IS NULL AND l.verdict IS NULL) > 0)::int
         || '|' || (count(*) FILTER (WHERE l.realisees IS NOT NULL) > 0)::int
         || '|' || (SELECT registre_tenu FROM app.etat_levees('$F', DATE '$F_DEBUT', DATE '$F_FIN'))
       FROM app.levees_prevues_realisees('$F', DATE '$F_DEBUT', DATE '$F_FIN') l)")"
MOIS_F0=$(sql "SELECT to_char(DATE '$F_DEBUT', 'YYYY-MM')")
chk "… le mois de L0-63, d'avant la première levée : des prévues, mais ni réalisées, ni écart, ni semaine jugée, ni verdict — jamais « 0 réalisée, en dessous » (f1, f2)" \
  "f1:1,null,null,0,null|f2:1,null,null,0,null" \
  "$(vu admin_commune "$ID_F" "$F" "(SELECT string_agg(CASE WHEN l.convention_id = '$(idde conventions f1)' THEN 'f1' ELSE 'f2' END || ':'
             || (l.prevues > 0)::int || ',' || COALESCE(l.realisees::text, 'null') || ',' || COALESCE(l.ecart::text, 'null') || ','
             || l.semaines_jugees || ',' || COALESCE(l.verdict, 'null'), '|' ORDER BY l.etablissement)
       FROM app.levees_prevues_realisees('$F', DATE '$F_DEBUT', DATE '$F_FIN') l WHERE l.mois = '$MOIS_F0')")"
# L'avis de fréquence juge ses propres semaines, avec la même règle : parmi les quatre
# dernières (lundis L0-28, L0-21, L0-14, L0-7), seule celle de L0-7 a un registre tenu dès
# son lundi (la première levée est le vendredi L0-10). f2 y a ses deux levées : aucun
# avis ; f1 n'en a aucune pour une prévue. Juger le registre au seul dimanche de la
# dernière semaine rendait « 3 … sur 4 …, pour 8 » et « 0 … sur 4 …, pour 4 ».
avis_de F "$T/avis_f.json"
chk "F : les avis des assimilés sont ceux du témoin" "$(avis_attendus F)" "$(cat "$T/avis_f.json")"
chk "… f2, deux levées sur la seule semaine jugée : aucun avis ; f1 : « 0 levée(s) validée(s) sur 1 semaine(s) complète(s), pour 1 prévue(s) par la convention. »" \
  "0|0 levée(s) validée(s) sur 1 semaine(s) complète(s), pour 1 prévue(s) par la convention." \
  "$(python3 -c "import json;a=json.load(open('$T/avis_f.json'));print(str(sum(1 for x in a if x[3] == 'f2')) + '|' + '#'.join(x[4] for x in a if x[3] == 'f1' and x[1] == 'levees'))")"

echo
echo "4. M2-2 réparti : la somme des catégories est l'indicateur"
m22() { # début fin — « cible|valeur » de M2-2 pour A
  sql "SELECT (detail->>'cible') || '|' || valeur FROM app._mesures_kpi_auto_periode_base(DATE '$1', LEAST(DATE '$2', app.jour_tunis()), ARRAY['$A']) WHERE code = 'M2-2'"
}
somme() { python3 -c "import json;c=json.load(open('$T/$1'))['conventionnement'];print(f\"{sum(x[1] for x in c)}|{sum(x[2] for x in c)}\")"; }
chk "l'année : Σ cible | Σ conventionnés = la cible et la valeur de M2-2" "$(somme "n_A_ANNEE.json")" "$(m22 "$ANNEE-01-01" "$ANNEE-12-31")"
chk "le mois : de même" "$(somme "n_A_MOIS.json")" "$(m22 "$(ancre M0)" "$(python3 -c "import calendar,datetime as d;x=d.date.fromisoformat('$(ancre M0)');print(x.replace(day=calendar.monthrange(x.year,x.month)[1]))")")"
# Les deux fenêtres lues en UNE requête, comparées en texte : une ligne « bureau » absente
# ou une erreur donne une chaîne vide, que chk compte en échec — jamais une arithmétique
# de bash qui, sur une valeur vide, sauterait le contrôle sans le compter. Le nombre
# attendu vient du témoin : une autre convention du jeu peut finir dans la même fenêtre.
bureaux_fenetres() { # les bureaux sous convention (M2-2) de A, de J-45 à J puis de J-39 à J
  vu admin_commune "$ID_A" "$A" "(SELECT a.conventionnes || '|' || b.conventionnes
     FROM app.conventionnement_par_categorie('$A', app.jour_tunis() - 45, app.jour_tunis()) a,
          app.conventionnement_par_categorie('$A', app.jour_tunis() - 39, app.jour_tunis()) b
    WHERE a.categorie = 'bureau' AND b.categorie = 'bureau')"
}
exp1_fenetres() { # la convention échue il y a 40 jours : comptée de J-45 à J, puis de J-39 à J
  vu admin_commune "$ID_A" "$A" "(SELECT count(*) FILTER (WHERE cv.date_fin >= app.jour_tunis() - 45) || '|' || count(*) FILTER (WHERE cv.date_fin >= app.jour_tunis() - 39)
     FROM conventions_comptees cv WHERE cv.commerce_id = '$(idde etabs bur_exp1)' AND cv.deleted_at IS NULL AND cv.date_debut <= app.jour_tunis())"
}
chk "M2-2 réparti, bureaux de A sur [J-45, J] puis [J-39, J] : comme le témoin" \
  "$(python3 -c "import json;b=json.load(open('$T/attendus.json'))['bureaux_a'];print(f\"{b['45']}|{b['39']}\")")" "$(bureaux_fenetres)"
chk "la convention échue il y a 40 jours recoupe [J-45, J] et pas [J-39, J] ; elle ne couvre pas aujourd'hui ; elle y est « expirée »" "1|0|0|1" \
  "$(exp1_fenetres)|$(vu admin_commune "$ID_A" "$A" "(SELECT count(*) FROM conventions_comptees cv WHERE cv.commerce_id = '$(idde etabs bur_exp1)' AND cv.deleted_at IS NULL AND cv.date_fin >= app.jour_tunis())::text")|$(vu admin_commune "$ID_A" "$A" "(SELECT count(*) FROM conventions_commerciales cv WHERE cv.commerce_id = '$(idde etabs bur_exp1)' AND cv.statut = 'signee' AND cv.date_fin < app.jour_tunis())::text")"

echo
echo "5. La FNCT lit le même tableau ; le gisement nomme son option"
tableau "$A" "$MOIS" "$T_A" >/dev/null; cp "$T/r.json" "$T/directeur.json"
chk "la FNCT lit le tableau de A (200), mot pour mot celui du directeur" "200|1" \
  "$(tableau "$A" "$MOIS" "$T_FNCT")|$(python3 -c "import json;print(int(json.load(open('$T/r.json')) == json.load(open('$T/directeur.json'))))")"
chk "A, ce mois : le gisement de la commune est le proxy (option 1), jamais additionné à la somme partielle des catégories échantillonnées" "proxy|1|1" \
  "$(val "d['gisement']['commune']['option']")|$(val "int(d['gisement']['commune']['kg_jour'] == d['gisement']['commune']['proxy']['kg_jour'])")|$(val "int(any(c['option'] == 'echantillonnage' and c['partielle'] for c in d['gisement']['categories']))")"
chk "A, ce mois : le café garde le ratio de la campagne A (la campagne B est sous le seuil), la supérette prend celui de la campagne B" "CA|CB" \
  "$(python3 -c "import json;i={v:k for k,v in json.load(open('$T/ids.json'))['campagnes'].items()};c={x['categorie']:x for x in json.load(open('$T/r.json'))['gisement']['categories']};print(i[c['cafe']['unites'][0]['campagne']['id']]+'|'+i[c['superette']['unites'][0]['campagne']['id']])")"
tableau "$A" "$(periode_de A PREC)" "$T_A" >/dev/null
chk "A, le mois précédent : les campagnes closes aujourd'hui ne sont pas retenues, aucune catégorie n'est échantillonnée" 0 \
  "$(val "sum(1 for c in d['gisement']['categories'] if c['option'])")"
tableau "$D" "$MOIS" "$T_D" >/dev/null
chk "D, ce mois : toutes ses catégories échantillonnées, le gisement retenu est l'option 3 en fourchette, le « à vérifier » non compté, le proxy rendu à part" \
  "echantillonnage|1|1|1" \
  "$(val "d['gisement']['commune']['option']")|$(val "int(d['gisement']['commune']['kg_jour_min'] < d['gisement']['commune']['kg_jour'] < d['gisement']['commune']['kg_jour_max'])")|$(val "d['gisement']['commune']['a_verifier_non_comptes']")|$(val "int(d['gisement']['commune']['proxy'] is not None and d['gisement']['commune']['proxy']['kg_jour'] != d['gisement']['commune']['kg_jour'])")"
tableau "$B" "$MOIS" "$T_B" >/dev/null
chk "B, sans établissement ni production : la ligne de la commune existe, sans option ni valeur (non renseigné)" "None|None|None|[]" \
  "$(val "d['gisement']['commune']['option']")|$(val "d['gisement']['commune']['kg_jour']")|$(val "d['gisement']['commune']['proxy']")|$(val "d['gisement']['categories']")"
tableau "$C" "$MOIS" "$T_C" >/dev/null
chk "C, sans établissement, avec production : le proxy, aucune ligne de catégorie, aucun en-tête" "proxy|[]|None" \
  "$(val "d['gisement']['commune']['option']")|$(val "d['gisement']['categories']")|$(val "d['etablissements']")"
chk "rien n'est classé : aucune réponse ne porte de rang" 0 "$(grep -c '"rang"' "$T/directeur.json")"

echo
echo "6. Le proxy sans part en vigueur, et une part future (transactions annulées)"
PROXY_A=$(vu admin_commune "$ID_A" "$A" "(SELECT COALESCE(option, 'nul') || '|' || COALESCE(kg_jour::text, 'nul') FROM app.gisement_assimiles('$A', DATE '$(ancre M0)', app.jour_tunis()) WHERE niveau = 'commune')")
sans_part() { # instruction — le proxy de A après elle, dans la même transaction, annulée
  $PSQL -c "BEGIN;
            $1;
            SELECT set_config('app.role', 'admin_commune', true), set_config('app.user_id', '$ID_A', true), set_config('app.commune_id', '$A', true);
            SET LOCAL ROLE siipi_app;
            SELECT 'vu:' || COALESCE(option, 'nul') || '|' || COALESCE(kg_jour::text, 'nul') || '|' || COALESCE(proxy_kg_jour::text, 'nul')
              FROM app.gisement_assimiles('$A', DATE '$(ancre M0)', app.jour_tunis()) WHERE niveau = 'commune';
            ROLLBACK;" 2>&1 | grep -oE '^vu:.*' | cut -d: -f2-
}
chk "avec la part en vigueur, A rend le proxy" "proxy|$(python3 -c "import json;print(json.load(open('$T/attendus.json'))['communes']['A']['periodes']['MOIS']['gisement']['commune']['kg_jour'])")" \
  "$(echo "$PROXY_A" | sed -E 's/\.0+$//; s/(\.[0-9]*[1-9])0+$/\1/')"
chk "la part retirée (par la voie normale, dans la transaction) : la ligne de la commune existe, sans option ni valeur, sans proxy" "nul|nul|nul" \
  "$(sans_part "UPDATE valeurs_parametres_nationaux SET retire_le = now(), motif_retrait = 'TEST transaction annulee' WHERE code = 'part_assimiles_proxy' AND retire_le IS NULL")"
chk "une part datée de demain n'est pas lue aujourd'hui : le proxy reste celui de la part en vigueur" "$PROXY_A|$PROXY_A" \
  "$(sans_part "INSERT INTO valeurs_parametres_nationaux (code, date_effet, valeur_nombre, provisoire, reference) VALUES ('part_assimiles_proxy', app.jour_tunis() + 1, 50, true, 'TEST part future')" | cut -d'|' -f1,2)|$PROXY_A"
chk "rien n'a été retiré ni ajouté : la part en vigueur est toujours celle du départ ($PART)" "$PART" "$(sql "SELECT valeur_nombre FROM app.parametre_national('part_assimiles_proxy', app.jour_tunis())")"
# Chaque période lit la part en vigueur à SA date de référence : la valeur que la campagne
# a datée du 1er du mois pour le mois en cours et l'année, la précédente pour le mois
# d'avant (s'il n'y en a aucune, pas de proxy). Lu dans les réponses de l'API, comparé aux
# valeurs posées et lues en base, pas au témoin.
part_lue() { python3 -c "import json,sys;from decimal import Decimal as D;p=json.load(open(sys.argv[1]))['gisement']['commune']['proxy'];print('aucune' if p is None else format(D(str(p['part_pct'])).normalize(), 'f'))" "$T/$1"; }
tableau "$A" "$ANNEE" "$T_A" >/dev/null; cp "$T/r.json" "$T/r_annee.json"
tableau "$A" "$MOIS" "$T_A" >/dev/null; cp "$T/r.json" "$T/r_mois.json"
tableau "$A" "$(periode_de A PREC)" "$T_A" >/dev/null; cp "$T/r.json" "$T/r_prec.json"
chk "A : le mois en cours et l'année lisent la part datée du 1er du mois ($PART_TEST), le mois précédent celle qui valait la veille (${PART_VEILLE:-aucune})" \
  "$(python3 -c "import sys;from decimal import Decimal as D;f=lambda x: 'aucune' if x == '' else format(D(x).normalize(), 'f');print(f(sys.argv[1]) + '|' + f(sys.argv[1]) + '|' + f(sys.argv[2]))" "$PART_TEST" "$PART_VEILLE")" \
  "$(part_lue r_mois.json)|$(part_lue r_annee.json)|$(part_lue r_prec.json)"

echo
echo "7. Minuit à Tunis, sous trois fuseaux de session"
PREC_DEBUT=$(ancre MPREC); PREC_FIN=$(sql "SELECT DATE '$(ancre M0)' - 1")
lecture() { # fuseau — l'en-tête, le gisement et les manquements de A, mois précédent puis ce mois, sous ce fuseau
  vu admin_commune "$ID_A" "$A" "(SELECT md5(string_agg(x, '#' ORDER BY x)) FROM (
      SELECT row_to_json(e)::text AS x FROM app.etablissements_assimiles('$A', DATE '$PREC_DEBUT', DATE '$PREC_FIN') e
      UNION ALL SELECT row_to_json(g)::text FROM app.gisement_assimiles('$A', DATE '$PREC_DEBUT', DATE '$PREC_FIN') g
      UNION ALL SELECT row_to_json(g)::text FROM app.gisement_assimiles('$A', DATE '$(ancre M0)', app.jour_tunis()) g
      UNION ALL SELECT row_to_json(m)::text FROM app.manquements_par_mois('$A', DATE '$(ancre Y)', app.jour_tunis()) m) t)" "$1"
}
lecture_e() { # fuseau — le gisement de E, mois précédent puis ce mois (clôtures de part et d'autre de minuit)
  vu admin_commune "$ID_E" "$E" "(SELECT md5(string_agg(x, '#' ORDER BY x)) FROM (
      SELECT row_to_json(g)::text AS x FROM app.gisement_assimiles('$E', DATE '$PREC_DEBUT', DATE '$PREC_FIN') g
      UNION ALL SELECT row_to_json(g)::text FROM app.gisement_assimiles('$E', DATE '$(ancre M0)', app.jour_tunis()) g) t)" "$1"
}
REF_TZ=$(lecture UTC)
chk "Etc/GMT+12 et Etc/GMT-14 lisent exactement ce que lit UTC (inscriptions et clôtures au jour de Tunis)" "$REF_TZ|$REF_TZ|1" \
  "$(lecture Etc/GMT+12)|$(lecture Etc/GMT-14)|$([ -n "$REF_TZ" ] && echo 1)"
inscrits_prec() { vu admin_commune "$ID_A" "$A" "(SELECT inscrits::text FROM app.etablissements_assimiles('$A', DATE '$PREC_DEBUT', DATE '$PREC_FIN'))" "$1"; }
# Le témoin compte le mois précédent ; le jeu y inscrit tout A sauf l'établissement de 0 h 30
# (le nombre se calcule en Python sur le jeu, jamais en bash sur une valeur lue en base).
chk "le témoin attend, le mois précédent, tous les établissements de A sauf celui inscrit à 0 h 30 le 1er" \
  "$(python3 -c "print(int('$N_A') - 1)")" \
  "$(python3 -c "import json;print(json.load(open('$T/attendus.json'))['communes']['A']['periodes']['PREC']['etablissements']['inscrits'])")"
INSCRITS_PREC=$(python3 -c "import json;print(json.load(open('$T/attendus.json'))['communes']['A']['periodes']['PREC']['etablissements']['inscrits'])")
chk "le mois précédent compte l'établissement inscrit à 23 h 30 son dernier jour, pas celui de 0 h 30 le lendemain, sous les trois fuseaux" \
  "$INSCRITS_PREC|$INSCRITS_PREC|$INSCRITS_PREC" \
  "$(inscrits_prec UTC)|$(inscrits_prec Etc/GMT+12)|$(inscrits_prec Etc/GMT-14)"
# Les clôtures de E, posées de part et d'autre de minuit à Tunis (voir la construction).
chk "E : les deux campagnes sont closes à 23 h 30 le dernier jour du mois précédent et à 0 h 30 le 1er, heure de Tunis" \
  "$PREC_FIN 23:30:00|$(ancre M0) 00:30:00" \
  "$(sql "SELECT (close_le AT TIME ZONE 'Africa/Tunis')::text FROM campagnes_pesee WHERE id = '$(idde campagnes CE1)'" | sed 's/^\(..........\)/\1 /')|$(sql "SELECT (close_le AT TIME ZONE 'Africa/Tunis')::text FROM campagnes_pesee WHERE id = '$(idde campagnes CE2)'" | sed 's/^\(..........\)/\1 /')"
retenue_e() { # fuseau début fin — la campagne retenue pour les restaurants de E, et sa date de clôture
  vu admin_commune "$ID_E" "$E" "(SELECT campagne_id || '|' || campagne_close_le FROM app.gisement_assimiles('$E', DATE '$2', DATE '$3')
     WHERE niveau = 'unite' AND categorie = 'restaurant')" "$1"
}
CE1=$(idde campagnes CE1); CE2=$(idde campagnes CE2)
chk "E, le mois précédent : la campagne close à 23 h 30 son dernier jour est retenue, jamais celle de 0 h 30 le lendemain — sous UTC, Etc/GMT+12 et Etc/GMT-14" \
  "$CE1|$PREC_FIN#$CE1|$PREC_FIN#$CE1|$PREC_FIN" \
  "$(retenue_e UTC "$PREC_DEBUT" "$PREC_FIN")#$(retenue_e Etc/GMT+12 "$PREC_DEBUT" "$PREC_FIN")#$(retenue_e Etc/GMT-14 "$PREC_DEBUT" "$PREC_FIN")"
chk "E, ce mois : la campagne close à 0 h 30 le 1er est retenue, datée du 1er — sous les trois fuseaux" \
  "$CE2|$(ancre M0)#$CE2|$(ancre M0)#$CE2|$(ancre M0)" \
  "$(retenue_e UTC "$(ancre M0)" "$JOUR")#$(retenue_e Etc/GMT+12 "$(ancre M0)" "$JOUR")#$(retenue_e Etc/GMT-14 "$(ancre M0)" "$JOUR")"
REF_E=$(lecture_e UTC)
chk "E : Etc/GMT+12 et Etc/GMT-14 lisent le gisement exactement comme UTC" "$REF_E|$REF_E|1" \
  "$(lecture_e Etc/GMT+12)|$(lecture_e Etc/GMT-14)|$([ -n "$REF_E" ] && echo 1)"

echo
echo "8. « À vérifier » : les avis des assimilés"
appel GET "/communes/$A/coherence" "$T_A" >/dev/null; cp "$T/r.json" "$T/coherence.json"
python3 - "$T/coherence.json" "$T/ids.json" > "$T/avis_obtenus.json" <<'PY'
import json, sys
avis = json.load(open(sys.argv[1], encoding='utf-8'))
ids = json.load(open(sys.argv[2], encoding='utf-8'))
nom_vers_cle = {f'TEST {k} du tableau': k for k in ids['etabs']}
id_vers_cle = {v: k for k, v in list(ids['etabs'].items()) + list(ids['conventions'].items())}
json.dump(sorted([[a['gravite'], a['domaine'], nom_vers_cle.get(a['sujet'], a['sujet']), id_vers_cle.get(a['sujet_id'], a['sujet_id']), a['constat']]
                  for a in avis if a['domaine'] in ('conventions', 'levees')]), sys.stdout, ensure_ascii=False, sort_keys=True)
PY
AVIS_ATTENDUS=$(python3 -c "import json;print(json.dumps(json.load(open('$T/attendus.json'))['communes']['A']['avis'], ensure_ascii=False, sort_keys=True))")
chk "les avis des domaines conventions et levées de A sont ceux du témoin, gravité, domaine, sujet, objet et constat" "$AVIS_ATTENDUS" "$(cat "$T/avis_obtenus.json")"
nb_avis() { python3 -c "import json,sys;print(sum(1 for a in json.load(open('$T/avis_obtenus.json')) if $1))"; }
chk "desservi sans rien, sous le registre, avant le début de sa convention : un avis chacun" "1|1|1" \
  "$(nb_avis "a[2] == 'bur_a1' and a[4].startswith('Établissement desservi sans convention')")|$(nb_avis "a[2] == 'bur_a2' and 'registre' in a[4]")|$(nb_avis "a[2] == 'bur_a3' and a[3] == 'a3' and 'avant le début' in a[4]")"
chk "brouillon sans grille, instruite dont la grille ne s'applique plus : un avis chacun" "1|1" \
  "$(nb_avis "a[3] == 'c1' and a[4].startswith('Convention à instruire')")|$(nb_avis "a[3] == 'c2' and a[4].startswith('Convention instruite')")"
chk "deux conventions expirées à des dates différentes : deux avis au même constat, et aucun « sans convention » pour elles" "2|1|0" \
  "$(nb_avis "a[3] in ('exp1', 'exp2')")|$(python3 -c "import json;print(len({a[4] for a in json.load(open('$T/avis_obtenus.json')) if a[3] in ('exp1','exp2')}))")|$(nb_avis "a[2] in ('bur_exp1', 'bur_exp2') and a[4].startswith('Établissement')")"
chk "sous la fréquence : un avis (information, levées) pour la convention qui manque une levée ; aucun pour celle expirée la semaine dernière, ni pour la résiliée" "1|information|0|0" \
  "$(nb_avis "a[3] == 'sous' and a[1] == 'levees'")|$(python3 -c "import json;print([a[0] for a in json.load(open('$T/avis_obtenus.json')) if a[3] == 'sous'][0])")|$(nb_avis "a[3] == 'exp2' and a[1] == 'levees'")|$(nb_avis "a[3] == 'res'")"
chk "chaque avis des assimilés porte son constat et son « quoi faire » en arabe ; aucun « à renouveler »" "0|0" \
  "$(python3 -c "import json;print(sum(1 for a in json.load(open('$T/coherence.json')) if a['domaine'] in ('conventions','levees') and not (a['constat_ar'] and a['quoi_faire_ar'])))")|$(python3 -c "import json;print(sum(1 for a in json.load(open('$T/coherence.json')) if 'renouveler' in a['constat'].lower()))")"
chk "le sujet est le nom de l'établissement (sans arabe : un nom propre passe tel quel)" 0 \
  "$(python3 -c "import json;print(sum(1 for a in json.load(open('$T/coherence.json')) if a['domaine'] in ('conventions','levees') and a['sujet_ar'] is not None))")"
appel GET "/communes/$A/accueil" "$T_A" >/dev/null
chk "l'accueil du portail porte les mêmes avis des assimilés" \
  "$(python3 -c "import json;print(sum(1 for a in json.load(open('$T/coherence.json')) if a['domaine'] in ('conventions','levees')))")" \
  "$(val "sum(1 for a in d['a_agir']['a_verifier'] if a['domaine'] in ('conventions','levees'))")"
chk "sans contexte (la commande recette:etat), avec celui du prestataire : la famille est muette" "0|0" \
  "$(sql "SELECT count(*) FROM app.incoherences_assimiles('$A')")|$(vu gestionnaire_prestataire "$ID_P" "$A" "(SELECT count(*) FROM app.incoherences_assimiles('$A'))::text")"
chk "B, C et D n'ont aucun avis des assimilés" "0|0|0" \
  "$(vu admin_commune "$ID_B" "$B" "(SELECT count(*) FROM app.incoherences_assimiles('$B'))::text")|$(vu admin_commune "$ID_C" "$C" "(SELECT count(*) FROM app.incoherences_assimiles('$C'))::text")|$(vu admin_commune "$ID_D" "$D" "(SELECT count(*) FROM app.incoherences_assimiles('$D'))::text")"
# Tout domaine émis par une fonction app.incoherences_* est dans la liste des préférences
# (src/preferences.ts), que reprennent le contrat et l'écran des paramètres.
DOMAINES_LISTE=$(python3 -c "import re;s=open('src/preferences.ts',encoding='utf-8').read();m=re.search(r'DOMAINES_ALERTE = \[(.*?)\] as const', s, re.S);print(','.join(sorted(re.findall(r\"'([a-z_]+)'\", m.group(1)))))")
DOMAINES_EMIS=$(sql "SELECT string_agg(DISTINCT d, ',' ORDER BY d) FROM (
    SELECT (regexp_matches(pg_get_functiondef(p.oid), '(?:''(?:bloquant|avertissement|information)''(?:::text)?|END)\s*,\s*''([a-z_]+)''', 'g'))[1] AS d
      FROM pg_proc p WHERE p.pronamespace = 'app'::regnamespace AND p.proname LIKE 'incoherences\_%') x")
chk "tout domaine émis par la famille « À vérifier » figure dans DOMAINES_ALERTE (préférences, contrat, écran)" "" \
  "$(python3 -c "print(','.join(sorted(set('$DOMAINES_EMIS'.split(',')) - set('$DOMAINES_LISTE'.split(',')))))")"
chk "… et la lecture des domaines émis n'est pas vide (conventions, levées comprises, et les réclamations, dont la gravité est un CASE … END)" "1|1|1" \
  "$(echo ",$DOMAINES_EMIS," | grep -c ',conventions,')|$(echo ",$DOMAINES_EMIS," | grep -c ',levees,')|$(echo ",$DOMAINES_EMIS," | grep -c ',reclamations,')"

echo
echo "9. En partant"
base_reelle_intacte "avant le nettoyage"
communes_reelles_intactes "avant le nettoyage"
trap - EXIT
rendre_tables_nationales
nettoyer
tables_nationales_rendues "en partant"
chk "les communes de test, leurs lignes et leurs comptes temporaires sont effacés" "0|0|0" \
  "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI)")|$(sql "SELECT count(*) FROM commerces WHERE commune_id IN ($ESSAI)")|$(sql "SELECT count(*) FROM users WHERE email LIKE 'test.compte.%@siipi.tn'")"
base_reelle_intacte "en partant"
communes_reelles_intactes "en partant"
rm -rf "$T" "$TABLES_NATIONALES_DIR"

echo
if [ "$fail" -eq 0 ]; then
  printf '[32m%s tests réussis, aucun échec.[0m

' "$pass"; exit 0
else
  printf '[31m%s réussis, %s ÉCHOUÉS.[0m

' "$pass" "$fail"; exit 1
fi
