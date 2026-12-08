#!/usr/bin/env bash
# =============================================================================
# Jalon F, F2 — l'API terrain et la zone de dépôt (migration 111).
# docs/specs_metier/SPEC_F_releve_terrain.md § F2 ; cadrage F0, §§ 1, 4, 5, 6 ;
# contrat : docs/specs_metier/jalon_f/API_TERRAIN.md.
#
# Critère de sortie de F2 : une collecte complète envoyée par un outil de test
# (curl) arrive dans la zone de dépôt ; renvoyée deux fois, elle n'existe qu'une
# fois ; un agent d'une autre commune ne peut ni la lire ni télécharger ses listes.
#
# Elle commence par ce que la plateforme REFUSE : sans compte, les autres rôles,
# l'agent de terrain partout hors de /terrain (routes et tables métier, relevées
# une à une en base), la liste siipi_personnel (« non servie », jamais vide), un
# compte désactivé (relu à chaque requête), puis les collectes fautives — format,
# clé inconnue (une personne), heure sans décalage, élément neutralisé, question
# inconnue, trace sans engin ni désigné ni décrit, engin décrit à moitié (type
# sans matricule, matricule sans type, matricule qui n'est pas en chiffres —
# décision du 30/11/2026), points numérotés avec un trou, note avec un
# fichier, fichier libre sans objet, version d'une autre commune, date qui
# n'existe pas au calendrier, rangs et durée hors bornes, durée d'une photo,
# point posé deux fois, deux médias pour une question, corps de plus de 64 Mo —
# dont aucune n'écrit une ligne. Puis la descente (contexte, formulaires, définition, listes
# et leurs versions, aucun nom de chauffeur), la montée (collecte entière, rejeu,
# médias par morceaux avec reprise, empreinte vérifiée, EXIF et métadonnées MP4
# retirés, type contrôlé), l'autre commune, la version retirée, l'élément
# proposé, l'engin désigné mais inconnu de la commune (proposé, pas refusé),
# l'engin décrit par son type et ses chiffres (reçu, proposé, l'engin de la
# commune dont l'immatriculation finit par ces chiffres proposé, rien d'office), une
# longue trace au-delà du lecteur général de 12 Mo, une note arabe aux
# diacritiques empilés, un WebM sans piste vidéo, le renvoi modifié consigné, et
# les lignes rouges en base (aucune vue ni fonction ne joint le déposant aux
# points de trace ; déposant illisible par l'API, ni dans le journal d'audit lu
# par le directeur ; un compte déposant ne s'efface pas ; positions hors du
# journal ; rien compté comme saisie de la commune).
#
# Tout s'écrit dans deux communes de test, avec des comptes temporaires ; le
# formulaire de la FNCT est téléversé tel quel comme formulaire de la commune de
# test (le formulaire type du seed n'est que lu).
#
#   docker compose exec -T api npm run test:api-terrain
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0
T=$(mktemp -d)
DOSSIER="${SIIPI_FICHIERS_DIR:-/var/siipi/fichiers}"
REFERENCE=tests/donnees/collecte_donnees_primaires_fnct.xlsx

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
# morceau <jeton> <média> <fichier> <début> <fin> [total] : PUT d'une plage du fichier.
morceau() {
  local total="${6:-$(stat -c %s "$3")}"
  python3 -c "import sys;f=open(sys.argv[1],'rb');f.seek(int(sys.argv[2]));sys.stdout.buffer.write(f.read(int(sys.argv[3])-int(sys.argv[2])+1))" "$3" "$4" "$5" > "$T/morceau.bin"
  curl -s -o "$T/r.json" -w '%{http_code}' -X PUT "$API/terrain/medias/$2/contenu" -H "Authorization: Bearer $1" \
    -H 'Content-Type: application/octet-stream' -H "Content-Range: bytes $4-$5/$total" --data-binary "@$T/morceau.bin"
}
# envoyer_media <jeton> <média> <fichier> : tous les morceaux de 1 Mo, depuis octets_recus.
envoyer_media() {
  local taille pos fin
  taille=$(stat -c %s "$3"); pos=$(val "d['octets_recus']")
  while [ "$pos" -lt "$taille" ] 2>/dev/null; do
    fin=$((pos + 1048576 - 1)); [ "$fin" -ge "$taille" ] && fin=$((taille - 1))
    morceau "$1" "$2" "$3" "$pos" "$fin" >/dev/null
    pos=$(val "d['octets_recus']")
    [ "$pos" = "erreur" ] && return 1
    [ "$(val "d.get('empreinte_ecartee', False)")" = "True" ] && return 2
  done
  return 0
}
sha() { sha256sum "$1" | cut -d' ' -f1; }

A=test_f2_a
B=test_f2_b
ESSAI_C="'$A','$B'"
. tests/outils/comptes_temporaires.sh
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh

# Les fichiers que la campagne a écrits : ceux des médias de ses communes, ses
# morceaux en cours, et le fichier de formulaire s'il n'est employé par aucune
# autre version (il est rangé par son empreinte : celui du formulaire de la FNCT
# est aussi celui du seed, qui le garde).
retirer_fichiers_essai() {
  local c
  $PSQL -c "SELECT chemin_relatif FROM fichiers WHERE commune_id IN ($ESSAI_C)" 2>/dev/null | while IFS= read -r c; do
    [ -n "$c" ] && rm -f "$DOSSIER/$c"
  done
  $PSQL -c "SELECT id FROM terrain_medias WHERE commune_id IN ($ESSAI_C)" 2>/dev/null | while IFS= read -r c; do
    [ -n "$c" ] && rm -f "$DOSSIER/_terrain_envois/${c:0:2}/$c.part"
  done
  $PSQL -c "SELECT DISTINCT fichier_chemin FROM formulaires_terrain_versions WHERE commune_id IN ($ESSAI_C)" 2>/dev/null > "$T/chemins_formulaires" || true
}
# Les dossiers des communes de test sur le volume (« test_f2_… ») ne portent que ses fichiers.
retirer_dossiers_essai() { rm -rf "$DOSSIER/$A" "$DOSSIER/$B"; }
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
  retirer_dossiers_essai
}
nettoyer_c
trap 'nettoyer_c; rm -rf "$T"' EXIT
releve_base_reelle

empreinte_type() { sql "SELECT md5(string_agg(f::text || v::text, ',' ORDER BY v.numero)) FROM formulaires_terrain f JOIN formulaires_terrain_versions v ON v.formulaire_id = f.id WHERE f.commune_id IS NULL AND f.est_type"; }
TYPE_AVANT=$(empreinte_type)

commune_essai "$A" "TEST Commune A de l'API terrain"
commune_essai "$B" "TEST Commune B de l'API terrain"
$PSQL -c "UPDATE communes SET code_municipalite = 99901 WHERE id = '$A'; UPDATE communes SET code_municipalite = 99902 WHERE id = '$B';" >/dev/null
compte_temporaire admin_commune "$A" "Directeur A du terrain"; T_DA=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire admin_commune "$B" "Directeur B du terrain"; T_DB=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$A" "Agent A du terrain"; AG_A=$COMPTE_ID; EM_A=$COMPTE_EMAIL; MDP_A=$COMPTE_MDP; T_A=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$A" "Second agent A du terrain"; AG_A2=$COMPTE_ID; T_A2=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire agent_terrain "$B" "Agent B du terrain"; T_B=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire gestionnaire_prestataire "$A" "Prestataire du terrain"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire citoyen "$A" "Citoyen du terrain"; T_C=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire super_admin_fnct "" "Agent FNCT du terrain"; T_F=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
for j in "$T_DA" "$T_DB" "$T_A" "$T_A2" "$T_B" "$T_P" "$T_C" "$T_F"; do
  [ -n "$j" ] || { echo "API injoignable sur $API, ou comptes temporaires refusés" >&2; exit 1; }
done
[ -f "$REFERENCE" ] || { echo "Formulaire de la FNCT absent : $REFERENCE" >&2; exit 1; }

# Le registre de la commune A : un engin en service (avec un nom de chauffeur, qui ne
# doit jamais partir), un engin en panne, un circuit et un point. B a son propre engin.
SUF=$$
EN_A="test_f2_engin_$SUF"; EN_PANNE="test_f2_panne_$SUF"; EN_B="test_f2_engin_b_$SUF"
$PSQL -c "INSERT INTO vehicules (id, registration, commune_id, type, capacity_m3, driver_name, etat) VALUES
            ('$EN_A', 'TEST-F2-$SUF-1', '$A', 'camion', 10, 'TEST Chauffeur Nomme', 'en_service'),
            ('$EN_PANNE', 'TEST-F2-$SUF-2', '$A', 'benne_tasseuse', 12, NULL, 'en_panne'),
            ('$EN_B', 'TEST-F2-$SUF-3', '$B', 'camion', 8, NULL, 'en_service');" >/dev/null
