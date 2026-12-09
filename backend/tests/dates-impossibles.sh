#!/usr/bin/env bash
# =============================================================================
# Les dates que PostgreSQL refuse : un 400 qui dit quoi écrire, jamais un 500 (JC-017).
# src/dates.ts (forme, calendrier et bornes d'une date reçue), scripts/verifier-dates.mjs
# (aucune route ne contrôle une date ailleurs ; lancé par npm run lint).
#
# Une date qu'une route laissait aller jusqu'à PostgreSQL — l'an 0000 (il n'y a pas
# d'année zéro), un 30 février, un texte quelconque, une heure de 25 h — répondait 500 :
# une fausse panne au lieu d'un refus. La campagne commence donc par ce que la plateforme
# REFUSE, route par route : chaque paramètre de lecture et chaque champ d'écriture qui
# reçoit une date ou une heure. Puis ce qu'elle ACCEPTE à la borne : 2000 pour l'activité
# et les filtres de lecture, 1900 pour un passé plus ancien — un engin, un agent, un
# rapport, une pièce, une référence WaPla, une caractérisation (décision du 08/12/2026).
#
# Elle n'écrit rien : un refus n'écrit pas, et chaque acceptation se prouve sur un corps
# incomplet (la date passe, un autre champ manque) ou un identifiant inconnu (introuvable).
# Ses lectures portent sur sa commune de test, avec des comptes temporaires ; la base
# réelle est relevée avant, et prouvée intacte pendant puis en partant.
#
#   docker compose exec -T api npm run test:dates-impossibles
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
API="${API_URL:-http://localhost:4000}"
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0
T=$(mktemp -d)

tok() {
  curl -s -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"email\":\"$1\",\"password\":\"${2:-Siipi2026!}\"}" \
    | python3 -c "import sys,json;print(json.load(sys.stdin).get('token',''))" 2>/dev/null
}
sql()  { $PSQL -c "$1" 2>/dev/null | tr -d ' '; }
chk() {
  if [ "$2" = "$3" ]; then printf '  \033[32m✓\033[0m %s\n' "$1"; pass=$((pass+1))
  else printf '  \033[31m✗\033[0m %s  (attendu %s, obtenu %s)\n' "$1" "$2" "$3"; fail=$((fail+1)); fi
}
req() {
  curl -s -o "$T/r.json" -w '%{http_code}' -X "$1" ${4:+-H "Authorization: Bearer $4"} \
       -H 'Content-Type: application/json' ${3:+-d "$3"} "$API$2"
}
# 1 si la dernière réponse porte ce texte (le message qui dit quoi écrire), 0 sinon.
contient() { python3 -c "import sys;print(int(sys.argv[1] in open('$T/r.json',encoding='utf-8').read()))" "$1" 2>/dev/null || echo erreur; }
lit()   { local c; c=$(req GET "$1" "" "$2"); echo "$c|$(contient "$3")"; }           # chemin jeton texte
ecrit() { local c; c=$(req "$1" "$2" "$4" "$3"); echo "$c|$(contient "$5")"; }         # méthode chemin jeton corps texte
# Acceptée : ni erreur du serveur, ni le refus de la borne (un autre champ peut manquer).
accepte() { local c; c=$(req "$1" "$2" "$4" "$3"); if [ "$c" != 500 ] && [ "$(contient "$5")" = 0 ]; then echo ok; else echo "$c|$(contient "$5")"; fi; }

BORNE_2000='entre le 01/01/2000 et le 31/12/2100'
BORNE_1900='entre le 01/01/1900 et le 31/12/2100'
FORMAT='Date attendue au format AAAA-MM-JJ'
CALENDRIER='au calendrier'
MOIS_BORNE='Mois attendu entre 2000-01 et 2100-12'
HEURE='Heure attendue au format HH:MM'
X=00000000-0000-4000-8000-000000000000

