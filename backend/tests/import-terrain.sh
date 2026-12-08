#!/usr/bin/env bash
# =============================================================================
# Un formulaire importé depuis l'application de terrain (décision écrite de
# Karim Larguech du 30/11/2026, partie 2 ; migrations 120 et 121).
#
# POST /terrain/formulaires/import : l'agent de terrain envoie un XLSForm (.xlsx,
# ou .xls Excel 97-2003, reconnu dans ses octets) ; SIIPI lui applique le MÊME
# contrôle que le portail (lireXlsForm, F1). Refusé : chaque erreur avec sa
# feuille et sa ligne, rien n'est gardé. Accepté : un formulaire COMMUNAL de la
# commune de l'agent, publié aussitôt ; le même fichier déjà en service n'en crée
# pas un second ; le directeur le voit, marqué, et le retire.
#
# Elle commence par ce que la plateforme REFUSE : sans compte, le directeur, le
# prestataire, une clé de plus dans le corps (aucun code, aucun nom), un contenu
# qui n'est pas du base64, un fichier qui n'est pas un classeur, un .xls tronqué,
# un formulaire refusé par F1 (ses erreurs rendues, ligne par ligne), la liste
# siipi_personnel, le code d'un formulaire conçu au portail — et rien n'est écrit.
# Puis l'import .xlsx et .xls (la même définition, témoin compris), en service
# pour la seule commune de l'agent, invisible d'une autre, le rejeu « déjà en
# service » (qui nomme le formulaire trouvé), le retrait par le directeur, qui tient
# (un nouvel import ne le remet pas en service, migration 121), et les lignes rouges : aucun compte sur
# la version ni sa publication, ni au journal ; le déposant porté par la base
# seule, illisible par l'API, absent de toute réponse.
#
# Le témoin de la lecture .xls (tests/outils/comparer_xls.ts) ne lit que les deux
# fichiers : le formulaire de la FNCT (version 1) et une feuille d'essai, chacun
# en .xlsx et en .xls écrits par LibreOffice 25.2, doivent donner la même
# définition, cellule par cellule.
#
# Tout s'écrit dans deux communes de test, avec des comptes temporaires.
#
#   docker compose exec -T api npm run test:import-terrain
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0
T=$(mktemp -d)
DOSSIER="${SIIPI_FICHIERS_DIR:-/var/siipi/fichiers}"
XLSX=tests/donnees/collecte_donnees_primaires_fnct_v1.xlsx
XLS=tests/donnees/collecte_donnees_primaires_fnct_v1.xls
CEL_XLSX=tests/donnees/xls_cellules.xlsx
CEL_XLS=tests/donnees/xls_cellules.xls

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
# corps <fichier> <nomFichier> [clé de plus] : le corps JSON d'un import, dans $T/c.json.
corps() {
  python3 -c "
import base64, json, sys
d = {'nomFichier': sys.argv[2], 'contenu': base64.b64encode(open(sys.argv[1], 'rb').read()).decode()}
if len(sys.argv) > 3: d[sys.argv[3]] = 'TEST valeur'
print(json.dumps(d))" "$@" > "$T/c.json"
  echo "$T/c.json"
}
importer() { envoyer POST /terrain/formulaires/import "$1" "$(corps "$2" "$3" ${4:-})"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

A=test_imp_a
B=test_imp_b
ESSAI_C="'$A','$B'"
. tests/outils/comptes_temporaires.sh
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh

# Les fichiers de formulaire que la campagne a écrits sur le volume : rangés par
# empreinte, ils ne sont retirés que si aucune autre version ne les emploie (le
# formulaire de la FNCT est aussi celui du seed).
retenir_chemins() {
  $PSQL -c "SELECT DISTINCT fichier_chemin FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)" 2>/dev/null >> "$T/chemins" || true
}
retirer_fichiers_orphelins() {
  local c
  [ -f "$T/chemins" ] || return 0
  sort -u "$T/chemins" | while IFS= read -r c; do
    [ -n "$c" ] || continue
    [ "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE fichier_chemin = '$c'")" = "0" ] \
      && [ "$(sql "SELECT count(*) FROM imports_editeur WHERE chemin = '$c'")" = "0" ] && rm -f "$DOSSIER/$c"
  done
  return 0
}
nettoyer_c() {
  retenir_chemins
  # Les communes d'abord : leurs imports (dont le déposant, RESTRICT) partent avec elles.
  effacer_communes_essai "$ESSAI_C"
  retirer_comptes_temporaires
  effacer_communes_essai "$ESSAI_C"
  retirer_fichiers_orphelins
}
nettoyer_c
trap 'nettoyer_c; rm -rf "$T"' EXIT
releve_base_reelle

for f in "$XLSX" "$XLS" "$CEL_XLSX" "$CEL_XLS"; do
  [ -f "$f" ] || { echo "Fichier d'essai absent : $f" >&2; exit 1; }
done

commune_essai "$A" "TEST Commune A de l'import depuis l'application"
commune_essai "$B" "TEST Commune B de l'import depuis l'application"
compte_temporaire admin_commune "$A" "Directeur A de l'import"; T_DA=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire admin_commune "$B" "Directeur B de l'import"; T_DB=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$A" "Agent A de l'import"; AG_A=$COMPTE_ID; T_A=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$B" "Agent B de l'import"; AG_B=$COMPTE_ID; T_B=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire gestionnaire_prestataire "$A" "Prestataire de l'import"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
for j in "$T_DA" "$T_DB" "$T_A" "$T_B" "$T_P"; do
  [ -n "$j" ] || { echo "API injoignable sur $API, ou comptes temporaires refusés" >&2; exit 1; }
done
nb_formulaires() { sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IN ($ESSAI_C)"; }

# Un XLSForm hors du sous-ensemble, écrit ici (un .xlsx minimal, textes en ligne) :
# un nom avec une espace (ligne 2), un type que SIIPI ne lit pas (ligne 3), une
# liste de choix absente (ligne 4).
python3 - "$T/refuse.xlsx" <<'PYEOF'
import sys, zipfile
from xml.sax.saxutils import escape
def feuille(lignes):
    xml = ['<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>']
    for i, l in enumerate(lignes, 1):
        xml.append(f'<row r="{i}">')
        for j, v in enumerate(l):
            ref = chr(65 + j) + str(i)
            xml.append(f'<c r="{ref}" t="inlineStr"><is><t>{escape(v)}</t></is></c>')
        xml.append('</row>')
    xml.append('</sheetData></worksheet>')
    return ''.join(xml)
z = zipfile.ZipFile(sys.argv[1], 'w')
z.writestr('[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/></Types>')
z.writestr('_rels/.rels', '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
z.writestr('xl/workbook.xml', '<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="survey" sheetId="1" r:id="rId1"/><sheet name="settings" sheetId="2" r:id="rId2"/></sheets></workbook>')
z.writestr('xl/_rels/workbook.xml.rels', '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/></Relationships>')
z.writestr('xl/worksheets/sheet1.xml', feuille([
    ['type', 'name', 'label'],
    ['text', 'nom avec espace', 'Une question'],
    ['geoshape', 'zone', 'Une zone'],
    ['select_one liste_absente', 'choix', 'Un choix'],
]))
z.writestr('xl/worksheets/sheet2.xml', feuille([['form_id', 'form_title'], ['test_imp_refuse', 'TEST refusé']]))
z.close()
PYEOF
# Un .xls abîmé : la moitié du formulaire de la FNCT en Excel 97-2003.
head -c $(( $(stat -c %s "$XLS") / 2 )) "$XLS" > "$T/tronque.xls"
printf 'Ceci est une note, pas un classeur.\n' > "$T/note.xlsx"

echo
echo "Ce qui est refusé : rien n'est écrit"
chk "sans compte : 401" 401 "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API/terrain/formulaires/import" -H 'Content-Type: application/json' --data-binary "@$(corps "$XLSX" f.xlsx)")"
chk "le directeur n'importe pas par l'API terrain : 403" 403 "$(importer "$T_DA" "$XLSX" f.xlsx)"
chk "le prestataire non plus : 403" 403 "$(importer "$T_P" "$XLSX" f.xlsx)"
chk "une clé de plus dans le corps (un code) : 400 — le code vient du fichier" 400 "$(importer "$T_A" "$XLSX" f.xlsx code)"
chk "une clé qui désignerait une personne (agent) : 400" 400 "$(importer "$T_A" "$XLSX" f.xlsx agent)"
echo '{"nomFichier":"f.xlsx","contenu":"pas du base64 !"}' > "$T/b.json"
chk "un contenu qui n'est pas du base64 : 400" 400 "$(envoyer POST /terrain/formulaires/import "$T_A" "$T/b.json")"
chk "un fichier qui n'est pas un classeur, même nommé .xlsx : 422, sur le classeur" "422|classeur" \
    "$(importer "$T_A" "$T/note.xlsx" note.xlsx)|$(val "d['erreurs'][0]['feuille']")"
chk "un .xls tronqué : 422, refus nommé (Excel 97-2003 illisible)" "422|1" \
    "$(importer "$T_A" "$T/tronque.xls" tronque.xls)|$(val "int('Excel 97-2003' in d['erreurs'][0]['message'])")"
CODE=$(importer "$T_A" "$T/refuse.xlsx" refuse.xlsx)
chk "un formulaire hors du sous-ensemble : 422, chaque erreur sur la feuille survey avec sa ligne (2, 3 et 4)" "422|1|1|1|1" \
    "$CODE|$(val "int(all(e['feuille'] == 'survey' and isinstance(e['ligne'], int) for e in d['erreurs']))")|$(val "int(any(e['ligne'] == 2 for e in d['erreurs']))")|$(val "int(any(e['ligne'] == 3 for e in d['erreurs']))")|$(val "int(any(e['ligne'] == 4 for e in d['erreurs']))")"
chk "le refus dit combien d'erreurs, et la première, en mots" 1 "$(val "int(d['error'].startswith('Formulaire refusé (') and len(d['erreurs']) >= 3)")"
chk "la liste siipi_personnel n'est jamais servie : 403" 403 "$(envoyer GET /terrain/listes/siipi_personnel "$T_A")"
chk "après ces refus : aucun formulaire, aucun import, aucun fichier" "0|0|0" \
    "$(nb_formulaires)|$(sql "SELECT count(*) FROM terrain_imports_formulaires WHERE commune_id IN ($ESSAI_C)")|$(ls "$DOSSIER/_formulaires_terrain/$(sha "$T/refuse.xlsx" | cut -c1-2)/$(sha "$T/refuse.xlsx").xlsx" 2>/dev/null | wc -l)"

echo
echo "Le témoin de la lecture .xls : la même définition qu'en .xlsx"
npx tsx tests/outils/comparer_xls.ts "$XLSX" "$XLS" collecte_donnees_primaires_fnct.xlsx > "$T/temoin.json" 2>/dev/null
chk "formulaire de la FNCT (v1) : mêmes cellules, même définition, mêmes avis, 42 questions et 21 éléments neutralisés des deux côtés" "True|True|42|21|42|21" \
    "$(python3 -c "import json;d=json.load(open('$T/temoin.json'));print('|'.join(map(str,[d['cellules_egales'],d['egal'],d['xlsx']['questions'],d['xlsx']['neutralises'],d['xls']['questions'],d['xls']['neutralises']])))" 2>/dev/null)"
npx tsx tests/outils/comparer_xls.ts "$CEL_XLSX" "$CEL_XLS" > "$T/temoin2.json" 2>/dev/null
chk "feuille d'essai (nombres entiers et décimaux, négatifs, booléens, formule, arabe) : mêmes cellules, même définition" "True|True|True" \
    "$(python3 -c "import json;d=json.load(open('$T/temoin2.json'));print('|'.join(map(str,[d['cellules_egales'],d['egal'],d['xls']['valide']])))" 2>/dev/null)"
npx tsx tests/outils/xls_abimes.ts "$XLS" > "$T/abimes.json" 2>/dev/null
chk "cinq .xls abîmés (tronqués, brouillés, table en boucle) : cinq refus nommés sur le classeur, aucune exception" "5|5" \
    "$(grep -c '"valide":false,"feuille":"classeur"' "$T/abimes.json")|$(grep '"valide"' "$T/abimes.json" | grep -c 'Excel 97-2003')"
chk "plus de 255 feuilles déclarées : refusé en le disant" 1 "$(grep '"cas":"feuilles_innombrables"' "$T/abimes.json" | grep -c 'plus de 255 feuilles')"
chk "dix mille feuilles au même endroit, sur 1,5 million d'enregistrements : refusé, jamais relu dix mille fois" 1     "$(grep '"cas":"feuilles_superposees"' "$T/abimes.json" | grep -c 'au même endroit')"
chk "255 feuilles puis 1,5 million d'enregistrements sans fin de feuille : lu en moins de 10 s (chaque feuille s'arrête à la suivante)" "255|1"     "$(python3 -c "import json;l=[json.loads(x) for x in open('$T/abimes.json') if 'feuilles_sans_fin' in x][0];print(f\"{l['feuilles']}|{int(l['ms'] < 10000)}\")" 2>/dev/null)"

echo
echo "Import accepté : en service aussitôt, pour la seule commune de l'agent"
CODE=$(importer "$T_A" "$XLSX" collecte_donnees_primaires_fnct_v1.xlsx)
F_A=$(val "d['formulaire']['formulaire_id']"); V1=$(val "d['formulaire']['version_id']")
chk ".xlsx accepté : 201, version 1, format xlsx, pas « déjà en service »" "201|1|xlsx|False" \
    "$CODE|$(val "d['formulaire']['numero']")|$(val "d['format']")|$(val "d['deja_en_service']")"
chk "le résumé dit les éléments neutralisés (personnel, chauffeurs) : 21" 21 "$(val "d['resume']['neutralises']")"
chk "aucune réponse ne nomme le déposant" 0 "$(grep -c "$AG_A" "$T/r.json")"
chk "en base : formulaire communal de A, version publiée, origine import_application, sans auteur ni publieur" "$A|publie|import_application|||" \
    "$(sql "SELECT f.commune_id || '|' || v.etat || '|' || v.origine || '|' || coalesce(v.televerse_par::text, '') || '|' || coalesce(v.publie_par::text, '') || '|' || coalesce(f.cree_par::text, '') FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE v.id = '$V1'")"
chk "le fichier d'origine est sur le volume, rangé par son empreinte, en .xlsx" "1|$(sha "$XLSX")" \
    "$(ls "$DOSSIER/$(sql "SELECT fichier_chemin FROM formulaires_terrain_versions WHERE id = '$V1'")" 2>/dev/null | wc -l)|$(sql "SELECT fichier_sha256 FROM formulaires_terrain_versions WHERE id = '$V1'")"
chk "le déposant est porté une fois, par la base (terrain_imports_formulaires)" "1|$AG_A" \
    "$(sql "SELECT count(*) FROM terrain_imports_formulaires WHERE version_id = '$V1'")|$(sql "SELECT depose_par FROM terrain_imports_formulaires WHERE version_id = '$V1'")"
chk "… illisible par l'API (aucun privilège pour siipi_app)" "f|f" \
    "$(sql "SELECT has_table_privilege('siipi_app', 'terrain_imports_formulaires', 'SELECT')")|$(sql "SELECT has_table_privilege('siipi_app', 'terrain_imports_formulaires', 'INSERT')")"
envoyer GET /terrain/formulaires "$T_A" >/dev/null
chk "l'agent A le reçoit à la synchronisation" 1 "$(val "sum(1 for f in d['formulaires'] if f['version_id'] == '$V1')")"
chk "sa définition se télécharge, sans liste siipi_personnel" "200|0" \
    "$(envoyer GET "/terrain/formulaires/versions/$V1" "$T_A")|$(val "sum(1 for f in d['definition'].get('fichiers', []) if f.get('liste_siipi') == 'siipi_personnel')")"
envoyer GET /terrain/formulaires "$T_B" >/dev/null
chk "l'agent B (autre commune) ne le voit pas, et sa définition lui est introuvable" "0|404" \
    "$(val "sum(1 for f in d['formulaires'] if f['version_id'] == '$V1')")|$(envoyer GET "/terrain/formulaires/versions/$V1" "$T_B")"
chk "le directeur B ne le lit pas : 404" 404 "$(envoyer GET "/formulaires-terrain/$F_A" "$T_DB")"

N_AVANT=$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)")
CODE=$(importer "$T_A" "$XLSX" autre_nom.xlsx)
chk "le même fichier, renvoyé (même sous un autre nom) : 200 « déjà en service », la même version, rien de créé" "200|True|$V1|$N_AVANT" \
    "$CODE|$(val "d['deja_en_service']")|$(val "d['formulaire']['version_id']")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)")"
