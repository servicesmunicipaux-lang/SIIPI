#!/usr/bin/env bash
# =============================================================================
# Jalon F, F6 — la validation des relevés de terrain et leur intégration dans
# SIIPI (migration 110). docs/specs_metier/SPEC_F_releve_terrain.md § F6 ;
# cadrage F0, §§ 5.2 et 5.3.
#
# Critère de sortie de F6 : une collecte de circuit mixte, envoyée par l'API
# terrain, devient dans SIIPI un circuit avec ses tronçons par type et ses
# arrêts, sans aucun fichier exporté ni réimporté à la main.
#
# Elle commence par ce que la plateforme REFUSE : sans compte, l'agent de
# terrain, le prestataire, le citoyen ; le directeur d'une autre commune (rien
# n'existe pour lui) ; la FNCT, qui lit et ne décide pas ; une intégration avant
# la validation, ou tant qu'un élément proposé attend ; un rejet sans motif ;
# des bornes qui empiètent sur un tronçon voisin ou sortent de la trace ; un
# point déplacé hors de Tunisie ; une décision reprise ; un geste sur une
# collecte rejetée. Puis les lignes rouges (aucune colonne, aucun filtre par
# agent ; l'auteur d'UNE collecte, pour le seul directeur, lecture journalisée ;
# aucune fonction ne joint le déposant aux points de trace), les corrections à
# côté de la donnée brute (qui ne bouge pas), le rattachement proposé et
# confirmé, l'intégration par le service de l'import GPX/KML (provenance
# releve_terrain, l'itinéraire prévu jamais remplacé), l'export, le journal.
#
# Tout s'écrit dans deux communes de test, avec des comptes temporaires ; le
# formulaire est conçu par l'éditeur de SIIPI (F1b) dans la commune de test.
#
#   docker compose exec -T api npm run test:validation-releves
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0
T=$(mktemp -d)
DOSSIER="${SIIPI_FICHIERS_DIR:-/var/siipi/fichiers}"

tok() {
  curl -s -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"email\":\"$1\",\"password\":\"${2:-Siipi2026!}\"}" \
    | python3 -c "import sys,json;print(json.load(sys.stdin).get('token',''))" 2>/dev/null
}
sql()  { $PSQL -c "$1" 2>/dev/null | tr -d ' '; }
val()  { python3 -c "import json;d=json.load(open('$T/r.json'));print($1)" 2>/dev/null || echo erreur; }
chk() {
  if [ "$2" = "$3" ]; then printf '  \033[32m✓\033[0m %s\n' "$1"; pass=$((pass+1))
  else printf '  \033[31m✗\033[0m %s  (attendu %s, obtenu %s)\n' "$1" "$2" "$3"; fail=$((fail+1)); fi
}
# envoyer <méthode> <chemin> <jeton> [fichier JSON du corps] : le code HTTP, la réponse dans $T/r.json.
envoyer() {
  if [ -n "${4:-}" ]; then
    curl -s -o "$T/r.json" -w '%{http_code}' -X "$1" "$API$2" -H "Authorization: Bearer $3" -H 'Content-Type: application/json' --data-binary "@$4"
  else
    curl -s -o "$T/r.json" -w '%{http_code}' -X "$1" "$API$2" -H "Authorization: Bearer $3"
  fi
}
json() { echo "$1" > "$T/j.json"; echo "$T/j.json"; }

A=test_f6_a
B=test_f6_b
ESSAI_C="'$A','$B'"
. tests/outils/comptes_temporaires.sh
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh

# Le classeur que l'éditeur écrit est rangé par son empreinte, sous _formulaires_terrain.
retirer_fichiers_essai() {
  $PSQL -c "SELECT DISTINCT fichier_chemin FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)" 2>/dev/null > "$T/chemins_formulaires" || true
}
retirer_formulaires_orphelins() {
  local c
  [ -f "$T/chemins_formulaires" ] || return 0
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    [ "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE fichier_chemin = '$c'")" = "0" ] && rm -f "$DOSSIER/$c"
  done < "$T/chemins_formulaires"
  return 0
}
nettoyer_c() {
  retirer_fichiers_essai
  effacer_communes_essai "$ESSAI_C"
  retirer_comptes_temporaires
  effacer_communes_essai "$ESSAI_C"
  retirer_formulaires_orphelins
  rm -rf "$DOSSIER/$A" "$DOSSIER/$B"
}
nettoyer_c
trap 'nettoyer_c; rm -rf "$T"' EXIT
releve_base_reelle

commune_essai "$A" "TEST Commune A des relevés de terrain"
commune_essai "$B" "TEST Commune B des relevés de terrain"
compte_temporaire admin_commune "$A" "Directeur A des relevés"; DIR_A=$COMPTE_ID; T_DA=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire admin_commune "$B" "Directeur B des relevés"; T_DB=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$A" "Agent Nomme Releves"; AG_A=$COMPTE_ID; T_A=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$B" "Agent B des relevés"; T_B=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire gestionnaire_prestataire "$A" "Prestataire des relevés"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire citoyen "$A" "Citoyen des relevés"; T_C=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire super_admin_fnct "" "FNCT des relevés"; T_F=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
for j in "$T_DA" "$T_DB" "$T_A" "$T_B" "$T_P" "$T_C" "$T_F"; do
  [ -n "$j" ] || { echo "API injoignable sur $API, ou comptes temporaires refusés" >&2; exit 1; }
done

