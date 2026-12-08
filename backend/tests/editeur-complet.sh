#!/usr/bin/env bash
# =============================================================================
# Jalon F, F8 — l'éditeur complet de formulaires dans SIIPI (migration 116).
# docs/specs_metier/SPEC_F_releve_terrain.md § F8 ; format :
# docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md § 9.
#
# Critère de sortie de F8 : « un formulaire avec contraintes, calculs et listes en
# cascade est construit entièrement dans SIIPI, sans Kobo, et se comporte de la
# même façon dans l'application ». La campagne construit ce formulaire PAR L'API,
# comme l'éditeur le fait : chaque contrainte, chaque calcul et chaque filtre est
# choisi par un menu (POST /formulaires-terrain/editeur/expression), l'expression
# rendue est posée dans la définition, rien n'est écrit à la main. Puis : création,
# publication, export XLSForm, retéléversement par la route de F1 — même
# définition. Le comportement dans l'application est éprouvé par le moteur de F3
# sur cette définition (mobile/test/moteur/moteur_logique_f8_test.dart, données
# mobile/test/donnees/logique_f8.definition.json) : la campagne vérifie que le
# fichier versé dans le dépôt est bien la définition que SIIPI garde.
#
# Et F8.2 : le formulaire de référence de la FNCT (le XLSForm Kobo versé tel quel)
# s'ouvre dans l'éditeur et s'enregistre sans modification : définition identique.
#
# Elle commence par ce que la plateforme REFUSE : sans compte, un prestataire, un
# citoyen, un agent de terrain (aux menus, à l'import, à l'ouverture d'une version) ;
# une logique et une expression envoyées ensemble ; un menu qui n'a pas de sens dans
# CE formulaire (des bornes sur un texte, une cascade sur une colonne que la liste
# n'a pas, une somme d'un texte, une liste qui n'est pas servie, une question d'une
# répétition lue hors d'elle, un nombre de chiffres sur un entier, « plus grand que »
# sur un texte, « a coché » comparé à un nombre, un nombre de 35 chiffres) ; une
# contrainte sans son message en français ET en arabe ; un texte qui casserait
# l'expression ; une expression écrite qui sort du sous-ensemble ou de la grammaire
# du téléphone (« ${a} + », « ${a} ${b} », « if(,1,2) »), ou que les menus auraient
# refusée (un filtre sur un texte, un calcul sur un entier, une comparaison à
# soi-même, un cycle) ; une expression qui lit un élément neutralisé ; une version
# qui se dirait partie d'une version d'un autre formulaire, d'un import d'une autre
# commune ou jamais fait, d'un nom choisi par l'écran, ou des deux ; l'écriture de
# la FNCT sur le formulaire d'une commune ; une provenance réécrite ou effacée en
# base. Et le volume : aucun fichier sans ligne, même après un refus.
#
# Tout s'écrit dans deux communes de test, avec des comptes temporaires ; le
# formulaire type du seed n'est que lu, et la campagne le prouve.
#
#   docker compose exec -T api npm run test:editeur-complet
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0
T=$(mktemp -d)
DOSSIER="${SIIPI_FICHIERS_DIR:-/var/siipi/fichiers}"
CODE_TYPE=collecte_donnees_primaires
# Le XLSForm de la FNCT tel que le seed le charge comme formulaire type (le même octet
# pour octet que docs/specs_metier/jalon_f/formulaire_reference/).
REFERENCE=seed/data/formulaires_types/collecte_donnees_primaires_fnct.xlsx
# La définition que le moteur de l'application éprouve : sa copie dans le dépôt de
# l'application (mobile/test/donnees/logique_f8.definition.json) est la même, à l'octet
# près — le conteneur de l'API ne voit pas mobile/.
DONNEES_MOBILE=tests/donnees/logique_f8.definition.json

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
envoyer() {
  if [ -n "${4:-}" ]; then
    curl -s -o "$T/r.json" -w '%{http_code}' -X "$1" "$API$2" -H "Authorization: Bearer $3" -H 'Content-Type: application/json' --data-binary "@$4"
  else
    curl -s -o "$T/r.json" -w '%{http_code}' -X "$1" "$API$2" -H "Authorization: Bearer $3"
  fi
}
recevoir() { curl -s -o "$3" -w '%{http_code}' "$API$1" -H "Authorization: Bearer $2"; }
refus_sql() { $PSQL -c "$1" 2>&1 | grep -c "$2" | head -1; }
corps_fichier() {  # corps_fichier <xlsx> <sortie> [nom]
  python3 -c "
import base64, json, sys
print(json.dumps({'nomFichier': sys.argv[3] if len(sys.argv) > 3 else sys.argv[1].rsplit('/', 1)[-1], 'contenu': base64.b64encode(open(sys.argv[1], 'rb').read()).decode()}))" "$@" > "$2.tmp" && mv "$2.tmp" "$2"
}
# expression <fichier> : le corps d'une demande au menu, la réponse dans $T/r.json.
expression() { envoyer POST /formulaires-terrain/editeur/expression "$T_A" "$1"; }

A=test_f8_a
B=test_f8_b
ESSAI_C="'$A','$B'"
. tests/outils/comptes_temporaires.sh
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh

