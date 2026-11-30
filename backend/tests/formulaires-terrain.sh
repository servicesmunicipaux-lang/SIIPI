#!/usr/bin/env bash
# =============================================================================
# Jalon F, F1 — les formulaires de terrain dans SIIPI (migration 108).
# docs/specs_metier/SPEC_F_releve_terrain.md § F1 ; cadrage F0, §§ 3 et 4.
#
# Critère de sortie de F1 : le formulaire de référence — LE FORMULAIRE DE LA FNCT,
# tel que Kobo l'exporte (adopté le 16/11/2026), dans sa version 1, redevenue la
# référence le 30/11/2026 (l'engin y est décrit par son type et son matricule) — est téléversé, accepté,
# publié et affecté à une commune ; un formulaire contenant un type non supporté
# est refusé avec un message qui nomme la ligne fautive.
#
# Elle commence par ce que la plateforme REFUSE : sans compte, un prestataire, un
# citoyen ; des formulaires fautifs, que la campagne fabrique (un type non lu, la
# vidéo, or_other, un groupe répété dans un autre, un groupe non fermé, une
# fonction non lue, pulldata ou un fichier qui ne correspond à aucune liste SIIPI,
# un renvoi vers une question absente, un réglage qui enverrait les données
# ailleurs, un nom réservé détourné, une colonne non lue, un fichier qui n'est pas
# un classeur) ; puis ce qu'elle NEUTRALISE sans refuser (lignes rouges,
# DECISIONS_2026-11-12 § 3) : les métadonnées qui désignent une personne, son
# téléphone ou sa position, siipi_personnel et personnel.csv, un groupe
# « Personnel », « Nom et Prénom », ce qui en dépend ; une commune qui écrit chez une
# autre ; la FNCT qui écrit dans une commune ; et, en base, une version publiée
# qu'on réécrirait, un état qui recule, deux versions publiées, un formulaire
# communal affecté ou « type ». Puis le parcours : le contrôle du formulaire de
# référence, son téléversement, sa publication, son affectation, sa lecture par
# la commune et pas par une autre, les versions, le retrait, le fichier d'origine,
# la bibliothèque des formulaires types et ses copies.
#
# Tout s'écrit dans deux communes de test, avec des comptes temporaires, et dans
# des formulaires nationaux « test_f1_… » effacés en partant, par leur identifiant ; le formulaire type
# chargé par le seed n'est que lu, et la campagne le prouve.
#
#   docker compose exec -T api npm run test:formulaires-terrain
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0
T=$(mktemp -d)
DOSSIER="${SIIPI_FICHIERS_DIR:-/var/siipi/fichiers}"
REFERENCE=tests/donnees/collecte_donnees_primaires_fnct.xlsx
# La version 1 du formulaire de la FNCT, redevenue le formulaire de référence le
# 30/11/2026 (décision de Karim Larguech) : dans la branche « Collecte depuis le
# terrain », aucune liste d'engin ; le type et les chiffres du matricule décrivent
# l'engin (engin_decrit). La version 2 (26/11/2026, qui ajoutait engin_terrain)
# reste dans docs/specs_metier/jalon_f/formulaire_reference/archives/ (b784cecb…).
REFERENCE_SHA=534bba4fa428dc3b9cb0ff1346e7f18d11a6d49236579b9e6ea34cb2ef921847
SHA_V2=b784cecb7f76fd1376551f3ebc33379cf90729f97b89e03aeaf1ee56dd905814
REFERENCE_SEED=seed/data/formulaires_types/collecte_donnees_primaires_fnct.xlsx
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
# corps <fichier> [code] : le corps d'un téléversement, avec le code de rechange s'il est donné.
corps() {
  python3 -c "
import base64, json, sys
d = {'nomFichier': sys.argv[1].rsplit('/', 1)[-1], 'contenu': base64.b64encode(open(sys.argv[1], 'rb').read()).decode()}
if len(sys.argv) > 2 and sys.argv[2]: d['code'] = sys.argv[2]
print(json.dumps(d))" "$1" "${2:-}" > "$T/corps.json"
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
# controler <fichier> <jeton> : POST /formulaires-terrain/controle.
controler() { corps "$1"; envoyer POST /formulaires-terrain/controle "$2" "$T/corps.json"; }
# televerser <fichier> <jeton> [requête] [code] : POST /formulaires-terrain.
televerser() { corps "$1" "${4:-}"; envoyer POST "/formulaires-terrain${3:-}" "$2" "$T/corps.json"; }
refus_sql() { $PSQL -c "$1" 2>&1 | grep -c "$2" | head -1; }

A=test_f1_a
B=test_f1_b
ESSAI_C="'$A','$B'"
. tests/outils/comptes_temporaires.sh
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh

# Les formulaires nationaux de la campagne, leurs lignes au journal et leurs
# fichiers (ceux qu'aucune autre version n'emploie : un fichier est rangé par son
# empreinte, et celui du formulaire de référence est aussi celui du seed).
# Seuls les formulaires nationaux que la campagne a créés, désignés par leur
# identifiant (noté dans $T/nationaux à leur création), sont effacés : un
# formulaire réel que la FNCT aurait nommé « test_f1_… » garde ses lignes et son journal.
nationaux_essai() {
  local ids
  ids=$(grep -E '^[0-9a-f-]{36}$' "$T/nationaux" 2>/dev/null | sed "s/.*/'&'/" | paste -sd, -)
  echo "${ids:-'00000000-0000-0000-0000-000000000000'}"
}
noter_national() { echo "$1" >> "$T/nationaux"; }
effacer_nationaux_essai() {
  local N; N=$(nationaux_essai)
  $PSQL -c "SELECT DISTINCT fichier_chemin FROM formulaires_terrain_versions WHERE formulaire_id IN
              (SELECT id FROM formulaires_terrain WHERE id IN ($N) OR commune_id IN ($ESSAI_C))" 2>/dev/null > "$T/chemins_essai" || true
  $PSQL -c "DELETE FROM audit_log WHERE table_name LIKE 'formulaires_terrain%' AND (record_id IN (
              SELECT id::text FROM formulaires_terrain WHERE commune_id IS NULL AND id IN ($N)
              UNION SELECT v.id::text FROM formulaires_terrain_versions v WHERE v.formulaire_id IN ($N)
              UNION SELECT a.id::text FROM formulaires_terrain_affectations a WHERE a.formulaire_id IN ($N)));" >/dev/null 2>&1
  $PSQL -c "DELETE FROM formulaires_terrain WHERE commune_id IS NULL AND id IN ($N);" >/dev/null 2>&1
}
retirer_fichiers_essai() {
  local c
  [ -f "$T/chemins_essai" ] || return 0
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    [ "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE fichier_chemin = '$c'")" = "0" ] && rm -f "$DOSSIER/$c"
  done < "$T/chemins_essai"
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

# Le formulaire type chargé par le seed : la campagne ne fait que le lire.
empreinte_type() { sql "SELECT md5(string_agg(f::text || v::text, ',' ORDER BY v.numero)) FROM formulaires_terrain f JOIN formulaires_terrain_versions v ON v.formulaire_id = f.id WHERE f.commune_id IS NULL AND f.est_type AND f.code = '$CODE_TYPE'"; }
TYPE_AVANT=$(empreinte_type)

commune_essai "$A" "TEST Commune A des formulaires"
commune_essai "$B" "TEST Commune B des formulaires"
compte_temporaire admin_commune "$A" "Directeur A des formulaires"; T_A=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire admin_commune "$B" "Directeur B des formulaires"; T_B=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire gestionnaire_prestataire "$A" "Prestataire des formulaires"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire citoyen "$A" "Citoyen des formulaires"; T_C=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire super_admin_fnct "" "Agent FNCT des formulaires"; T_F=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
[ -n "$T_A" ] && [ -n "$T_B" ] && [ -n "$T_P" ] && [ -n "$T_C" ] && [ -n "$T_F" ] \
  || { echo "API injoignable sur $API, ou comptes temporaires refusés" >&2; exit 1; }
[ -f "$REFERENCE" ] || { echo "Formulaire de référence absent : $REFERENCE" >&2; exit 1; }

# Les classeurs d'essai : des XLSForm fabriqués ici (cellules en texte). Le
# formulaire de la FNCT, lui, n'est jamais modifié : il se téléverse tel quel.
python3 - "$T" <<'PYEOF'
import sys, zipfile
from xml.sax.saxutils import escape
d = sys.argv[1]

def colonne(i):
    s = ''
    i += 1
    while i:
        i, r = divmod(i - 1, 26)
        s = chr(65 + r) + s
    return s

def feuille(lignes):
    xml = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>']
    for n, ligne in enumerate(lignes, 1):
        xml.append(f'<row r="{n}">')
        for i, v in enumerate(ligne):
            if v == '':
                continue
            xml.append(f'<c r="{colonne(i)}{n}" t="inlineStr"><is><t>{escape(v)}</t></is></c>')
        xml.append('</row>')
    xml.append('</sheetData></worksheet>')
    return ''.join(xml)

def classeur(chemin, survey, choices=None, settings=None):
    noms = [('survey', survey)]
    if choices is not None: noms.append(('choices', choices))
    noms.append(('settings', settings if settings is not None else [['form_title', 'form_id', 'version'], ['Essai', 'test_f1_essai', '1']]))
    with zipfile.ZipFile(chemin, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                   '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
                   '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
                   + ''.join(f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in range(1, len(noms) + 1))
                   + '</Types>')
        z.writestr('_rels/.rels', '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                   '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        z.writestr('xl/workbook.xml', '<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
                   + ''.join(f'<sheet name="{nom}" sheetId="{i}" r:id="rId{i}"/>' for i, (nom, _) in enumerate(noms, 1)) + '</sheets></workbook>')
        z.writestr('xl/_rels/workbook.xml.rels', '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                   + ''.join(f'<Relationship Id="rId{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in range(1, len(noms) + 1))
                   + '</Relationships>')
        for i, (_, lignes) in enumerate(noms, 1):
            z.writestr(f'xl/worksheets/sheet{i}.xml', feuille(lignes))

E = ['type', 'name', 'label::Français (fr)', 'label::العربية (ar)', 'relevant', 'calculation', 'constraint', 'constraint_message::Français (fr)']
def q(t, n, fr='Question', ar='سؤال', rel='', calc='', cons='', msg=''):
    return [t, n, fr, ar, rel, calc, cons, msg]
CH = [['list_name', 'name', 'label::Français (fr)', 'label::العربية (ar)'], ['oui_non', 'oui', 'Oui', 'نعم'], ['oui_non', 'non', 'Non', 'لا']]

# Un formulaire correct, base des variantes fautives.
classeur(f'{d}/correct.xlsx', [E, q('text', 'observation'), q('select_one oui_non', 'propre')], CH)
# Ligne 3 : un type que l'application ne lit pas.
classeur(f'{d}/type_non_lu.xlsx', [E, q('text', 'observation'), q('geoshape', 'zone')], CH)
classeur(f'{d}/video.xlsx', [E, q('text', 'observation'), q('video', 'film')], CH)
classeur(f'{d}/or_other.xlsx', [E, q('select_one oui_non or_other', 'propre')], CH)
classeur(f'{d}/username.xlsx', [E, ['username', 'username'], q('text', 'observation')], CH)
classeur(f'{d}/audit.xlsx', [E, ['audit', 'audit'], q('text', 'observation')], CH)
classeur(f'{d}/start_geopoint.xlsx', [E, ['start-geopoint', 'debut'], q('text', 'observation')], CH)
classeur(f'{d}/repetition_imbriquee.xlsx', [E, q('begin_repeat', 'externe'), q('begin_repeat', 'interne'), q('text', 'x'), ['end_repeat'], ['end_repeat']], CH)
classeur(f'{d}/groupe_ouvert.xlsx', [E, q('begin_group', 'bloc'), q('text', 'x')], CH)
classeur(f'{d}/fonction.xlsx', [E, q('text', 'x'), q('calculate', 'n', '', '', '', 'count(${x})')], CH)
classeur(f'{d}/pulldata.xlsx', [E, q('text', 'x'), q('calculate', 'n', '', '', '', "pulldata('vehicules', 'matricule', 'name', ${x})")], CH)
classeur(f'{d}/fichier_inconnu.xlsx', [E, q('select_one_from_file vehicules.csv', 'engin')], CH)
classeur(f'{d}/pulldata_colonne.xlsx', [E, q('text', 'x'), q('calculate', 'n', '', '', '', "pulldata('siipi_engins', 'driver_name', 'name', ${x})")], CH)
classeur(f'{d}/renvoi.xlsx', [E, q('text', 'x', rel="${absente} = 'oui'")], CH)
classeur(f'{d}/submission_url.xlsx', [E, q('text', 'x')], CH, [['form_title', 'form_id', 'submission_url'], ['Essai', 'test_f1_essai', 'https://exemple.test/envoi']])
classeur(f'{d}/sans_form_id.xlsx', [E, q('text', 'x')], CH, [['form_title'], ['Essai']])
classeur(f'{d}/form_id_espace.xlsx', [E, q('text', 'x')], CH, [['form_title', 'form_id'], ['Essai', 'mauvais id']])
classeur(f'{d}/personnel.xlsx', [E, q('select_one_from_file siipi_personnel.csv', 'agent'), q('text', 'observation')], CH)
# Un formulaire DIFFÉRENT de celui de la FNCT, qui porte les mêmes éléments : même lecture
# (neutralisés, avec un avis), jamais un refus. Les métadonnées, un groupe « Personnel »,
# « Nom et Prénom », personnel.csv, pulldata('personnel', …), et ce qui en dépend.
classeur(f'{d}/personnes.xlsx', [E,
    ['username', 'username'], ['deviceid', 'deviceid'], ['phonenumber', 'phonenumber'], ['audit', 'audit'], ['start-geopoint', 'debut'],
    q('text', 'observation'),
    q('begin_group', 'equipe', 'Personnel', 'الأعوان'), q('image', 'portrait', 'Photo', 'صورة'), ['end_group'],
    q('text', 'qui', 'Nom et Prénom', 'الاسم واللقب'),
    q('select_one_from_file personnel.csv', 'chauffeur', 'Chauffeur', 'سائق'),
    q('calculate', 'nom_chauffeur', '', '', '', "pulldata('personnel', 'label', 'name', ${chauffeur})"),
    q('note', 'rappel', 'Chauffeur : ${nom_chauffeur}', 'السائق: ${nom_chauffeur}'),
    q('integer', 'nb', 'Nombre', 'عدد', cons='. > 0', msg='Positif')], CH)
classeur(f'{d}/reserve.xlsx', [E, q('text', 'troncon')], CH)
classeur(f'{d}/appearance.xlsx', [E + ['appearance'], q('text', 'x') + ['multiline']], CH)
classeur(f'{d}/liste_absente.xlsx', [E, q('select_one couleurs', 'couleur')], CH)
classeur(f'{d}/plusieurs.xlsx', [E, q('text', 'observation'), q('geoshape', 'zone'), q('barcode', 'code')], CH)
classeur(f'{d}/contrainte_sans_message.xlsx', [E, q('integer', 'n', cons='. > 0')], CH)
# Une valeur par défaut calculée passe par le contrôle des expressions (today, count : refusés).
ED = E + ['default']
classeur(f'{d}/defaut_today.xlsx', [ED, q('date', 'jour') + ['today()']], CH)
classeur(f'{d}/defaut_count.xlsx', [ED, q('text', 'x') + [''], q('integer', 'n') + ['count(${x})']], CH)
# Une seconde trace, dans le groupe des points : une trace sans session ni engin.
classeur(f'{d}/trace_seconde.xlsx', [E, q('begin_repeat', 'point'), q('geotrace', 'trajet2'), ['end_repeat']], CH)
# Une colonne répétée dans settings : la dernière l'emporterait en silence.
classeur(f'{d}/settings_double.xlsx', [E, q('text', 'x')], CH, [['form_title', 'form_id', 'form_id'], ['Essai', 'test_f1_essai', 'autre_id']])
# Un groupe refusé pour son nom : une seule erreur, sur sa ligne ; son end_group ne ferme pas un autre groupe.
classeur(f'{d}/groupe_nom.xlsx', [E, q('begin_group', 'bloc'), q('begin_group', '1bloc'), q('text', 'x'), ['end_group'], q('text', 'y'), ['end_group']], CH)
open(f'{d}/texte.xlsx', 'w').write('Ceci n’est pas un classeur.\n')

PYEOF

echo
echo "1. Ce qui est refusé : les comptes"
chk "sans compte : 401 (liste, contrôle)" "401|401" \
    "$(curl -s -o /dev/null -w '%{http_code}' "$API/formulaires-terrain")|$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API/formulaires-terrain/controle" -H 'Content-Type: application/json' -d '{"nomFichier":"x.xlsx","contenu":"AA=="}')"
corps "$T/correct.xlsx"
chk "un prestataire, un citoyen : 403 (liste, contrôle, téléversement)" "403|403|403|403|403" \
    "$(envoyer GET /formulaires-terrain "$T_P")|$(envoyer GET /formulaires-terrain "$T_C")|$(envoyer POST /formulaires-terrain/controle "$T_P" "$T/corps.json")|$(envoyer POST "/formulaires-terrain?communeId=$A" "$T_P" "$T/corps.json")|$(envoyer POST "/formulaires-terrain?communeId=$A" "$T_C" "$T/corps.json")"
chk "le directeur de B téléverse dans A : introuvable (404)" 404 "$(televerser "$T/correct.xlsx" "$T_B" "?communeId=$A")"
chk "la FNCT téléverse dans une commune : 403, la commune conçoit les siens" "403|1" \
    "$(televerser "$T/correct.xlsx" "$T_F" "?communeId=$A")|$(val "int('formulaires nationaux' in d['error'])")"

echo
echo "2. Ce qui est refusé : les formulaires hors du sous-ensemble (le message nomme la ligne)"
chk "un type non supporté (geoshape, ligne 3) : refusé au contrôle, la feuille et la ligne nommées" "200|False|survey|3|1" \
    "$(controler "$T/type_non_lu.xlsx" "$T_A")|$(val "d['valide']")|$(val "d['erreurs'][0]['feuille']")|$(val "d['erreurs'][0]['ligne']")|$(val "int(d['erreurs'][0]['message'].startswith('Ligne 3 : le type geoshape n’est pas lu par l’application'))")"
chk "… et au téléversement : 422, le message nomme la ligne fautive, rien n'est inscrit" "422|1|0" \
    "$(televerser "$T/type_non_lu.xlsx" "$T_A" "?communeId=$A")|$(val "int('Ligne 3 : le type geoshape' in d['error'])")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id = '$A'")"