# Les six derniers chiffres de l'immatriculation de EN_A : l'engin que l'agent
# DÉCRIT dans la branche « Collecte depuis le terrain » (décision du 30/11/2026).
export CHIFFRES_A="$(sql "SELECT right(regexp_replace(registration, '[^0-9]', '', 'g'), 6) FROM vehicules WHERE id = '$EN_A'")"
CI_A=$(sql "INSERT INTO circuits (commune_id, nom, code, vehicule_id) VALUES ('$A', 'TEST Circuit F2', 'TF2', '$EN_A') RETURNING id")
$PSQL -c "INSERT INTO points_collecte (circuit_id, commune_id, voyage, ordre, nom, type, geom, observation)
          VALUES ('$CI_A', '$A', 1, 1, 'TEST Point F2', 'point_de_collecte', ST_SetSRID(ST_MakePoint(10.18, 36.8), 4326), 'TEST observation libre');" >/dev/null
[ -n "$CI_A" ] || { echo "Impossible de bâtir le registre de la commune de test" >&2; exit 1; }

# Le formulaire : celui de la FNCT, tel quel, téléversé et publié par le directeur de
# A dans sa commune ; un formulaire de B, pour les refus.
python3 -c "
import base64, json, sys
print(json.dumps({'nomFichier': 'collecte_donnees_primaires_fnct.xlsx', 'code': sys.argv[2], 'contenu': base64.b64encode(open(sys.argv[1], 'rb').read()).decode()}))" "$REFERENCE" test_f2_ref > "$T/f.json"
envoyer POST "/formulaires-terrain?communeId=$A" "$T_DA" "$T/f.json" >/dev/null
F_A=$(val "d['formulaireId']"); V1=$(val "d['version']['id']")
envoyer POST "/formulaires-terrain/versions/$V1/publication" "$T_DA" >/dev/null
envoyer POST "/formulaires-terrain?communeId=$B" "$T_DB" "$T/f.json" >/dev/null
VB=$(val "d['version']['id']")
envoyer POST "/formulaires-terrain/versions/$VB/publication" "$T_DB" >/dev/null
[ "$(sql "SELECT count(*) FROM formulaires_terrain_versions WHERE id IN ('$V1','$VB') AND etat = 'publie'")" = "2" ] \
  || { echo "Impossible de publier le formulaire de la FNCT dans les communes de test" >&2; exit 1; }

# Les fichiers et les collectes d'essai.
python3 - "$T" <<'PYEOF'
import hashlib, os, struct, sys
d = sys.argv[1]

def segment(marqueur, contenu):
    return bytes([0xff, marqueur]) + struct.pack('>H', len(contenu) + 2) + contenu

# Une photo JPEG dont l'EXIF porte une position GPS (36.8° N, 10.18° E) et le
# modèle de l'appareil ; 2,3 Mo de données d'image : trois morceaux.
def rationnel(n, dd=1):
    return struct.pack('<II', n, dd)
ifd0 = struct.pack('<H', 2)
ifd0 += struct.pack('<HHII', 0x0110, 2, 12, 0)        # Model, rempli plus bas
ifd0 += struct.pack('<HHII', 0x8825, 4, 1, 0)         # GPSInfoIFDPointer
ifd0 += struct.pack('<I', 0)
modele = b'TEST-PHONE\x00\x00'
gps = struct.pack('<H', 4)
debut_ifd0 = 8
debut_modele = debut_ifd0 + len(ifd0)
debut_gps = debut_modele + len(modele)
fin_gps = debut_gps + 2 + 4 * 12 + 4
lat = rationnel(36) + rationnel(48) + rationnel(0)
lng = rationnel(10) + rationnel(10) + rationnel(48)
gps += struct.pack('<HHI', 0x0001, 2, 2) + b'N\x00\x00\x00'
gps += struct.pack('<HHII', 0x0002, 5, 3, fin_gps)
gps += struct.pack('<HHI', 0x0003, 2, 2) + b'E\x00\x00\x00'
gps += struct.pack('<HHII', 0x0004, 5, 3, fin_gps + 24)
gps += struct.pack('<I', 0)
ifd0 = struct.pack('<H', 2) + struct.pack('<HHII', 0x0110, 2, 12, debut_modele) + struct.pack('<HHII', 0x8825, 4, 1, debut_gps) + struct.pack('<I', 0)
tiff = b'II' + struct.pack('<HI', 42, debut_ifd0) + ifd0 + modele + gps + lat + lng
jpeg = b'\xff\xd8' + segment(0xe0, b'JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00') + segment(0xe1, b'Exif\x00\x00' + tiff)
jpeg += segment(0xdb, bytes(65)) + segment(0xda, bytes(10)) + os.urandom(2_300_000).replace(b'\xff', b'\x00') + b'\xff\xd9'
open(f'{d}/photo.jpg', 'wb').write(jpeg)
# Une seconde photo, petite.
petite = b'\xff\xd8' + segment(0xe1, b'Exif\x00\x00' + tiff) + segment(0xda, bytes(10)) + os.urandom(40_000).replace(b'\xff', b'\x00') + b'\xff\xd9'
open(f'{d}/libre.jpg', 'wb').write(petite)

# Une vidéo MP4 minimale : une piste vidéo, et la position de l'appareil photo
# d'Android dans moov/udta/©xyz.
def boite(t, contenu):
    return struct.pack('>I', 8 + len(contenu)) + t + contenu
hdlr = boite(b'hdlr', bytes(4) + bytes(4) + b'vide' + bytes(12) + b'VideoHandle\x00')
trak = boite(b'trak', boite(b'mdia', hdlr))
udta = boite(b'udta', boite(b'\xa9xyz', struct.pack('>HH', 12, 0) + b'+36.8000+010.1800/'))
mp4 = boite(b'ftyp', b'mp42' + bytes(4) + b'isommp42') + boite(b'moov', trak + udta) + boite(b'mdat', os.urandom(30_000))
open(f'{d}/video.mp4', 'wb').write(mp4)
# Un « son » qui porte une piste vidéo : refusé à la lecture de ses octets.
open(f'{d}/faux_son.m4a', 'wb').write(mp4)
# Deux WebM minimaux : l'un porte une piste vidéo (TrackType 1), l'autre une
# piste son seule (TrackType 2) ; leurs grappes sont de taille inconnue, comme
# celles d'un enregistrement en direct.
def ebml(ident, contenu):
    assert len(contenu) < 127
    return ident + bytes([0x80 | len(contenu)]) + contenu
def webm(type_piste, codec):
    entete = ebml(b'\x1a\x45\xdf\xa3', ebml(b'\x42\x82', b'webm'))
    piste = ebml(b'\xae', ebml(b'\xd7', b'\x01') + ebml(b'\x83', bytes([type_piste])) + ebml(b'\x86', codec))
    segment = ebml(b'\x16\x54\xae\x6b', piste) + b'\x1f\x43\xb6\x75\x01\xff\xff\xff\xff\xff\xff\xff' + os.urandom(20_000)
    return entete + b'\x18\x53\x80\x67\x01\xff\xff\xff\xff\xff\xff\xff' + segment
open(f'{d}/webm_video.webm', 'wb').write(webm(1, b'V_VP8'))
open(f'{d}/webm_son.webm', 'wb').write(webm(2, b'A_OPUS'))
for n in ('photo.jpg', 'libre.jpg', 'video.mp4', 'faux_son.m4a', 'webm_video.webm', 'webm_son.webm'):
    print(n, hashlib.sha256(open(f'{d}/{n}', 'rb').read()).hexdigest(), os.path.getsize(f'{d}/{n}'), file=open(f'{d}/empreintes', 'a'))
PYEOF