# Le registre de A : un engin, un circuit dont l'itinéraire est PRÉVU (dessiné),
# un circuit sans itinéraire. B a son engin.
SUF=$$
EN_A="test_f6_engin_$SUF"; EN_B="test_f6_engin_b_$SUF"
$PSQL -c "INSERT INTO vehicules (id, registration, commune_id, type, capacity_m3, etat) VALUES
            ('$EN_A', 'TEST-F6-$SUF-1', '$A', 'camion', 10, 'en_service'),
            ('$EN_B', 'TEST-F6-$SUF-2', '$B', 'camion', 8, 'en_service');" >/dev/null
CI_PREVU=$(sql "INSERT INTO circuits (commune_id, nom, code, vehicule_id, mode_collecte, trace, trace_source, trace_fichier)
                VALUES ('$A', 'TEST Circuit prévu F6', 'TF6P', '$EN_A', 'porte_a_porte',
                        ST_Multi(ST_SetSRID(ST_GeomFromText('LINESTRING(10.18 36.80, 10.19 36.81)'), 4326)), 'kmz_prevu', 'TEST prevu.kmz')
                RETURNING id")
TRACE_PREVUE=$(sql "SELECT md5(ST_AsText(trace)) FROM circuits WHERE id = '$CI_PREVU'")
[ -n "$CI_PREVU" ] && [ -n "$TRACE_PREVUE" ] || { echo "Impossible de bâtir le registre de la commune de test" >&2; exit 1; }

# Le formulaire de relevé de circuit, conçu dans l'éditeur de SIIPI (F1b) : trajet,
# engin et circuit servis par SIIPI, tronçon avec son type de collecte, points
# avec leur position et leur type.
python3 - "$T" <<'PYEOF'
import json, sys
d = sys.argv[1]
L = lambda fr, ar=None: {'fr': fr, 'ar': ar}
def q(type_, nom, fr=None, ar=None, **k):
    n = {'type': type_, 'nom': nom, 'libelle': L(fr, ar) if fr or ar else None}
    n.update(k)
    return n
releve = {
  'formulaire': {'id': 'test_f6_releve', 'titre': L('TEST Relevé de circuit F6', 'اختبار رفع الدائرة'), 'version': None, 'langue_defaut': 'fr'},
  'questions': [
    q('start', 'debut'), q('end', 'fin'),
    q('geotrace', 'trajet', 'Trajet', 'المسار'),
    q('calculate', 'trajet_intervalle_s', calcul='5'),
    q('calculate', 'trajet_distance_m', calcul="''"),
    q('select_one_from_file', 'engin', 'Engin', 'الآلية', fichier='siipi_engins.csv'),
    q('select_one_from_file', 'circuit', 'Circuit', 'الدائرة', fichier='siipi_circuits.csv'),
    q('groupe', 'troncon', 'Tronçon', 'المقطع', enfants=[
      q('select_one', 'mode_collecte', 'Type de collecte', 'نوع الجمع', liste='mode'),
    ]),
    q('repetition', 'point', 'Points', 'النقاط', enfants=[
      q('geopoint', 'position', 'Position', 'الموقع'),
      q('select_one', 'type_point', 'Type de point', 'نوع النقطة', liste='type_point'),
    ]),
  ],
  'listes': {
    'mode': [{'nom': 'porte_a_porte', 'libelle': L('Porte à porte', 'باب باب')}, {'nom': 'conteneurs', 'libelle': L('Conteneurs', 'حاويات')}],
    'type_point': [{'nom': 'point_noir', 'libelle': L('Point noir', 'نقطة سوداء')},
                   {'nom': 'point_de_collecte', 'libelle': L('Point de collecte', 'نقطة تجميع')},
                   {'nom': 'debut_collecte', 'libelle': L('Début de collecte', 'بداية الجمع')}],
  },
}
json.dump({'definition': releve}, open(f'{d}/releve.json', 'w'))
PYEOF
envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_DA" "$T/releve.json" >/dev/null
VA=$(val "d['version']['id']")
envoyer POST "/formulaires-terrain/versions/$VA/publication" "$T_DA" >/dev/null
[ "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE id = '$VA' AND etat = 'publie'")" = "1" ] \
  || { echo "Impossible de publier le formulaire de relevé dans la commune de test" >&2; exit 1; }
envoyer POST "/formulaires-terrain/editeur?communeId=$B" "$T_DB" "$T/releve.json" >/dev/null
VB=$(val "d['version']['id']")
envoyer POST "/formulaires-terrain/versions/$VB/publication" "$T_DB" >/dev/null

# collecte <fichier> <variante> : une collecte siipi-collecte/1 de ce formulaire.
#   mixte  : engin désigné, aucun circuit ; 12 points de trace (le 6e écarté pour
#            sa précision), deux tronçons (porte à porte, puis conteneurs), trois
#            points posés, une note située près du 2e point, une note sans position.
#   propose: un engin saisi hors liste (« autre »), le circuit prévu désigné, un
#            tronçon sans type.
#   simple : la collecte de B, ou celle qu'on rejette.
collecte() {
  python3 - "$1" "$2" "$3" "$EN_A" "$CI_PREVU" "$EN_B" <<'PYEOF'
import json, sys, uuid
sortie, variante, version, engin, circuit_prevu, engin_b = sys.argv[1:7]
u = lambda: str(uuid.uuid4())
h = lambda m, s=0: f'2026-11-19T08:{m:02d}:{s:02d}.000+01:00'
cid = u()
pts = [{'rang': r, 'horodatage': h(10 + r), 'latitude': 36.8 + r / 2000, 'longitude': 10.18 + r / 2000, 'altitude': 10.0,
        'precision_m': 40.0 if r == 6 else 4.0, 'vitesse_kmh': 12.0 + r, 'cap': 45.0, 'ecarte': r == 6,
        **({'motif_ecart': 'precision'} if r == 6 else {})} for r in range(1, 13)]
t1, t2 = u(), u()
i1, i2, i3 = u(), u(), u()
n1, n2 = u(), u()
c = {
  'format': 'siipi-collecte/1', 'id': cid, 'formulaire_version_id': version,
  'commence_le': h(10), 'termine_le': h(30),
  'reponses': {'debut': h(10), 'fin': h(30), 'engin': engin},
  'repetitions': {'point': [
      {'id': i1, 'rang': 1, 'reponses': {'position': f'{36.8 + 2/2000} {10.18 + 2/2000} 10 4', 'type_point': 'debut_collecte'}},
      {'id': i2, 'rang': 2, 'reponses': {'position': f'{36.8 + 8/2000} {10.18 + 8/2000} 10 4', 'type_point': 'point_de_collecte'}},
      {'id': i3, 'rang': 3, 'reponses': {'position': f'{36.8 + 10/2000} {10.18 + 10/2000} 10 4', 'type_point': 'point_noir'}}]},
  'medias': [],
  'trace': {
      'question': 'trajet',
      'reglage': {'mode': 'secondes', 'intervalle_s': 5, 'distance_m': None, 'seuil_precision_m': 15, 'origine': 'formulaire'},
      'commencee_le': h(10), 'arretee_le': h(29), 'pauses': [],
      'batterie': {'debut_pct': 90, 'fin_pct': 85, 'consommee_pct': 5, 'en_charge_vue': False},
      'points': pts,
      'troncons': [{'id': t1, 'rang': 1, 'rang_debut': 1, 'rang_fin': 6, 'ouvert_le': h(10), 'ferme_le': h(16), 'reponses': {'mode_collecte': 'porte_a_porte'}},
                   {'id': t2, 'rang': 2, 'rang_debut': 7, 'rang_fin': 12, 'ouvert_le': h(16), 'ferme_le': h(29), 'reponses': {'mode_collecte': 'conteneurs'}}],
      'points_poses': [
          {'instance_id': i1, 'troncon_id': t1, 'rang_trace': 2, 'horodatage': h(12), 'latitude': 36.8 + 2/2000, 'longitude': 10.18 + 2/2000, 'precision_m': 4.0},
          {'instance_id': i2, 'troncon_id': t2, 'rang_trace': 8, 'horodatage': h(18), 'latitude': 36.8 + 8/2000, 'longitude': 10.18 + 8/2000, 'precision_m': 4.0},
          {'instance_id': i3, 'troncon_id': t2, 'rang_trace': 10, 'horodatage': h(20), 'latitude': 36.8 + 10/2000, 'longitude': 10.18 + 10/2000, 'precision_m': 4.0}]},
  'objets_libres': [
      {'id': n1, 'nature': 'note', 'horodatage': h(18, 30), 'latitude': 36.8 + 8/2000 + 0.00005, 'longitude': 10.18 + 8/2000, 'precision_m': 4.0,
       'troncon_id': t2, 'rang_trace': 8, 'texte': 'TEST bac plein devant le marché'},
      {'id': n2, 'nature': 'note', 'horodatage': h(25), 'texte': 'TEST rue barrée, détour'}],
}
if variante == 'propose':
    c['reponses']['engin'] = 'autre'
    c['reponses']['engin@autre'] = 'TEST camion prêté par la commune voisine'
    c['reponses']['circuit'] = circuit_prevu
    c['trace']['troncons'] = [dict(c['trace']['troncons'][0], rang_fin=12, reponses={})]
    c['trace']['troncons'][0]['ferme_le'] = h(29)
    for p in c['trace']['points_poses']: p['troncon_id'] = t1
    c['objets_libres'] = []
if variante == 'simple':
    c['objets_libres'] = []
if variante == 'b':
    c['reponses']['engin'] = engin_b
    c['objets_libres'] = []
json.dump(c, open(sortie, 'w'), ensure_ascii=False)
print(cid, t1, t2, i1, i2, i3, n1, n2)
PYEOF
}
read -r C1 T1 T2 I1 I2 I3 N1 N2 < <(collecte "$T/c1.json" mixte "$VA")
read -r C2 U1 _ J1 J2 J3 _ _ < <(collecte "$T/c2.json" propose "$VA")
read -r C3 _ _ K1 _ _ _ _ < <(collecte "$T/c3.json" simple "$VA")
read -r CB _ _ _ _ _ _ _ < <(collecte "$T/cb.json" b "$VB")
for f in c1 c2 c3; do
  code=$(envoyer POST /terrain/collectes "$T_A" "$T/$f.json")
  [ "$code" = 201 ] || { echo "La collecte $f n'est pas reçue par l'API terrain ($code) : $(cat "$T/r.json")" >&2; exit 1; }
done
[ "$(envoyer POST /terrain/collectes "$T_B" "$T/cb.json")" = 201 ] || { echo "La collecte de B n'est pas reçue" >&2; exit 1; }
# L'empreinte de la donnée brute : elle ne doit jamais bouger, quoi que fasse la commune.
brut() { sql "SELECT md5(concat_ws('|',
  (SELECT string_agg(t::text, ',' ORDER BY t.session_id, t.rang) FROM terrain_points_trace t WHERE t.commune_id = '$A'),
  (SELECT string_agg(t::text, ',' ORDER BY t.id) FROM terrain_troncons t WHERE t.commune_id = '$A'),
  (SELECT string_agg(t::text, ',' ORDER BY t.id) FROM terrain_points_releves t WHERE t.commune_id = '$A'),
  (SELECT string_agg(t::text, ',' ORDER BY t.id) FROM terrain_reponses t WHERE t.commune_id = '$A'),
  (SELECT string_agg(t::text, ',' ORDER BY t.id) FROM terrain_medias t WHERE t.commune_id = '$A'),
  (SELECT string_agg((to_jsonb(t) - 'etat')::text, ',' ORDER BY t.id) FROM terrain_sessions t WHERE t.commune_id = '$A')))"; }
