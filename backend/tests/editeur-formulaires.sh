#!/usr/bin/env bash
# =============================================================================
# Jalon F, F1b — l'éditeur simple de formulaires dans SIIPI (migration 113).
# docs/specs_metier/SPEC_F_releve_terrain.md § F1b ; format :
# docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md.
#
# Critère de sortie de F1b, en entier : « Un formulaire de relevé de circuit, avec
# trajet, tronçon, points et listes d'engins et de personnel, est créé et publié
# entièrement dans SIIPI, puis exporté et rouvert dans Kobo sans erreur. »
# ÉCART ASSUMÉ : la liste du personnel est écartée tant que le point ouvert 2
# (DECISIONS_2026-11-12.md § 3) n'est pas tranché — lignes rouges : aucun nom
# d'agent servi. Une question qui la nomme est neutralisée, la campagne le prouve,
# et l'export joint personnel.csv VIDE (ses en-têtes, aucune ligne) pour que Kobo
# déploie le formulaire. « Rouvert dans Kobo » ne se joue pas ici (aucun Kobo sur
# la pile d'essai) : le fichier exporté est RETÉLÉVERSÉ par la route de F1, qui
# l'accepte et en tire la même définition. La réouverture dans Kobo reste à faire
# par une personne.
#
# Elle commence par ce que la plateforme REFUSE : sans compte, un prestataire, un
# citoyen, un agent de terrain ; une définition mal formée (des enfants sous une
# question, une version XLSForm sur deux lignes) ; une définition qui sort du sous-ensemble,
# refusée PAR LE CONTRÔLE DE F1, avec ses messages, chaque erreur rattachée à la
# question qu'elle vise (type non lu, vidéo, seconde trace, liste SIIPI inconnue,
# fonction non lue, renvoi vers une question absente, nom réservé, répétition
# dans une répétition) ; une commune qui écrit chez une autre ; la FNCT qui écrit
# dans une commune ; une commune qui part d'un formulaire qui n'est pas un type ;
# un brouillon téléversé ou publié qu'on réécrirait (API puis base). Puis le
# parcours : contrôle, création, réenregistrement du brouillon, publication,
# export, retéléversement du fichier exporté, nouvelle version ; enfin F1b.8 :
# partir du formulaire type de la FNCT (inchangé, neutralisations et réglage du
# trajet compris), et la FNCT qui enregistre un formulaire de l'éditeur comme
# formulaire type.
#
# Tout s'écrit dans deux communes de test, avec des comptes temporaires, et dans
# des formulaires nationaux créés ici, effacés en partant par leur identifiant ;
# le formulaire type du seed n'est que lu, et la campagne le prouve.
#
#   docker compose exec -T api npm run test:editeur-formulaires
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0
T=$(mktemp -d)
DOSSIER="${SIIPI_FICHIERS_DIR:-/var/siipi/fichiers}"
CODE_TYPE=collecte_donnees_primaires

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
# recevoir <chemin> <jeton> <fichier> : le code HTTP, le corps brut dans <fichier>.
recevoir() { curl -s -o "$3" -w '%{http_code}' "$API$1" -H "Authorization: Bearer $2"; }
json() { echo "$1" > "$T/j.json"; echo "$T/j.json"; }
refus_sql() { $PSQL -c "$1" 2>&1 | grep -c "$2" | head -1; }
# corps_fichier <xlsx> : le corps d'un téléversement de F1.
corps_fichier() {
  python3 -c "
import base64, json, sys
print(json.dumps({'nomFichier': sys.argv[1].rsplit('/', 1)[-1], 'contenu': base64.b64encode(open(sys.argv[1], 'rb').read()).decode()}))" "$1" > "$T/corps.json"
}

A=test_f1b_a
B=test_f1b_b
ESSAI_C="'$A','$B'"
. tests/outils/comptes_temporaires.sh
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh

# Les formulaires nationaux de la campagne (notés à leur création), leurs lignes au
# journal ; puis les fichiers que plus aucune version n'emploie (un fichier est rangé
# par son empreinte : celui d'un formulaire réel n'est jamais touché).
nationaux_essai() {
  local ids
  ids=$(grep -E '^[0-9a-f-]{36}$' "$T/nationaux" 2>/dev/null | sed "s/.*/'&'/" | paste -sd, -)
  echo "${ids:-'00000000-0000-0000-0000-000000000000'}"
}
noter_national() { echo "$1" >> "$T/nationaux"; }
noter_chemins() {
  $PSQL -c "SELECT DISTINCT fichier_chemin FROM formulaires_terrain_versions WHERE formulaire_id IN
              (SELECT id FROM formulaires_terrain WHERE id IN ($(nationaux_essai)) OR commune_id IN ($ESSAI_C))" 2>/dev/null >> "$T/chemins_essai" || true
}
effacer_nationaux_essai() {
  local N; N=$(nationaux_essai)
  noter_chemins
  $PSQL -c "DELETE FROM audit_log WHERE table_name LIKE 'formulaires_terrain%' AND (record_id IN (
              SELECT id::text FROM formulaires_terrain WHERE commune_id IS NULL AND id IN ($N)
              UNION SELECT v.id::text FROM formulaires_terrain_versions v WHERE v.formulaire_id IN ($N)
              UNION SELECT a.id::text FROM formulaires_terrain_affectations a WHERE a.formulaire_id IN ($N)));" >/dev/null 2>&1
  $PSQL -c "UPDATE formulaires_terrain SET copie_de_version_id = NULL WHERE commune_id IN ($ESSAI_C);" >/dev/null 2>&1
  $PSQL -c "DELETE FROM formulaires_terrain WHERE commune_id IS NULL AND id IN ($N);" >/dev/null 2>&1
}
retirer_fichiers_essai() {
  local c
  [ -f "$T/chemins_essai" ] || return 0
  sort -u "$T/chemins_essai" | while IFS= read -r c; do
    [ -n "$c" ] || continue
    case "$c" in _formulaires_terrain/*) ;; *) continue ;; esac
    [ "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE fichier_chemin = '$c'")" = "0" ] && rm -f "$DOSSIER/$c"
  done
  return 0
}
nettoyer_c() {
  effacer_nationaux_essai
  effacer_communes_essai "$ESSAI_C"
  retirer_comptes_temporaires
  effacer_communes_essai "$ESSAI_C"
  retirer_fichiers_essai
}
nettoyer_c
trap 'nettoyer_c; rm -rf "$T"' EXIT
releve_base_reelle

empreinte_type() { sql "SELECT md5(string_agg(f::text || v::text, ',' ORDER BY v.numero)) FROM formulaires_terrain f JOIN formulaires_terrain_versions v ON v.formulaire_id = f.id WHERE f.commune_id IS NULL AND f.est_type AND f.code = '$CODE_TYPE'"; }
TYPE_AVANT=$(empreinte_type)

commune_essai "$A" "TEST Commune A de l'éditeur"
commune_essai "$B" "TEST Commune B de l'éditeur"
compte_temporaire admin_commune "$A" "Directeur A de l'éditeur"; T_A=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire admin_commune "$B" "Directeur B de l'éditeur"; T_B=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire gestionnaire_prestataire "$A" "Prestataire de l'éditeur"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire citoyen "$A" "Citoyen de l'éditeur"; T_C=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire super_admin_fnct "" "Agent FNCT de l'éditeur"; T_F=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$A" "Agent de terrain de l'éditeur"; T_AG=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
[ -n "$T_A" ] && [ -n "$T_B" ] && [ -n "$T_P" ] && [ -n "$T_C" ] && [ -n "$T_F" ] && [ -n "$T_AG" ] \
  || { echo "API injoignable sur $API, ou comptes temporaires refusés" >&2; exit 1; }

# Les définitions, telles que l'éditeur les envoie : un arbre de nœuds (les champs
# calculés par le contrôle — ligne, role, listes_siipi, fichiers, trace — absents).
# Les blocs propres à SIIPI sont ceux que pose l'éditeur : trajet (geotrace et ses
# deux réglages), tronçon (groupe troncon), point (répétition point avec sa
# position), listes siipi_engins, siipi_circuits, siipi_points.
python3 - "$T" <<'PYEOF'
import json, sys, copy
d = sys.argv[1]
L = lambda fr, ar=None: {'fr': fr, 'ar': ar}
def q(type_, nom, fr=None, ar=None, **k):
    n = {'type': type_, 'nom': nom, 'libelle': L(fr, ar) if fr or ar else None}
    n.update(k)
    return n
releve = {
  'formulaire': {'id': 'test_f1b_releve', 'titre': L('Relevé de circuit (éditeur)', 'رفع الدائرة (المحرر)'), 'version': None, 'langue_defaut': 'fr'},
  'questions': [
    q('start', 'debut'), q('end', 'fin'), q('today', 'jour'),
    q('geotrace', 'trajet', 'Trajet', 'المسار'),
    q('calculate', 'trajet_intervalle_s', calcul='10'),
    q('calculate', 'trajet_distance_m', calcul="''"),
    q('select_one_from_file', 'engin', 'Engin', 'الآلية', requis=True, fichier='siipi_engins.csv'),
    q('select_one_from_file', 'circuit', 'Circuit', 'الدائرة', fichier='siipi_circuits.csv'),
    q('datetime', 'heure_depart', 'Heure de départ', 'ساعة الانطلاق'),
    q('note', 'consigne', 'Relevez chaque tronçon puis chaque point.', 'ارفع كل مقطع ثم كل نقطة.'),
    q('groupe', 'troncon', 'Tronçon', 'المقطع', enfants=[
      q('select_one', 'etat_troncon', 'État du tronçon', 'حالة المقطع', requis=True, liste='etat'),
      q('text', 'observation', 'Observation', 'ملاحظة', relevant="${etat_troncon} = 'sale'"),
      q('select_multiple', 'dechets_vus', 'Déchets vus', 'النفايات الملاحظة', liste='dechets'),
    ]),
    q('repetition', 'point', 'Points', 'النقاط', enfants=[
      q('geopoint', 'position', 'Position', 'الموقع', requis=True),
      q('select_one', 'type_point', 'Type de point', 'نوع النقطة', requis=True, liste='type_point'),
      q('select_one_from_file', 'point_siipi', 'Point connu', 'نقطة معروفة', fichier='siipi_points.csv', relevant="${type_point} = 'point_collecte'"),
      q('integer', 'nb_bacs', 'Nombre de bacs', 'عدد الحاويات', contrainte='. >= 0', message_contrainte=L('Un nombre positif.', 'عدد موجب.')),
      q('decimal', 'volume_m3', 'Volume estimé (m³)', 'الحجم المقدر (م³)'),
      q('image', 'photo', 'Photo', 'صورة', parametres={'max-pixels': '2048'}),
      q('audio', 'commentaire_oral', 'Commentaire oral', 'تعليق صوتي'),
    ]),
    q('date', 'date_controle', 'Date du contrôle', 'تاريخ المراقبة'),
  ],
  'listes': {
    'etat': [{'nom': 'propre', 'libelle': L('Propre', 'نظيف')}, {'nom': 'sale', 'libelle': L('Sale', 'متّسخ')}],
    'dechets': [{'nom': 'menagers', 'libelle': L('Ménagers', 'منزلية')}, {'nom': 'gravats', 'libelle': L('Gravats', 'ردم')}],
    'type_point': [{'nom': 'point_noir', 'libelle': L('Point noir', 'نقطة سوداء')}, {'nom': 'point_collecte', 'libelle': L('Point de collecte', 'نقطة تجميع')}],
  },
}
json.dump({'definition': releve}, open(f'{d}/releve.json', 'w'))
# La même, libellé du tronçon changé : le réenregistrement du brouillon.
r2 = copy.deepcopy(releve); r2['questions'][10]['libelle'] = L('Tronçon de rue', 'مقطع الطريق')
json.dump({'definition': r2}, open(f'{d}/releve_modifie.json', 'w'))

def variante(nom, modifier):
    v = copy.deepcopy(releve); v['formulaire']['id'] = 'test_f1b_refus'; modifier(v)
    json.dump({'definition': v}, open(f'{d}/{nom}.json', 'w'))
variante('geoshape', lambda v: v['questions'].insert(9, q('geoshape', 'zone', 'Zone', 'المنطقة')))
variante('video', lambda v: v['questions'].insert(9, q('video', 'film', 'Film', 'فيديو')))
variante('seconde_trace', lambda v: v['questions'][11]['enfants'].append(q('geotrace', 'trace_point', 'Trace', 'مسار')))
variante('liste_inconnue', lambda v: v['questions'].insert(9, q('select_one_from_file', 'bac', 'Bac', 'حاوية', fichier='siipi_bacs.csv')))
variante('fonction', lambda v: v['questions'][10]['enfants'][1].update(relevant='count(${dechets_vus}) > 1'))
variante('renvoi', lambda v: v['questions'][10]['enfants'][1].update(relevant="${absente} = 'x'"))
variante('reserve', lambda v: v['questions'].insert(9, q('text', 'siipi_note', 'Note', 'ملاحظة')))
variante('repetition_imbriquee', lambda v: v['questions'][11]['enfants'].append(q('repetition', 'sous_points', 'Sous-points', 'نقاط فرعية', enfants=[q('text', 'x', 'X', 'س')])))
# Ce qui désigne une personne : NEUTRALISÉ, pas refusé (DECISIONS_2026-11-12 § 3).
def personnes(v):
    v['formulaire']['id'] = 'test_f1b_personnes'
    v['questions'].insert(9, q('select_one_from_file', 'chauffeur', 'Chauffeur', 'السائق', fichier='siipi_personnel.csv'))
    v['questions'].insert(10, q('text', 'nom_et_prenom', 'Nom et prénom du chauffeur', 'الاسم واللقب'))
    v['questions'].insert(11, q('username', 'compte'))
json.dump({'definition': (lambda v: (personnes(v), v)[1])(copy.deepcopy(releve))}, open(f'{d}/personnes.json', 'w'))
# Des enfants sous une question qui n'est pas un groupe : ils disparaîtraient à l'écriture.
v = copy.deepcopy(releve); v['questions'][8]['enfants'] = [q('text', 't1', 'T1', 'ت1')]
json.dump({'definition': v}, open(f'{d}/enfants_hors_groupe.json', 'w'))
# Une version XLSForm sur deux lignes : elle entrerait telle quelle dans settings.
v = copy.deepcopy(releve); v['formulaire']['version'] = '1\n2'
json.dump({'definition': v}, open(f'{d}/version_deux_lignes.json', 'w'))
# Un formulaire qui ne garde aucune question de son départ annoncé.
json.dump({'definition': {'formulaire': {'id': 'test_f1b_sans_lien', 'titre': L('TEST sans lien', 'اختبار')},
                          'questions': [q('text', 'test_seule', 'Seule', 'وحيدة')]}}, open(f'{d}/sans_lien.json', 'w'))
# Mal formées : refusées par le schéma, avant tout contrôle.
json.dump({'definition': {'formulaire': releve['formulaire'], 'questions': 'trajet'}}, open(f'{d}/pas_une_liste.json', 'w'))
v = copy.deepcopy(releve); v['questions'][10]['enfants'][0]['liste'] = 'etat or_other'
json.dump({'definition': v}, open(f'{d}/liste_detournee.json', 'w'))
# Le national de la FNCT, plus court.
nat = copy.deepcopy(releve); nat['formulaire']['id'] = 'test_f1b_national'; nat['formulaire']['titre'] = L('TEST national de l’éditeur', 'اختبار وطني')
json.dump({'definition': nat}, open(f'{d}/national.json', 'w'))
PYEOF

echo
echo "1. Sans compte, un prestataire, un citoyen : rien"
chk "sans jeton : 401" 401 "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API/formulaires-terrain/editeur/controle" -H 'Content-Type: application/json' --data-binary "@$T/releve.json")"
chk "prestataire et citoyen : 403 au contrôle, 403 à la création" "403|403|403|403" \
    "$(envoyer POST /formulaires-terrain/editeur/controle "$T_P" "$T/releve.json")|$(envoyer POST /formulaires-terrain/editeur/controle "$T_C" "$T/releve.json")|$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_P" "$T/releve.json")|$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_C" "$T/releve.json")"

echo
echo "2. Une définition mal formée : refusée par le schéma, en mots"
chk "questions qui ne sont pas une liste : 400" 400 "$(envoyer POST /formulaires-terrain/editeur/controle "$T_A" "$T/pas_une_liste.json")"
chk "un nom de liste qui glisserait « or_other » dans la ligne de type : 400, la question nommée" "400|1" \
    "$(envoyer POST /formulaires-terrain/editeur/controle "$T_A" "$T/liste_detournee.json")|$(val "int('etat_troncon' in d['error'])")"
chk "des enfants sous une question qui n'est pas un groupe : 400, la question nommée, rien d'inscrit" "400|1|0" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/enfants_hors_groupe.json")|$(val "int('heure_depart' in d['error'] and 'groupe' in d['error'])")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id = '$A'")"
chk "une version XLSForm sur deux lignes : 400" "400|1" \
    "$(envoyer POST /formulaires-terrain/editeur/controle "$T_A" "$T/version_deux_lignes.json")|$(val "int('version' in json.dumps(d, ensure_ascii=False).lower())")"

echo
echo "3. Hors du sous-ensemble : refusée par LE CONTRÔLE DE F1, la question nommée"
refus_edite() {  # $1 = variante, $2 = fragment du message de F1, $3 = élément visé
  envoyer POST /formulaires-terrain/editeur/controle "$T_A" "$T/$1.json" >/dev/null
  val "int(not d['valide'] and d['definition'] is None and any('''$2''' in e['message'] and e['element'] == '$3' for e in d['erreurs']))"
}
chk "un type non lu (geoshape)" 1 "$(refus_edite geoshape 'le type geoshape n’est pas lu par l’application' zone)"
chk "la vidéo : « l’agent prend une vidéo à tout moment »" 1 "$(refus_edite video 'le type video n’est pas lu. Retirez la question' film)"
chk "une seconde trace dans les points" 1 "$(refus_edite seconde_trace 'une seule trace par formulaire, la question trajet' trace_point)"
chk "une liste SIIPI qui n'existe pas" 1 "$(refus_edite liste_inconnue 'la liste siipi_bacs n’existe pas dans SIIPI' bac)"
chk "une fonction non lue (count)" 1 "$(refus_edite fonction 'la fonction count n’est pas lue' observation)"
chk "un renvoi vers une question absente" 1 "$(refus_edite renvoi '${absente} ne désigne aucune question' observation)"
chk "un nom réservé (siipi_…)" 1 "$(refus_edite reserve 'siipi_note est un nom réservé par SIIPI' siipi_note)"
chk "une répétition dans une répétition" 1 "$(refus_edite repetition_imbriquee 'un groupe répété ne peut pas en contenir un autre' sous_points)"
chk "à la création : 422, la question nommée dans le message, rien n'est inscrit" "422|1|0" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/geoshape.json")|$(val "int(d['error'].startswith('Formulaire refusé (1 erreur) : zone — Ligne'))")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id = '$A'")"

echo
echo "4. Ce qui désigne une personne est neutralisé, jamais servi (lignes rouges)"
envoyer POST /formulaires-terrain/editeur/controle "$T_A" "$T/personnes.json" >/dev/null
chk "valide ; siipi_personnel, « Nom et prénom » et username neutralisés ; la liste du personnel n'est pas servie" "True|chauffeur,compte,nom_et_prenom|siipi_circuits,siipi_engins,siipi_points" \
    "$(val "d['valide']")|$(val "','.join(sorted(n['nom'] for n in d['definition']['neutralises']))")|$(val "','.join(sorted(l['nom'] for l in d['definition']['listes_siipi']))")"
chk "la question du personnel ne porte aucune liste servie" "None" "$(val "[x for x in d['definition']['questions'] if x['nom'] == 'chauffeur'][0]['liste_siipi']")"

echo
echo "5. Une commune n'écrit pas chez une autre ; la FNCT n'écrit pas dans une commune"
chk "B dans la commune A : 404" 404 "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_B" "$T/releve.json")"
chk "la FNCT avec communeId : 403" 403 "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_F" "$T/releve.json")"

echo
echo "6. Le relevé de circuit, conçu entièrement dans SIIPI (critère de sortie)"
chk "contrôle : valide ; trajet (10 s), tronçon, points, listes d'engins, de circuits et de points" "200|True|10|formulaire|troncon|point|siipi_circuits,siipi_engins,siipi_points|0" \
    "$(envoyer POST /formulaires-terrain/editeur/controle "$T_A" "$T/releve.json")|$(val "d['valide']")|$(val "d['definition']['trace']['intervalle_s']")|$(val "d['definition']['trace']['intervalle_origine']")|$(val "d['definition']['troncon']")|$(val "d['definition']['point']")|$(val "','.join(sorted(l['nom'] for l in d['definition']['listes_siipi']))")|$(val "len(d['erreurs'])")"
chk "bilingue : les deux langues lues, aucun avis de libellé arabe manquant" "fr,ar|0" \
    "$(val "','.join(d['definition']['formulaire']['langues'])")|$(val "sum(1 for a in d['avis'] if 'libellé arabe' in a['message'])")"
cp "$T/r.json" "$T/controle_releve.json"
chk "création par le directeur de A : 201, version 1 en brouillon" "201|1|brouillon" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/releve.json")|$(val "d['version']['numero']")|$(val "d['version']['etat']")"
F_R=$(val "d['formulaireId']"); V1=$(val "d['version']['id']")
chk "en base : origine editeur, le classeur nommé d'après le code, la version XLSForm datée du jour de Tunis, à la seconde, numérotée" "editeur|test_f1b_releve.xlsx|$(node -e "console.log(new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Tunis'}).format(new Date()).replace(/-/g,''))")|1" \
    "$(sql "SELECT origine FROM formulaires_terrain_versions WHERE id = '$V1'")|$(sql "SELECT fichier_nom FROM formulaires_terrain_versions WHERE id = '$V1'")|$(sql "SELECT left(version_xlsform, 8) FROM formulaires_terrain_versions WHERE id = '$V1'")|$(sql "SELECT (version_xlsform ~ '^[0-9]{14}_v1$')::int FROM formulaires_terrain_versions WHERE id = '$V1'")"
CHEMIN_V1=$(sql "SELECT fichier_chemin FROM formulaires_terrain_versions WHERE id = '$V1'"); echo "$CHEMIN_V1" >> "$T/chemins_essai"
chk "le classeur est sur le volume, et son empreinte est celle de la version" "$(sql "SELECT fichier_sha256 FROM formulaires_terrain_versions WHERE id = '$V1'")" \
    "$(sha256sum "$DOSSIER/$CHEMIN_V1" 2>/dev/null | cut -d' ' -f1)"
chk "la définition gardée est celle que le contrôle de F1 a rendue (hors version XLSForm)" 1 \
    "$(envoyer GET "/formulaires-terrain/versions/$V1" "$T_A" >/dev/null; python3 -c "
import json
a = json.load(open('$T/r.json'))['definition']; b = json.load(open('$T/controle_releve.json'))['definition']
for x in (a, b): x['formulaire']['version'] = None
print(int(a == b))")"
chk "un même code dans la commune : 409" 409 "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/releve.json")"

echo
echo "7. Le brouillon de l'éditeur se réenregistre ; sa définition et son classeur changent ensemble"
chk "réenregistrer : 200, toujours la version 1, le libellé du tronçon changé" "200|1|Tronçon de rue|1" \
    "$(envoyer PUT "/formulaires-terrain/versions/$V1/definition" "$T_A" "$T/releve_modifie.json")|$(val "d['version']['numero']")|$(envoyer GET "/formulaires-terrain/versions/$V1" "$T_A" >/dev/null; val "[x for x in d['definition']['questions'] if x['nom'] == 'troncon'][0]['libelle']['fr']")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R'")"
CHEMIN_V1B=$(sql "SELECT fichier_chemin FROM formulaires_terrain_versions WHERE id = '$V1'"); echo "$CHEMIN_V1B" >> "$T/chemins_essai"
chk "un autre classeur, à la nouvelle empreinte ; le précédent reste sur le volume (rien ne s'efface)" "1|1|1" \
    "$([ "$CHEMIN_V1B" != "$CHEMIN_V1" ] && echo 1 || echo 0)|$([ "$(sha256sum "$DOSSIER/$CHEMIN_V1B" | cut -d' ' -f1)" = "$(sql "SELECT fichier_sha256 FROM formulaires_terrain_versions WHERE id = '$V1'")" ] && echo 1 || echo 0)|$([ -f "$DOSSIER/$CHEMIN_V1" ] && echo 1 || echo 0)"
chk "B ne réenregistre pas le brouillon de A (404) ; la FNCT non plus (403)" "404|403" \
    "$(envoyer PUT "/formulaires-terrain/versions/$V1/definition" "$T_B" "$T/releve.json")|$(envoyer PUT "/formulaires-terrain/versions/$V1/definition" "$T_F" "$T/releve.json")"

echo
echo "8. Publiée, affectée à sa commune, en service pour elle seule"
chk "publication par A : 200" "200|publie" "$(envoyer POST "/formulaires-terrain/versions/$V1/publication" "$T_A")|$(val "d['etat']")"
chk "en service dans A ; B ne la lit pas" "1|404" \
    "$(envoyer GET "/formulaires-terrain/en-service?communeId=$A" "$T_A" >/dev/null; val "sum(1 for x in d if x['version_id'] == '$V1')")|$(envoyer GET "/formulaires-terrain/$F_R" "$T_B")"
chk "publiée, elle ne se réenregistre plus (409)" "409|1" \
    "$(envoyer PUT "/formulaires-terrain/versions/$V1/definition" "$T_A" "$T/releve.json")|$(val "int('publiée' in d['error'])")"
chk "en base : ni sa définition ni son classeur ne changent" "1|1" \
    "$(refus_sql "UPDATE formulaires_terrain_versions SET definition = definition || '{\"x\":1}' WHERE id = '$V1'" 'VERSION_FIGEE')|$(refus_sql "UPDATE formulaires_terrain_versions SET fichier_nom = 'autre.xlsx' WHERE id = '$V1'" 'VERSION_FIGEE')"
chk "en base : l’origine d’une version ne change pas" 1 \
    "$(refus_sql "UPDATE formulaires_terrain_versions SET origine = 'autre' WHERE id = '$V1'" 'VERSION_FIGEE')"

echo
echo "9. L'export XLSForm (F1b.7), puis le fichier exporté retéléversé par la route de F1"
chk "export : 200, une archive zip" "200|application/zip" \
    "$(recevoir "/formulaires-terrain/versions/$V1/export" "$T_A" "$T/export.zip")|$(curl -s -o /dev/null -w '%{content_type}' "$API/formulaires-terrain/versions/$V1/export" -H "Authorization: Bearer $T_A")"
python3 - "$T" <<'PYEOF'
import sys, zipfile, json
d = sys.argv[1]
z = zipfile.ZipFile(f'{d}/export.zip')
noms = sorted(z.namelist())
open(f'{d}/export.xlsx', 'wb').write(z.read('test_f1b_releve.xlsx'))
json.dump({'noms': noms, 'engins': z.read('siipi_engins.csv').decode().strip(), 'points': z.read('siipi_points.csv').decode().strip()}, open(f'{d}/archive.json', 'w'))
PYEOF
chk "l'archive : le classeur, les trois listes SIIPI, un LISEZMOI — aucune liste du personnel" \
    "LISEZMOI.txt,siipi_circuits.csv,siipi_engins.csv,siipi_points.csv,test_f1b_releve.xlsx" \
    "$(python3 -c "import json;print(','.join(json.load(open('$T/archive.json'))['noms']))")"
chk "les CSV portent les colonnes servies, sans ligne (aucun nom de chauffeur)" "name,label,immatriculation,type,type_formulaire,classe_collecte,capacite_m3|name,label,circuit_id,voyage,ordre,type,lat,lng" \
    "$(python3 -c "import json;a=json.load(open('$T/archive.json'));print(a['engins']+'|'+a['points'])")"
chk "l'export de A : introuvable pour B (404), refusé au prestataire, au citoyen et à l'agent de terrain (403)" "404|403|403|403" \
    "$(recevoir "/formulaires-terrain/versions/$V1/export" "$T_B" "$T/x.zip")|$(recevoir "/formulaires-terrain/versions/$V1/export" "$T_P" "$T/x.zip")|$(recevoir "/formulaires-terrain/versions/$V1/export" "$T_C" "$T/x.zip")|$(recevoir "/formulaires-terrain/versions/$V1/export" "$T_AG" "$T/x.zip")"
chk "l'agent de terrain (rôle du téléphone) : 403 au contrôle, à la création, à la nouvelle version, au réenregistrement" "403|403|403|403" \
    "$(envoyer POST /formulaires-terrain/editeur/controle "$T_AG" "$T/releve.json")|$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_AG" "$T/releve.json")|$(envoyer POST "/formulaires-terrain/$F_R/editeur" "$T_AG" "$T/releve.json")|$(envoyer PUT "/formulaires-terrain/versions/$V1/definition" "$T_AG" "$T/releve.json")"
chk "le classeur exporté est le fichier d'origine de la version, à l'octet près" "$(sql "SELECT fichier_sha256 FROM formulaires_terrain_versions WHERE id = '$V1'")" \
    "$(sha256sum "$T/export.xlsx" | cut -d' ' -f1)"
corps_fichier "$T/export.xlsx"
chk "le classeur exporté passe le contrôle de F1 sans erreur" "200|True|0" \
    "$(envoyer POST /formulaires-terrain/controle "$T_A" "$T/corps.json")|$(val "d['valide']")|$(val "len(d['erreurs'])")"
chk "retéléversé en nouvelle version (route de F1) : 201, version 2, origine téléversement" "201|2|televersement" \
    "$(envoyer POST "/formulaires-terrain/$F_R/versions" "$T_A" "$T/corps.json")|$(val "d['version']['numero']")|$(sql "SELECT origine FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R' AND numero = 2")"
V2=$(val "d['version']['id']")
chk "la définition relue du fichier exporté est celle de la version 1, à l'identique" 1 \
    "$(sql "SELECT (a.definition = b.definition)::int FROM formulaires_terrain_versions a, formulaires_terrain_versions b WHERE a.id = '$V1' AND b.id = '$V2'")"
chk "téléversé comme formulaire nouveau par la commune B : accepté (201)" 201 \
    "$(envoyer POST "/formulaires-terrain?communeId=$B" "$T_B" "$T/corps.json")"
chk "un brouillon téléversé ne se réenregistre pas par l'éditeur (409) ; en base, son fichier ne change pas" "409|1" \
    "$(envoyer PUT "/formulaires-terrain/versions/$V2/definition" "$T_A" "$T/releve.json")|$(refus_sql "UPDATE formulaires_terrain_versions SET fichier_nom = 'autre.xlsx' WHERE id = '$V2'" 'VERSION_FIGEE')"

echo
echo "10. Une nouvelle version conçue dans l'éditeur"
chk "depuis la version publiée : 201, version 3, origine editeur, le code du formulaire gardé" "201|3|editeur|test_f1b_releve" \
    "$(envoyer POST "/formulaires-terrain/$F_R/editeur" "$T_A" "$T/releve_modifie.json")|$(val "d['version']['numero']")|$(sql "SELECT origine FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R' AND numero = 3")|$(sql "SELECT definition->'formulaire'->>'id' FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R' AND numero = 3")"
chk "B (404) et la FNCT (403) n'y ajoutent rien" "404|403|3" \
    "$(envoyer POST "/formulaires-terrain/$F_R/editeur" "$T_B" "$T/releve.json")|$(envoyer POST "/formulaires-terrain/$F_R/editeur" "$T_F" "$T/releve.json")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R'")"
chk "une version hors du sous-ensemble : 422, aucune version de plus" "422|3" \
    "$(envoyer POST "/formulaires-terrain/$F_R/editeur" "$T_A" "$T/video.json")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R'")"
chk "un double envoi : 200, le brouillon 3 rendu, aucune version de plus" "200|3|3" \
    "$(envoyer POST "/formulaires-terrain/$F_R/editeur" "$T_A" "$T/releve_modifie.json")|$(val "d['version']['numero']")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R'")"
chk "la version XLSForm de la version 3 porte son numéro, et n'est pas celle de la version 1" "1|1" \
    "$(sql "SELECT (version_xlsform ~ '^[0-9]{14}_v3$')::int FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R' AND numero = 3")|$(sql "SELECT (a.version_xlsform <> b.version_xlsform)::int FROM formulaires_terrain_versions a, formulaires_terrain_versions b WHERE a.formulaire_id = '$F_R' AND a.numero = 1 AND b.formulaire_id = '$F_R' AND b.numero = 3")"
python3 -c "
import json; d = json.load(open('$T/releve.json'))
d['definition']['formulaire']['version'] = '$(sql "SELECT version_xlsform FROM formulaires_terrain_versions WHERE id = '$V1'")'
json.dump(d, open('$T/version_prise.json', 'w'))"
chk "une version XLSForm déjà portée par la version 1 : 409, aucune version de plus" "409|1|3" \
    "$(envoyer POST "/formulaires-terrain/$F_R/editeur" "$T_A" "$T/version_prise.json")|$(val "int('version 1' in d['error'])")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_R'")"

echo
echo "11. Partir d'un formulaire type (F1b.8) : le formulaire de la FNCT, inchangé"
VT=$(sql "SELECT v.id FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE f.commune_id IS NULL AND f.est_type AND f.code = '$CODE_TYPE' AND v.etat = 'publie'")
chk "le formulaire type du seed a une version publiée" 1 "$([ -n "$VT" ] && echo 1 || echo 0)"
VT=${VT:-00000000-0000-0000-0000-000000000000}
envoyer GET "/formulaires-terrain/versions/$VT" "$T_A" >/dev/null
python3 -c "
import json
v = json.load(open('$T/r.json'))
d = v['definition']; d['formulaire']['id'] = 'test_f1b_collecte_a'
json.dump({'definition': d, 'depuisVersionId': '$VT'}, open('$T/depuis_type.json', 'w'))
json.dump({'definition': d, 'depuisVersionId': '$V1'}, open('$T/depuis_non_type.json', 'w'))
json.dump({'neutralises': len(d['neutralises']), 'intervalle': d['trace']['intervalle_s']}, open('$T/type.json', 'w'))
"
chk "une commune ne part pas d'un formulaire qui n'est pas un type (403)" 403 \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/depuis_non_type.json")"
chk "la FNCT non plus : un formulaire de commune n'est pas un départ (403), rien d'inscrit" "403|0" \
    "$(envoyer POST /formulaires-terrain/editeur "$T_F" "$T/depuis_non_type.json")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IS NULL AND code = 'test_f1b_collecte_a'")"
chk "une définition qui ne garde aucune question du formulaire type ne s'en dit pas partie (409)" "409|0" \
    "$(python3 -c "
import json; d = json.load(open('$T/sans_lien.json')); d['depuisVersionId'] = '$VT'; json.dump(d, open('$T/sans_lien_depuis.json', 'w'))"; envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/sans_lien_depuis.json")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id = '$A' AND code = 'test_f1b_sans_lien'")"
chk "A part du formulaire type : 201, la copie dit d'où elle vient" "201|$VT|editeur" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/depuis_type.json")|$(sql "SELECT copie_de_version_id FROM formulaires_terrain WHERE commune_id = '$A' AND code = 'test_f1b_collecte_a'")|$(sql "SELECT v.origine FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE f.commune_id = '$A' AND f.code = 'test_f1b_collecte_a'")"
VC=$(val "d['version']['id']")
chk "passé par l'éditeur, il garde ses neutralisations et le réglage du trajet écrit par Kobo" \
    "$(python3 -c "import json;t=json.load(open('$T/type.json'));print(f\"{t['neutralises']}|{t['intervalle']}|formulaire\")")" \
    "$(envoyer GET "/formulaires-terrain/versions/$VC" "$T_A" >/dev/null; val "f\"{len(d['definition']['neutralises'])}|{d['definition']['trace']['intervalle_s']}|{d['definition']['trace']['intervalle_origine']}\"")"
chk "sa définition est celle du formulaire type, au code près (hors numéros de ligne)" 1 \
    "$(python3 -c "
import json
a = json.load(open('$T/r.json'))['definition']; b = json.load(open('$T/depuis_type.json'))['definition']
for x in (a, b): x['formulaire']['version'] = None
sans = lambda x: json.loads(json.dumps(x), object_hook=lambda o: {k: v for k, v in o.items() if k != 'ligne'})
print(int(sans(a) == sans(b)))")"
chk "son export joint engins.csv avec les colonnes du formulaire de la FNCT, et personnel.csv VIDE (ses en-têtes, aucune ligne, aucun nom), que Kobo exige" "200|name,label,matricule,id_commune,type_engin|name,label|1" \
    "$(recevoir "/formulaires-terrain/versions/$VC/export" "$T_A" "$T/export_type.zip")|$(python3 -c "import zipfile;print(zipfile.ZipFile('$T/export_type.zip').read('engins.csv').decode().strip())")|$(python3 -c "import zipfile;print(zipfile.ZipFile('$T/export_type.zip').read('personnel.csv').decode().strip())")|$(python3 -c "import zipfile;print(len(zipfile.ZipFile('$T/export_type.zip').read('personnel.csv').decode().strip().splitlines()))")"
python3 - "$T/export_type.zip" > "$T/joints.txt" <<'PYEOF'
import sys, zipfile, re, io
z = zipfile.ZipFile(sys.argv[1]); noms = set(z.namelist())
classeur = zipfile.ZipFile(io.BytesIO(z.read([n for n in noms if n.endswith('.xlsx')][0])))
texte = ' '.join(classeur.read(n).decode('utf-8', 'replace') for n in classeur.namelist() if n.endswith('.xml'))
nommes = set(re.findall(r'select_one_from_file ([A-Za-z0-9_.-]+\.csv)', texte))
nommes |= {f + '.csv' for f in re.findall(r'pulldata\(\s*(?:&apos;|&quot;|[\'"])(\w+)', texte)}
print(f"{int('personnel.csv' in nommes)}|{int(bool(nommes) and nommes <= noms)}")
PYEOF
chk "chaque fichier que nomme le classeur exporté (personnel.csv compris) est joint ; le LISEZMOI dit pourquoi personnel.csv est vide" "1|1|1" \
    "$(cat "$T/joints.txt")|$(python3 -c "import zipfile;t=zipfile.ZipFile('$T/export_type.zip').read('LISEZMOI.txt').decode();print(int('personnel.csv : joint vide' in t and 'point ouvert 2' in t))")"

echo
echo "12. La FNCT conçoit un formulaire national, et l'enregistre comme formulaire type"
chk "création nationale : 201" 201 "$(envoyer POST /formulaires-terrain/editeur "$T_F" "$T/national.json")"
F_N=$(val "d['formulaireId']"); VN=$(val "d['version']['id']"); noter_national "$F_N"
chk "un brouillon national n'est pas un départ pour une commune : introuvable pour elle (404)" 404 \
    "$(python3 -c "
import json; d = json.load(open('$T/releve.json')); d['definition']['formulaire']['id'] = 'test_f1b_depuis_brouillon'; d['depuisVersionId'] = '$VN'
json.dump(d, open('$T/depuis_brouillon.json', 'w'))"; envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/depuis_brouillon.json")"
chk "publié, puis marqué « type » : la commune A le voit dans la bibliothèque" "200|200|True|1" \
    "$(envoyer POST "/formulaires-terrain/versions/$VN/publication" "$T_F")|$(envoyer PUT "/formulaires-terrain/$F_N" "$T_F" "$(json '{"estType":true}')")|$(val "d['est_type']")|$(envoyer GET "/formulaires-terrain?communeId=$A" "$T_A" >/dev/null; val "sum(1 for x in d if x['id'] == '$F_N' and x['est_type'])")"
chk "la commune A en part à son tour : 201" 201 \
    "$(python3 -c "
import json; d = json.load(open('$T/national.json')); d['definition']['formulaire']['id'] = 'test_f1b_depuis_national'; d['depuisVersionId'] = '$VN'
json.dump(d, open('$T/depuis_national.json', 'w'))"; envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/depuis_national.json")"

echo
echo "13. Le cloisonnement et le journal"
chk "les versions de l'éditeur sont au journal, sans leur définition" "1|0" \
    "$(sql "SELECT (count(*) >= 2)::int FROM audit_log WHERE table_name = 'formulaires_terrain_versions' AND record_id IN ('$V1','$VN')")|$(sql "SELECT count(*) FROM audit_log WHERE table_name = 'formulaires_terrain_versions' AND (new_data ? 'definition' OR old_data ? 'definition')")"
chk "la migration 113 est appliquée, son origine en place" "1|1" \
    "$(sql "SELECT count(*) FROM schema_migrations WHERE filename = '113_formulaires_editeur.sql'")|$(sql "SELECT count(*) FROM pg_constraint WHERE conname = 'formulaires_terrain_versions_origine' AND pg_get_constraintdef(oid) LIKE '%editeur%'")"

echo
echo "Aucune commune réelle n'a reçu de ligne ; le formulaire type est intact"
base_reelle_intacte "pendant la campagne"
chk "le formulaire type du seed n'a pas bougé" "$TYPE_AVANT" "$(empreinte_type)"
nettoyer_c
chk "ses communes de test, ses formulaires nationaux d'essai et ses comptes temporaires sont effacés" "0|0|0|0" \
    "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE id IN ($(nationaux_essai))")|$(sql "SELECT count(*) FROM users WHERE email LIKE 'test.compte.%@siipi.tn'")"
chk "les classeurs de la campagne ont quitté le volume" "0|0" \
    "$([ -f "$DOSSIER/$CHEMIN_V1" ] && echo 1 || echo 0)|$([ -f "$DOSSIER/$CHEMIN_V1B" ] && echo 1 || echo 0)"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