# collecte <fichier> <id> <version> [variante] : une collecte siipi-collecte/1 du
# formulaire de la FNCT. Variantes : les fautes que la plateforme refuse, et les cas
# du parcours.
collecte() {
  python3 - "$T" "$1" "$2" "$3" "${4:-complete}" "$EN_A" "$EN_B" <<'PYEOF'
import json, sys, uuid
d, sortie, cid, version, variante, engin, engin_b = sys.argv[1:8]
emp = {l.split()[0]: (l.split()[1], int(l.split()[2])) for l in open(f'{d}/empreintes')}
ids = json.load(open(f'{d}/ids.json')) if variante not in ('complete', 'longue', 'decrit') and __import__('os').path.exists(f'{d}/ids.json') else {}
def nouvel(nom):
    if nom not in ids: ids[nom] = str(uuid.uuid4())
    return ids[nom]
i1, i2 = nouvel('instance1'), nouvel('instance2')
t1, t2 = nouvel('troncon1'), nouvel('troncon2')
m_photo, m_libre, m_note, m_video = nouvel('media_photo'), nouvel('media_libre'), nouvel('note'), nouvel('video')
h = lambda m, s=0: f'2026-11-19T08:{m:02d}:{s:02d}.000+01:00'
c = {
  'format': 'siipi-collecte/1', 'id': cid, 'formulaire_version_id': version,
  'commence_le': h(40), 'termine_le': h(59),
  'reponses': {'start': h(40), 'end': h(59), 'today': '2026-11-19', 'Nom_de_circuit': 'TEST circuit du centre',
               'Comment_souhaitez_vous_aliment': 't_l_charger_depuis_la_plateforme', 'engin': engin},
  'repetitions': {'group_yr3lt49': [
      {'id': i1, 'rang': 1, 'reponses': {'Localisation': '36.8001 10.1801 12 4', 'Point': 'point_noir', 'photo': f'{m_photo}.jpg'}},
      {'id': i2, 'rang': 2, 'reponses': {'Localisation': '36.8005 10.1805 12 5', 'Point': 'point_de_collecte'}}]},
  'medias': [
      {'id': m_photo, 'collecte_id': cid, 'question': 'photo', 'instance_id': i1, 'nature': 'photo', 'type_mime': 'image/jpeg',
       'taille': emp['photo.jpg'][1], 'sha256': emp['photo.jpg'][0], 'horodatage': h(45), 'libre': False},
      {'id': m_libre, 'collecte_id': cid, 'question': None, 'instance_id': None, 'nature': 'photo', 'type_mime': 'image/jpeg',
       'taille': emp['libre.jpg'][1], 'sha256': emp['libre.jpg'][0], 'horodatage': h(50), 'libre': True},
      {'id': m_video, 'collecte_id': cid, 'question': None, 'instance_id': None, 'nature': 'video', 'type_mime': 'video/mp4',
       'taille': emp['video.mp4'][1], 'sha256': emp['video.mp4'][0], 'horodatage': h(52), 'libre': True}],
  'trace': {
      'question': 'trajet',
      'reglage': {'mode': 'secondes', 'intervalle_s': 5, 'distance_m': None, 'seuil_precision_m': 15, 'origine': 'formulaire'},
      'commencee_le': h(40), 'arretee_le': h(58),
      'pauses': [{'debut': h(44), 'fin': h(45)}],
      'batterie': {'debut_pct': 92, 'fin_pct': 88, 'consommee_pct': 4, 'en_charge_vue': False},
      'points': [{'rang': r, 'horodatage': h(40 + r), 'latitude': 36.8 + r / 10000, 'longitude': 10.18 + r / 10000,
                  'altitude': 12.0, 'precision_m': 4.0 if r != 3 else 40.0, 'vitesse_kmh': 18.0, 'cap': 270.0,
                  'ecarte': r == 3, **({'motif_ecart': 'precision'} if r == 3 else {})} for r in range(1, 6)],
      'troncons': [{'id': t1, 'rang': 1, 'rang_debut': 1, 'rang_fin': 3, 'ouvert_le': h(40), 'ferme_le': h(43)},
                   {'id': t2, 'rang': 2, 'rang_debut': 4, 'rang_fin': 5, 'ouvert_le': h(43), 'ferme_le': h(58)}],
      'points_poses': [{'instance_id': i1, 'troncon_id': t1, 'rang_trace': 2, 'horodatage': h(42), 'latitude': 36.8002, 'longitude': 10.1802, 'precision_m': 4.0}]},
  'objets_libres': [
      {'id': m_note, 'nature': 'note', 'horodatage': h(47), 'latitude': 36.8003, 'longitude': 10.1803, 'troncon_id': t2, 'rang_trace': 4,
       'texte': 'TEST bac renversé devant l’école — صندوق مقلوب'},
      {'id': m_libre, 'nature': 'photo', 'horodatage': h(50), 'type_mime': 'image/jpeg', 'taille': emp['libre.jpg'][1], 'sha256': emp['libre.jpg'][0]},
      {'id': m_video, 'nature': 'video', 'horodatage': h(52), 'latitude': 36.8004, 'longitude': 10.1804, 'type_mime': 'video/mp4',
       'taille': emp['video.mp4'][1], 'sha256': emp['video.mp4'][0], 'duree_s': 12.5}],
}
v = variante
if v == 'format': c['format'] = 'siipi-collecte/0'
if v == 'personne': c['agent'] = 'TEST Nom'
if v == 'sans_decalage': c['commence_le'] = '2026-11-19T08:40:12'
if v == 'neutralise': c['reponses']['username'] = 'agent.test'
if v == 'inconnue': c['reponses']['question_inexistante'] = 'x'
if v == 'sans_engin': del c['reponses']['engin']
# L'engin DÉCRIT (décision du 30/11/2026) : la branche « Collecte depuis le terrain »
# de la version 1, sans liste d'engin ; le type et les chiffres du matricule.
if v.startswith('decrit'):
    c['reponses']['Comment_souhaitez_vous_aliment'] = 'collecte_depuis_le_terrain'
    del c['reponses']['engin']
    if v in ('decrit', 'decrit_type_seul', 'decrit_illisible'): c['reponses']['Type_d_engin'] = 'benne'
    if v in ('decrit', 'decrit_matricule_seul'): c['reponses']['chiffres_matricule'] = __import__('os').environ['CHIFFRES_A']
    if v == 'decrit_illisible': c['reponses']['chiffres_matricule'] = '12a4'
if v == 'decrit':
    # Une collecte à part (identifiants neufs) : la trace et ses tronçons seuls.
    c['repetitions'], c['medias'], c['objets_libres'] = {}, [], []
    c['trace']['points_poses'] = []
if v == 'trou': c['trace']['points'][3]['rang'] = 7
if v == 'note_fichier': c['objets_libres'][0].update({'type_mime': 'image/jpeg', 'taille': 10, 'sha256': '0' * 64})
if v == 'libre_sans_objet': c['objets_libres'] = c['objets_libres'][:1] + c['objets_libres'][2:]
if v == 'troncon_reponse': c['trace']['troncons'][0]['reponses'] = {'Nom_de_circuit': 'x'}
if v == 'modifiee': c['reponses']['Nom_de_circuit'] = 'TEST circuit renommé'
if v == 'date_impossible': c['commence_le'] = '2026-02-30T08:40:00.000+01:00'
if v == 'an_zero': c['trace']['points'][0]['horodatage'] = '0000-01-01T00:00:00.000Z'
if v == 'rang_enorme': c['trace']['troncons'][0]['rang'] = 2147483648
if v == 'instance_enorme': c['repetitions']['group_yr3lt49'][0]['rang'] = 2147483648
if v == 'duree_enorme': c['objets_libres'][2]['duree_s'] = 1e9
if v == 'duree_photo': c['objets_libres'][1]['duree_s'] = 3.0
if v == 'pose_double': c['trace']['points_poses'].append(dict(c['trace']['points_poses'][0]))
if v == 'media_double':
    c['medias'].append({'id': str(uuid.uuid4()), 'collecte_id': cid, 'question': 'photo', 'instance_id': i1, 'nature': 'photo',
                        'type_mime': 'image/jpeg', 'taille': emp['libre.jpg'][1], 'sha256': emp['libre.jpg'][0], 'horodatage': h(46), 'libre': False})
if v == 'longue':
    # Une longue trace (70 000 points : au-delà des 12 Mo du lecteur général), un
    # engin désigné qui n'est pas (plus) de la commune, une note arabe de 2 000
    # caractères affichés à 11 points de code chacun, deux WebM.
    c['reponses']['engin'] = engin_b
    c['repetitions']['group_yr3lt49'][0]['reponses'].pop('photo')
    m_wv, m_ws = nouvel('webm_video'), nouvel('webm_son')
    c['medias'] = [
        {'id': m, 'collecte_id': cid, 'question': None, 'instance_id': None, 'nature': 'video', 'type_mime': 'video/webm',
         'taille': emp[f][1], 'sha256': emp[f][0], 'horodatage': h(52), 'libre': True}
        for m, f in ((m_wv, 'webm_video.webm'), (m_ws, 'webm_son.webm'))]
    c['objets_libres'] = [
        {'id': m_note, 'nature': 'note', 'horodatage': h(47), 'texte': ('\u0628' + ''.join(chr(x) for x in range(0x064b, 0x0655))) * 2000}] + [
        {'id': m, 'nature': 'video', 'horodatage': h(52), 'type_mime': 'video/webm', 'taille': emp[f][1], 'sha256': emp[f][0], 'duree_s': 4.0}
        for m, f in ((m_wv, 'webm_video.webm'), (m_ws, 'webm_son.webm'))]
    t = c['trace']
    t['troncons'], t['points_poses'] = [], []
    # Un point par demi-seconde, de 08:00 à 17:43.
    t['points'] = [{'rang': r, 'horodatage': f'2026-11-19T{8 + r // 7200:02d}:{(r // 120) % 60:02d}:{(r // 2) % 60:02d}.{500 * (r % 2):03d}+01:00',
                    'latitude': 36.8 + r / 1e7, 'longitude': 10.18 + r / 1e7, 'altitude': 12.123456789, 'precision_m': 4.56789,
                    'vitesse_kmh': 18.123456, 'cap': 270.5, 'ecarte': False} for r in range(1, 70_001)]
if v == 'autre':
    # Une collecte de la version 1 (retirée depuis), avec un engin proposé, sans trace,
    # et un « son » qui porte une piste vidéo.
    c['reponses']['engin'] = 'autre'
    c['reponses']['engin@autre'] = 'TEST camion prêté par la commune voisine'
    del c['trace']
    c['repetitions'] = {}
    m_son = nouvel('son')
    c['medias'] = [{'id': m_son, 'collecte_id': cid, 'question': None, 'instance_id': None, 'nature': 'son', 'type_mime': 'audio/mp4',
                    'taille': emp['faux_son.m4a'][1], 'sha256': emp['faux_son.m4a'][0], 'horodatage': h(50), 'libre': True}]
    c['objets_libres'] = [{'id': m_son, 'nature': 'son', 'horodatage': h(50), 'type_mime': 'audio/mp4',
                           'taille': emp['faux_son.m4a'][1], 'sha256': emp['faux_son.m4a'][0], 'duree_s': 20.0}]
json.dump(c, open(sortie, 'w'), ensure_ascii=False)
json.dump(ids, open(f'{d}/ids.json', 'w'))
PYEOF
}
id_de() { python3 -c "import json;print(json.load(open('$T/ids.json'))['$1'])"; }
compte_zone() { sql "SELECT (SELECT count(*) FROM terrain_sessions WHERE commune_id IN ($ESSAI_C)) || '|' || (SELECT count(*) FROM terrain_points_trace WHERE commune_id IN ($ESSAI_C)) || '|' || (SELECT count(*) FROM terrain_reponses WHERE commune_id IN ($ESSAI_C)) || '|' || (SELECT count(*) FROM terrain_medias WHERE commune_id IN ($ESSAI_C))"; }