chk "plusieurs fautes : toutes rendues d'un coup (lignes 3 et 4)" "3,4" "$(controler "$T/plusieurs.xlsx" "$T_A" >/dev/null; val "','.join(str(e['ligne']) for e in d['erreurs'])")"
controle_message() {  # $1 = fichier, $2 = fragment attendu dans le premier refus
  controler "$1" "$T_A" >/dev/null
  val "int(not d['valide'] and any('''$2''' in e['message'] for e in d['erreurs']))"
}
chk "video : « l’agent prend une vidéo à tout moment »" 1 "$(controle_message "$T/video.xlsx" 'Ligne 3 : le type video n’est pas lu. Retirez la question')"
chk "or_other : « Ajoutez le choix autre à la liste »" 1 "$(controle_message "$T/or_other.xlsx" 'Ligne 2 : or_other n’est pas lu. Ajoutez le choix autre')"
chk "un groupe répété dans un autre : refusé, nommé" 1 "$(controle_message "$T/repetition_imbriquee.xlsx" 'Ligne 3 : un groupe répété ne peut pas en contenir un autre. Sortez le groupe interne')"
chk "un groupe non fermé : refusé, nommé" 1 "$(controle_message "$T/groupe_ouvert.xlsx" 'Ligne 2 : le groupe bloc n’est pas fermé')"
chk "une fonction non lue (count) : refusée, avec la liste des fonctions lues" 1 "$(controle_message "$T/fonction.xlsx" 'la fonction count n’est pas lue. Fonctions lues : selected')"
chk "pulldata sur un fichier qui ne correspond à aucune liste SIIPI (vehicules) : refusé, nommé" 1 "$(controle_message "$T/pulldata.xlsx" 'pulldata ne lit que les fichiers servis par SIIPI ; vehicules ne correspond à aucune liste SIIPI')"
chk "select_one_from_file vehicules.csv : refusé, le fichier nommé" 1 "$(controle_message "$T/fichier_inconnu.xlsx" 'Ligne 2 : le fichier vehicules.csv ne correspond à aucune liste servie par SIIPI')"
chk "pulldata sur une colonne non servie (driver_name, un nom) : refusé" 1 "$(controle_message "$T/pulldata_colonne.xlsx" 'la liste siipi_engins n’a pas de colonne driver_name')"
chk "un renvoi vers une question absente : refusé" 1 "$(controle_message "$T/renvoi.xlsx" '${absente} ne désigne aucune question')"
chk "submission_url : refusé, les données iraient ailleurs" 1 "$(controle_message "$T/submission_url.xlsx" 'submission_url enverrait les données ailleurs que dans SIIPI')"
chk "un form_id qui n'est pas un identifiant (une espace) : refusé" 1 "$(controle_message "$T/form_id_espace.xlsx" 'form_id « mauvais id » n’est pas un identifiant')"
chk "un nom réservé détourné (troncon sur une question text) : refusé" 1 "$(controle_message "$T/reserve.xlsx" 'troncon est un nom réservé par SIIPI')"
chk "une colonne non lue (appearance) : refusée" 1 "$(controle_message "$T/appearance.xlsx" 'la colonne appearance n’est pas lue')"
chk "une liste de choix absente : refusée" 1 "$(controle_message "$T/liste_absente.xlsx" 'la liste couleurs n’existe pas dans la feuille choices')"
chk "un fichier qui n'est pas un classeur : refusé au contrôle, 422 au téléversement" "200|False|422" \
    "$(controler "$T/texte.xlsx" "$T_A")|$(val "d['valide']")|$(televerser "$T/texte.xlsx" "$T_A" "?communeId=$A")"