# Un paramètre de jour : l'an 0000, le 30 février, un texte et la veille de la borne refusés,
# chacun avec le message qui dit quoi écrire ; le jour de la borne lu.
borne_jour() {  # libellé, chemin avec « ? », paramètre, jeton, borne (2000 ou 1900)
  local b="$5" m; [ "$b" = 1900 ] && m="$BORNE_1900" || m="$BORNE_2000"
  chk "$1 : l'an 0000, le 30 février, « abc », le 31/12/$((b - 1)) refusés (400, message) ; le 01/01/$b lu" \
      "400|1|400|1|400|1|400|1|200" \
      "$(lit "$2&$3=0000-01-01" "$4" "$m")|$(lit "$2&$3=2026-02-30" "$4" "$CALENDRIER")|$(lit "$2&$3=abc" "$4" "$FORMAT")|$(lit "$2&$3=$((b - 1))-12-31" "$4" "$m")|$(req GET "$2&$3=$b-01-01" "" "$4")"
}
borne_mois() {  # libellé, chemin avec « ? », paramètre, jeton
  chk "$1 : l'an 0000 et décembre 1999 refusés (400, message), « 2026-13 » mal écrit (400) ; janvier 2000 lu" \
      "400|1|400|1|400|1|200" \
      "$(lit "$2&$3=0000-01" "$4" "$MOIS_BORNE")|$(lit "$2&$3=1999-12" "$4" "$MOIS_BORNE")|$(lit "$2&$3=2026-13" "$4" 'Mois attendu au format AAAA-MM')|$(req GET "$2&$3=2000-01" "" "$4")"
}
borne_annee() {  # libellé, chemin avec « ? », jeton
  chk "$1 : « abc », l'an 0000 et 1999 refusés (400, message) ; 2000 lu" "400|1|400|1|400|1|200" \
      "$(lit "$2&annee=abc" "$3" 'sur quatre chiffres')|$(lit "$2&annee=0000" "$3" 'entre 2000 et 2100')|$(lit "$2&annee=1999" "$3" 'entre 2000 et 2100')|$(req GET "$2&annee=2000" "" "$3")"
}
refuse()  { chk "$1" "400|1" "$(ecrit "$2" "$3" "$4" "$5" "$6")"; }   # libellé méthode chemin jeton corps texte
admise()  { chk "$1" ok "$(accepte "$2" "$3" "$4" "$5" "$6")"; }

C=test_dates_impossibles
ESSAI="'$C'"
. tests/outils/comptes_temporaires.sh
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh
nettoyer() {
  effacer_communes_essai "$ESSAI"
  retirer_comptes_temporaires
  effacer_communes_essai "$ESSAI"
}
nettoyer
trap 'nettoyer; rm -rf "$T"' EXIT
releve_base_reelle

commune_essai "$C" "TEST Commune des dates impossibles"
compte_temporaire admin_commune "$C" "Directeur des dates"; T_D=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire super_admin_fnct "" "FNCT des dates"; T_F=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire gestionnaire_prestataire "$C" "Prestataire des dates"; T_P=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
compte_temporaire citoyen "$C" "Citoyen des dates"; T_C=$(tok "$COMPTE_EMAIL" "$COMPTE_MDP")
[ -n "$T_D" ] && [ -n "$T_F" ] && [ -n "$T_P" ] && [ -n "$T_C" ] \
  || { echo "API injoignable sur $API, ou compte temporaire refusé" >&2; exit 1; }