chk "… et la réponse nomme le formulaire trouvé (son code et son titre en base), pas le fichier renommé"     "$(sql "SELECT code || '|' || titre_fr FROM formulaires_terrain WHERE id = '$F_A'")" "$(val "d['formulaire']['code'] + '|' + d['formulaire']['titre']['fr'].replace(' ', '')")"

CODE=$(importer "$T_A" "$XLS" collecte_donnees_primaires_fnct_v1.xls)
V2=$(val "d['formulaire']['version_id']")
chk "le même formulaire en .xls : 201, version 2 du même formulaire, format xls" "201|2|xls|$F_A" \
    "$CODE|$(val "d['formulaire']['numero']")|$(val "d['format']")|$(val "d['formulaire']['formulaire_id']")"
chk "… la même définition que celle lue du .xlsx (en base)" t \
    "$(sql "SELECT (SELECT definition FROM formulaires_terrain_versions WHERE id = '$V1') = (SELECT definition FROM formulaires_terrain_versions WHERE id = '$V2')")"
chk "… rangée en .xls ; la version 1 est remplacée (retirée, avec son motif), une seule en service" "1|retire|1|1" \
    "$(sql "SELECT (fichier_chemin LIKE '%.xls')::int FROM formulaires_terrain_versions WHERE id = '$V2'")|$(sql "SELECT etat FROM formulaires_terrain_versions WHERE id = '$V1'")|$(sql "SELECT (motif_retrait LIKE 'Remplacée par la version 2%')::int FROM formulaires_terrain_versions WHERE id = '$V1'")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_A' AND etat = 'publie'")"