chk "default = today() : refusé, la fonction nommée" 1 "$(controle_message "$T/defaut_today.xlsx" 'Ligne 2, colonne default : la fonction today n’est pas lue')"
chk "default = count(\${x}) : refusé, la fonction nommée" 1 "$(controle_message "$T/defaut_count.xlsx" 'Ligne 3, colonne default : la fonction count n’est pas lue')"
chk "une seconde trace (trajet2, dans le groupe point) : refusée" 1 "$(controle_message "$T/trace_seconde.xlsx" 'Ligne 3 : une seule trace par formulaire, la question trajet. Retirez la question trajet2.')"
chk "une colonne répétée dans settings (form_id) : refusée" 1 "$(controle_message "$T/settings_double.xlsx" 'Feuille settings : la colonne form_id figure deux fois. Gardez-en une.')"
chk "un groupe refusé pour son nom : une seule erreur, ligne 3 ; son end_group ne ferme pas le groupe parent" "False|1|3" \
    "$(controler "$T/groupe_nom.xlsx" "$T_A" >/dev/null; val "d['valide']")|$(val "len(d['erreurs'])")|$(val "d['erreurs'][0]['ligne']")"
chk "une contrainte sans message : un avis, pas un refus" "True|1" \
    "$(controler "$T/contrainte_sans_message.xlsx" "$T_A" >/dev/null; val "d['valide']")|$(val "int(any('la contrainte n’a pas de message' in a['message'] for a in d['avis']))")"