C1=$(python3 -c "import uuid;print(uuid.uuid4())")

echo
echo "1. Ce que la plateforme refuse : les autres comptes, et l'agent hors de /terrain"
chk "sans jeton : 401" 401 "$(curl -s -o /dev/null -w '%{http_code}' "$API/terrain/formulaires")"
chk "le directeur, le prestataire, le citoyen, la FNCT : 403 sur /terrain" "403|403|403|403" \
    "$(envoyer GET /terrain/formulaires "$T_DA")|$(envoyer GET /terrain/formulaires "$T_P")|$(envoyer GET /terrain/formulaires "$T_C")|$(envoyer GET /terrain/formulaires "$T_F")"
chk "l'agent de terrain hors de /terrain : 403 « application de terrain » (circuits, communes, fichiers, comptes, observatoire)" "403|403|403|403|403|1" \
    "$(envoyer GET "/circuits?communeId=$A" "$T_A")|$(envoyer GET /communes "$T_A")|$(envoyer GET "/fichiers?communeId=$A" "$T_A")|$(envoyer GET "/comptes?communeId=$A" "$T_A")|$(envoyer GET /observatoire/carte-communes "$T_A")|$(val "int(d.get('code') == 'COMPTE_TERRAIN')")"
# Les routes du jalon G (G5a, G5b, G7a) sont venues après F : la même porte les ferme.
chk "l'agent de terrain hors de /terrain : 403 aussi sur les routes du jalon G (dessertes, levées, campagnes de pesée, densités, constats)" "403|403|403|403|403|1" \
    "$(envoyer GET "/dessertes?communeId=$A" "$T_A")|$(envoyer GET "/levees?communeId=$A" "$T_A")|$(envoyer GET "/campagnes-pesee?communeId=$A" "$T_A")|$(envoyer GET /densites-assimiles "$T_A")|$(envoyer GET "/constats-assimiles?communeId=$A" "$T_A")|$(val "int(d.get('code') == 'COMPTE_TERRAIN')")"
