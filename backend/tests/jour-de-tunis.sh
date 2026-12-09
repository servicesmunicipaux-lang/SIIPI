#!/usr/bin/env bash
# =============================================================================
# Le jour de Tunis, jamais celui de la session (JC-018, migration 122, règle 1.3 de CLAUDE.md).
#
# La session PostgreSQL de SIIPI est en UTC : entre minuit et 1 h (Tunis), son CURRENT_DATE était
# la veille — une pesée du jour refusée « dans l'avenir », une ligne saisie sans date rangée la
# veille. Une campagne ne choisit pas son heure ; elle choisit le fuseau de SA session, le plus
# éloigné de Tunis dans le bon sens à l'heure où elle tourne : UTC−12 avant midi (la session est
# encore la veille), UTC+14 après (elle est déjà le lendemain), comme `rattachements-secondaires`.
# La base doit répondre quand même par le jour de Tunis (app.jour_tunis()).
#
# Elle commence par ce que la base REFUSE : une pesée datée de demain (Tunis), même quand la session
# est déjà demain. Puis ce qu'elle ACCEPTE : une pesée datée d'aujourd'hui (Tunis), même quand la
# session est encore hier. Puis chaque valeur par défaut de date, évaluée dans ce fuseau, et les
# fonctions en vigueur : aucune ne prend plus le jour de la session. Ce que calculent les routes et
# les écrans, les gardes du lint le tiennent (scripts/verifier-dates.mjs, web/scripts/verifier-jour.mjs).
#
# Ses pesées d'essai vivent dans sa commune de test, effacée en partant ; la base réelle est relevée
# avant, et prouvée intacte pendant puis en partant.
#
#   docker compose exec -T api npm run test:jour-de-tunis
# =============================================================================

set -u
cd "$(dirname "$0")/.." || exit 1
PSQL="psql -q -tA -h ${PGHOST:-localhost} -p ${PGPORT:-5432} -U ${PGUSER:-siipi_admin} -d ${PGDATABASE:-siipi_national}"
pass=0; fail=0

sql()  { $PSQL -c "$1" 2>/dev/null | tr -d ' '; }
# Une requête dans une session réglée sur un fuseau : sa sortie, ou son erreur, en une ligne.
dans() { $PSQL -c "SET TimeZone = '$1'; $2" 2>&1 | tr '\n' ' ' | sed 's/ *$//'; }
chk() {
  if [ "$2" = "$3" ]; then printf '  \033[32m✓\033[0m %s\n' "$1"; pass=$((pass+1))
  else printf '  \033[31m✗\033[0m %s  (attendu %s, obtenu %s)\n' "$1" "$2" "$3"; fail=$((fail+1)); fi
}

C=test_jour_de_tunis
ESSAI="'$C'"
. tests/outils/communes_essai.sh
. tests/outils/base_reelle.sh
nettoyer() { effacer_communes_essai "$ESSAI"; }
nettoyer
trap 'nettoyer' EXIT
releve_base_reelle
commune_essai "$C" "TEST Commune du jour de Tunis"

EN_RETARD='Etc/GMT+12'   # UTC−12 : avant 13 h à Tunis, son jour est encore la veille
EN_AVANCE='Etc/GMT-14'   # UTC+14 : dès 11 h à Tunis, son jour est déjà le lendemain
HEURE=$(sql "SELECT extract(hour FROM now() AT TIME ZONE 'Africa/Tunis')::int")
# Le fuseau qui, à cette heure-ci, met la session sur un autre jour que Tunis.
if [ "${HEURE:-0}" -lt 12 ]; then ECART="$EN_RETARD"; else ECART="$EN_AVANCE"; fi
JOUR=$(sql "SELECT app.jour_tunis()")
DEMAIN=$(sql "SELECT app.jour_tunis() + 1")
pesee() {  # fuseau, date
  dans "$1" "INSERT INTO pesees (commune_id, date_pesee, poids_net_kg, vehicule_immat, observation)
             VALUES ('$C', '$2', 1000, 'TEST-JT', 'TEST jour de Tunis') RETURNING 'enregistree'"
}

# -----------------------------------------------------------------------------
echo
echo "1. La session n'est pas sur le jour de Tunis : c'est voulu"
chk "à $HEURE h (Tunis), le fuseau $ECART met la session sur un autre jour que Tunis" t \
    "$(dans "$ECART" "SELECT CURRENT_DATE <> app.jour_tunis()")"