chk "settings sans form_id : accepté, l'identifiant tiré du nom du fichier, et dit" "True|sans_form_id|1" \
    "$(controler "$T/sans_form_id.xlsx" "$T_A" >/dev/null; val "d['valide']")|$(val "d['definition']['formulaire']['id']")|$(val "int(any('pas de form_id ; l’identifiant « sans_form_id » est tiré du nom du fichier' in a['message'] for a in d['avis']))")"
chk "siipi_personnel : la question neutralisée, la liste jamais servie, le formulaire accepté (point ouvert 2)" "True|0|1|0" \
    "$(controler "$T/personnel.xlsx" "$T_A" >/dev/null; val "d['valide']")|$(val "len(d['erreurs'])")|$(val "int([q for q in d['definition']['questions'] if q['nom'] == 'agent'][0]['neutralise']['point_ouvert'].startswith('DECISIONS_2026-11-12.md § 3, point ouvert 2'))")|$(val "int('personnel' in json.dumps([d['definition']['listes_siipi'], d['definition']['fichiers']]))")"
echo
echo "2 bis. Un autre formulaire qui désigne des personnes : même lecture que celui de la FNCT (neutralisé, jamais refusé)"
controler "$T/personnes.xlsx" "$T_A" >/dev/null
neutralise() { val "int(bool([q for q in __import__('itertools').chain(*[[x] + x.get('enfants', []) for x in d['definition']['questions']]) if q['nom'] == '$1'][0]['neutralise']))"; }
chk "accepté : aucune erreur" "True|0" "$(val "d['valide']")|$(val "len(d['erreurs'])")"
chk "username, deviceid, phonenumber, audit, start-geopoint : présents, neutralisés" "1|1|1|1|1" \
    "$(neutralise username)|$(neutralise deviceid)|$(neutralise phonenumber)|$(neutralise audit)|$(neutralise debut)"
chk "le groupe « Personnel » et sa photo, « Nom et Prénom », personnel.csv, pulldata('personnel'), la note qui en dépend : neutralisés" "1|1|1|1|1|1" \
    "$(neutralise equipe)|$(neutralise portrait)|$(neutralise qui)|$(neutralise chauffeur)|$(neutralise nom_chauffeur)|$(neutralise rappel)"
chk "ce qui ne désigne personne reste (observation, nb)" "0|0" "$(neutralise observation)|$(neutralise nb)"
chk "chaque neutralisation a son avis, qui nomme la ligne et le point ouvert" "1|1|1" \
    "$(val "int(any(a['ligne'] == 2 and 'la métadonnée username' in a['message'] and 'points ouverts 1 et 2' in a['message'] for a in d['avis']))")|$(val "int(any(a['ligne'] == 8 and 'le groupe equipe' in a['message'] and 'point ouvert 2' in a['message'] for a in d['avis']))")|$(val "int(any(a['ligne'] == 14 and 'la question rappel' in a['message'] and 'dépend de nom_chauffeur' in a['message'] for a in d['avis']))")"
chk "aucune liste de personnel servie : ni listes_siipi, ni fichiers" "0|0" \
    "$(val "len(d['definition']['listes_siipi'])")|$(val "len(d['definition']['fichiers'])")"
echo
chk "après tous ces refus, aucun formulaire inscrit (A, B, national d'essai)" "0|0|0" \
    "$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id = '$A'")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id = '$B'")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE code LIKE 'test_f1_%'")"

echo
echo "3. Le formulaire de la FNCT, version 1 (référence depuis le 30/11/2026) : contrôlé, téléversé, publié, affecté (critère de sortie)"
chk "le fichier de la campagne est la version 1 du formulaire de la FNCT, octet pour octet ; le seed charge le même" "$REFERENCE_SHA|$REFERENCE_SHA" "$(sha256sum "$REFERENCE" | cut -d' ' -f1)|$(sha256sum "$REFERENCE_SEED" | cut -d' ' -f1)"
chk "il passe le contrôle : aucune erreur" "200|True|0" \
    "$(controler "$REFERENCE" "$T_F")|$(val "d['valide']")|$(val "len(d['erreurs'])")"