BRUT=$(brut)

echo
echo "1. Ce que la plateforme refuse : les autres comptes"
chk "sans jeton : 401" 401 "$(curl -s -o /dev/null -w '%{http_code}' "$API/releves-terrain?communeId=$A")"
chk "l'agent de terrain : 403 « application de terrain » ; le prestataire, le citoyen : 403" "403|1|403|403" \
    "$(envoyer GET "/releves-terrain?communeId=$A" "$T_A")|$(val "int(d.get('code') == 'COMPTE_TERRAIN')")|$(envoyer GET "/releves-terrain?communeId=$A" "$T_P")|$(envoyer GET "/releves-terrain/$C1" "$T_C")"
chk "le directeur de B : rien de A dans sa liste ; la fiche, l'export, la validation, l'auteur d'une collecte de A : 404" "0|404|404|404|404" \
    "$(envoyer GET "/releves-terrain?communeId=$A" "$T_DB" >/dev/null; val "len(d)")|$(envoyer GET "/releves-terrain/$C1" "$T_DB")|$(envoyer GET "/releves-terrain/$C1/fichier?format=gpx" "$T_DB")|$(envoyer POST "/releves-terrain/$C1/validation" "$T_DB")|$(envoyer GET "/releves-terrain/$C1/auteur" "$T_DB")"