# -----------------------------------------------------------------------------
echo
echo "2. Une pesée datée de demain est refusée, d'aujourd'hui acceptée, quel que soit le fuseau"
chk "une pesée datée de demain ($DEMAIN), dans une session déjà au lendemain (UTC+14) : refusée" 1 \
    "$(pesee "$EN_AVANCE" "$DEMAIN" | grep -c 'PESEE_DANS_LE_FUTUR')"
chk "une pesée datée d'aujourd'hui ($JOUR), dans une session encore la veille (UTC−12) : enregistrée" enregistree \
    "$(pesee "$EN_RETARD" "$JOUR")"
chk "… et la même, dans une session déjà au lendemain (UTC+14) : enregistrée" enregistree \
    "$(pesee "$EN_AVANCE" "$JOUR")"

# -----------------------------------------------------------------------------
echo
echo "3. Une ligne saisie sans date prend le jour de Tunis"
DEFAUTS="controles_terrain.date_controle declarations_passage.date_passage incidents.date_incident circuits.date_debut
circuit_equipe.date_debut presences.jour pesees.date_pesee plans_entretien.reference_date"
resultats=""
for colonne in $DEFAUTS; do
  expr=$($PSQL -c "SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d
                     JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
                    WHERE d.adrelid = 'public.${colonne%%.*}'::regclass AND a.attname = '${colonne#*.}'" 2>/dev/null)
  resultats="$resultats$(dans "$ECART" "SELECT ($expr)::date = app.jour_tunis()")|"
done
chk "les huit valeurs par défaut de date, évaluées dans le fuseau $ECART : le jour de Tunis" "t|t|t|t|t|t|t|t|" "$resultats"
chk "… et une pesée saisie sans date, dans ce fuseau, est datée du jour de Tunis" "$JOUR" \
    "$(dans "$ECART" "INSERT INTO pesees (commune_id, poids_net_kg, vehicule_immat, observation)
                       VALUES ('$C', 1000, 'TEST-JT', 'TEST jour de Tunis') RETURNING date_pesee")"

# -----------------------------------------------------------------------------
echo
echo "4. Aucune fonction en vigueur ne prend le jour de la session"
chk "aucune fonction de app, public ou wapla ne lit CURRENT_DATE ni now()::date" 0 \
    "$(sql "SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
             WHERE n.nspname IN ('app','public','wapla') AND p.prokind = 'f'
               AND pg_get_functiondef(p.oid) ~* '(current_date|now\(\)\s*::\s*date)'")"
chk "aucune valeur par défaut de colonne ne le lit" 0 \
    "$(sql "SELECT count(*) FROM information_schema.columns
             WHERE table_schema IN ('public','app','wapla') AND column_default ~* '(current_date|now\(\)\s*::\s*date)'")"
chk "l'année d'un numéro de demande est celle de Tunis, pas celle de l'horloge de la session" "1|0" \
    "$(sql "SELECT (pg_get_functiondef('app.numero_demande'::regproc) ~ 'jour_tunis')::int")|$(sql "SELECT (pg_get_functiondef('app.numero_demande'::regproc) ~ 'to_char\(now\(\)')::int")"
chk "les équipes et les pesées attendues du jour, sans jour donné, sont celles du jour de Tunis" "t|t" \
    "$(dans "$ECART" "SELECT (SELECT count(*) FROM app.equipes_du_jour('$C')) = (SELECT count(*) FROM app.equipes_du_jour('$C', app.jour_tunis()))
                      AND pg_get_function_arguments('app.equipes_du_jour'::regproc) ~ 'jour_tunis'")|$(dans "$ECART" "SELECT pg_get_function_arguments('app.pesees_attendues'::regproc) ~ 'jour_tunis'")"

# -----------------------------------------------------------------------------
echo
echo "5. En partant"
base_reelle_intacte "pendant la campagne"
chk "les pesées d'essai sont dans la commune de test, et nulle part ailleurs" "0" \
    "$(sql "SELECT count(*) FROM pesees WHERE vehicule_immat = 'TEST-JT' AND commune_id <> '$C'")"
nettoyer
chk "la commune de test et ses pesées sont retirées" "0|0" \
    "$(sql "SELECT count(*) FROM communes WHERE id IN ($ESSAI)")|$(sql "SELECT count(*) FROM pesees WHERE vehicule_immat = 'TEST-JT'")"
base_reelle_intacte "en partant"

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s tests réussis, aucun échec.\033[0m\n\n' "$pass"; exit 0
else
  printf '\033[31m%s réussis, %s ÉCHOUÉS.\033[0m\n\n' "$pass" "$fail"; exit 1
fi