cp "$T/r.json" "$T/reference.json"
ref() { python3 -c "import json,itertools;d=json.load(open('$T/reference.json'))
def tous(l):
    for q in l:
        yield q
        yield from tous(q.get('enfants', []))
Q={q['nom']:q for q in tous(d['definition']['questions'])}
print($1)" 2>/dev/null || echo erreur; }
chk "sans form_id ni form_title : identifiant et titre tirés du nom du fichier, dits en avis" "collecte_donnees_primaires_fnct|1|1" \
    "$(ref "d['definition']['formulaire']['id']")|$(ref "int(any('pas de form_id' in a['message'] for a in d['avis']))")|$(ref "int(any('pas de form_title' in a['message'] for a in d['avis']))")"
chk "les métadonnées username, deviceid, phonenumber, audit, start-geopoint : présentes, neutralisées" "1|1|1|1|1" \
    "$(ref "'|'.join(str(int(bool(Q[n]['neutralise']))) for n in ['username','deviceid','phonenumber','audit','start-geopoint'])")"
chk "personnel_grp et ses questions (personnel.csv, pulldata('personnel')), nb_chauffeurs, nb_agents : neutralisés (point ouvert 2)" "1|1|1|1|1|1|1" \
    "$(ref "'|'.join(str(int(bool(Q[n]['neutralise']) and Q[n]['neutralise']['point_ouvert'].startswith('DECISIONS_2026-11-12.md § 3, point ouvert 2'))) for n in ['personnel_grp','chauffeur','agent_collecte','autre_personnel','nom_personnel','nb_chauffeurs','nb_agents'])")"
chk "le groupe « Personnel » de la collecte depuis le terrain (Nom et Prénom, fonction, photo) : neutralisé" "1|1|1|1" \
    "$(ref "'|'.join(str(int(bool(Q[n]['neutralise']))) for n in ['group_ps78j60','Nom_et_Pr_nom','Fonction','Photo_002'])")"
chk "21 éléments neutralisés, chacun marqué (motif fr, motif ar, point ouvert) ; le résumé les compte" "21|21|21" \
    "$(ref "len(d['definition']['neutralises'])")|$(ref "sum(1 for q in Q.values() if q['neutralise'] and q['neutralise']['motif_fr'] and q['neutralise']['motif_ar'] and q['neutralise']['point_ouvert'])")|$(ref "d['resume']['neutralises']")"
chk "les lignes neutralisées directement ont leur avis (4 à 9 métadonnées, 34, 44, 45, 58)" "4,6,7,8,9,34,44,45,58" \
    "$(ref "','.join(str(l) for l in sorted({a['ligne'] for a in d['avis'] if 'neutralisation' in a['message']}))")"
chk "ce qui ne désigne personne n'est pas neutralisé (commune, engin, trajet, Localisation, photo)" "0|0|0|0|0" \
    "$(ref "'|'.join(str(int(bool(Q[n]['neutralise']))) for n in ['commune','engin','trajet','Localisation','photo'])")"
chk "aucun nom de liste personnel servi : listes_siipi = siipi_engins seule, aucun fichier personnel" "siipi_engins|0" \
    "$(ref "','.join(l['nom'] for l in d['definition']['listes_siipi'])")|$(ref "int('personnel' in json.dumps([d['definition']['listes_siipi'], d['definition']['fichiers']]))")"
chk "engins.csv servi depuis siipi_engins, colonnes du formulaire (matricule ← immatriculation, id_commune ← code municipal, type_engin ← catégorie du formulaire, migration 117)" \
    "engins.csv|siipi_engins|immatriculation|commune:code_municipalite|type_formulaire|engin,matricule_engin" \
    "$(ref "'|'.join([d['definition']['fichiers'][0]['fichier'], d['definition']['fichiers'][0]['liste_siipi'], d['definition']['fichiers'][0]['colonnes']['matricule'], d['definition']['fichiers'][0]['colonnes']['id_commune'], d['definition']['fichiers'][0]['colonnes']['type_engin'], ','.join(d['definition']['fichiers'][0]['questions'])])")"
chk "version 1 : aucun engin_terrain ; la branche « Collecte depuis le terrain » (group_mb2qr63) ne pose aucune liste d'engin" "0|0" \
    "$(ref "int('engin_terrain' in Q)")|$(ref "sum(1 for g in d['definition']['questions'] if g['nom'] == 'group_mb2qr63' for q in tous(g.get('enfants', [])) if q['type'] == 'select_one_from_file' and not q['neutralise'])")"
chk "version 1 : l'engin est décrit (decision du 30/11/2026) — Type_d_engin et chiffres_matricule, groupe Engins (group_kp8ox73), dit en avis (lignes 50 et 53)" "Type_d_engin|chiffres_matricule|group_kp8ox73|1" \
    "$(ref "'|'.join([d['definition']['engin_decrit']['type'], d['definition']['engin_decrit']['matricule'], d['definition']['engin_decrit']['groupe']])")|$(ref "int(any(a['ligne'] == 50 and 'Lignes 50 et 53' in a['message'] and 'décrivent l’engin' in a['message'] for a in d['avis']))")"
chk "version 1 : la liste siipi_engins ne sert que la branche « Télécharger depuis la plateforme » ; 42 questions, 21 neutralisés" "engin,matricule_engin|42|21" \
    "$(ref "','.join(d['definition']['listes_siipi'][0]['questions'])")|$(ref "d['resume']['questions']")|$(ref "d['resume']['neutralises']")"
chk "choice_filter par colonne (gouv_id, id_commune, type_engin) : gardé tel quel" "gouv_id=\${gouvernorat}|id_commune=\${commune} and type_engin=\${type_engin}" \
    "$(ref "Q['commune']['filtre_choix'] + '|' + Q['engin']['filtre_choix']")"
chk "le réglage du geotrace écrit par Kobo dans default : lu (5 s), jamais refusé, sorti de default" "5|formulaire|unset capture=location interval=5|None|1" \
    "$(ref "'|'.join([str(d['definition']['trace']['intervalle_s']), d['definition']['trace']['intervalle_origine'], d['definition']['trace']['reglage_kobo'], str(Q['trajet']['defaut']), str(int(any(a['ligne'] == 65 and 'lu comme un réglage' in a['message'] for a in d['avis'])))])")"
chk "la répétition des points repérée par son geopoint (group_yr3lt49), dite" "group_yr3lt49|point|1" \
    "$(ref "d['definition']['point']")|$(ref "Q['group_yr3lt49']['role']")|$(ref "int(any(a['ligne'] == 66 and 'répétition des points relevés' in a['message'] for a in d['avis']))")"
chk "style, contraintes sans message (53, 73), aucun libellé arabe : des avis" "1|1|1|1" \
    "$(ref "int(any('style est propre à Kobo' in a['message'] for a in d['avis']))")|$(ref "int(any(a['ligne'] == 53 and 'contrainte n’a pas de message' in a['message'] for a in d['avis']))")|$(ref "int(any(a['ligne'] == 73 and 'contrainte n’a pas de message' in a['message'] for a in d['avis']))")|$(ref "int(any('Aucun libellé arabe' in a['message'] for a in d['avis']))")"
chk "le formulaire type du seed porte le code collecte_donnees_primaires : le téléverser sous ce code en national est refusé (409), rien n'est inscrit" "409|1" \
    "$(televerser "$REFERENCE" "$T_F" "" "$CODE_TYPE")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IS NULL AND code = '$CODE_TYPE'")"
chk "la FNCT téléverse le fichier de la FNCT, inchangé, sous le code test_f1_collecte : version 1, brouillon" "201|1|brouillon" \
    "$(televerser "$REFERENCE" "$T_F" "" test_f1_collecte)|$(val "d['version']['numero']")|$(val "d['version']['etat']")"
F_NAT=$(val "d['formulaireId']"); V1=$(val "d['version']['id']"); noter_national "$F_NAT"
chk "un formulaire sans version publiée ne devient pas « type » : 409 (route), TYPE_REFUSE (base)" "409|1|1" \
    "$(envoyer PUT "/formulaires-terrain/$F_NAT" "$T_F" "$(json '{"estType":true}')")|$(val "int('Publiez une version' in d['error'])")|$(refus_sql "UPDATE formulaires_terrain SET est_type = true WHERE id = '$F_NAT'" 'TYPE_REFUSE')"
chk "le fichier d'origine est gardé, rangé par son empreinte" "1|1" \
    "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE id = '$V1' AND fichier_sha256 = '$REFERENCE_SHA'")|$([ -f "$DOSSIER/$(sql "SELECT fichier_chemin FROM formulaires_terrain_versions WHERE id = '$V1'")" ] && echo 1 || echo 0)"
chk "affecter un formulaire sans version publiée : 409" 409 "$(envoyer PUT "/formulaires-terrain/$F_NAT/affectation" "$T_F" "$(json "{\"toutes\":false,\"communes\":[\"$A\"]}")")"
chk "un brouillon national est invisible des communes (404 sur la version)" 404 "$(envoyer GET "/formulaires-terrain/versions/$V1" "$T_A")"
chk "le directeur ne publie pas un formulaire national (introuvable pour lui)" 404 "$(envoyer POST "/formulaires-terrain/versions/$V1/publication" "$T_A")"
chk "la FNCT publie la version 1" "200|publie" "$(envoyer POST "/formulaires-terrain/versions/$V1/publication" "$T_F")|$(val "d['etat']")"
chk "republier une version publiée : 409" 409 "$(envoyer POST "/formulaires-terrain/versions/$V1/publication" "$T_F")"
chk "le directeur n'affecte pas (403)" 403 "$(envoyer PUT "/formulaires-terrain/$F_NAT/affectation" "$T_A" "$(json "{\"toutes\":true}")")"
chk "toutes et une liste à la fois : 400" 400 "$(envoyer PUT "/formulaires-terrain/$F_NAT/affectation" "$T_F" "$(json "{\"toutes\":true,\"communes\":[\"$A\"]}")")"
chk "une commune inconnue : 400" 400 "$(envoyer PUT "/formulaires-terrain/$F_NAT/affectation" "$T_F" "$(json '{"toutes":false,"communes":["test_f1_inexistante"]}')")"
chk "la FNCT l'affecte à la commune A" "200|$A" "$(envoyer PUT "/formulaires-terrain/$F_NAT/affectation" "$T_F" "$(json "{\"toutes\":false,\"communes\":[\"$A\"]}")")|$(val "','.join(a['commune_id'] for a in d['affectations'])")"
chk "la commune A l'a en service (provenance nationale, version 1)" "1|nationale|1" \
    "$(envoyer GET "/formulaires-terrain/en-service?communeId=$A" "$T_A" >/dev/null; val "sum(1 for x in d if x['formulaire_id'] == '$F_NAT')")|$(val "[x for x in d if x['formulaire_id'] == '$F_NAT'][0]['provenance']")|$(val "[x for x in d if x['formulaire_id'] == '$F_NAT'][0]['numero']")"