# -----------------------------------------------------------------------------
echo
echo "1. Les lectures : un jour que PostgreSQL refuse n'est jamais une erreur du serveur"
borne_jour "les contrôles de terrain (depuis ; lu tel quel jusqu'ici)" "/circuits/controles?communeId=$C" depuis "$T_D" 2000
borne_jour "la performance des prestataires (depuis)" "/circuits/performance?communeId=$C" depuis "$T_D" 2000
borne_jour "… (jusqu'à)" "/circuits/performance?communeId=$C" jusqua "$T_D" 2000
borne_jour "la carte publique, sans compte (depuis)" "/citoyen/carte?communeId=$C" depuis "" 2000
borne_jour "les passages déclarés (depuis)" "/passages?communeId=$C" depuis "$T_D" 2000
borne_jour "la confrontation des deux registres (depuis)" "/passages/confrontation?communeId=$C" depuis "$T_D" 2000
borne_jour "… (jusqu'à)" "/passages/confrontation?communeId=$C" jusqua "$T_D" 2000
borne_jour "les équipes du jour" "/personnel/equipes?communeId=$C" jour "$T_D" 2000
borne_jour "la feuille de présence" "/personnel/presences?communeId=$C" jour "$T_D" 2000
borne_jour "le registre des pesées (depuis)" "/pesees?communeId=$C" depuis "$T_D" 2000
borne_jour "… (jusqu'à)" "/pesees?communeId=$C" jusqua "$T_D" 2000
borne_jour "les pesées attendues" "/pesees/attendues?communeId=$C" jour "$T_D" 2000
borne_jour "les tonnages par circuit (depuis)" "/pesees/tonnages?communeId=$C" depuis "$T_D" 2000
borne_jour "… (jusqu'à)" "/pesees/tonnages?communeId=$C" jusqua "$T_D" 2000
borne_jour "le carnet d'entretien (depuis)" "/maintenance/interventions?communeId=$C" depuis "$T_D" 2000
borne_jour "… (jusqu'à)" "/maintenance/interventions?communeId=$C" jusqua "$T_D" 2000
borne_jour "« Ma commune dans SIIPI » (jour)" "/kpi/completude?communeId=$C" jour "$T_D" 2000
borne_jour "la série d'un indicateur (début)" "/kpi/serie?communeId=$C&code=TAUX_COLLECTE&pas=mois&fin=2000-12-31" debut "$T_D" 2000
borne_jour "… (fin)" "/kpi/serie?communeId=$C&code=TAUX_COLLECTE&pas=mois&debut=2000-01-01" fin "$T_D" 2000
borne_jour "les séries de la commune (début)" "/kpi/series?communeId=$C&fin=2000-12-31" debut "$T_D" 2000
borne_jour "… (fin)" "/kpi/series?communeId=$C&debut=2000-01-01" fin "$T_D" 2000
borne_jour "le repère du gouvernorat (début)" "/kpi/reference-gouvernorat?communeId=$C&code=TAUX_COLLECTE&pas=mois&fin=2000-12-31" debut "$T_D" 2000
borne_jour "… (fin)" "/kpi/reference-gouvernorat?communeId=$C&code=TAUX_COLLECTE&pas=mois&debut=2000-01-01" fin "$T_D" 2000
borne_jour "les indicateurs de communication (début)" "/communication/indicateurs?communeId=$C&fin=2000-12-31" debut "$T_D" 2000
borne_jour "… (fin)" "/communication/indicateurs?communeId=$C&debut=2000-01-01" fin "$T_D" 2000
borne_jour "le déploiement national, pour la FNCT (début)" "/observatoire/activite?fin=2000-12-31" debut "$T_F" 2000
borne_jour "… (fin)" "/observatoire/activite?debut=2000-01-01" fin "$T_F" 2000
borne_jour "les traces GPS (un 30 février était lu sans erreur, comme le 2 mars)" "/gps/traces?communeId=$C" jour "$T_D" 2000
borne_jour "les relevés de terrain (du ; l'an 0000 passait le contrôle du calendrier)" "/releves-terrain?communeId=$C" du "$T_D" 2000
borne_jour "… (au)" "/releves-terrain?communeId=$C" au "$T_D" 2000
borne_jour "la caractérisation retenue à une date, bornée à 1900" "/references/caracterisation-retenue?communeId=$C" date "$T_D" 1900