chk "… mais il sait qui il est (GET /auth/me)" "200|agent_terrain" "$(envoyer GET /auth/me "$T_A")|$(val "d['role']")"
# En base : sous l'identité de l'agent, chaque table lisible par l'API, une à une.
LUES=$($PSQL -c "BEGIN; SELECT set_config('app.user_id', '$AG_A', true), set_config('app.role', 'agent_terrain', true), set_config('app.commune_id', '$A', true); SET LOCAL ROLE siipi_app;
DO \$\$ DECLARE t record; n bigint; l text := ''; BEGIN
  FOR t IN SELECT ns.nspname, cl.relname FROM pg_class cl JOIN pg_namespace ns ON ns.oid = cl.relnamespace
            WHERE cl.relkind IN ('r', 'v', 'm', 'p') AND ns.nspname IN ('public', 'wapla')
              AND has_table_privilege('siipi_app', cl.oid, 'SELECT') ORDER BY 2 LOOP
    BEGIN EXECUTE format('SELECT count(*) FROM %I.%I', t.nspname, t.relname) INTO n;
      IF n > 0 THEN l := l || t.relname || ','; END IF;
    EXCEPTION WHEN others THEN NULL; END;
  END LOOP;
  RAISE EXCEPTION 'LUES:%', l;
END \$\$;" 2>&1 | grep -o 'LUES:.*' | sed 's/^LUES://')
chk "en base, sous l'identité de l'agent : aucune table métier ni référentiel lu (seuls son propre compte, les tables de PostGIS et la nature de l'instance)" \
    "geometry_columns,instance_siipi,spatial_ref_sys,users," "$LUES"
chk "la liste siipi_personnel : 403 « non servie : décision en attente », jamais une liste vide" "403|1|0" \
    "$(envoyer GET /terrain/listes/siipi_personnel "$T_A")|$(val "int('décision en attente' in d['error'])")|$(val "int('lignes' in d)")"
chk "une liste inconnue : 404" 404 "$(envoyer GET /terrain/listes/siipi_vehicules "$T_A")"
chk "en base : un agent de terrain sans commune est refusé" 1 \
    "$($PSQL -c "INSERT INTO users (email, password_hash, full_name, role) VALUES ('test.f2.sanscommune@siipi.tn', 'x', 'TEST', 'agent_terrain')" 2>&1 | grep -c users_agent_terrain_commune)"

echo
echo "2. Le compte : créé par le directeur de sa commune, relu à chaque requête"
chk "le directeur de A crée un agent de terrain dans A" "201|agent_terrain|$A" \
    "$(envoyer POST /comptes "$T_DA" "$(json "{\"email\":\"test.compte.f2.$SUF@siipi.tn\",\"fullName\":\"TEST Agent cree\",\"role\":\"agent_terrain\",\"communeId\":\"$A\"}")")|$(val "d['role']")|$(val "d['commune_id']")"
chk "le directeur de B ne crée pas d'agent dans A" 1 \
    "$(c=$(envoyer POST /comptes "$T_DB" "$(json "{\"email\":\"test.compte.f2b.$SUF@siipi.tn\",\"fullName\":\"TEST Agent B\",\"role\":\"agent_terrain\",\"communeId\":\"$A\"}")"); [ "$c" = 403 ] || [ "$c" = 404 ] && echo 1 || echo "$c")"
chk "le directeur désactive le second agent : sa requête suivante est refusée (401), sans attendre l'expiration du jeton" "200|401" \
    "$(envoyer GET /terrain/formulaires "$T_A2")|$($PSQL -c "UPDATE users SET is_active = false WHERE id = '$AG_A2'" >/dev/null; envoyer GET /terrain/formulaires "$T_A2")"
$PSQL -c "UPDATE users SET is_active = true WHERE id = '$AG_A2'" >/dev/null
chk "changé de rôle, le même jeton ne vaut plus rien sur /terrain (401)" 401 \
    "$($PSQL -c "UPDATE users SET role = 'citoyen' WHERE id = '$AG_A2'" >/dev/null; envoyer GET /terrain/formulaires "$T_A2")"
$PSQL -c "UPDATE users SET role = 'agent_terrain' WHERE id = '$AG_A2'" >/dev/null

echo
echo "3. Les collectes fautives : refusées, et rien n'est écrit"
AVANT=$(compte_zone)
for cas in "format|400|Format de collecte inconnu" "personne|400|Requête invalide" "sans_decalage|400|Requête invalide" \
           "neutralise|422|neutralisé" "inconnue|422|ne désigne aucune question" "sans_engin|422|ni décrit (type d’engin" \
           "decrit_type_seul|422|manquent : saisissez-les" "decrit_matricule_seul|422|manque : choisissez-le" \
           "decrit_illisible|422|ne s’écrit pas en chiffres seulement" \
           "trou|422|sans trou" "note_fichier|422|aucun fichier" "libre_sans_objet|422|n’est pas annoncé" \
           "troncon_reponse|422|n’appartient pas à cet endroit" "date_impossible|400|Requête invalide" "an_zero|400|Requête invalide" \
           "rang_enorme|400|Requête invalide" "instance_enorme|400|Requête invalide" "duree_enorme|400|Requête invalide" \
           "duree_photo|422|n’a pas de durée" "pose_double|422|posé deux fois" "media_double|422|une question a une seule réponse"; do
  IFS='|' read -r v code motif <<< "$cas"
  collecte "$T/c.json" "$C1" "$V1" "$v"
  chk "collecte « $v » : $code ($motif)" "$code|1" "$(envoyer POST /terrain/collectes "$T_A" "$T/c.json")|$(val "int('$motif' in d['error'])")"
done
collecte "$T/c.json" "$C1" "$V1" date_impossible
envoyer POST /terrain/collectes "$T_A" "$T/c.json" >/dev/null
chk "le 30 février : le motif dit le calendrier (jamais un 500 que le téléphone rejouerait sans fin)" 1 "$(grep -c 'calendrier' "$T/r.json")"
python3 -c "import sys;open(sys.argv[1],'w').write('{\"format\":\"siipi-collecte/1\",\"x\":\"' + 'a' * (65 * 1024 * 1024) + '\"}')" "$T/geante.json"
chk "un corps de plus de 64 Mo : 413, le message dit le plafond de la collecte (pas celui de /fichiers)" "413|1|0" \
    "$(envoyer POST /terrain/collectes "$T_A" "$T/geante.json")|$(val "int('64 Mo' in d['error'])")|$(val "int('/fichiers' in d['error'])")"
rm -f "$T/geante.json"
collecte "$T/c.json" "$C1" "$VB"
chk "une version publiée pour une AUTRE commune : 422" "422|1" "$(envoyer POST /terrain/collectes "$T_A" "$T/c.json")|$(val "int('Formulaire inconnu de votre commune' in d['error'])")"
chk "aucune ligne écrite par ces refus" "$AVANT" "$(compte_zone)"

echo
echo "4. Ce qui descend : la commune, les formulaires, les listes"
chk "contexte : la commune de l'agent, son code municipal, les plafonds (morceau, corps d'une collecte)" "200|$A|99901|1048576|67108864" \
    "$(envoyer GET /terrain/contexte "$T_A")|$(val "d['commune']['id']")|$(val "d['commune']['code_municipalite']")|$(val "d['limites']['morceau_octets']")|$(val "d['limites']['corps_collecte_octets']")"
chk "formulaires : la version publiée de A, et elle seule" "200|$V1|1" \
    "$(envoyer GET /terrain/formulaires "$T_A")|$(val "d['formulaires'][0]['version_id']")|$(val "len(d['formulaires'])")"
chk "définition : 200 pour A (format siipi-formulaire/1) ; l'agent de B ne la lit pas (404)" "200|siipi-formulaire/1|404" \
    "$(envoyer GET "/terrain/formulaires/versions/$V1" "$T_A")|$(val "d['definition']['format']")|$(envoyer GET "/terrain/formulaires/versions/$V1" "$T_B")"
chk "les listes servies : trois, chacune avec sa version" "200|siipi_circuits,siipi_engins,siipi_points" \
    "$(envoyer GET /terrain/listes "$T_A")|$(val "','.join(sorted(l['nom'] for l in d['listes'] if l['version']))")"
envoyer GET /terrain/listes/siipi_engins "$T_A" >/dev/null
VER_ENGINS=$(val "d['version']")
chk "siipi_engins : l'engin en service seulement, les colonnes du cadrage (et type_formulaire, migration 118), aucun nom de chauffeur" \
    "$EN_A|capacite_m3,classe_collecte,immatriculation,label,name,type,type_formulaire|0" \
    "$(val "','.join(l['name'] for l in d['lignes'])")|$(val "','.join(sorted(d['lignes'][0]))")|$(grep -c 'Chauffeur' "$T/r.json")"
chk "siipi_circuits et siipi_points : le circuit et son point, sans observation libre" "1|1|0" \
    "$(envoyer GET /terrain/listes/siipi_circuits "$T_A" >/dev/null; val "len(d['lignes'])")|$(envoyer GET /terrain/listes/siipi_points "$T_A" >/dev/null; val "len(d['lignes'])")|$(grep -c 'observation' "$T/r.json")"
chk "la version ne change pas sans changement ; ETag repris : 304" "$VER_ENGINS|304" \
    "$(envoyer GET /terrain/listes/siipi_engins "$T_A" >/dev/null; val "d['version']")|$(curl -s -o /dev/null -w '%{http_code}' "$API/terrain/listes/siipi_engins" -H "Authorization: Bearer $T_A" -H "If-None-Match: \"$VER_ENGINS\"")"
$PSQL -c "UPDATE vehicules SET etat = 'en_service' WHERE id = '$EN_PANNE'" >/dev/null
chk "un engin remis en service : la version change, la liste aussi" "1|2" \
    "$(envoyer GET /terrain/listes/siipi_engins "$T_A" >/dev/null; [ "$(val "d['version']")" != "$VER_ENGINS" ] && echo 1 || echo 0)|$(val "len(d['lignes'])")"
chk "l'agent de B ne télécharge pas les listes de A : il reçoit celles de sa commune" "$EN_B|0" \
    "$(envoyer GET /terrain/listes/siipi_engins "$T_B" >/dev/null; val "','.join(l['name'] for l in d['lignes'])")|$(grep -c "$EN_A" "$T/r.json")"

echo
echo "5. Critère de sortie : une collecte complète arrive dans la zone de dépôt, une seule fois"
rm -f "$T/ids.json"
collecte "$T/c1.json" "$C1" "$V1"
chk "envoyée par curl : 201, déjà reçue : non" "201|False" "$(envoyer POST /terrain/collectes "$T_A" "$T/c1.json")|$(val "d['deja_recue']")"
chk "la session : engin désigné, jour de Tunis, version en service, déposant posé par la base" "$EN_A|2026-11-19|false|$AG_A|recue" \
    "$(sql "SELECT engin_id || '|' || jour_tunis || '|' || version_retiree || '|' || depose_par || '|' || etat FROM terrain_sessions WHERE id = '$C1'")"
chk "5 points de trace (le point écarté gardé, marqué), 2 tronçons, 2 points relevés" "5|1|2|2" \
    "$(sql "SELECT count(*) FROM terrain_points_trace WHERE session_id = '$C1'")|$(sql "SELECT count(*) FROM terrain_points_trace WHERE session_id = '$C1' AND ecarte AND motif_ecart = 'precision'")|$(sql "SELECT count(*) FROM terrain_troncons WHERE session_id = '$C1'")|$(sql "SELECT count(*) FROM terrain_points_releves WHERE session_id = '$C1'")"
chk "le point posé sur la carte garde son tronçon ; l'autre, la position de sa réponse geopoint" "pose_sur_carte|$(id_de troncon1)|reponse_geopoint|36.8005" \
    "$(sql "SELECT source_position || '|' || troncon_id FROM terrain_points_releves WHERE id = '$(id_de instance1)'")|$(sql "SELECT source_position || '|' || latitude FROM terrain_points_releves WHERE id = '$(id_de instance2)'")"