noter_chemins() {
  $PSQL -c "SELECT DISTINCT fichier_chemin FROM formulaires_terrain_versions WHERE formulaire_id IN
              (SELECT id FROM formulaires_terrain WHERE commune_id IN ($ESSAI_C))
            UNION SELECT DISTINCT importe_fichier_chemin FROM formulaires_terrain_versions WHERE importe_fichier_chemin IS NOT NULL AND formulaire_id IN
              (SELECT id FROM formulaires_terrain WHERE commune_id IN ($ESSAI_C))
            UNION SELECT DISTINCT chemin FROM imports_editeur WHERE commune_id IN ($ESSAI_C)" 2>/dev/null >> "$T/chemins_essai" || true
}
# Les fichiers du volume des formulaires qu'aucune ligne ne nomme (version, import).
orphelins() {
  $PSQL -c "SELECT fichier_chemin FROM formulaires_terrain_versions
            UNION SELECT importe_fichier_chemin FROM formulaires_terrain_versions WHERE importe_fichier_chemin IS NOT NULL
            UNION SELECT chemin FROM imports_editeur" > "$T/references" 2>/dev/null
  python3 -c "
import os, sys
d = sys.argv[1]; refs = {l.strip() for l in open(sys.argv[2]) if l.strip()}
n = 0
for r, _, fs in os.walk(os.path.join(d, '_formulaires_terrain')):
    for f in fs:
        if os.path.relpath(os.path.join(r, f), d).replace(os.sep, '/') not in refs: n += 1
print(n)" "$DOSSIER" "$T/references"
}
fichiers_volume() { find "$DOSSIER/_formulaires_terrain" -type f 2>/dev/null | wc -l | tr -d ' '; }
# Un fichier rangé par son empreinte n'est retiré que si plus aucune version ne le nomme :
# le formulaire de référence importé a l'empreinte du fichier du formulaire type, qui reste.
retirer_fichiers_essai() {
  local c
  [ -f "$T/chemins_essai" ] || return 0
  sort -u "$T/chemins_essai" | while IFS= read -r c; do
    [ -n "$c" ] || continue
    case "$c" in _formulaires_terrain/*) ;; *) continue ;; esac
    [ "$(sql "SELECT (SELECT count(*) FROM formulaires_terrain_versions WHERE fichier_chemin = '$c' OR importe_fichier_chemin = '$c') + (SELECT count(*) FROM imports_editeur WHERE chemin = '$c')")" = "0" ] && rm -f "$DOSSIER/$c"
  done
  return 0
}
nettoyer_c() {
  noter_chemins
  $PSQL -c "UPDATE formulaires_terrain SET copie_de_version_id = NULL WHERE commune_id IN ($ESSAI_C);" >/dev/null 2>&1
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

commune_essai "$A" "TEST Commune A de l'éditeur complet"
commune_essai "$B" "TEST Commune B de l'éditeur complet"
compte_temporaire admin_commune "$A" "Directeur A de l'éditeur complet"; T_A=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire admin_commune "$B" "Directeur B de l'éditeur complet"; T_B=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire gestionnaire_prestataire "$A" "Prestataire de l'éditeur complet"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire citoyen "$A" "Citoyen de l'éditeur complet"; T_C=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$A" "Agent de terrain de l'éditeur complet"; T_AG=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire super_admin_fnct "" "FNCT de l'éditeur complet"; T_F=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
[ -n "$T_A" ] && [ -n "$T_B" ] && [ -n "$T_P" ] && [ -n "$T_C" ] && [ -n "$T_AG" ] && [ -n "$T_F" ] \
  || { echo "API injoignable sur $API, ou comptes temporaires refusés" >&2; exit 1; }
[ -f "$REFERENCE" ] || { echo "Formulaire de référence introuvable ($REFERENCE)" >&2; exit 1; }

# La définition de départ : des questions SANS aucune logique. Toute contrainte, tout
# calcul et tout filtre viendront des menus.
python3 - "$T" <<'PYEOF'
import json, sys
d = sys.argv[1]
L = lambda fr, ar=None: {'fr': fr, 'ar': ar}
def q(type_, nom, fr=None, ar=None, **k):
    n = {'type': type_, 'nom': nom, 'libelle': L(fr, ar) if fr or ar else None}
    n.update(k)
    return n
base = {
  'formulaire': {'id': 'test_f8_logique', 'titre': L('Contrôle des bacs (éditeur complet)', 'مراقبة الحاويات (المحرر الكامل)'), 'version': None, 'langue_defaut': 'fr'},
  'questions': [
    q('start', 'debut'), q('end', 'fin'),
    q('select_one', 'zone', 'Zone', 'المنطقة', requis=True, liste='zone'),
    q('select_one', 'quartier', 'Quartier', 'الحي', requis=True, liste='quartier'),
    q('select_one_from_file', 'engin', 'Engin', 'الآلية', fichier='siipi_engins.csv'),
    q('calculate', 'immatriculation'),
    q('integer', 'bacs_pleins', 'Bacs pleins', 'حاويات ممتلئة', requis=True),
    q('integer', 'bacs_vides', 'Bacs vides', 'حاويات فارغة', requis=True),
    q('integer', 'bacs_vus', 'Bacs vus en tout', 'مجموع الحاويات المشاهدة'),
    q('text', 'code_bac', 'Code du bac (6 chiffres)', 'رمز الحاوية (6 أرقام)'),
    q('calculate', 'total_bacs'),
    q('calculate', 'niveau'),
    q('calculate', 'etiquette'),
    q('calculate', 'nom_zone'),
    q('repetition', 'point', 'Points', 'النقاط', enfants=[
      q('geopoint', 'position', 'Position', 'الموقع', requis=True),
      q('decimal', 'volume_m3', 'Volume (m³)', 'الحجم (م³)'),
    ]),
    q('calculate', 'volume_total'),
    q('calculate', 'nombre_points'),
  ],
  'listes': {
    'zone': [{'nom': 'nord', 'libelle': L('Nord', 'الشمال')}, {'nom': 'sud', 'libelle': L('Sud', 'الجنوب')}],
    'quartier': [
      {'nom': 'q_nord_1', 'libelle': L('Nord 1', 'الشمال 1'), 'colonnes': {'zone': 'nord'}},
      {'nom': 'q_nord_2', 'libelle': L('Nord 2', 'الشمال 2'), 'colonnes': {'zone': 'nord'}},
      {'nom': 'q_sud_1', 'libelle': L('Sud 1', 'الجنوب 1'), 'colonnes': {'zone': 'sud'}},
    ],
  },
}
json.dump(base, open(f'{d}/base.json', 'w'), ensure_ascii=False)

# Les menus, tels que l'écran les envoie.
M = lambda fr, ar: {'fr': fr, 'ar': ar}
menus = [
  ('quartier', 'filtre_choix', {'genre': 'cascade', 'conditions': [{'colonne': 'zone', 'valeur': {'question': 'zone'}}]}, None),
  ('immatriculation', 'calcul', {'genre': 'valeur_liste', 'fichier': 'siipi_engins', 'colonne': 'immatriculation', 'cle': 'name', 'question': 'engin'}, None),
  ('bacs_pleins', 'contrainte', {'genre': 'bornes', 'min': '0', 'max': '50'}, M('Entre 0 et 50 bacs.', 'بين 0 و50 حاوية.')),
  ('bacs_vides', 'contrainte', {'genre': 'bornes', 'min': '0', 'max': None}, M('Un nombre positif.', 'عدد موجب.')),
  ('bacs_vus', 'contrainte', {'genre': 'comparaison', 'operateur': '>=', 'question': 'bacs_pleins'}, M('Au moins autant que les bacs pleins.', 'على الأقل بقدر الحاويات الممتلئة.')),
  ('code_bac', 'contrainte', {'genre': 'chiffres', 'min': 6, 'max': 6}, M('Six chiffres.', 'ستة أرقام.')),
  ('total_bacs', 'calcul', {'genre': 'somme', 'questions': ['bacs_pleins', 'bacs_vides']}, None),
  ('niveau', 'calcul', {'genre': 'condition', 'question': 'total_bacs', 'operateur': '>', 'valeur': {'nombre': '10'}, 'alors': {'texte': 'eleve'}, 'sinon': {'texte': 'normal'}}, None),
  ('etiquette', 'calcul', {'genre': 'concatenation', 'parties': [{'question': 'zone'}, {'texte': ' / '}, {'question': 'quartier'}]}, None),
  ('nom_zone', 'calcul', {'genre': 'libelle_choix', 'question': 'zone'}, None),
  ('volume_total', 'calcul', {'genre': 'somme_repetition', 'question': 'volume_m3'}, None),
  ('nombre_points', 'calcul', {'genre': 'nombre_repetitions', 'repetition': 'point', 'compteur': 'compte_point'}, None),
]
json.dump([{'question': a, 'colonne': c, 'logique': l, 'message_contrainte': m} for a, c, l, m in menus], open(f'{d}/menus.json', 'w'), ensure_ascii=False)

def demande(nom, question, colonne, logique=None, expression=None, message=None, extra=None):
    corps = {'definition': base, 'question': question, 'colonne': colonne}
    if logique is not None: corps['logique'] = logique
    if expression is not None: corps['expression'] = expression
    if message is not None: corps['message_contrainte'] = message
    corps.update(extra or {})
    json.dump(corps, open(f'{d}/{nom}.json', 'w'), ensure_ascii=False)
demande('les_deux', 'total_bacs', 'calcul', logique={'genre': 'copie', 'question': 'bacs_pleins'}, expression='${bacs_pleins}')
demande('bornes_texte', 'code_bac', 'contrainte', logique={'genre': 'bornes', 'min': '0', 'max': '9'}, message=M('x', 'x'))
demande('sans_message', 'bacs_pleins', 'contrainte', logique={'genre': 'bornes', 'min': '0', 'max': '50'})
demande('cascade_colonne', 'quartier', 'filtre_choix', logique={'genre': 'cascade', 'conditions': [{'colonne': 'gouvernorat', 'valeur': {'question': 'zone'}}]})
demande('somme_texte', 'total_bacs', 'calcul', logique={'genre': 'somme', 'questions': ['bacs_pleins', 'code_bac']})
demande('liste_non_servie', 'immatriculation', 'calcul', logique={'genre': 'valeur_liste', 'fichier': 'siipi_personnel', 'colonne': 'label', 'cle': 'name', 'question': 'engin'})
demande('hors_repetition', 'total_bacs', 'calcul', logique={'genre': 'copie', 'question': 'volume_m3'})
demande('calcul_sur_saisie', 'bacs_pleins', 'calcul', logique={'genre': 'copie', 'question': 'bacs_vides'})
demande('apostrophe', 'niveau', 'calcul', logique={'genre': 'condition', 'question': 'total_bacs', 'operateur': '>', 'valeur': {'nombre': '10'}, 'alors': {'texte': "l'eleve"}, 'sinon': {'texte': 'normal'}})
demande('texte_count', 'nombre_points', 'calcul', expression='count(${position})')
demande('texte_renvoi', 'total_bacs', 'calcul', expression='${absente} + 1')
demande('texte_valide', 'total_bacs', 'calcul', expression='${bacs_pleins}+${bacs_vides}')
demande('texte_reconnu', 'quartier', 'filtre_choix', expression='zone=${zone}')
# Le message en deux langues ; les menus qui n'ont pas de sens sur ce type.
demande('message_fr_seul', 'bacs_pleins', 'contrainte', logique={'genre': 'bornes', 'min': '0', 'max': '50'}, message=M('Entre 0 et 50 bacs.', None))
demande('message_ar_seul', 'bacs_pleins', 'contrainte', logique={'genre': 'bornes', 'min': '0', 'max': '50'}, message=M(None, 'بين 0 و50 حاوية.'))
demande('chiffres_entier', 'bacs_vus', 'contrainte', logique={'genre': 'chiffres', 'min': 6, 'max': 6}, message=M('Six chiffres.', 'ستة أرقام.'))
demande('ordre_texte', 'niveau', 'calcul', logique={'genre': 'condition', 'question': 'code_bac', 'operateur': '>', 'valeur': {'texte': 'abc'}, 'alors': {'texte': 'a'}, 'sinon': {'texte': 'b'}})
demande('coche_nombre', 'niveau', 'calcul', logique={'genre': 'condition', 'question': 'zone', 'operateur': 'coche', 'valeur': {'nombre': '3'}, 'alors': {'texte': 'a'}, 'sinon': {'texte': 'b'}})
demande('nombre_long', 'bacs_pleins', 'contrainte', logique={'genre': 'bornes', 'min': '0', 'max': '1' * 35}, message=M('x', 'x'))
# Le texte : la grammaire du téléphone, et les refus des menus.
demande('texte_incomplet', 'total_bacs', 'calcul', expression='${bacs_pleins} +')
demande('texte_juxtapose', 'total_bacs', 'calcul', expression='${bacs_pleins} ${bacs_vides}')
demande('texte_argument_vide', 'niveau', 'calcul', expression='if(,1,2)')
demande('texte_filtre_texte', 'code_bac', 'filtre_choix', expression="name = 'a'")
demande('texte_calcul_entier', 'bacs_pleins', 'calcul', expression='${bacs_vides} + 1')
demande('texte_soi_meme', 'bacs_vus', 'contrainte', expression='. > ${bacs_vus}', message=M('x', 'x'))
demande('texte_sans_message', 'bacs_vides', 'contrainte', expression='. >= 0')
demande('texte_fr_seul', 'bacs_vides', 'contrainte', expression='. >= 0', message=M('Positif.', None))
demande('texte_cycle', 'total_bacs', 'calcul', expression='${total_bacs} + 1')
# Un élément neutralisé (le compte qui saisit) : rien ne s'appuie sur lui.
neutre = json.loads(json.dumps(base)); neutre['questions'].insert(2, q('username', 'utilisateur'))
demande('neutre_menu', 'etiquette', 'calcul', logique={'genre': 'copie', 'question': 'utilisateur'}, extra={'definition': neutre})
demande('neutre_texte', 'etiquette', 'calcul', expression="concat(${utilisateur}, '-')", extra={'definition': neutre})
demande('neutre_pulldata', 'immatriculation', 'calcul', expression="pulldata('personnel', 'nom', 'name', ${engin})")
PYEOF

echo
echo "1. Sans compte, un prestataire, un citoyen, un agent de terrain : rien"
python3 -c "
import json; b = json.load(open('$T/base.json'))
json.dump({'definition': b}, open('$T/lecture.json', 'w'))
json.dump({'definition': b, 'question': 'total_bacs', 'colonne': 'calcul', 'logique': {'genre': 'somme', 'questions': ['bacs_pleins', 'bacs_vides']}}, open('$T/somme.json', 'w'))"
python3 -c "
import base64, json, sys
print(json.dumps({'nomFichier': 'collecte_donnees_primaires_fnct.xlsx', 'contenu': base64.b64encode(open(sys.argv[1], 'rb').read()).decode(),
                  'code': 'collecte_donnees_primaires', 'titreFr': 'Collecte des données primaires', 'titreAr': 'جمع المعطيات الأولية'}))" "$REFERENCE" > "$T/reference.json"
chk "sans jeton : 401 au menu, à la lecture, à l'import" "401|401|401" \
    "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API/formulaires-terrain/editeur/expression" -H 'Content-Type: application/json' --data-binary "@$T/somme.json")|$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API/formulaires-terrain/editeur/lecture" -H 'Content-Type: application/json' --data-binary "@$T/lecture.json")|$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API/formulaires-terrain/editeur/import" -H 'Content-Type: application/json' --data-binary "@$T/reference.json")"
VT=$(sql "SELECT v.id FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE f.commune_id IS NULL AND f.est_type AND f.code = '$CODE_TYPE' AND v.etat = 'publie'")
for role in P C AG; do
  eval "J=\$T_$role"
  chk "rôle $role : 403 au menu, à la lecture, à l'import, à l'ouverture d'une version" "403|403|403|403" \
      "$(envoyer POST /formulaires-terrain/editeur/expression "$J" "$T/somme.json")|$(envoyer POST /formulaires-terrain/editeur/lecture "$J" "$T/lecture.json")|$(envoyer POST "/formulaires-terrain/editeur/import?communeId=$A" "$J" "$T/reference.json")|$(envoyer GET "/formulaires-terrain/versions/${VT:-00000000-0000-0000-0000-000000000000}/editeur" "$J")"
done

echo
echo "2. Un menu qui n'a pas de sens dans ce formulaire : refusé, en mots"
refus() {  # $1 = demande, $2 = fragment du message
  local code; code=$(expression "$T/$1.json")
  echo "$code|$(val "int('''$2''' in json.dumps(d, ensure_ascii=False))")"
}
chk "une logique ET une expression : 400" "400|1" "$(refus les_deux 'l’une ou l’autre')"
chk "des bornes sur une question texte : 400" "400|1" "$(refus bornes_texte 'Des bornes portent sur un nombre')"
chk "une contrainte sans son message : 400" "400|1" "$(refus sans_message 'donnez son message en français et en arabe')"
chk "un message en français seulement : 400 (un agent arabophone lirait le repli)" "400|1" "$(refus message_fr_seul 'en français et en arabe')"
chk "un message en arabe seulement : 400" "400|1" "$(refus message_ar_seul 'en français et en arabe')"
chk "un nombre de chiffres sur un entier (il perd son zéro de tête) : 400" "400|1" "$(refus chiffres_entier 'porte sur une question texte')"
chk "« plus grand que » sur une question texte : 400" "400|1" "$(refus ordre_texte 'compare deux nombres ou deux dates')"
chk "« a coché » comparé à un nombre (le menu se perdrait) : 400" "400|1" "$(refus coche_nombre 'écrite en texte')"
chk "une borne de 35 chiffres (arrondie par le téléphone) : 400" "400|1" "$(refus nombre_long '15 caractères au plus')"
chk "un menu qui lit un élément neutralisé : 400, le point ouvert nommé" "400|1" "$(refus neutre_menu 'DECISIONS_2026-11-12.md § 3')"
chk "une cascade sur une colonne que la liste n'a pas : 400, les colonnes nommées" "400|1" "$(refus cascade_colonne 'n’a pas de colonne gouvernorat. Colonnes : name, zone')"
chk "la somme d'une question texte : 400" "400|1" "$(refus somme_texte 'code_bac est une question text, pas un nombre')"
chk "la valeur d'une liste que SIIPI ne sert pas (siipi_personnel) : 400" "400|1" "$(refus liste_non_servie 'La liste siipi_personnel n’est pas servie par SIIPI')"
chk "une question d'une répétition lue hors d'elle : 400, la somme proposée" "400|1" "$(refus hors_repetition 'elle ne se lit que par une somme')"
chk "un calcul posé sur une question saisie : 400" "400|1" "$(refus calcul_sur_saisie 'Un calcul se pose sur une question « Calcul »')"
chk "un texte avec une apostrophe droite (il casserait l'expression) : 400" "400|1" "$(refus apostrophe 'ni apostrophe droite')"

echo
echo "3. L'éditeur d'expression en texte (utilisateurs avancés) : contrôlé par le serveur, par le contrôle de F1"
chk "count() : hors du sous-ensemble, non valide, l'erreur de F1 rattachée à la question" "200|False|1" \
    "$(expression "$T/texte_count.json")|$(val "d['valide']")|$(val "int(any('la fonction count n’est pas lue' in e['message'] and e['element'] == 'nombre_points' for e in d['erreurs']))")"
chk "un renvoi vers une question absente : non valide" "200|False|1" \
    "$(expression "$T/texte_renvoi.json")|$(val "d['valide']")|$(val "int(any('\${absente} ne désigne aucune question' in e['message'] for e in d['erreurs']))")"
chk "une somme écrite à la main : valide, gardée telle quelle, que les menus ne disent pas (sans coalesce)" "200|True|\${bacs_pleins}+\${bacs_vides}|None" \
    "$(expression "$T/texte_valide.json")|$(val "d['valide']")|$(val "d['expression']")|$(val "d['logique']")"
chk "une cascade écrite dans Kobo (zone=\${zone}) : gardée telle quelle, et les menus la reconnaissent" "200|True|zone=\${zone}|cascade|zone" \
    "$(expression "$T/texte_reconnu.json")|$(val "d['valide']")|$(val "d['expression']")|$(val "d['logique']['genre']")|$(val "d['logique']['conditions'][0]['colonne']")"
for cas in texte_incomplet texte_juxtapose texte_argument_vide; do
  chk "la grammaire du téléphone : $cas non valide, l'erreur rattachée à la question" "200|False|1" \
      "$(expression "$T/$cas.json")|$(val "d['valide']")|$(val "int(any('ne se lit pas' in e['message'] for e in d['erreurs']))")"
done
chk "en texte, un filtre de choix sur une question texte : 400, comme au menu" "400|1" "$(refus texte_filtre_texte 'Un filtre de choix porte sur une question à choix')"
chk "en texte, un calcul sur une question entière : 400" "400|1" "$(refus texte_calcul_entier 'Un calcul se pose sur une question « Calcul »')"
chk "en texte, une comparaison de la réponse à elle-même : 400" "400|1" "$(refus texte_soi_meme 'ne se désigne pas elle-même')"
chk "en texte, une contrainte sans message : 400" "400|1" "$(refus texte_sans_message 'en français et en arabe')"
chk "en texte, un message en français seulement : 400" "400|1" "$(refus texte_fr_seul 'en français et en arabe')"
chk "en texte, un calcul qui se lit lui-même : 400" "400|1" "$(refus texte_cycle 'ferait un cycle')"
chk "en texte, un assemblage qui lit un élément neutralisé : 400, le point ouvert nommé" "400|1" "$(refus neutre_texte 'DECISIONS_2026-11-12.md § 3')"
chk "en texte, pulldata sur la liste du personnel : 400, le point ouvert nommé" "400|1" "$(refus neutre_pulldata 'point ouvert 2')"

echo
echo "4. Le formulaire construit entièrement par les menus (critère de sortie)"
# Chaque menu est envoyé avec la définition du moment ; l'expression rendue est posée,
# et le compteur d'une répétition s'ajoute où l'API le dit. Comme l'écran.
python3 - "$T" "$API" "$T_A" > "$T/construction.txt" <<'PYEOF'
import json, sys, urllib.request
d, api, jeton = sys.argv[1:4]
definition = json.load(open(f'{d}/base.json'))
rendus = {}
for m in json.load(open(f'{d}/menus.json')):
    corps = {'definition': definition, 'question': m['question'], 'colonne': m['colonne'], 'logique': m['logique']}
    if m['message_contrainte']: corps['message_contrainte'] = m['message_contrainte']
    req = urllib.request.Request(f'{api}/formulaires-terrain/editeur/expression', data=json.dumps(corps).encode(),
                                 headers={'Authorization': f'Bearer {jeton}', 'Content-Type': 'application/json'}, method='POST')
    r = json.load(urllib.request.urlopen(req))
    rendus[m['question']] = r
    if not r['valide']:
        print(f"REFUS {m['question']} {r['erreurs']}"); continue
    def poser(noeuds):
        for q in noeuds:
            if q['nom'] == m['question']:
                q[m['colonne']] = r['expression']
                if m['message_contrainte']: q['message_contrainte'] = m['message_contrainte']
            if 'enfants' in q:
                poser(q['enfants'])
                q['enfants'] += [a['noeud'] for a in r['auxiliaires'] if a['repetition'] == q['nom']]
    poser(definition['questions'])
json.dump({'definition': definition}, open(f'{d}/construit.json', 'w'), ensure_ascii=False)
json.dump(rendus, open(f'{d}/rendus.json', 'w'), ensure_ascii=False)
print('ok')
PYEOF
chk "les douze menus sont acceptés, un à un, par le contrôle de F1" "ok" "$(cat "$T/construction.txt")"
rendu() { python3 -c "import json;r=json.load(open('$T/rendus.json'));print(r['$1']$2)" 2>/dev/null || echo erreur; }
chk "cascade : la liste des quartiers filtrée par la zone" "zone = \${zone}" "$(rendu quartier "['expression']")"
chk "valeur d'une liste servie (pulldata sur siipi_engins)" "pulldata('siipi_engins', 'immatriculation', 'name', \${engin})" "$(rendu immatriculation "['expression']")"
chk "bornes, comparaison, nombre de chiffres" ". >= 0 and . <= 50|. >= \${bacs_pleins}|regex(., '^\\d{6}\$')" \
    "$(rendu bacs_pleins "['expression']")|$(rendu bacs_vus "['expression']")|$(rendu code_bac "['expression']")"
chk "somme (une réponse vide compte zéro), condition, assemblage, libellé d'un choix" \
    "coalesce(\${bacs_pleins}, 0) + coalesce(\${bacs_vides}, 0)|if(\${total_bacs} > 10, 'eleve', 'normal')|concat(\${zone}, ' / ', \${quartier})|jr:choice-name(\${zone}, '\${zone}')" \
    "$(rendu total_bacs "['expression']")|$(rendu niveau "['expression']")|$(rendu etiquette "['expression']")|$(rendu nom_zone "['expression']")"
chk "nombre de répétitions : sum() d'un compteur posé DANS la répétition, jamais count()" "sum(\${compte_point})|point|compte_point|1" \
    "$(rendu nombre_points "['expression']")|$(rendu nombre_points "['auxiliaires'][0]['repetition']")|$(rendu nombre_points "['auxiliaires'][0]['noeud']['nom']")|$(rendu nombre_points "['auxiliaires'][0]['noeud']['calcul']")"
chk "chaque menu rendu se relit en lui-même (la logique rendue est celle envoyée)" 1 \
    "$(python3 -c "
import json
r = json.load(open('$T/rendus.json')); m = {x['question']: x['logique'] for x in json.load(open('$T/menus.json'))}
print(int(all(r[k]['logique'] == m[k] for k in m)))")"

chk "contrôle du formulaire entier : valide, aucune erreur" "200|True|0" \
    "$(envoyer POST /formulaires-terrain/editeur/controle "$T_A" "$T/construit.json")|$(val "d['valide']")|$(val "len(d['erreurs'])")"
cp "$T/r.json" "$T/controle_construit.json"
chk "la définition garde les expressions XLSForm, et les messages de contrainte en deux langues" "zone = \${zone}|Entre 0 et 50 bacs.|بين 0 و50 حاوية." \
    "$(val "[x for x in d['definition']['questions'] if x['nom'] == 'quartier'][0]['filtre_choix']")|$(val "[x for x in d['definition']['questions'] if x['nom'] == 'bacs_pleins'][0]['message_contrainte']['fr']")|$(val "[x for x in d['definition']['questions'] if x['nom'] == 'bacs_pleins'][0]['message_contrainte']['ar']")"
chk "la définition nomme le fichier servi que lit le pulldata" 1 \
    "$(val "int(any(f['fichier'] == 'siipi_engins.csv' for f in d['definition']['fichiers']))")"
chk "la lecture rend, pour chaque expression, le menu qui l'a écrite" "200|1" \
    "$(envoyer POST /formulaires-terrain/editeur/lecture "$T_A" "$T/construit.json")|$(python3 -c "
import json
l = json.load(open('$T/r.json'))['logiques']; m = json.load(open('$T/menus.json'))
print(int(all(l[x['question']][x['colonne']] == x['logique'] for x in m)))")"

ORPHELINS_AVANT=$(orphelins)
chk "création par le directeur de A : 201, version 1" "201|1" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/construit.json")|$(val "d['version']['numero']")"
F_L=$(val "d['formulaireId']"); V1=$(val "d['version']['id']")
FICHIERS_AVANT=$(fichiers_volume)
chk "le même code une seconde fois : 409, et aucun fichier de plus sur le volume" "409|$FICHIERS_AVANT" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/construit.json")|$(fichiers_volume)"
chk "publication : 200" 200 "$(envoyer POST "/formulaires-terrain/versions/$V1/publication" "$T_A")"
chk "export XLSForm : 200 ; le classeur, siipi_engins.csv (lu par pulldata), aucune liste du personnel" "200|1|0" \
    "$(recevoir "/formulaires-terrain/versions/$V1/export" "$T_A" "$T/export.zip")|$(python3 -c "import zipfile;print(int('siipi_engins.csv' in zipfile.ZipFile('$T/export.zip').namelist()))")|$(python3 -c "import zipfile;print(sum(1 for n in zipfile.ZipFile('$T/export.zip').namelist() if 'personnel' in n))")"
python3 -c "
import zipfile; z = zipfile.ZipFile('$T/export.zip')
open('$T/export.xlsx', 'wb').write(z.read('test_f8_logique.xlsx'))"
corps_fichier "$T/export.xlsx" "$T/corps_export.json"
chk "retéléversé par la route de F1 : 201, version 2, origine téléversement" "201|2|televersement" \
    "$(envoyer POST "/formulaires-terrain/$F_L/versions" "$T_A" "$T/corps_export.json")|$(val "d['version']['numero']")|$(sql "SELECT origine FROM formulaires_terrain_versions WHERE formulaire_id = '$F_L' AND numero = 2")"
V2=$(val "d['version']['id']")
chk "la définition relue du fichier exporté est celle de la version 1, à l'identique" 1 \
    "$(sql "SELECT (a.definition = b.definition)::int FROM formulaires_terrain_versions a, formulaires_terrain_versions b WHERE a.id = '$V1' AND b.id = '$V2'")"
envoyer GET "/formulaires-terrain/versions/$V1" "$T_A" >/dev/null
chk "le fichier de définition éprouvé par le moteur de l'application (mobile/test/donnees) est la définition gardée (hors version XLSForm)" 1 \
    "$(python3 -c "
import json
a = json.load(open('$T/r.json'))['definition']
try: b = json.load(open('$DONNEES_MOBILE', encoding='utf-8'))
except Exception: print(0); raise SystemExit
for x in (a, b): x['formulaire']['version'] = None
print(int(a == b))")"

echo
echo "5. Une version ouverte dans l'éditeur (F8.2) : sans perte, et sa provenance"
chk "la version 2 (téléversée) s'ouvre dans l'éditeur : sans perte, aucun écart, ses menus relus" "200|True|0|cascade|nombre_repetitions" \
    "$(envoyer GET "/formulaires-terrain/versions/$V2/editeur" "$T_A")|$(val "d['sansPerte']")|$(val "len(d['ecarts'])")|$(val "d['logiques']['quartier']['filtre_choix']['genre']")|$(val "d['logiques']['nombre_points']['calcul']['genre']")"
python3 -c "
import json; d = json.load(open('$T/r.json'))['definition']
d['questions'][3]['libelle']['fr'] = 'Quartier de la zone'
# Comme l'écran : la version XLSForm n'est pas reprise, la nouvelle version reçoit la sienne.
d['formulaire']['version'] = None
json.dump({'definition': d, 'editeDepuisVersionId': '$V2'}, open('$T/v3.json', 'w'), ensure_ascii=False)
json.dump({'definition': d, 'editeDepuisVersionId': '$V2', 'importe': {'id': '00000000-0000-4000-8000-000000000000'}}, open('$T/v3_les_deux.json', 'w'), ensure_ascii=False)
json.dump({'definition': d, 'importe': {'id': '00000000-0000-4000-8000-0000000000ff'}}, open('$T/v3_jamais_importe.json', 'w'), ensure_ascii=False)"
chk "B ne l'ouvre pas (404)" 404 "$(envoyer GET "/formulaires-terrain/versions/$V2/editeur" "$T_B")"
chk "partie d'une version ET d'un fichier importé : 400" 400 "$(envoyer POST "/formulaires-terrain/$F_L/editeur" "$T_A" "$T/v3_les_deux.json")"
chk "partie d'un import qui n'existe pas : 404, rien d'inscrit" "404|2" \
    "$(envoyer POST "/formulaires-terrain/$F_L/editeur" "$T_A" "$T/v3_jamais_importe.json")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_L'")"
chk "la FNCT n'écrit pas dans le formulaire d'une commune (403), rien d'inscrit" "403|2" \
    "$(envoyer POST "/formulaires-terrain/$F_L/editeur" "$T_F" "$T/v3.json")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_L'")"
chk "nouvelle version depuis la version 2 : 201, version 3, qui dit d'où elle part" "201|3|2" \
    "$(envoyer POST "/formulaires-terrain/$F_L/editeur" "$T_A" "$T/v3.json")|$(val "d['version']['numero']")|$(sql "SELECT e.numero FROM formulaires_terrain_versions v JOIN formulaires_terrain_versions e ON e.id = v.edite_depuis_version_id WHERE v.formulaire_id = '$F_L' AND v.numero = 3")"
V3=$(val "d['version']['id']")
chk "la liste des versions le montre (edite_depuis_numero)" 2 \
    "$(envoyer GET "/formulaires-terrain/$F_L" "$T_A" >/dev/null; val "[v for v in d['versions_liste'] if v['numero'] == 3][0]['edite_depuis_numero']")"
# Un autre formulaire de A, pour la version de départ prise ailleurs.
python3 -c "
import json; b = json.load(open('$T/construit.json'))['definition']; b['formulaire']['id'] = 'test_f8_autre'
json.dump({'definition': b}, open('$T/autre.json', 'w'), ensure_ascii=False)"
envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/autre.json" >/dev/null
F_AUTRE=$(val "d['formulaireId']")
chk "une version d'un AUTRE formulaire n'est pas un départ : 404, rien d'inscrit" "404|1" \
    "$(envoyer POST "/formulaires-terrain/$F_AUTRE/editeur" "$T_A" "$T/v3.json")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_AUTRE'")"
chk "en base : la provenance ne se réécrit pas, ni ne se prend dans un autre formulaire" "1|1" \
    "$(refus_sql "UPDATE formulaires_terrain_versions SET edite_depuis_version_id = '$V1' WHERE id = '$V3'" 'VERSION_FIGEE')|$(refus_sql "INSERT INTO formulaires_terrain_versions (formulaire_id, numero, origine, definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, edite_depuis_version_id) SELECT '$F_AUTRE', 9, 'editeur', definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, '$V1' FROM formulaires_terrain_versions WHERE id = '$V3'" 'VERSION_FIGEE')"
chk "en base : un fichier importé ne se dit que d'une version de l'éditeur, rangé par son empreinte" "1|1" \
    "$(refus_sql "UPDATE formulaires_terrain_versions SET importe_fichier_nom = 'x.xlsx', importe_fichier_sha256 = repeat('a', 64), importe_fichier_chemin = '_formulaires_terrain/aa/' || repeat('a', 64) || '.xlsx' WHERE id = '$V2'" 'formulaires_terrain_versions_import\|VERSION_FIGEE')|$(refus_sql "INSERT INTO formulaires_terrain_versions (formulaire_id, numero, origine, definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, importe_fichier_nom, importe_fichier_sha256, importe_fichier_chemin) SELECT '$F_AUTRE', 9, 'editeur', definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, 'x.xlsx', repeat('a', 64), 'ailleurs.xlsx' FROM formulaires_terrain_versions WHERE id = '$V3'" 'formulaires_terrain_versions_import\|VERSION_FIGEE')"
chk "en base : la provenance ne s'efface pas (NULL refusé), ni la version de départ (RESTRICT)" "1|1" \
    "$(refus_sql "UPDATE formulaires_terrain_versions SET edite_depuis_version_id = NULL WHERE id = '$V3'" 'VERSION_FIGEE')|$(refus_sql "DELETE FROM formulaires_terrain_versions WHERE id = '$V2'" 'edite_depuis_version_id_fkey')"
chk "en base : un fichier importé sans son import (importe_id) n'est pas une provenance" 1 \
    "$(refus_sql "INSERT INTO formulaires_terrain_versions (formulaire_id, numero, origine, definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, importe_fichier_nom, importe_fichier_sha256, importe_fichier_chemin) SELECT '$F_AUTRE', 9, 'editeur', definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, 'x.xlsx', repeat('a', 64), '_formulaires_terrain/aa/' || repeat('a', 64) || '.xlsx' FROM formulaires_terrain_versions WHERE id = '$V3'" 'VERSION_FIGEE')"

echo
echo "6. Le formulaire de référence de la FNCT importé dans l'éditeur, enregistré sans modification (F8.2)"
chk "un fichier qui n'est pas un formulaire : 422 (le contrôle de F1), rien gardé" "422|1" \
    "$(echo '{"nomFichier":"faux.xlsx","contenu":"UEsDBAo="}' > "$T/faux.json"; envoyer POST /formulaires-terrain/editeur/import "$T_A" "$T/faux.json")|$(val "int('Formulaire refusé' in d['error'])")"
chk "import : 200, sans perte, aucun écart" "200|True|0" \
    "$(envoyer POST "/formulaires-terrain/editeur/import?communeId=$A" "$T_A" "$T/reference.json")|$(val "d['sansPerte']")|$(val "len(d['ecarts'])")"
SHA_REF=$(val "d['fichier']['sha256']"); IMP_A=$(val "d['fichier']['id']")
chk "l'import est inscrit : la commune A, le nom tel que déposé, l'empreinte, l'auteur" "$A|collecte_donnees_primaires_fnct.xlsx|$SHA_REF|1" \
    "$(sql "SELECT commune_id || '|' || nom || '|' || sha256 || '|' || (cree_par IS NOT NULL)::int FROM imports_editeur WHERE id = '$IMP_A'")"
chk "le fichier importé est sur le volume, rangé par son empreinte" "$SHA_REF" \
    "$(sha256sum "$DOSSIER/_formulaires_terrain/${SHA_REF:0:2}/$SHA_REF.xlsx" 2>/dev/null | cut -d' ' -f1)"
chk "les éléments qui désignent une personne arrivent marqués neutralisés (l'éditeur les verrouille)" 1 \
    "$(val "int(sum(1 for q in d['definition']['questions'] if q.get('neutralise')) >= 1)")"
chk "les expressions de Kobo que les menus savent dire sont reconnues (au moins une), les autres restent du texte" 1 \
    "$(val "int(any(v is not None for x in d['logiques'].values() for v in x.values()))")"
python3 -c "
import json
r = json.load(open('$T/r.json'))
def nettoyer(l):
    for q in l:
        q.pop('neutralise', None)
        if 'enfants' in q: nettoyer(q['enfants'])
d = r['definition']; nettoyer(d['questions']); d['formulaire']['id'] = 'test_f8_reference'
json.dump({'definition': d, 'importe': {'id': r['fichier']['id']}}, open('$T/reference_editee.json', 'w'), ensure_ascii=False)
json.dump({'definition': d, 'importe': {'id': r['fichier']['id'], 'nom': 'nimporte.xlsx'}}, open('$T/reference_nom_libre.json', 'w'), ensure_ascii=False)
b = json.loads(json.dumps(d)); b['formulaire']['id'] = 'test_f8_par_b'
json.dump({'definition': b, 'importe': {'id': r['fichier']['id']}}, open('$T/reference_par_b.json', 'w'), ensure_ascii=False)
# Ne garder que les métadonnées du fichier (start, end…) et une question à soi : un nom partagé ne suffit pas.
m = json.loads(json.dumps(d)); m['formulaire']['id'] = 'test_f8_metadonnees'
m['questions'] = [q for q in m['questions'] if q['type'] in ('start', 'end', 'today')] + [{'type': 'text', 'nom': 'test_seule', 'libelle': {'fr': 'Seule', 'ar': 'وحيدة'}}]
json.dump({'definition': m, 'importe': {'id': r['fichier']['id']}}, open('$T/reference_metadonnees.json', 'w'), ensure_ascii=False)"
chk "le nom n'est pas choisi par l'écran (importe : son identifiant seul) : 400" 400 \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/reference_nom_libre.json")"
chk "B ne nomme pas un import de A : 404, rien d'inscrit dans B" "404|0" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$B" "$T_B" "$T/reference_par_b.json")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id = '$B'")"
chk "les seules métadonnées du fichier (start, end) ne font pas une provenance : 409" "409|1" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/reference_metadonnees.json")|$(val "int('métadonnées' in d['error'])")"
chk "enregistré tel quel depuis l'éditeur dans A : 201, la version dit le fichier importé" "201|collecte_donnees_primaires_fnct.xlsx|$SHA_REF" \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/reference_editee.json")|$(sql "SELECT v.importe_fichier_nom FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE f.commune_id = '$A' AND f.code = 'test_f8_reference'")|$(sql "SELECT v.importe_fichier_sha256 FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE f.commune_id = '$A' AND f.code = 'test_f8_reference'")"
VR=$(val "d['version']['id']")
chk "en base : la version nomme son import (importe_id), et une provenance qui ne recopie pas l'import est refusée" "$IMP_A|1" \
    "$(sql "SELECT importe_id FROM formulaires_terrain_versions WHERE id = '$VR'")|$(refus_sql "INSERT INTO formulaires_terrain_versions (formulaire_id, numero, origine, definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, importe_id, importe_fichier_nom, importe_fichier_sha256, importe_fichier_chemin) SELECT formulaire_id, 9, 'editeur', definition, avis, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, importe_id, 'nimporte.xlsx', importe_fichier_sha256, importe_fichier_chemin FROM formulaires_terrain_versions WHERE id = '$VR'" 'VERSION_FIGEE')"
chk "le formulaire type du seed a une version publiée" 1 "$([ -n "$VT" ] && echo 1 || echo 0)"
envoyer GET "/formulaires-terrain/versions/${VT:-00000000-0000-0000-0000-000000000000}" "$T_A" >/dev/null; cp "$T/r.json" "$T/type.json"
envoyer GET "/formulaires-terrain/versions/$VR" "$T_A" >/dev/null
chk "sa définition est celle du formulaire de référence lu par F1, au code près (hors numéros de ligne) : neutralisations, engins.csv et réglage du trajet compris" 1 \
    "$(python3 -c "
import json
a = json.load(open('$T/r.json'))['definition']; b = json.load(open('$T/type.json'))['definition']
for x in (a, b): x['formulaire']['version'] = None; x['formulaire']['id'] = None
sans = lambda x: json.loads(json.dumps(x), object_hook=lambda o: {k: v for k, v in o.items() if k != 'ligne'})
print(int(sans(a) == sans(b)))")"
chk "la version du formulaire type s'ouvre aussi dans l'éditeur sans perte" "200|True" \
    "$(envoyer GET "/formulaires-terrain/versions/${VT:-00000000-0000-0000-0000-000000000000}/editeur" "$T_A")|$(val "d['sansPerte']")"
python3 -c "
import json; d = json.load(open('$T/base.json')); d['formulaire']['id'] = 'test_f8_sans_lien'
d['questions'] = [{'type': 'text', 'nom': 'test_seule', 'libelle': {'fr': 'Seule', 'ar': 'وحيدة'}}]
json.dump({'definition': d, 'importe': {'id': '$IMP_A'}}, open('$T/sans_lien.json', 'w'), ensure_ascii=False)"
chk "une définition qui ne garde aucune question du fichier importé ne s'en dit pas partie (409)" 409 \
    "$(envoyer POST "/formulaires-terrain/editeur?communeId=$A" "$T_A" "$T/sans_lien.json")"

echo
echo "Aucune commune réelle n'a reçu de ligne ; le formulaire type est intact"
base_reelle_intacte "pendant la campagne"
chk "le formulaire type du seed n'a pas bougé" "$TYPE_AVANT" "$(empreinte_type)"
chk "les migrations 116 et 117 sont appliquées" 2 "$(sql "SELECT count(*) FROM schema_migrations WHERE filename IN ('116_formulaires_editeur_complet.sql', '117_formulaires_editeur_imports.sql')")"
chk "aucun fichier sans ligne n'est apparu sur le volume pendant la campagne (imports et refus compris)" "$ORPHELINS_AVANT" "$(orphelins)"
nettoyer_c
chk "ses communes de test et ses comptes temporaires sont effacés" "0|0|0" \
    "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM users WHERE email LIKE 'test.compte.%@siipi.tn'")"
chk "le fichier du formulaire type, de même empreinte que l'import, reste sur le volume" 1 \
    "$([ -f "$DOSSIER/_formulaires_terrain/${SHA_REF:0:2}/$SHA_REF.xlsx" ] && echo 1 || echo 0)"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