chk "la FNCT lit (liste, fiche) mais ne décide pas : validation, rejet, correction, intégration, auteur : 403" "200|200|403|403|403|403|403" \
    "$(envoyer GET "/releves-terrain?communeId=$A" "$T_F")|$(envoyer GET "/releves-terrain/$C1" "$T_F")|$(envoyer POST "/releves-terrain/$C1/validation" "$T_F")|$(envoyer POST "/releves-terrain/$C1/rejet" "$T_F" "$(json '{"motif":"TEST motif"}')")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_F" "$(json "{\"nature\":\"ecarter_troncon\",\"objetId\":\"$T1\",\"ecarte\":true}")")|$(envoyer POST "/releves-terrain/$C1/integration" "$T_F" "$(json '{}')")|$(envoyer GET "/releves-terrain/$C1/auteur" "$T_F")"
chk "en base, sous l'identité de la FNCT : app.releve_decider refuse (introuvable)" 1 \
    "$($PSQL -c "BEGIN; SELECT set_config('app.user_id', gen_random_uuid()::text, true), set_config('app.role', 'super_admin_fnct', true); SET LOCAL ROLE siipi_app; SELECT app.releve_decider('$C1', 'validee', NULL, NULL, NULL); ROLLBACK;" 2>&1 | grep -c RELEVE_INTROUVABLE)"
chk "l'API n'écrit aucune des tables de F6 directement (décisions, corrections, rattachements : lecture seule)" "0|0|0" \
    "$(sql "SELECT count(*) FROM information_schema.role_table_grants WHERE grantee = 'siipi_app' AND table_name = 'terrain_decisions' AND privilege_type <> 'SELECT'")|$(sql "SELECT count(*) FROM information_schema.role_table_grants WHERE grantee = 'siipi_app' AND table_name = 'terrain_corrections' AND privilege_type <> 'SELECT'")|$(sql "SELECT count(*) FROM information_schema.role_table_grants WHERE grantee = 'siipi_app' AND table_name = 'terrain_rattachements' AND privilege_type <> 'SELECT'")"

echo
echo "2. Les lignes rouges : jamais par agent ; l'auteur d'une collecte, au seul directeur, journalisé"
chk "la liste du directeur : ses trois collectes, par date, formulaire et état — aucune clé qui désigne une personne" "200|3|recue|0" \
    "$(envoyer GET "/releves-terrain?communeId=$A" "$T_DA")|$(val "len(d)")|$(val "d[0]['etat']")|$(val "sum(1 for l in d for k in l if any(m in k for m in ('agent', 'depos', 'auteur', 'user', 'compte', 'nom_')))")"
chk "la liste n'a pas de filtre par agent : un paramètre inconnu est ignoré, jamais compris (même résultat)" 3 \
    "$(envoyer GET "/releves-terrain?communeId=$A&agent=$AG_A" "$T_DA" >/dev/null; val "len(d)")"
chk "la fiche ne nomme ni ne désigne l'agent (ni son nom, ni son compte)" "200|0|0" \
    "$(envoyer GET "/releves-terrain/$C1" "$T_DA")|$(grep -c 'Agent Nomme Releves' "$T/r.json")|$(grep -c "$AG_A" "$T/r.json")"
AVANT_ACCES=$(sql "SELECT count(*) FROM access_log WHERE '$C1' = ANY (terrain_session_ids)")
chk "l'auteur, demandé par le directeur pour CETTE collecte : rendu, et la lecture est journalisée (une ligne de plus)" "200|TEST Agent Nomme Releves|1|$DIR_A" \
    "$(envoyer GET "/releves-terrain/$C1/auteur" "$T_DA")|$(val "d['auteur']")|$(( $(sql "SELECT count(*) FROM access_log WHERE '$C1' = ANY (terrain_session_ids)") - AVANT_ACCES ))|$(sql "SELECT user_id FROM access_log WHERE '$C1' = ANY (terrain_session_ids) ORDER BY id DESC LIMIT 1")"
chk "aucune fonction ne joint le déposant aux points de trace, ni aux tronçons du circuit" "0|0" \
    "$(sql "SELECT count(*) FROM pg_proc WHERE prosrc ILIKE '%depose_par%' AND prosrc ILIKE '%terrain_points_trace%'")|$(sql "SELECT count(*) FROM pg_proc WHERE prosrc ILIKE '%depose_par%' AND prosrc ILIKE '%troncons_circuits%'")"