chk "les réponses : 6 de la session, 5 des instances ; la note arrivée ; 3 médias attendus" "6|5|recu|3" \
    "$(sql "SELECT count(*) FROM terrain_reponses WHERE session_id = '$C1' AND porteur = 'session'")|$(sql "SELECT count(*) FROM terrain_reponses WHERE session_id = '$C1' AND porteur = 'instance'")|$(sql "SELECT etat FROM terrain_medias WHERE id = '$(id_de note)'")|$(sql "SELECT count(*) FROM terrain_medias WHERE session_id = '$C1' AND etat = 'attendu'")"
chk "renvoyée : 200, déjà reçue, rien d'écrit ; elle n'existe qu'une fois" "200|True|False|1|5" \
    "$(envoyer POST /terrain/collectes "$T_A" "$T/c1.json")|$(val "d['deja_recue']")|$(val "d['contenu_different']")|$(sql "SELECT count(*) FROM terrain_sessions WHERE id = '$C1'")|$(sql "SELECT count(*) FROM terrain_points_trace WHERE session_id = '$C1'")"
chk "renvoyée une troisième fois, modifiée : déjà reçue, l'écart dit (avec ce qu'il faut faire), rien réécrit" "200|True|True|1|TEST circuit du centre" \
    "$(collecte "$T/c1m.json" "$C1" "$V1" modifiee; envoyer POST /terrain/collectes "$T_A" "$T/c1m.json")|$(val "d['deja_recue']")|$(val "d['contenu_different']")|$(val "int('directeur' in d['message'])")|$($PSQL -c "SELECT valeur FROM terrain_reponses WHERE session_id = '$C1' AND question = 'Nom_de_circuit'")"
chk "… et l'écart est consigné chez SIIPI, daté, une fois par contenu (le même renvoi rejoué n'ajoute rien), sans compte" "1|1|1|0" \
    "$(sql "SELECT count(*) FROM terrain_renvois_differents WHERE session_id = '$C1'")|$(envoyer POST /terrain/collectes "$T_A" "$T/c1m.json" >/dev/null; sql "SELECT count(*) FROM terrain_renvois_differents WHERE session_id = '$C1'")|$(sql "SELECT count(*) FROM terrain_renvois_differents WHERE session_id = '$C1' AND commune_id = '$A' AND recu_le IS NOT NULL AND empreinte_envoi <> (SELECT empreinte_envoi FROM terrain_sessions WHERE id = '$C1')")|$(sql "SELECT count(*) FROM information_schema.columns WHERE table_name = 'terrain_renvois_differents' AND column_name ~ '(user|depos|agent|auteur|compte|par$|nom)'")"
chk "l'état : pas encore reçue, ses trois médias manquent" "200|False|3" \
    "$(envoyer GET "/terrain/collectes/$C1/etat" "$T_A")|$(val "d['recue']")|$(val "len(d['medias_manquants'])")"

echo
echo "6. Un agent d'une autre commune, ou un autre agent : ni lecture, ni écriture"
chk "l'agent de B : l'état de la collecte de A est introuvable (404)" 404 "$(envoyer GET "/terrain/collectes/$C1/etat" "$T_B")"
chk "le second agent de A non plus : « ses envois » seulement (404)" 404 "$(envoyer GET "/terrain/collectes/$C1/etat" "$T_A2")"
chk "l'agent de B renvoie le même identifiant : 409, rien n'est écrit chez B" "409|0" \
    "$(envoyer POST /terrain/collectes "$T_B" "$T/c1.json")|$(sql "SELECT count(*) FROM terrain_sessions WHERE commune_id = '$B'")"
DECL_PHOTO=$(python3 -c "import json;c=json.load(open('$T/c1.json'));print(json.dumps([m for m in c['medias'] if m['id']=='$(id_de media_photo)'][0]))")
echo "$DECL_PHOTO" > "$T/decl_photo.json"
chk "l'agent de B ne déclare ni n'envoie un média de A (404, 404)" "404|404" \
    "$(envoyer POST /terrain/medias "$T_B" "$T/decl_photo.json")|$(morceau "$T_B" "$(id_de media_photo)" "$T/photo.jpg" 0 1023)"
chk "la commune A lit sa zone de dépôt, B et le prestataire n'en lisent rien (en base)" "5|0|0" \
    "$(for r in "admin_commune|$A" "admin_commune|$B" "gestionnaire_prestataire|$A"; do IFS='|' read -r role com <<< "$r"; $PSQL -c "BEGIN; SELECT set_config('app.user_id', gen_random_uuid()::text, true), set_config('app.role', '$role', true), set_config('app.commune_id', '$com', true); SET LOCAL ROLE siipi_app; SELECT count(*) FROM terrain_points_trace WHERE session_id = '$C1'; ROLLBACK;" 2>/dev/null | grep -E '^[0-9]+$' | tail -1; done | paste -sd'|' -)"

echo
echo "7. Les médias par morceaux : reprise, empreinte, type, métadonnées"
MP=$(id_de media_photo); ML=$(id_de media_libre); MV=$(id_de video)
TAILLE_PHOTO=$(stat -c %s "$T/photo.jpg")
chk "déclaré : 0 octet reçu" "200|0" "$(envoyer POST /terrain/medias "$T_A" "$T/decl_photo.json")|$(val "d['octets_recus']")"
chk "une déclaration qui n'est pas celle de la collecte : 422" 422 \
    "$(python3 -c "import json;d=json.load(open('$T/decl_photo.json'));d['taille']+=1;json.dump(d,open('$T/decl_faux.json','w'))"; envoyer POST /terrain/medias "$T_A" "$T/decl_faux.json")"
chk "un morceau sans Content-Range : 400 ; en JSON : 415" "400|415" \
    "$(curl -s -o "$T/r.json" -w '%{http_code}' -X PUT "$API/terrain/medias/$MP/contenu" -H "Authorization: Bearer $T_A" -H 'Content-Type: application/octet-stream' --data-binary 'abc')|$(curl -s -o "$T/r.json" -w '%{http_code}' -X PUT "$API/terrain/medias/$MP/contenu" -H "Authorization: Bearer $T_A" -H 'Content-Type: application/json' -H "Content-Range: bytes 0-1/$TAILLE_PHOTO" --data-binary '{}')"
chk "un morceau de plus de 1 Mo : 413" 413 "$(morceau "$T_A" "$MP" "$T/photo.jpg" 0 1048576)"
chk "un morceau qui ne commence pas à octets_recus est ignoré" "200|0" "$(morceau "$T_A" "$MP" "$T/photo.jpg" 1048576 2097151)|$(val "d['octets_recus']")"
chk "premier morceau : 1 048 576 octets reçus" "200|1048576" "$(morceau "$T_A" "$MP" "$T/photo.jpg" 0 1048575)|$(val "d['octets_recus']")"
chk "coupure, puis nouvelle déclaration : l'envoi reprend à 1 048 576" "200|1048576" "$(envoyer POST /terrain/medias "$T_A" "$T/decl_photo.json")|$(val "d['octets_recus']")"
envoyer_media "$T_A" "$MP" "$T/photo.jpg"
chk "la suite : reçu, complet" "True|$TAILLE_PHOTO" "$(val "d['recu']")|$(val "d['octets_recus']")"
FICHIER=$(sql "SELECT fichier_id FROM terrain_medias WHERE id = '$MP'")
CHEMIN=$(sql "SELECT chemin_relatif FROM fichiers WHERE id = '$FICHIER'")
chk "le fichier : usage terrain, sans déposant, empreinte du fichier nettoyé (≠ celle du téléphone)" "terrain|true|true" \
    "$(sql "SELECT usage || '|' || (televerse_par IS NULL) || '|' || (sha256 <> '$(sha "$T/photo.jpg")') FROM fichiers WHERE id = '$FICHIER'")"
chk "sur le volume : l'EXIF (position, appareil) est retiré, l'image reste un JPEG" "0|0|1" \
    "$(grep -c 'TEST-PHONE' "$DOSSIER/$CHEMIN")|$(grep -c 'Exif' "$DOSSIER/$CHEMIN")|$(head -c 3 "$DOSSIER/$CHEMIN" | od -An -tx1 | tr -d ' \n' | grep -c '^ffd8ff')"
chk "le morceau partiel est effacé ; redéclaré, le média dit « reçu »" "0|True" \
    "$(ls "$DOSSIER/_terrain_envois/${MP:0:2}/$MP.part" 2>/dev/null | wc -l)|$(envoyer POST /terrain/medias "$T_A" "$T/decl_photo.json" >/dev/null; val "d['recu']")"