# -----------------------------------------------------------------------------
echo
echo "2. Les lectures : un mois, une année"
borne_mois "les revenus des barbechas" "/barbechas/revenus?communeId=$C" mois "$T_D"
borne_mois "les sorties du carnet de bord" "/exploitation/carnets?communeId=$C" mois "$T_D"
borne_mois "la consommation des engins" "/exploitation/consommation?communeId=$C" mois "$T_D"
borne_mois "le tonnage estimé" "/volumetrie/tonnage?communeId=$C" mois "$T_D"
borne_mois "les manquements (l'an 0000 y était lu sans erreur)" "/constats-assimiles?communeId=$C" mois "$T_D"
borne_annee "le tonnage mensuel (une année illisible était ignorée en silence)" "/pesees/mensuel?communeId=$C" "$T_D"
borne_annee "la production spécifique" "/pesees/production-specifique?communeId=$C" "$T_D"
borne_annee "la redevance ANGeD" "/pesees/redevance?communeId=$C" "$T_D"

# -----------------------------------------------------------------------------
echo
echo "3. Les écritures : une date ou une heure que PostgreSQL refuse n'est jamais une erreur du serveur"
refuse "un engin mis en circulation en l'an 0000" POST /trucks "$T_D" '{"datePremiereCirculation":"0000-01-01"}' "$BORNE_1900"
refuse "… en 1899" POST /trucks "$T_D" '{"datePremiereCirculation":"1899-12-31"}' "$BORNE_1900"
refuse "… « dans cet état depuis » un 30 février (modification)" PATCH "/trucks/$X" "$T_D" '{"etatDepuis":"2026-02-30"}' "$CALENDRIER"
refuse "le récépissé INPDP daté de l'an 0000" PUT "/communes/$C/recepisse-inpdp" "$T_D" '{"numero":"TEST-DI","date":"0000-01-01"}' "$BORNE_2000"
refuse "un agent recruté en l'an 0000" POST /personnel "$T_D" '{"dateRecrutement":"0000-01-01"}' "$BORNE_1900"
refuse "… parti un 30 février" POST /personnel "$T_D" '{"dateDepart":"2026-02-30"}' "$CALENDRIER"
refuse "une affectation qui commence en l'an 0000" POST "/personnel/$X/affectations" "$T_D" "{\"circuitId\":\"$X\",\"dateDebut\":\"0000-01-01\"}" "$BORNE_2000"
refuse "… qui finit un 30 février" PATCH "/personnel/$X/affectations/$X" "$T_D" '{"dateFin":"2026-02-30"}' "$CALENDRIER"
refuse "un pointage de présence daté de l'an 0000" PUT /personnel/presences "$T_D" "[{\"personnelId\":\"$X\",\"present\":true,\"jour\":\"0000-01-01\"}]" "$BORNE_2000"
refuse "une pesée datée de l'an 0000" POST /pesees "$T_D" '{"datePesee":"0000-01-01"}' "$BORNE_2000"
refuse "un circuit qui commence en l'an 0000" POST /circuits "$T_D" '{"dateDebut":"0000-01-01"}' "$BORNE_2000"
refuse "… observé en 1899" POST /circuits "$T_D" '{"etudeDate":"1899-12-31"}' "$BORNE_1900"
refuse "… qui part à 25 h 99" POST /circuits "$T_D" '{"heureDepart":"25:99"}' "$HEURE"
refuse "un contrôle de terrain daté « abc » (texte libre jusqu'ici)" POST /circuits/controles "$T_D" "{\"circuitId\":\"$X\",\"dateControle\":\"abc\",\"etat\":\"fait\"}" "$FORMAT"
refuse "un point d'arrêt prévu à 25 h" POST "/circuits/$X/points" "$T_D" '{"lat":36.8,"lng":10.2,"heureEstimee":"25:00"}' "$HEURE"
refuse "… un point noir résorbé en l'an 0000" POST "/circuits/$X/points" "$T_D" '{"lat":36.8,"lng":10.2,"resorbeLe":"0000-01-01"}' "$BORNE_2000"
refuse "un passage déclaré « abc » (texte libre jusqu'ici)" POST /passages "$T_P" "{\"circuitId\":\"$X\",\"datePassage\":\"abc\",\"statut\":\"effectue\"}" "$FORMAT"
refuse "… commencé à 25 h (texte libre jusqu'ici)" POST /passages "$T_P" "{\"circuitId\":\"$X\",\"statut\":\"effectue\",\"heureDebut\":\"25:00\"}" "$HEURE"
refuse "un incident daté de l'an 0000" POST /passages/incidents "$T_P" "{\"communeId\":\"$C\",\"dateIncident\":\"0000-01-01\"}" "$BORNE_2000"
refuse "une annonce aux habitants qui commence « abc »" POST /citoyen/annonces "$T_D" "{\"communeId\":\"$C\",\"type\":\"information\",\"dateDebut\":\"abc\",\"dateFin\":\"2026-12-31\",\"messageFr\":\"TEST\"}" "$FORMAT"
refuse "… qui finit un 30 février" POST /citoyen/annonces "$T_D" "{\"communeId\":\"$C\",\"type\":\"information\",\"dateDebut\":\"2026-12-01\",\"dateFin\":\"2026-02-30\",\"messageFr\":\"TEST\"}" "$CALENDRIER"
refuse "un enlèvement souhaité « abc » (texte libre jusqu'ici)" POST /enlevements "$T_C" '{"dateSouhaitee":"abc"}' "$FORMAT"
refuse "… prévu par la commune en l'an 0000" PATCH "/enlevements/$X" "$T_D" '{"datePrevue":"0000-01-01"}' "$BORNE_2000"
refuse "un rapport daté « abc » (texte libre jusqu'ici)" POST /rapports-etudes "$T_D" '{"dateDocument":"abc"}' "$FORMAT"
refuse "une publication qui commence en l'an 0000" POST /communication "$T_D" '{"dateDebut":"0000-01-01"}' "$BORNE_2000"
refuse "une intervention d'entretien datée de l'an 0000" POST /maintenance/interventions "$T_D" '{"dateIntervention":"0000-01-01"}' "$BORNE_2000"
refuse "une sortie du carnet de bord datée de l'an 0000" POST /exploitation/carnets "$T_D" '{"jour":"0000-01-01"}' "$BORNE_2000"
refuse "un bon de carburant daté d'un 30 février" POST /exploitation/bons-carburant "$T_D" '{"date":"2026-02-30"}' "$CALENDRIER"
refuse "un quota de carburant depuis l'an 0000" POST /exploitation/quotas "$T_D" '{"depuis":"0000-01-01"}' "$BORNE_2000"
refuse "une immobilisation depuis l'an 0000" POST /declassement/immobilisations "$T_D" '{"debut":"0000-01-01"}' "$BORNE_2000"
refuse "un plein inscrit au registre en l'an 0000" POST /registres/carburant "$T_D" '{"datePlein":"0000-01-01"}' "$BORNE_2000"
refuse "une dotation d'EPI à renouveler un 30 février" POST /registres/epi "$T_D" '{"dateRenouvellement":"2026-02-30"}' "$CALENDRIER"
refuse "une demande de carte de pré-collecteur datée de l'an 0000" POST /cartes-precollecteur/demandes "$T_D" '{"dateDemande":"0000-01-01"}' "$BORNE_2000"
refuse "… une pièce datée de 1899" POST "/cartes-precollecteur/demandes/$X/pieces" "$T_D" '{"pieceCode":"TEST","datePiece":"1899-12-31"}' "$BORNE_1900"
refuse "des faits relevés en l'an 0000 (acteur informel)" PUT "/acteurs-informels/$X/faits" "$T_D" '{"faitsRelevesLe":"0000-01-01"}' "$BORNE_2000"
refuse "un paramètre national qui prend effet en l'an 0000" POST /parametres-nationaux/redevance_anged "$T_F" '{"dateEffet":"0000-01-01"}' "$BORNE_2000"
refuse "une densité qui prend effet un 30 février" POST /volumetrie/densites "$T_F" '{"dateEffet":"2026-02-30"}' "$CALENDRIER"
refuse "une référence WaPla de 1899" POST /wapla/facteurs-reference "$T_F" '{"dateEffet":"1899-12-31"}' "$BORNE_1900"
refuse "un boîtier GPS clos en l'an 0000" POST "/gps/boitiers/$X/cloture" "$T_D" '{"dateFin":"0000-01-01T00:00:00Z"}' "$BORNE_2000"
refuse "… clos à une heure sans fuseau" POST "/gps/boitiers/$X/cloture" "$T_D" '{"dateFin":"2026-11-15T08:00:00"}' 'ISO 8601'
refuse "une déclaration ODD datée d'une étude de l'an 0000" PUT "/kpi/declarations/$C/2026" "$T_D" '{"valeurs":{"ODD_12_5_1":{"valeur":35,"source":"TEST","dateReference":"0000-01-01"}}}' "$BORNE_2000"
refuse "une action sur des points prévue en l'an 0000" POST /points/actions "$T_D" '{"titre":"TEST","datePrevue":"0000-01-01"}' "$BORNE_2000"