chk "aucune colonne de compte dans les tables de F6 (l'auteur d'un geste est au journal d'audit)" "" \
    "$(sql "SELECT string_agg(table_name || '.' || column_name, ',') FROM information_schema.columns WHERE table_name IN ('terrain_decisions', 'terrain_corrections', 'terrain_rattachements') AND (column_name ~ '(user|depos|agent|auteur|compte|par$|nom)')")"
chk "les tables de F6 : RLS activée et forcée" "4|4" \
    "$(sql "SELECT count(*) FROM pg_class WHERE relname IN ('terrain_decisions', 'terrain_corrections', 'terrain_rattachements', 'troncons_circuits') AND relrowsecurity")|$(sql "SELECT count(*) FROM pg_class WHERE relname IN ('terrain_decisions', 'terrain_corrections', 'terrain_rattachements', 'troncons_circuits') AND relforcerowsecurity")"

echo
echo "3. La fiche (F6.2) : le trajet, ses tronçons et leur type, les points, les objets libres"
envoyer GET "/releves-terrain/$C1" "$T_DA" >/dev/null
chk "12 points de trace avec leur vitesse, le 6e écarté et gardé ; deux tronçons typés par leur réponse" "12|18|True|porte_a_porte:reponse,conteneurs:reponse" \
    "$(val "len(d['trace'])")|$(val "d['trace'][5]['vitesse_kmh']")|$(val "d['trace'][5]['ecarte']")|$(val "','.join(f\"{t['mode_collecte']}:{t['mode_origine']}\" for t in d['troncons'])")"
chk "trois points relevés, leur type lu dans les réponses ; l'engin désigné" "debut_collecte,point_de_collecte,point_noir|TEST-F6-$SUF-1" \
    "$(val "','.join(p['type'] for p in d['points'])")|$(val "d['session']['engin_immatriculation']")"
chk "la note située près du 2e point : SIIPI propose ce point (à moins de 25 m) ; la note sans position : le tronçon ouvert à son heure" "point_releve|$I2|troncon|$T2" \
    "$(val "[m for m in d['medias'] if m['id'] == '$N1'][0]['proposition']['cible']")|$(val "[m for m in d['medias'] if m['id'] == '$N1'][0]['proposition']['id']")|$(val "[m for m in d['medias'] if m['id'] == '$N2'][0]['proposition']['cible']")|$(val "[m for m in d['medias'] if m['id'] == '$N2'][0]['proposition']['id']")"
chk "rien n'est rattaché tant que la commune ne l'a pas fait" "None|None" \
    "$(val "[m for m in d['medias'] if m['id'] == '$N1'][0]['rattachement']")|$(val "[m for m in d['medias'] if m['id'] == '$N2'][0]['rattachement']")"

echo
echo "4. Les corrections (F6.3) : à côté de la donnée brute, qui ne bouge pas"
chk "des bornes qui empiètent sur le tronçon voisin : 422, le message nomme le tronçon" "422|1" \
    "$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"bornes_troncon\",\"objetId\":\"$T1\",\"rangDebut\":1,\"rangFin\":8}")")|$(val "int('tronçon 2' in d['error'])")"
chk "des bornes hors de la trace : 422" 422 \
    "$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"bornes_troncon\",\"objetId\":\"$T2\",\"rangDebut\":7,\"rangFin\":40}")")"
chk "une correction sans sa valeur : 400 ; un point hors de Tunisie : 422 ; l'objet d'une autre collecte : 422" "400|422|422" \
    "$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"type_troncon\",\"objetId\":\"$T1\"}")")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"position_point\",\"objetId\":\"$I3\",\"latitude\":48.85,\"longitude\":2.35}")")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"type_point\",\"objetId\":\"$K1\",\"typePoint\":\"autre\"}")")"
# Corriger le découpage : la coupure passe du point 6/7 au point 5/6.
chk "corriger le découpage : le 1er tronçon raccourci (1 à 5), puis le 2e allongé (6 à 12)" "201|201" \
    "$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"bornes_troncon\",\"objetId\":\"$T1\",\"rangDebut\":1,\"rangFin\":5}")")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"bornes_troncon\",\"objetId\":\"$T2\",\"rangDebut\":6,\"rangFin\":12}")")"
chk "déplacer le 3e point, puis changer son type ; écarter le 1er tronçon, puis revenir sur l'écart" "201|201|201|201" \
    "$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"position_point\",\"objetId\":\"$I3\",\"latitude\":36.8052,\"longitude\":10.1853,\"motif\":\"TEST bac de l'autre côté\"}")")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"type_point\",\"objetId\":\"$I3\",\"typePoint\":\"hors_conteneur\"}")")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"ecarter_troncon\",\"objetId\":\"$T1\",\"ecarte\":true}")")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"ecarter_troncon\",\"objetId\":\"$T1\",\"retourBrut\":true}")")"
envoyer GET "/releves-terrain/$C1" "$T_DA" >/dev/null
chk "la fiche montre la valeur en vigueur et la valeur reçue : bornes 1-5 (reçu 1-6), 6-12 ; point déplacé, typé « hors_conteneur » par correction ; tronçon rétabli" \
    "1-5:1-6,6-12:7-12|36.8052|36.805|hors_conteneur:correction|False" \
    "$(val "','.join(f\"{t['rang_debut']}-{t['rang_fin']}:{t['rang_debut_recu']}-{t['rang_fin_recu']}\" for t in d['troncons'])")|$(val "d['points'][2]['lat']")|$(val "d['points'][2]['lat_recue']")|$(val "d['points'][2]['type'] + ':' + d['points'][2]['type_origine']")|$(val "d['troncons'][0]['ecarte']")"