# La photo libre, abîmée en route : un octet change.
python3 -c "import json;c=json.load(open('$T/c1.json'));json.dump([m for m in c['medias'] if m['id']=='$ML'][0],open('$T/decl_libre.json','w'))"
cp "$T/libre.jpg" "$T/libre_abimee.jpg"; printf '\x01' | dd of="$T/libre_abimee.jpg" bs=1 seek=100 conv=notrunc 2>/dev/null
envoyer POST /terrain/medias "$T_A" "$T/decl_libre.json" >/dev/null
envoyer_media "$T_A" "$ML" "$T/libre_abimee.jpg"; R=$?
chk "un média abîmé en route : empreinte écartée, l'envoi repart de zéro, la date est gardée" "2|0|t" \
    "$R|$(val "d['octets_recus']")|$(sql "SELECT empreinte_ecartee_le IS NOT NULL FROM terrain_medias WHERE id = '$ML'")"
envoyer POST /terrain/medias "$T_A" "$T/decl_libre.json" >/dev/null
envoyer_media "$T_A" "$ML" "$T/libre.jpg"
chk "renvoyé intact : reçu" True "$(val "d['recu']")"
python3 -c "import json;c=json.load(open('$T/c1.json'));json.dump([m for m in c['medias'] if m['id']=='$MV'][0],open('$T/decl_video.json','w'))"
envoyer POST /terrain/medias "$T_A" "$T/decl_video.json" >/dev/null
envoyer_media "$T_A" "$MV" "$T/video.mp4"
CHEMIN_V=$(sql "SELECT f.chemin_relatif FROM terrain_medias m JOIN fichiers f ON f.id = m.fichier_id WHERE m.id = '$MV'")
chk "la vidéo : reçue, video/mp4, même taille, la position de l'appareil (udta/©xyz) retirée" "True|video/mp4|1|0" \
    "$(val "d['recu']")|$(sql "SELECT f.type_mime FROM terrain_medias m JOIN fichiers f ON f.id = m.fichier_id WHERE m.id = '$MV'")|$([ "$(stat -c %s "$DOSSIER/$CHEMIN_V")" = "$(stat -c %s "$T/video.mp4")" ] && echo 1 || echo 0)|$(grep -c '+36.8000' "$DOSSIER/$CHEMIN_V")"
chk "l'accusé : la collecte et tous ses médias, empreintes vérifiées" "200|True|0|recue" \
    "$(envoyer GET "/terrain/collectes/$C1/etat" "$T_A")|$(val "d['recue']")|$(val "len(d['medias_manquants'])")|$(val "d['etat']")"

echo
echo "8. Une version retirée depuis, un engin proposé, un média qui n'est pas ce qu'il dit"
envoyer POST "/formulaires-terrain/$F_A/versions" "$T_DA" "$T/f.json" >/dev/null
V2=$(val "d['version']['id']")
envoyer POST "/formulaires-terrain/versions/$V2/publication" "$T_DA" >/dev/null
C2=$(python3 -c "import uuid;print(uuid.uuid4())")
collecte "$T/c2.json" "$C2" "$V1" autre
chk "la version 1, retirée depuis : la collecte est acceptée, et marquée" "201|t|1" \
    "$(envoyer POST /terrain/collectes "$T_A" "$T/c2.json")|$(sql "SELECT version_retiree FROM terrain_sessions WHERE id = '$C2'")|$(val "int(any('retirée' in a for a in d['avis']))")"
chk "« autre » : l'engin est proposé, en attente de la commune ; la session n'a pas d'engin" "true||engin|en_attente|TEST camion prêté par la commune voisine" \
    "$(sql "SELECT engin_propose || '|' || coalesce(engin_id, '') FROM terrain_sessions WHERE id = '$C2'")|$(sql "SELECT nature || '|' || issue FROM terrain_elements_proposes WHERE session_id = '$C2'")|$($PSQL -c "SELECT valeur FROM terrain_elements_proposes WHERE session_id = '$C2'")"
python3 -c "import json;c=json.load(open('$T/c2.json'));json.dump(c['medias'][0],open('$T/decl_son.json','w'))"
MS=$(id_de son)
envoyer POST /terrain/medias "$T_A" "$T/decl_son.json" >/dev/null
chk "un « son » qui porte une piste vidéo : refusé à la lecture de ses octets (422), gardé refusé, nommé dans l'état" "422|refuse|False|$MS" \
    "$(morceau "$T_A" "$MS" "$T/faux_son.m4a" 0 "$(($(stat -c %s "$T/faux_son.m4a") - 1))")|$(sql "SELECT etat FROM terrain_medias WHERE id = '$MS'")|$(envoyer GET "/terrain/collectes/$C2/etat" "$T_A" >/dev/null; val "d['recue']")|$(val "d['medias_refuses'][0]['id']")"
chk "… et aucun fichier n'est entré dans le stockage pour lui" 0 "$(sql "SELECT count(*) FROM terrain_medias WHERE id = '$MS' AND fichier_id IS NOT NULL")"

C3=$(python3 -c "import uuid;print(uuid.uuid4())")
collecte "$T/c3.json" "$C3" "$V2" longue
chk "une longue trace (70 000 points, plus de 12 Mo) : reçue en entier" "1|201|70000" \
    "$([ "$(stat -c %s "$T/c3.json")" -gt 12582912 ] && echo 1 || echo 0)|$(envoyer POST /terrain/collectes "$T_A" "$T/c3.json")|$(sql "SELECT count(*) FROM terrain_points_trace WHERE session_id = '$C3'")"
chk "un engin désigné mais inconnu de la commune (celui de B) : la trace n'est pas refusée, l'engin est proposé à la commune, et c'est dit" "true||engin|$EN_B|1" \
    "$(sql "SELECT engin_propose || '|' || coalesce(engin_id, '') FROM terrain_sessions WHERE id = '$C3'")|$(sql "SELECT nature || '|' || valeur FROM terrain_elements_proposes WHERE session_id = '$C3'")|$(val "int(any('$EN_B' in a and 'proposée à la commune' in a for a in d['avis']))")"
chk "une note de 2 000 caractères affichés à 11 points de code chacun (22 000) : reçue" "recu|22000" \
    "$(sql "SELECT etat || '|' || length(texte) FROM terrain_medias WHERE id = '$(id_de note)' AND session_id = '$C3'")"
MWV=$(id_de webm_video); MWS=$(id_de webm_son)
python3 -c "import json;c=json.load(open('$T/c3.json'));[json.dump(m,open('$T/decl_'+m['id']+'.json','w')) for m in c['medias']]"
envoyer POST /terrain/medias "$T_A" "$T/decl_$MWV.json" >/dev/null
envoyer_media "$T_A" "$MWV" "$T/webm_video.webm"
chk "un WebM qui porte une piste vidéo : reçu, video/webm" "True|video/webm" \
    "$(val "d['recu']")|$(sql "SELECT f.type_mime FROM terrain_medias m JOIN fichiers f ON f.id = m.fichier_id WHERE m.id = '$MWV'")"
envoyer POST /terrain/medias "$T_A" "$T/decl_$MWS.json" >/dev/null
chk "un WebM de son seul, déclaré vidéo : refusé (422), nommé dans l'état" "422|1|refuse|$MWS" \
    "$(morceau "$T_A" "$MWS" "$T/webm_son.webm" 0 "$(($(stat -c %s "$T/webm_son.webm") - 1))")|$(val "int('aucune piste vidéo' in d['error'])")|$(sql "SELECT etat FROM terrain_medias WHERE id = '$MWS'")|$(envoyer GET "/terrain/collectes/$C3/etat" "$T_A" >/dev/null; val "d['medias_refuses'][0]['id']")"

echo
echo "9. Les lignes rouges, en base"
chk "aucune vue ne joint le déposant aux points de trace" 0 \
    "$(sql "SELECT count(*) FROM pg_views WHERE definition ILIKE '%depose_par%' AND definition ILIKE '%terrain_points_trace%'")"
chk "aucune fonction ne joint le déposant aux points de trace" 0 \
    "$(sql "SELECT count(*) FROM pg_proc WHERE prosrc ILIKE '%depose_par%' AND prosrc ILIKE '%terrain_points_trace%'")"
# Deux déposants, et deux seulement : celui d'une collecte (migration 111) et celui d'un formulaire importé
# depuis l'application (migration 120, décision du 30/11/2026) ; l'un et l'autre illisibles par l'API.
chk "aucune colonne de personne dans la zone de dépôt, hors les deux déposants (collecte, formulaire importé)" "terrain_imports_formulaires.depose_par,terrain_sessions.depose_par" \
    "$(sql "SELECT string_agg(table_name || '.' || column_name, ',' ORDER BY table_name, column_name) FROM information_schema.columns WHERE table_name LIKE 'terrain\_%' AND (column_name ~ '(user|depos|agent|auteur|compte|par$|nom)')")"