CODE=$(importer "$T_B" "$XLS" collecte_donnees_primaires_fnct_v1.xls)
VB=$(val "d['formulaire']['version_id']")
chk "l'agent B importe le même .xls : un formulaire à part, dans B seule" "201|$B" \
    "$CODE|$(sql "SELECT commune_id FROM formulaires_terrain_versions WHERE id = '$VB'")"
envoyer GET /terrain/formulaires "$T_A" >/dev/null
chk "… que l'agent A ne reçoit pas" 0 "$(val "sum(1 for f in d['formulaires'] if f['version_id'] == '$VB')")"

echo
echo "Le directeur le voit, marqué, et le retire"
envoyer GET "/formulaires-terrain?communeId=$A" "$T_DA" >/dev/null
chk "la liste de la commune le marque « importé depuis l'application »" True "$(val "next(f['importe_application'] for f in d if f['id'] == '$F_A')")"
envoyer GET "/formulaires-terrain/$F_A" "$T_DA" >/dev/null
chk "ses versions portent l'origine import_application, et la réponse ne nomme personne" "import_application,import_application|0|0" \
    "$(val "','.join(v['origine'] for v in sorted(d['versions_liste'], key=lambda v: v['numero']))")|$(grep -c "$AG_A" "$T/r.json")|$(val "int(any('televerse_par' in v for v in d['versions_liste']))")"