chk "la donnée brute de la zone de dépôt n'a pas bougé ; six corrections inscrites, aucune réécrite" "$BRUT|6" \
    "$(brut)|$(sql "SELECT count(*) FROM terrain_corrections WHERE session_id = '$C1'")"
chk "en base : une correction ne se réécrit pas (l'API n'a aucun droit d'écriture)" 1 \
    "$($PSQL -c "BEGIN; SELECT set_config('app.user_id', '$DIR_A', true), set_config('app.role', 'admin_commune', true), set_config('app.commune_id', '$A', true); SET LOCAL ROLE siipi_app; UPDATE terrain_corrections SET motif = 'x'; ROLLBACK;" 2>&1 | grep -c 'permission denied')"

echo
echo "5. Les objets libres (F6.6) : SIIPI propose, la commune rattache"
chk "rattacher la note à ce que SIIPI propose (le 2e point) : 201, proposition suivie" "201|point_releve|True" \
    "$(envoyer POST "/releves-terrain/medias/$N1/rattachement" "$T_DA" "$(json "{\"cible\":\"point_releve\",\"id\":\"$I2\",\"propositionSuivie\":true}")")|$(val "d['cible']")|$(val "d['proposition_suivie']")"
chk "un élément d'une autre collecte : 422 ; un objet de la commune B : 404 ; « aucun » avec un élément : 400" "422|404|400" \
    "$(envoyer POST "/releves-terrain/medias/$N2/rattachement" "$T_DA" "$(json "{\"cible\":\"point_releve\",\"id\":\"$K1\"}")")|$(envoyer POST "/releves-terrain/medias/$(sql "SELECT id FROM terrain_medias WHERE commune_id = '$B' LIMIT 1")/rattachement" "$T_DA" "$(json "{\"cible\":\"aucun\"}")")|$(envoyer POST "/releves-terrain/medias/$N2/rattachement" "$T_DA" "$(json "{\"cible\":\"aucun\",\"id\":\"$I1\"}")")"
chk "la commune choisit un autre élément que la proposition (le 1er tronçon pour la note sans position)" "201|False" \
    "$(envoyer POST "/releves-terrain/medias/$N2/rattachement" "$T_DA" "$(json "{\"cible\":\"troncon\",\"id\":\"$T1\",\"propositionSuivie\":false}")")|$(val "d['proposition_suivie']")"

echo
echo "6. Les décisions : valider, rejeter"
chk "intégrer une collecte reçue, non validée : 409" "409|1" \
    "$(envoyer POST "/releves-terrain/$C1/integration" "$T_DA" "$(json '{"valider":true,"nouveauCircuit":{"nom":"TEST trop tôt"}}')")|$(val "int('Validez' in d['error'])")"
chk "un rejet sans motif : 400" 400 "$(envoyer POST "/releves-terrain/$C3/rejet" "$T_DA" "$(json '{"motif":""}')")"
chk "rejeter la 3e collecte, avec son motif ; puis la valider ou la corriger : 409" "200|rejetee|409|409" \
    "$(envoyer POST "/releves-terrain/$C3/rejet" "$T_DA" "$(json '{"motif":"TEST relevé fait sur le mauvais circuit"}')")|$(sql "SELECT etat FROM terrain_sessions WHERE id = '$C3'")|$(envoyer POST "/releves-terrain/$C3/validation" "$T_DA")|$(envoyer POST "/releves-terrain/$C3/corrections" "$T_DA" "$(json "{\"nature\":\"ecarter_point\",\"objetId\":\"$K1\",\"ecarte\":true}")")"
chk "valider la collecte mixte ; une seconde validation : 409" "200|validee|409" \
    "$(envoyer POST "/releves-terrain/$C1/validation" "$T_DA")|$(sql "SELECT etat FROM terrain_sessions WHERE id = '$C1'")|$(envoyer POST "/releves-terrain/$C1/validation" "$T_DA")"
chk "le filtre par état : une collecte validée, une rejetée" "1|1" \
    "$(envoyer GET "/releves-terrain?communeId=$A&etat=validee" "$T_DA" >/dev/null; val "len(d)")|$(envoyer GET "/releves-terrain?communeId=$A&etat=rejetee" "$T_DA" >/dev/null; val "len(d)")"

echo
echo "7. L'intégration (F6.4, critère de sortie) : un circuit mixte, ses tronçons par type, ses arrêts"
CIRCUITS_AVANT=$(sql "SELECT count(*) FROM circuits WHERE commune_id = '$A'")
chk "l'aperçu n'écrit rien : deux tronçons (porte à porte, conteneurs), trois arrêts, mode « mixte »" "200|False|porte_a_porte,conteneurs|3|mixte|$CIRCUITS_AVANT" \
    "$(envoyer POST "/releves-terrain/$C1/integration" "$T_DA" "$(json '{"nouveauCircuit":{"nom":"TEST Circuit mixte F6","code":"TF6M"}}')")|$(val "d['ecrit']")|$(val "','.join(t['mode_collecte'] for t in d['troncons'])")|$(val "len(d['arrets'])")|$(val "d['mode_collecte_releve']")|$(sql "SELECT count(*) FROM circuits WHERE commune_id = '$A'")"
chk "un circuit existant ET un nouveau circuit : 400" 400 \
    "$(envoyer POST "/releves-terrain/$C1/integration" "$T_DA" "$(json "{\"circuitId\":\"$CI_PREVU\",\"nouveauCircuit\":{\"nom\":\"TEST x\"}}")")"
chk "sans circuit désigné ni nouveau circuit : 422, le message dit quoi choisir" "422|1" \
    "$(envoyer POST "/releves-terrain/$C1/integration" "$T_DA" "$(json '{"valider":true}')")|$(val "int('choisissez un circuit' in d['error'])")"