chk "les deux déposants sont illisibles par l'API (privilège de colonne retiré)" "1|1" \
    "$($PSQL -c "BEGIN; SET LOCAL ROLE siipi_app; SELECT depose_par FROM terrain_sessions LIMIT 1; ROLLBACK;" 2>&1 | grep -c 'permission denied')|$($PSQL -c "BEGIN; SET LOCAL ROLE siipi_app; SELECT depose_par FROM terrain_imports_formulaires LIMIT 1; ROLLBACK;" 2>&1 | grep -c 'permission denied')"
# Les statistiques d'abord : les 70 000 points de trace viennent d'entrer, et tant que l'autovacuum ne les a
# pas comptés le planificateur croit la table presque vide ; il joint alors le journal d'audit point par point
# (boucle imbriquée sous RLS), et la jointure ci-dessous a tourné plus de quarante minutes.
$PSQL -c "ANALYZE terrain_points_trace; ANALYZE terrain_medias; ANALYZE audit_log;" >/dev/null 2>&1
# Le journal d'audit, lu comme le lit le directeur de la commune (son identité, sous siipi_app).
sous_directeur_a() { $PSQL -c "BEGIN; SELECT set_config('app.user_id', gen_random_uuid()::text, true), set_config('app.role', 'admin_commune', true), set_config('app.commune_id', '$A', true); SET LOCAL ROLE siipi_app; $1; ROLLBACK;" 2>/dev/null | grep -E '^[0-9]+$' | tail -1; }
chk "le directeur lit au journal la réception des collectes et des fichiers de terrain, mais jamais le déposant : ni changed_by d'un agent, ni depose_par" "1|0|0" \
    "$(sous_directeur_a "SELECT (count(*) >= 3)::int FROM audit_log WHERE commune_id = '$A' AND changed_by_role = 'agent_terrain' AND table_name IN ('terrain_sessions', 'fichiers')")|$(sous_directeur_a "SELECT count(*) FROM audit_log WHERE changed_by_role = 'agent_terrain' AND changed_by IS NOT NULL")|$(sous_directeur_a "SELECT count(*) FROM audit_log WHERE table_name = 'terrain_sessions' AND (new_data ? 'depose_par' OR old_data ? 'depose_par')")"
chk "… si bien qu'aucune jointure du journal aux points de trace ne rend un compte (par la session, ni par le fichier d'un média)" "0|0" \
    "$(sous_directeur_a "SELECT count(*) FROM audit_log a JOIN terrain_points_trace p ON p.session_id::text = a.record_id WHERE a.changed_by IS NOT NULL")|$(sous_directeur_a "SELECT count(*) FROM audit_log a JOIN terrain_medias m ON m.fichier_id::text = a.record_id JOIN terrain_points_trace p ON p.session_id = m.session_id WHERE a.changed_by IS NOT NULL")"
chk "un compte qui a déposé une collecte ne s'efface pas (ON DELETE RESTRICT, dit en clair)" "1|1" \
    "$($PSQL -c "DELETE FROM users WHERE id = '$AG_A'" 2>&1 | grep -c terrain_sessions_depose_par_fkey)|$(sql "SELECT count(*) FROM users WHERE id = '$AG_A'")"
chk "le journal garde la réception, jamais une position (aucune ligne des points, tronçons, réponses, médias)" "3|0" \
    "$(sql "SELECT count(*) FROM audit_log WHERE table_name = 'terrain_sessions' AND record_id IN ('$C1','$C2','$C3')")|$(sql "SELECT count(*) FROM audit_log WHERE table_name IN ('terrain_points_trace','terrain_troncons','terrain_points_releves','terrain_reponses','terrain_medias')")"
chk "les gestes de l'agent sont au journal, mais rien n'est compté comme saisie de la commune (app._saisies_communales : directeur et prestataire seuls)" "1|1" \
    "$(sql "SELECT (count(*) >= 2)::int FROM audit_log WHERE commune_id = '$A' AND changed_by_role = 'agent_terrain'")|$(sql "SELECT ((SELECT count(*) FROM app._saisies_communales() WHERE commune_id = '$A') = (SELECT count(*) FROM audit_log WHERE commune_id = '$A' AND changed_by_role IN ('admin_commune', 'gestionnaire_prestataire')))::int")"
chk "les douze tables de la zone de dépôt (renvois différents ; décisions, corrections et rattachements de F6 ; imports de formulaires depuis l'application) : RLS activée et forcée" "12|12" \
    "$(sql "SELECT count(*) FROM pg_class WHERE relname LIKE 'terrain\_%' AND relkind = 'r' AND relrowsecurity")|$(sql "SELECT count(*) FROM pg_class WHERE relname LIKE 'terrain\_%' AND relkind = 'r' AND relforcerowsecurity")"
chk "une collecte reçue ne se modifie pas (en base)" 1 \
    "$($PSQL -c "UPDATE terrain_sessions SET voyage = 2 WHERE id = '$C1'" 2>&1 | grep -c TERRAIN_FIGE)"

echo
echo "8 bis. L'engin décrit (décision du 30/11/2026) : reçu, proposé, jamais rattaché d'office"
# Un geste refusé par la contrainte de la migration 119, dans une transaction annulée.
refus_contrainte() { $PSQL -c "BEGIN; $1; ROLLBACK;" 2>&1 | grep -c 'terrain_elements_proposes_engin_decrit'; }
chk "le formulaire de la FNCT décrit l'engin, servi au téléphone (Type_d_engin, chiffres_matricule)" "Type_d_engin|chiffres_matricule" \
    "$(envoyer GET "/terrain/formulaires/versions/$V2" "$T_A" >/dev/null; val "d['definition']['engin_decrit']['type'] + '|' + d['definition']['engin_decrit']['matricule']")"
C4=$(python3 -c "import uuid;print(uuid.uuid4())")
collecte "$T/c4.json" "$C4" "$V2" decrit
chk "le type et les chiffres du matricule, aucun engin de la liste : la collecte et sa trace sont reçues" "201|5|1" \
    "$(envoyer POST /terrain/collectes "$T_A" "$T/c4.json")|$(sql "SELECT count(*) FROM terrain_points_trace WHERE session_id = '$C4'")|$(val "int(any('L’engin est décrit' in a for a in d['avis']))")"
chk "la session n'a pas d'engin, il est proposé ; l'élément proposé porte le type et les chiffres, en attente" "true||engin|siipi_engins|chiffres_matricule|benne|$CHIFFRES_A|en_attente" \
    "$(sql "SELECT engin_propose || '|' || coalesce(engin_id, '') FROM terrain_sessions WHERE id = '$C4'")|$(sql "SELECT nature || '|' || liste_siipi || '|' || question || '|' || engin_type_decrit || '|' || engin_matricule_decrit || '|' || issue FROM terrain_elements_proposes WHERE session_id = '$C4'")"
chk "SIIPI propose l'engin de A dont l'immatriculation se termine par ces chiffres (le même type : camion → benne), et lui seul" "$EN_A|true" \
    "$(sql "SELECT string_agg(id || '|' || type_concorde::text, ',') FROM app.engins_candidats_decrits((SELECT id FROM terrain_elements_proposes WHERE session_id = '$C4'))")"
chk "en base : un engin décrit porte son type ET ses chiffres, en chiffres seulement" "1|1" \
    "$(refus_contrainte "UPDATE terrain_elements_proposes SET engin_matricule_decrit = NULL WHERE session_id = '$C4'")|$(refus_contrainte "UPDATE terrain_elements_proposes SET engin_matricule_decrit = '12a4' WHERE session_id = '$C4'")"

echo
echo "Aucune commune réelle n'a reçu de ligne ; le formulaire type est intact"
base_reelle_intacte "pendant la campagne"
chk "les formulaires types du seed n'ont pas bougé" "$TYPE_AVANT" "$(empreinte_type)"
nettoyer_c
chk "ses communes de test, leur zone de dépôt, leurs fichiers et ses comptes temporaires sont effacés" "0|0|0|0|0" \
    "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI_C)")|$(sql "SELECT count(*) FROM terrain_sessions WHERE commune_id IN ($ESSAI_C)")|$(find "$DOSSIER/$A" -type f 2>/dev/null | wc -l)|$(ls "$DOSSIER/_terrain_envois/${MP:0:2}/$MP.part" 2>/dev/null | wc -l)|$(sql "SELECT count(*) FROM users WHERE email LIKE 'test.compte.%@siipi.tn'")"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