# -----------------------------------------------------------------------------
echo
echo "4. Ce qu'elles acceptent : la borne de chaque champ, et un 29 février"
admise "un engin en circulation depuis 1950 : la date passe (1900, pas 2000)" POST /trucks "$T_D" '{"datePremiereCirculation":"1950-06-01"}' "$BORNE_1900"
admise "… et depuis le 1er janvier 1900, la borne" POST /trucks "$T_D" '{"datePremiereCirculation":"1900-01-01"}' "$BORNE_1900"
admise "un agent recruté en 1985" POST /personnel "$T_D" '{"dateRecrutement":"1985-03-01"}' "$BORNE_1900"
admise "un rapport de 1990" POST /rapports-etudes "$T_D" '{"dateDocument":"1990-05-01"}' "$BORNE_1900"
admise "une référence WaPla de 1991 (les normales 1991-2020)" POST /wapla/facteurs-reference "$T_F" '{"dateEffet":"1991-01-01"}' "$BORNE_1900"
admise "une pièce de carte de 1975" POST "/cartes-precollecteur/demandes/$X/pieces" "$T_D" '{"pieceCode":"TEST","datePiece":"1975-01-01"}' "$BORNE_1900"
admise "une pesée du 1er janvier 2000, la borne de l'activité" POST /pesees "$T_D" '{"datePesee":"2000-01-01"}' "$BORNE_2000"
admise "un 29 février d'année bissextile" POST /pesees "$T_D" '{"datePesee":"2024-02-29"}' "$CALENDRIER"
admise "un circuit qui part à 23:59" POST /circuits "$T_D" '{"heureDepart":"23:59"}' "$HEURE"