chk "l'intégration : 201, un circuit créé" "201|True|True|3|2" \
    "$(envoyer POST "/releves-terrain/$C1/integration" "$T_DA" "$(json '{"valider":true,"nouveauCircuit":{"nom":"TEST Circuit mixte F6","code":"TF6M"}}')")|$(val "d['ecrit']")|$(val "d['bilan']['circuit_cree']")|$(val "d['bilan']['arrets_crees']")|$(val "d['bilan']['troncons_crees']")"
CM=$(val "d['circuit']['id']")
chk "le circuit : de la commune, mode « mixte », l'engin de la collecte, itinéraire « releve_terrain »" "$A|mixte|$EN_A|releve_terrain|2" \
    "$(sql "SELECT commune_id || '|' || mode_collecte || '|' || vehicule_id || '|' || trace_source || '|' || ST_NumGeometries(trace) FROM circuits WHERE id = '$CM'")"
chk "ses tronçons, par type, dans l'ordre ; le découpage corrigé (5 sommets, puis 6 moins le point écarté)" "1:porte_a_porte:5,2:conteneurs:6" \
    "$(sql "SELECT string_agg(rang || ':' || mode_collecte || ':' || ST_NPoints(geom), ',' ORDER BY rang) FROM troncons_circuits WHERE circuit_id = '$CM' AND deleted_at IS NULL")"
chk "leur longueur est mesurée sur l'ellipsoïde ; leur provenance : la collecte" "1|1" \
    "$(sql "SELECT (bool_and(longueur_m > 0 AND abs(longueur_m - ST_Length(geom::geography)) < 0.1))::int FROM troncons_circuits WHERE circuit_id = '$CM'")|$(sql "SELECT (bool_and(terrain_session_id = '$C1' AND source = 'releve_terrain'))::int FROM troncons_circuits WHERE circuit_id = '$CM'")"
chk "ses arrêts : provenance releve_terrain, dans l'ordre de la trace, le type et la position corrigés, l'heure de Tunis" \
    "1:debut_collecte:08:12:00,2:point_de_collecte:08:18:00,3:hors_conteneur:08:20:00|36.8052|3" \
    "$(sql "SELECT string_agg(ordre || ':' || type || ':' || heure_observee, ',' ORDER BY ordre) FROM points_collecte WHERE circuit_id = '$CM' AND deleted_at IS NULL")|$(sql "SELECT round(ST_Y(geom)::numeric, 4) FROM points_collecte WHERE circuit_id = '$CM' AND ordre = 3")|$(sql "SELECT count(*) FROM points_collecte WHERE circuit_id = '$CM' AND source = 'releve_terrain'")"
chk "la collecte est « intégrée » ; une seconde intégration, une correction : 409" "integree|409|409" \
    "$(sql "SELECT etat FROM terrain_sessions WHERE id = '$C1'")|$(envoyer POST "/releves-terrain/$C1/integration" "$T_DA" "$(json "{\"valider\":true,\"circuitId\":\"$CM\"}")")|$(envoyer POST "/releves-terrain/$C1/corrections" "$T_DA" "$(json "{\"nature\":\"ecarter_troncon\",\"objetId\":\"$T2\",\"ecarte\":true}")")"
chk "la donnée brute n'a toujours pas bougé" "$BRUT" "$(brut)"
chk "après l'intégration, un objet libre se rattache à un arrêt du circuit" "201|arret" \
    "$(envoyer POST "/releves-terrain/medias/$N1/rattachement" "$T_DA" "$(json "{\"cible\":\"arret\",\"id\":\"$(sql "SELECT id FROM points_collecte WHERE circuit_id = '$CM' AND ordre = 2")\"}")")|$(val "d['cible']")"
chk "la fiche dit la décision : le circuit et le bilan" "TEST Circuit mixte F6|3" \
    "$(envoyer GET "/releves-terrain/$C1" "$T_DA" >/dev/null; val "d['decisions'][-1]['circuit_nom']")|$(val "d['decisions'][-1]['bilan']['arrets_crees']")"

echo
echo "8. Les éléments proposés (F6.5), et l'itinéraire prévu jamais remplacé"
EL=$(sql "SELECT id FROM terrain_elements_proposes WHERE session_id = '$C2' AND nature = 'engin'")
chk "la collecte porte un engin proposé, en attente ; elle désigne le circuit prévu" "en_attente|TEST camion prêté par la commune voisine|$CI_PREVU" \
    "$(envoyer GET "/releves-terrain/$C2" "$T_DA" >/dev/null; val "d['elements'][0]['issue']")|$(val "d['elements'][0]['valeur']")|$(val "d['session']['circuit_id']")"
envoyer POST "/releves-terrain/$C2/validation" "$T_DA" >/dev/null
chk "validée, elle ne s'intègre pas tant que l'élément attend sa décision : 409, il est nommé" "409|1" \
    "$(envoyer POST "/releves-terrain/$C2/integration" "$T_DA" "$(json '{"valider":true}')")|$(val "int('TEST camion prêté' in d['error'])")"
chk "rejeter sans motif : 400 ; rapprocher d'un engin d'une autre commune : 422" "400|422" \
    "$(envoyer POST "/releves-terrain/elements/$EL/decision" "$T_DA" "$(json '{"issue":"rejete"}')")|$(envoyer POST "/releves-terrain/elements/$EL/decision" "$T_DA" "$(json "{\"issue\":\"rapproche\",\"reference\":\"$EN_B\"}")")"