chk "le directeur B ne retire pas la version de A : 404" 404 \
    "$(envoyer POST "/formulaires-terrain/versions/$V2/retrait" "$T_DB" "$(echo '{"motif":"TEST retrait refusé"}' > "$T/m.json"; echo "$T/m.json")")"
chk "le directeur A la retire, avec son motif" "200|retire" \
    "$(envoyer POST "/formulaires-terrain/versions/$V2/retrait" "$T_DA" "$T/m.json")|$(val "d['etat']")"
envoyer GET /terrain/formulaires "$T_A" >/dev/null
chk "retirée, elle ne descend plus vers les téléphones de A" 0 "$(val "sum(1 for f in d['formulaires'] if f['formulaire_id'] == '$F_A')")"
N_AVANT=$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)")
CODE=$(importer "$T_A" "$XLS" collecte_donnees_primaires_fnct_v1.xls)
chk "le retrait tient : le même fichier réimporté est refusé (409, « retiré par votre commune »), rien de créé" "409|1|$N_AVANT|0"     "$CODE|$(val "int('retiré par votre commune' in d['error'])")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE formulaire_id = '$F_A' AND etat = 'publie'")"
CODE=$(importer "$T_A" "$XLSX" collecte_donnees_primaires_fnct_v1.xlsx)
chk "… et un autre fichier du même code aussi" "409|$N_AVANT" "$CODE|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)")"
chk "le journal garde les gestes de l'agent sans son compte (changed_by NULL), jamais le déposant" "0|0" \
    "$(sql "SELECT count(*) FROM audit_log WHERE commune_id = '$A' AND changed_by_role = 'agent_terrain' AND changed_by IS NOT NULL")|$(sql "SELECT count(*) FROM audit_log WHERE (old_data::text LIKE '%$AG_A%' OR new_data::text LIKE '%$AG_A%') AND table_name LIKE 'formulaires_terrain%'")"