chk "la commune A lit sa définition : le code donné, les éléments neutralisés marqués" "200|test_f1_collecte|21" "$(envoyer GET "/formulaires-terrain/versions/$V1" "$T_A")|$(val "d['definition']['formulaire']['id']")|$(val "len(d['definition']['neutralises'])")"
chk "la commune B ne l'a pas : ni en service, ni dans sa liste, ni en lecture (404)" "0|0|404" \
    "$(envoyer GET "/formulaires-terrain/en-service?communeId=$B" "$T_B" >/dev/null; val "sum(1 for x in d if x['formulaire_id'] == '$F_NAT')")|$(envoyer GET "/formulaires-terrain?communeId=$B" "$T_B" >/dev/null; val "sum(1 for x in d if x['id'] == '$F_NAT')")|$(envoyer GET "/formulaires-terrain/versions/$V1" "$T_B")"
chk "une commune hors du périmètre du directeur : introuvable (404), liste et en service ; la FNCT la lit" "404|404|200" \
    "$(envoyer GET "/formulaires-terrain?communeId=$B" "$T_A")|$(envoyer GET "/formulaires-terrain/en-service?communeId=$B" "$T_A")|$(envoyer GET "/formulaires-terrain?communeId=$B" "$T_F")"
chk "un caractère nul dans communeId : introuvable (404), jamais 500 (liste, en service, téléversement, copie)" "404|404|404|404" \
    "$(envoyer GET "/formulaires-terrain?communeId=a%00b" "$T_A")|$(envoyer GET "/formulaires-terrain/en-service?communeId=a%00b" "$T_A")|$(televerser "$T/correct.xlsx" "$T_A" "?communeId=a%00b")|$(envoyer POST "/formulaires-terrain/$F_NAT/copie?communeId=a%00b" "$T_A" "$(json '{}')")"
chk "le fichier d'origine se télécharge à l'identique (celui de la FNCT)" "200|$REFERENCE_SHA" \
    "$(curl -s -o "$T/telecharge.xlsx" -w '%{http_code}' "$API/formulaires-terrain/versions/$V1/fichier" -H "Authorization: Bearer $T_A")|$(sha256sum "$T/telecharge.xlsx" | cut -d' ' -f1)"

echo
echo "4. Les versions : numérotées, figées une fois publiées"
chk "une nouvelle version (le même fichier) : version 2, brouillon" "201|2|brouillon" \
    "$(corps "$REFERENCE"; envoyer POST "/formulaires-terrain/$F_NAT/versions" "$T_F" "$T/corps.json")|$(val "d['version']['numero']")|$(val "d['version']['etat']")"
V2=$(val "d['version']['id']")
chk "… sans form_id, la version prend le code du formulaire, pas le nom du fichier" "test_f1_collecte" \
    "$(sql "SELECT definition->'formulaire'->>'id' FROM formulaires_terrain_versions WHERE id = '$V2'")"
chk "un form_id différent du code : un avis, pas un refus" "201|1" \
    "$(corps "$T/correct.xlsx"; envoyer POST "/formulaires-terrain/$F_NAT/versions" "$T_F" "$T/corps.json")|$(val "int(any('n’est pas le code du formulaire' in a['message'] for a in d['avis']))")"
V3=$(val "d['version']['id']")
chk "le brouillon 2 est invisible de la commune A ; la version 1 reste en service" "404|1" \
    "$(envoyer GET "/formulaires-terrain/versions/$V2" "$T_A")|$(envoyer GET "/formulaires-terrain/en-service?communeId=$A" "$T_A" >/dev/null; val "[x for x in d if x['formulaire_id'] == '$F_NAT'][0]['numero']")"
chk "publier la version 2 retire la version 1 (« Remplacée par la version 2. »)" "200|retire|Remplacée par la version 2." \
    "$(envoyer POST "/formulaires-terrain/versions/$V2/publication" "$T_F")|$(sql "SELECT etat FROM formulaires_terrain_versions WHERE id = '$V1'")|$($PSQL -c "SELECT motif_retrait FROM formulaires_terrain_versions WHERE id = '$V1'")"
chk "la commune A a maintenant la version 2 en service" 2 "$(envoyer GET "/formulaires-terrain/en-service?communeId=$A" "$T_A" >/dev/null; val "[x for x in d if x['formulaire_id'] == '$F_NAT'][0]['numero']")"
chk "une version plus ancienne que la publiée ne se publie pas (409)" "409|1" \
    "$(envoyer POST "/formulaires-terrain/versions/$V1/publication" "$T_F")|$(val "int('Seul un brouillon se publie' in d['error'])")"
chk "un retrait sans motif : 400" 400 "$(envoyer POST "/formulaires-terrain/versions/$V3/retrait" "$T_F" "$(json '{"motif":""}')")"
chk "le brouillon 3 retiré avec son motif ; un second retrait : 409" "200|retire|409" \
    "$(envoyer POST "/formulaires-terrain/versions/$V3/retrait" "$T_F" "$(json '{"motif":"TEST essai de retrait"}')")|$(val "d['etat']")|$(envoyer POST "/formulaires-terrain/versions/$V3/retrait" "$T_F" "$(json '{"motif":"TEST encore"}')")"
chk "le détail du formulaire liste ses 3 versions, la plus récente d'abord" "3,2,1" \
    "$(envoyer GET "/formulaires-terrain/$F_NAT" "$T_F" >/dev/null; val "','.join(str(v['numero']) for v in d['versions_liste'])")"

echo
echo "5. La base refuse aussi (migration 108)"
chk "réécrire la définition d'une version publiée : refusé" 1 "$(refus_sql "UPDATE formulaires_terrain_versions SET definition = definition || '{\"x\":1}' WHERE id = '$V2'" 'VERSION_FIGEE')"
chk "remettre une version publiée en brouillon : refusé" 1 "$(refus_sql "UPDATE formulaires_terrain_versions SET etat = 'brouillon', publie_le = NULL WHERE id = '$V2'" 'VERSION_FIGEE')"
chk "changer le fichier d'une version : refusé" 1 "$(refus_sql "UPDATE formulaires_terrain_versions SET fichier_nom = 'autre.xlsx' WHERE id = '$V1'" 'VERSION_FIGEE')"
chk "une version retirée ne se republie pas : refusé" 1 "$(refus_sql "UPDATE formulaires_terrain_versions SET etat = 'publie', publie_le = now(), retire_le = NULL, motif_retrait = NULL WHERE id = '$V3'" 'VERSION_FIGEE')"
chk "deux versions publiées du même formulaire : refusé" 1     "$(refus_sql "INSERT INTO formulaires_terrain_versions (formulaire_id, numero, etat, origine, definition, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, publie_le) SELECT formulaire_id, 98, 'publie', origine, definition, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, now() FROM formulaires_terrain_versions WHERE id = '$V1'" 'uq_formulaires_terrain_version_publiee')"
chk "une version publiée sans date : refusée" 1 \
    "$(refus_sql "INSERT INTO formulaires_terrain_versions (formulaire_id, numero, etat, origine, definition, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille) SELECT formulaire_id, 99, 'publie', origine, definition, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille FROM formulaires_terrain_versions WHERE id = '$V1'" 'formulaires_terrain_versions_dates')"