chk "rapprocher de l'engin de la commune : 200 ; une seconde décision : 409" "200|rapproche|$EN_A|409" \
    "$(envoyer POST "/releves-terrain/elements/$EL/decision" "$T_DA" "$(json "{\"issue\":\"rapproche\",\"reference\":\"$EN_A\"}")")|$(val "d['issue']")|$(val "d['rapproche_de']")|$(envoyer POST "/releves-terrain/elements/$EL/decision" "$T_DA" "$(json '{"issue":"rejete","motif":"TEST changement d avis"}')")"
chk "intégrée dans le circuit prévu : son itinéraire dessiné est gardé, le trajet relevé entre en tronçon (type non renseigné, dit)" \
    "201|prevu_garde|kmz_prevu|$TRACE_PREVUE|1|1" \
    "$(envoyer POST "/releves-terrain/$C2/integration" "$T_DA" "$(json '{"valider":true}')")|$(val "d['bilan']['itineraire']")|$(sql "SELECT trace_source FROM circuits WHERE id = '$CI_PREVU'")|$(sql "SELECT md5(ST_AsText(trace)) FROM circuits WHERE id = '$CI_PREVU'")|$(sql "SELECT count(*) FROM troncons_circuits WHERE circuit_id = '$CI_PREVU' AND mode_collecte IS NULL")|$(val "int(any('non renseigné' in a for a in d['bilan']['avis']))")"

echo
echo "9. L'export (F6.7) et le journal (F6.8)"
code=$(curl -s -o "$T/e.gpx" -w '%{http_code}' "$API/releves-terrain/$C1/fichier?format=gpx" -H "Authorization: Bearer $T_DA")
chk "GPX : trois arrêts, deux segments de trace" "200|3|2" "$code|$(grep -c '<wpt ' "$T/e.gpx")|$(grep -c '<trkseg>' "$T/e.gpx")"
code=$(curl -s -o "$T/e.kml" -w '%{http_code}' "$API/releves-terrain/$C1/fichier?format=kml" -H "Authorization: Bearer $T_DA")
chk "KML : trois arrêts dans « Waypoints », le tracé" "200|3|1" "$code|$(grep -o '<Point>' "$T/e.kml" | wc -l)|$(grep -c 'MultiGeometry' "$T/e.kml")"
curl -s -o "$T/r.json" "$API/releves-terrain/$C1/fichier?format=geojson" -H "Authorization: Bearer $T_F"
chk "GeoJSON (lu par la FNCT) : les arrêts, le tracé, chaque tronçon avec son type" "3|1|porte_a_porte,conteneurs" \
    "$(val "sum(1 for f in d['features'] if f['properties']['element'] == 'arret')")|$(val "sum(1 for f in d['features'] if f['properties']['element'] == 'trace')")|$(val "','.join(f['properties']['mode_collecte'] for f in d['features'] if f['properties']['element'] == 'troncon')")"
chk "le fichier ne nomme pas l'agent" "0|0|0" "$(grep -c 'Agent Nomme' "$T/e.gpx")|$(grep -c 'Agent Nomme' "$T/e.kml")|$(grep -c 'Agent Nomme' "$T/r.json")"
chk "au journal d'audit : intégration, rejet et validation (états de la session), par le directeur" "integree,rejetee,validee|$DIR_A" \
    "$(sql "SELECT string_agg(DISTINCT new_data->>'etat', ',' ORDER BY new_data->>'etat') FROM audit_log WHERE table_name = 'terrain_sessions' AND operation = 'UPDATE' AND record_id IN ('$C1','$C3')")|$(sql "SELECT string_agg(DISTINCT changed_by::text, ',') FROM audit_log WHERE table_name = 'terrain_sessions' AND operation = 'UPDATE' AND record_id = '$C1'")"
chk "… et les décisions, corrections, rattachements, la décision sur l'élément ; jamais une position corrigée" "1|1|1|1|0" \
    "$(sql "SELECT (count(*) >= 2)::int FROM audit_log WHERE table_name = 'terrain_decisions' AND commune_id = '$A'")|$(sql "SELECT (count(*) = 6)::int FROM audit_log WHERE table_name = 'terrain_corrections' AND commune_id = '$A'")|$(sql "SELECT (count(*) = 3)::int FROM audit_log WHERE table_name = 'terrain_rattachements' AND commune_id = '$A'")|$(sql "SELECT count(*) FROM audit_log WHERE table_name = 'terrain_elements_proposes' AND record_id = '$EL'")|$(sql "SELECT count(*) FROM audit_log WHERE table_name = 'terrain_corrections' AND (new_data ? 'latitude' OR new_data ? 'longitude')")"
chk "les tronçons du circuit entrent au journal sans leur géométrie" "1|0" \
    "$(sql "SELECT (count(*) >= 3)::int FROM audit_log WHERE table_name = 'troncons_circuits' AND commune_id = '$A'")|$(sql "SELECT count(*) FROM audit_log WHERE table_name = 'troncons_circuits' AND new_data ? 'geom'")"

echo
echo "10. Le même service que l'import GPX/KML"
chk "l'import d'un fichier et l'intégration d'un relevé posent par la même fonction (services/poseReleve.ts)" "1|1|0" \
    "$(grep -c 'poserReleve(client' src/routes/pointsCollecte.routes.ts)|$(grep -c 'poserReleve(client' src/routes/relevesTerrain.routes.ts)|$(grep -c 'INSERT INTO points_collecte' src/routes/relevesTerrain.routes.ts)"

echo
echo "Aucune commune réelle n'a reçu de ligne"
base_reelle_intacte "pendant la campagne"
nettoyer_c
chk "ses communes de test, leur zone de dépôt, leurs circuits et ses comptes temporaires sont effacés" "0|0|0|0" \
    "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM terrain_sessions WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM troncons_circuits WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM users WHERE email LIKE 'test.compte.%@siipi.tn'")"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