# -----------------------------------------------------------------------------
echo
echo "5. Un paramètre laissé vide vaut « absent »"
chk "la feuille de présence et les pesées attendues, jour vide : 200" "200|200" \
    "$(req GET "/personnel/presences?communeId=$C&jour=" "" "$T_D")|$(req GET "/pesees/attendues?communeId=$C&jour=" "" "$T_D")"
chk "la carte publique, « depuis » vide : 200 ; la feuille de présence sans jour : 200" "200|200" \
    "$(req GET "/citoyen/carte?communeId=$C&depuis=" "" "")|$(req GET "/personnel/presences?communeId=$C" "" "$T_D")"

# -----------------------------------------------------------------------------
echo
echo "6. En partant"
base_reelle_intacte "pendant la campagne"
chk "rien n'a été écrit dans la commune de test : ni engin, ni agent, ni pesée, ni circuit, ni récépissé" "0|0|0|0|0" \
    "$(sql "SELECT count(*) FROM vehicules WHERE commune_id = '$C'")|$(sql "SELECT count(*) FROM personnel WHERE commune_id = '$C'")|$(sql "SELECT count(*) FROM pesees WHERE commune_id = '$C'")|$(sql "SELECT count(*) FROM circuits WHERE commune_id = '$C'")|$(sql "SELECT count(*) FROM parametres_commune WHERE commune_id = '$C' AND recepisse_inpdp IS NOT NULL")"
nettoyer
chk "la commune de test est retirée" 0 "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI)")"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