echo
echo "6. Un formulaire communal reste dans sa commune"
chk "le directeur de A téléverse le formulaire de la FNCT dans sa commune, sous le code du formulaire type" "201|brouillon" \
    "$(televerser "$REFERENCE" "$T_A" "?communeId=$A" "$CODE_TYPE")|$(val "d['version']['etat']")"
F_A=$(val "d['formulaireId']"); VA1=$(val "d['version']['id']")
# La version publiée du formulaire type seulement : sur une base qui a porté la
# version 1 du formulaire de la FNCT, le type garde aussi cette version, retirée,
# avec son propre fichier.
chk "un fichier identique n'est écrit qu'une fois (même chemin que la version publiée du formulaire type)" 1 \
    "$(sql "SELECT count(DISTINCT fichier_chemin) FROM formulaires_terrain_versions WHERE id = '$VA1' OR (etat = 'publie' AND formulaire_id = (SELECT id FROM formulaires_terrain WHERE commune_id IS NULL AND code = '$CODE_TYPE'))")"
chk "la FNCT le lit, mais ne le publie pas (403)" "200|403" "$(envoyer GET "/formulaires-terrain/versions/$VA1" "$T_F")|$(envoyer POST "/formulaires-terrain/versions/$VA1/publication" "$T_F")"
chk "le directeur de B ne le voit pas (404)" "404|404" "$(envoyer GET "/formulaires-terrain/$F_A" "$T_B")|$(envoyer POST "/formulaires-terrain/versions/$VA1/publication" "$T_B")"
chk "le directeur de A le publie ; il est en service dans A (provenance commune)" "200|commune" \
    "$(envoyer POST "/formulaires-terrain/versions/$VA1/publication" "$T_A")|$(envoyer GET "/formulaires-terrain/en-service?communeId=$A" "$T_A" >/dev/null; val "[x for x in d if x['formulaire_id'] == '$F_A'][0]['provenance']")"
chk "la FNCT ne l'affecte pas à d'autres communes (409)" "409|1" \
    "$(envoyer PUT "/formulaires-terrain/$F_A/affectation" "$T_F" "$(json "{\"toutes\":false,\"communes\":[\"$B\"]}")")|$(val "int('reste dans cette commune' in d['error'])")"
chk "en base : affecter un formulaire communal est refusé" 1 "$(refus_sql "INSERT INTO formulaires_terrain_affectations (formulaire_id, commune_id) VALUES ('$F_A', '$B')" 'AFFECTATION_REFUSEE')"
chk "en base : un formulaire communal « type » est refusé" 1 "$(refus_sql "UPDATE formulaires_terrain SET est_type = true WHERE id = '$F_A'" 'formulaires_terrain_type_national')"
chk "le directeur ne le marque pas « type » (409)" 409 "$(envoyer PUT "/formulaires-terrain/$F_A" "$T_A" "$(json '{"estType":true}')")"
chk "un second formulaire de même code dans A : 409" 409 "$(televerser "$REFERENCE" "$T_A" "?communeId=$A" "$CODE_TYPE")"

echo
echo "7. La bibliothèque des formulaires types (F1.7)"
F_TYPE=$(sql "SELECT id FROM formulaires_terrain WHERE commune_id IS NULL AND est_type AND code = '$CODE_TYPE' AND deleted_at IS NULL")
chk "le formulaire type « Collecte des données primaires » (le fichier de la FNCT) est chargé, publié" "1|Collectedesdonnéesprimaires|publie|$REFERENCE_SHA" \
    "$(sql "SELECT count(*) FROM formulaires_terrain WHERE id = '${F_TYPE:-00000000-0000-0000-0000-000000000000}'")|$(sql "SELECT titre_fr FROM formulaires_terrain WHERE id = '${F_TYPE:-00000000-0000-0000-0000-000000000000}'")|$(sql "SELECT etat FROM formulaires_terrain_versions WHERE formulaire_id = '${F_TYPE:-00000000-0000-0000-0000-000000000000}' ORDER BY numero DESC LIMIT 1")|$(sql "SELECT fichier_sha256 FROM formulaires_terrain_versions WHERE formulaire_id = '${F_TYPE:-00000000-0000-0000-0000-000000000000}' ORDER BY numero DESC LIMIT 1")"
F_TYPE=${F_TYPE:-00000000-0000-0000-0000-000000000000}
# Une base qui a porté la version 2 (26/11/2026) la garde, retirée avec le motif
# de la décision du 30/11/2026 : jamais publiée, jamais effacée. La version
# publiée est la dernière, et porte le fichier de la version 1.
chk "la version 2 du formulaire type n'est plus publiée ; si la base l'a portée, elle est retirée avec le motif du 30/11/2026, jamais effacée ; la version publiée est la dernière" "0|0|1" \
    "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_TYPE' AND fichier_sha256 = '$SHA_V2' AND etat = 'publie'")|$(sql "SELECT count(*) FROM formulaires_terrain_versions v WHERE v.formulaire_id = '$F_TYPE' AND v.fichier_sha256 = '$SHA_V2' AND v.etat = 'retire' AND EXISTS (SELECT 1 FROM formulaires_terrain_versions w WHERE w.formulaire_id = v.formulaire_id AND w.numero = v.numero + 1 AND w.fichier_sha256 = '$REFERENCE_SHA') AND v.motif_retrait NOT LIKE '%décision du 30/11/2026%'")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_TYPE' AND etat = 'publie' AND numero = (SELECT max(numero) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_TYPE')")"
chk "l'ancien formulaire type releve_circuit n'est plus « type » ni en service ; s'il existe, il est retiré avec son motif, jamais effacé" "0|0|0" \
    "$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IS NULL AND code = 'releve_circuit' AND est_type")|$(sql "SELECT count(*) FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE f.commune_id IS NULL AND f.code = 'releve_circuit' AND v.etat = 'publie'")|$(sql "SELECT count(*) FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE f.commune_id IS NULL AND f.code = 'releve_circuit' AND v.etat = 'retire' AND v.motif_retrait NOT LIKE 'Remplacé le 16/11/2026 par le formulaire de la FNCT%' AND v.motif_retrait NOT LIKE 'Remplacée par la version%'")"
chk "toute commune le voit dans sa liste, sans affectation (A et B)" "1|1" \
    "$(envoyer GET "/formulaires-terrain?communeId=$A" "$T_A" >/dev/null; val "sum(1 for x in d if x['id'] == '$F_TYPE' and x['est_type'])")|$(envoyer GET "/formulaires-terrain?communeId=$B" "$T_B" >/dev/null; val "sum(1 for x in d if x['id'] == '$F_TYPE')")"