chk "les gestes de l'agent sont au journal" 1 "$(sql "SELECT (count(*) >= 2)::int FROM audit_log WHERE commune_id = '$A' AND changed_by_role = 'agent_terrain' AND table_name LIKE 'formulaires_terrain%'")"

echo
echo "Le portail lit aussi le .xls ; un code du portail n'est jamais remplacé depuis un téléphone"
chk "contrôle au portail d'un .xls : valide" "200|True" \
    "$(envoyer POST /formulaires-terrain/controle "$T_DA" "$(corps "$CEL_XLS" essai.xls)")|$(val "d['valide']")"
CODE=$(envoyer POST "/formulaires-terrain?communeId=$A" "$T_DA" "$(corps "$CEL_XLS" essai.xls)")
VP=$(val "d['version']['id']")
chk "téléversement d'un .xls au portail : 201, rangé en .xls, servi en application/vnd.ms-excel" "201|1|application/vnd.ms-excel" \
    "$CODE|$(sql "SELECT (fichier_chemin LIKE '%.xls')::int FROM formulaires_terrain_versions WHERE id = '$VP'")|$(curl -s -o /dev/null -w '%{content_type}' "$API/formulaires-terrain/versions/$VP/fichier" -H "Authorization: Bearer $T_DA")"
N_AVANT=$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)")
CODE=$(importer "$T_A" "$CEL_XLSX" essai.xlsx)
chk "l'agent importe un formulaire du même code que celui du directeur : 409 en mots, rien de créé" "409|1|$N_AVANT" \
    "$CODE|$(val "int('seul le directeur' in d['error'])")|$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)")"
chk "un compte qui a déposé un import ne s'efface pas (RESTRICT)" 1 \
    "$($PSQL -c "DELETE FROM users WHERE id = '$AG_A'" 2>&1 | grep -c terrain_imports_formulaires_depose_par_fkey)"

echo
echo "Aucune commune réelle n'a reçu de ligne"
base_reelle_intacte "pendant la campagne"
nettoyer_c
chk "ses communes de test, leurs formulaires et imports, et ses comptes temporaires sont effacés" "0|0|0|0" \
    "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM formulaires_terrain WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM terrain_imports_formulaires WHERE commune_id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM users WHERE id IN ('$AG_A', '$AG_B')")"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