chk "copié dans A sous le même code : 409 (A a déjà collecte_donnees_primaires)" 409 "$(envoyer POST "/formulaires-terrain/$F_TYPE/copie?communeId=$A" "$T_A" "$(json '{}')")"
chk "copié dans B : un formulaire à part, version 1 en brouillon, origine copie" "201|1|brouillon" \
    "$(envoyer POST "/formulaires-terrain/$F_TYPE/copie?communeId=$B" "$T_B" "$(json '{}')")|$(val "d['version']['numero']")|$(val "d['version']['etat']")"
F_B=$(val "d['formulaireId']"); VB1=$(val "d['version']['id']")
chk "la copie garde son lien et la définition de la version copiée" "copie|$B|1" \
    "$(sql "SELECT origine FROM formulaires_terrain_versions WHERE id = '$VB1'")|$(sql "SELECT commune_id FROM formulaires_terrain WHERE id = '$F_B'")|$(sql "SELECT count(*) FROM formulaires_terrain_versions c JOIN formulaires_terrain_versions s ON s.id = c.copie_de_version_id WHERE c.id = '$VB1' AND c.definition = s.definition")"
chk "la copie a ses propres versions : B la publie, le formulaire type ne bouge pas" "200|$TYPE_AVANT" \
    "$(envoyer POST "/formulaires-terrain/versions/$VB1/publication" "$T_B")|$(empreinte_type)"
chk "copié dans A sous un autre code : 201" 201 "$(envoyer POST "/formulaires-terrain/$F_TYPE/copie?communeId=$A" "$T_A" "$(json '{"code":"collecte_a"}')")"
VA2=$(val "d['version']['id']")
chk "… sa définition porte le code de la copie, l'écart avec le fichier est dit" "collecte_a|1" \
    "$(sql "SELECT definition->'formulaire'->>'id' FROM formulaires_terrain_versions WHERE id = '$VA2'")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE id = '$VA2' AND avis::text LIKE '%n’est pas le code de la copie%'")"
VT=$(sql "SELECT id FROM formulaires_terrain_versions WHERE formulaire_id = '$F_TYPE' AND etat = 'publie'")
chk "le directeur n'écrit pas sur le formulaire type national (titres, retrait de sa version : 403)" "403|403" \
    "$(envoyer PUT "/formulaires-terrain/$F_TYPE" "$T_A" "$(json '{"titreFr":"TEST détourné"}')")|$(envoyer POST "/formulaires-terrain/versions/${VT:-00000000-0000-0000-0000-000000000000}/retrait" "$T_A" "$(json '{"motif":"TEST retrait détourné"}')")"
chk "une commune ne copie qu'un formulaire type (le formulaire national d'essai : 403)" 403 "$(envoyer POST "/formulaires-terrain/$F_NAT/copie?communeId=$A" "$T_A" "$(json '{"code":"x_copie"}')")"
chk "la FNCT reprend le formulaire de A en formulaire national (version 1 en brouillon)" "201|brouillon" \
    "$(envoyer POST "/formulaires-terrain/$F_A/copie" "$T_F" "$(json '{"code":"test_f1_repris"}')")|$(val "d['version']['etat']")"
F_R=$(val "d['formulaireId']"); VR1=$(val "d['version']['id']"); noter_national "$F_R"
chk "… elle publie sa version, puis le marque « type »" "200|200|True" \
    "$(envoyer POST "/formulaires-terrain/versions/$VR1/publication" "$T_F")|$(envoyer PUT "/formulaires-terrain/$F_R" "$T_F" "$(json '{"estType":true}')")|$(val "d['est_type']")"
chk "… et le formulaire de A n'a pas bougé (une version, publiée)" "1|publie" \
    "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_A'")|$(sql "SELECT etat FROM formulaires_terrain_versions WHERE id = '$VA1'")"

echo
echo "8. L'affectation se clôt, elle ne s'efface pas"
chk "affecté à toutes les communes : l'affectation à A est close, gardée" "200|1|1|1" \
    "$(envoyer PUT "/formulaires-terrain/$F_NAT/affectation" "$T_F" "$(json '{"toutes":true}')")|$(sql "SELECT count(*) FROM formulaires_terrain_affectations WHERE formulaire_id = '$F_NAT' AND commune_id IS NULL AND retire_le IS NULL")|$(sql "SELECT count(*) FROM formulaires_terrain_affectations WHERE formulaire_id = '$F_NAT' AND commune_id = '$A' AND retire_le IS NOT NULL")|$(sql "SELECT count(*) FROM formulaires_terrain_affectations WHERE formulaire_id = '$F_NAT' AND retire_le IS NULL")"
chk "la commune B l'a maintenant en service" 1 "$(envoyer GET "/formulaires-terrain/en-service?communeId=$B" "$T_B" >/dev/null; val "sum(1 for x in d if x['formulaire_id'] == '$F_NAT')")"
chk "retirer la seule version publiée : le formulaire sort du service de B ; la liste dit « affecté, aucune version en service »" "200|0|True|True" \
    "$(envoyer POST "/formulaires-terrain/versions/$V2/retrait" "$T_F" "$(json '{"motif":"TEST retrait de la version en service"}')")|$(envoyer GET "/formulaires-terrain/en-service?communeId=$B" "$T_B" >/dev/null; val "sum(1 for x in d if x['formulaire_id'] == '$F_NAT')")|$(envoyer GET /formulaires-terrain "$T_F" >/dev/null; val "[x for x in d if x['id'] == '$F_NAT'][0]['affecte_sans_version']")|$(val "[x for x in d if x['id'] == '$F_NAT'][0]['version_publiee'] is None")"
chk "en base : une affectation close ne se rouvre pas" 1 "$(refus_sql "UPDATE formulaires_terrain_affectations SET retire_le = NULL WHERE formulaire_id = '$F_NAT' AND commune_id = '$A'" 'AFFECTATION_FIGEE')"

echo
echo "9. Le cloisonnement vit dans la base : ENABLE et FORCE ROW LEVEL SECURITY"
chk "les trois tables des formulaires : RLS activée et forcée" "3|3" \
    "$(sql "SELECT count(*) FROM pg_class WHERE relname IN ('formulaires_terrain','formulaires_terrain_versions','formulaires_terrain_affectations') AND relrowsecurity")|$(sql "SELECT count(*) FROM pg_class WHERE relname IN ('formulaires_terrain','formulaires_terrain_versions','formulaires_terrain_affectations') AND relforcerowsecurity")"

echo
echo "10. Le journal garde les gestes, sans la définition"
chk "publications et retraits au journal ; aucune définition recopiée" "1|0" \
    "$(sql "SELECT (count(*) >= 3)::int FROM audit_log WHERE table_name = 'formulaires_terrain_versions' AND operation = 'UPDATE' AND record_id IN ('$V1','$V2','$V3')")|$(sql "SELECT count(*) FROM audit_log WHERE table_name = 'formulaires_terrain_versions' AND (new_data ? 'definition' OR old_data ? 'definition')")"

echo
echo "Aucune commune réelle n'a reçu de ligne ; le formulaire type est intact"
base_reelle_intacte "pendant la campagne"
chk "le formulaire type du seed n'a pas bougé" "$TYPE_AVANT" "$(empreinte_type)"
nettoyer_c
chk "ses communes de test, ses formulaires nationaux d'essai et ses comptes temporaires sont effacés" "0|0|0|0" \
    "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE id IN ($(nationaux_essai))")|$(sql "SELECT count(*) FROM users WHERE email LIKE 'test.compte.%@siipi.tn'")"
chk "le fichier du formulaire type reste sur le volume" 1 \
    "$([ -f "$DOSSIER/$(sql "SELECT fichier_chemin FROM formulaires_terrain_versions WHERE formulaire_id = '$F_TYPE' ORDER BY numero DESC LIMIT 1")" ] && echo 1 || echo 0)"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
