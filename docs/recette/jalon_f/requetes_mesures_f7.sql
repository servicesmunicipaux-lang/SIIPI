-- Jalon F, F7 — mesures de l'essai terrain (PLAN_ESSAI_F7.md § 4).
--
-- LECTURE SEULE : tout tourne dans une transaction READ ONLY, terminée par ROLLBACK. Une écriture
-- glissée ici par erreur serait refusée par PostgreSQL au lieu de toucher la base d'une commune.
--
-- Écrites le 19/11/2026, AVANT F2 : les tables sont celles PROPOSÉES par le cadrage
-- (docs/specs_metier/jalon_f/F0_CADRAGE.md § 5.1) et les champs ceux que l'application envoie
-- (mobile/ECARTS_CONTRAT.md §§ 2, 8, 9). Chaque nom supposé porte « HYPOTHÈSE » : le contrôle du
-- schéma (première requête) dit, avant le jour 1, ce qu'il faut ajuster aux migrations de F2.
--
-- Lignes rouges (DECISIONS_2026-11-12.md § 3, points 1 et 2 non tranchés) : aucune requête ne lit
-- depose_par, aucune ne relie un compte à des positions, aucune ne compte ni ne regroupe par auteur.
-- Tout se regroupe par jour de Tunis, engin, circuit, collecte. Une valeur absente reste NULL
-- (règle d'or 1.1) : jamais de COALESCE(…, 0) sur une mesure.
--
-- Usage (instance de production, voir PLAN_ESSAI_F7.md § 4) :
--   psql … -v commune=<identifiant> -v debut=2026-12-01 -v fin=2026-12-05 -f requetes_mesures_f7.sql

\set ON_ERROR_STOP on
\pset null '(absent)'

BEGIN TRANSACTION READ ONLY;
SET LOCAL TIME ZONE 'Africa/Tunis';

\echo '=== Contrôle du schéma : colonnes des tables terrain_* livrées par F2 ==='
\echo '    Comparer aux HYPOTHÈSES ci-dessous ; ajuster ce fichier avant le jour 1.'
SELECT table_name, string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) AS colonnes
  FROM information_schema.columns
 WHERE table_schema = 'public' AND table_name LIKE 'terrain\_%'
 GROUP BY table_name
 ORDER BY table_name;

\echo '=== Q0 — Tracés connus des circuits de la commune (à garder AU JOUR 0, avant toute intégration) ==='
\echo '    L import remplace l itinéraire d un circuit (cadrage § 5.2, constat E4) : sans cette copie,'
\echo '    Q7 comparerait le relevé à lui-même. Sortie à enregistrer dans le dossier de l essai.'
SELECT c.id AS circuit_id, c.code, c.nom,
       round(ST_Length(c.trace::geography)) AS longueur_m,
       ST_AsGeoJSON(c.trace, 6) AS trace_geojson
  FROM circuits c
 WHERE c.commune_id = :'commune'
   AND c.trace IS NOT NULL
   AND c.deleted_at IS NULL
 ORDER BY c.code, c.nom;

-- Les collectes de l'essai : une seule définition, reprise par chaque mesure (variable psql
-- :f7_sessions, une sous-requête ; une vue temporaire serait refusée dans une transaction READ ONLY).
-- HYPOTHÈSE : terrain_sessions(id, commune_id, engin_id, circuit_id, commence_le, termine_le,
--             recu_le, jour_tunis, etat, batterie jsonb, pauses jsonb).
\set f7_sessions '(SELECT s.* FROM terrain_sessions s WHERE s.commune_id = ' :'commune' ' AND s.jour_tunis BETWEEN ' :'debut' '::date AND ' :'fin' '::date)'

\echo '=== Q1 — Collectes reçues, à rapprocher du carnet d essai (collectes perdues, § 4.3) ==='
-- HYPOTHÈSE : terrain_points_trace(session_id, rang, horodatage, position, precision_m, ecarte) ;
--             terrain_points_releves(id, session_id, troncon_id, rang, horodatage, position) ;
--             terrain_medias(id, session_id, nature, libre, fichier_id).
SELECT s.jour_tunis,
       s.engin_id,
       c.nom                                         AS circuit,
       to_char(s.commence_le, 'HH24:MI')             AS debut_tunis,
       to_char(s.termine_le,  'HH24:MI')             AS fin_tunis,
       to_char(s.recu_le,     'DD/MM HH24:MI')       AS recue_tunis,
       s.etat,
       (SELECT count(*) FROM terrain_points_trace p WHERE p.session_id = s.id)                AS points_trace,
       (SELECT count(*) FROM terrain_points_trace p WHERE p.session_id = s.id AND p.ecarte)   AS dont_ecartes,
       (SELECT count(*) FROM terrain_points_releves r WHERE r.session_id = s.id)              AS points_poses,
       (SELECT count(*) FROM terrain_medias m WHERE m.session_id = s.id AND m.libre)          AS objets_libres_a_fichier,
       left(s.id::text, 8)                           AS collecte
  FROM :f7_sessions s
  LEFT JOIN circuits c ON c.id = s.circuit_id
 ORDER BY s.jour_tunis, s.engin_id, s.commence_le;

\echo '=== Q2a — Doublons probables : même engin, débuts à moins de 60 s ==='
SELECT s1.jour_tunis, s1.engin_id,
       left(s1.id::text, 8) AS collecte_1, to_char(s1.commence_le, 'HH24:MI:SS') AS debut_1,
       left(s2.id::text, 8) AS collecte_2, to_char(s2.commence_le, 'HH24:MI:SS') AS debut_2
  FROM :f7_sessions s1
  JOIN :f7_sessions s2
    ON s2.engin_id = s1.engin_id
   AND s2.id::text > s1.id::text
   AND abs(extract(epoch FROM s2.commence_le - s1.commence_le)) < 60
 ORDER BY s1.jour_tunis, s1.engin_id;

\echo '=== Q2b — Points de trace en double dans une collecte (même instant) ==='
SELECT left(p.session_id::text, 8) AS collecte, p.horodatage, count(*) AS fois
  FROM terrain_points_trace p
  JOIN :f7_sessions s ON s.id = p.session_id
 GROUP BY p.session_id, p.horodatage
HAVING count(*) > 1
 ORDER BY 1, 2;

\echo '=== Q2c — Points posés en double : même collecte, moins de 2 m et 10 s ==='
SELECT left(r1.session_id::text, 8) AS collecte, r1.rang AS rang_1, r2.rang AS rang_2,
       round(ST_Distance(r1.position::geography, r2.position::geography)::numeric, 1) AS distance_m,
       extract(epoch FROM r2.horodatage - r1.horodatage)                              AS ecart_s
  FROM terrain_points_releves r1
  JOIN terrain_points_releves r2
    ON r2.session_id = r1.session_id
   AND r2.rang > r1.rang
   AND abs(extract(epoch FROM r2.horodatage - r1.horodatage)) < 10
   AND ST_DWithin(r1.position::geography, r2.position::geography, 2)
  JOIN :f7_sessions s ON s.id = r1.session_id
 ORDER BY 1, 2;

\echo '=== Q3 — Médias déclarés et jamais arrivés (collecte incomplète) ==='
SELECT left(m.session_id::text, 8) AS collecte, s.engin_id, m.nature, m.libre
  FROM terrain_medias m
  JOIN :f7_sessions s ON s.id = m.session_id
 WHERE m.fichier_id IS NULL
 ORDER BY 1;

\echo '=== Q4 — Autonomie : batterie consommée par heure de trajet (§ 4.2) ==='
-- HYPOTHÈSE : terrain_sessions.batterie = l objet « trace.batterie » de l application
--             {debut_pct, fin_pct, consommee_pct, en_charge_vue} ; consommee_pct ABSENTE quand non
--             mesurable. Durée prise entre commence_le et termine_le (pauses comprises) à défaut des
--             instants du trajet lui-même, s ils ne sont pas gardés à part.
SELECT s.jour_tunis, s.engin_id, left(s.id::text, 8) AS collecte,
       round(extract(epoch FROM s.termine_le - s.commence_le) / 3600.0, 2) AS duree_h,
       (s.batterie ->> 'debut_pct')::numeric     AS debut_pct,
       (s.batterie ->> 'fin_pct')::numeric       AS fin_pct,
       (s.batterie ->> 'consommee_pct')::numeric AS consommee_pct,
       CASE WHEN s.batterie ? 'consommee_pct'
              AND s.termine_le > s.commence_le
            THEN round((s.batterie ->> 'consommee_pct')::numeric
                       / (extract(epoch FROM s.termine_le - s.commence_le) / 3600.0), 1)
       END                                        AS pct_par_heure,
       CASE WHEN NOT (s.batterie ? 'consommee_pct') THEN 'non mesurée'
            WHEN (s.batterie ->> 'en_charge_vue')::boolean THEN 'mise en charge vue'
       END                                        AS remarque
  FROM :f7_sessions s
 WHERE EXISTS (SELECT 1 FROM terrain_points_trace p WHERE p.session_id = s.id)
 ORDER BY s.jour_tunis, s.engin_id, s.commence_le;

\echo '=== Q5 — Intervalle entre deux points posés successifs (majorant du temps de saisie, § 4.1) ==='
WITH intervalles AS (
  SELECT r.session_id,
         extract(epoch FROM r.horodatage - lag(r.horodatage) OVER (PARTITION BY r.session_id ORDER BY r.rang)) AS s
    FROM terrain_points_releves r
    JOIN :f7_sessions f ON f.id = r.session_id
)
SELECT f.jour_tunis, f.engin_id, left(i.session_id::text, 8) AS collecte,
       count(i.s)                                                            AS intervalles,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY i.s)::numeric)     AS mediane_s,
       round(percentile_cont(0.9) WITHIN GROUP (ORDER BY i.s)::numeric)     AS decile9_s
  FROM intervalles i
  JOIN :f7_sessions f ON f.id = i.session_id
 WHERE i.s IS NOT NULL
 GROUP BY f.jour_tunis, f.engin_id, i.session_id
 ORDER BY 1, 2;

\echo '=== Q6 — Trous de trace : plus de 30 s entre deux points gardés, hors pause (§ 4.3) ==='
-- HYPOTHÈSE : terrain_sessions.pauses = [{debut, fin}] envoyé par l application. Seuil de 30 s pour
--             un réglage de 5 s : à adapter si le réglage de l essai diffère (trace.reglage).
WITH gardes AS (
  SELECT p.session_id, p.rang, p.horodatage,
         lag(p.horodatage) OVER (PARTITION BY p.session_id ORDER BY p.rang) AS precedent
    FROM terrain_points_trace p
    JOIN :f7_sessions s ON s.id = p.session_id
   WHERE NOT p.ecarte
)
SELECT left(g.session_id::text, 8) AS collecte, s.engin_id,
       to_char(g.precedent,  'HH24:MI:SS') AS de,
       to_char(g.horodatage, 'HH24:MI:SS') AS a,
       round(extract(epoch FROM g.horodatage - g.precedent)) AS trou_s
  FROM gardes g
  JOIN :f7_sessions s ON s.id = g.session_id
 WHERE g.precedent IS NOT NULL
   AND g.horodatage - g.precedent > interval '30 seconds'
   AND NOT EXISTS (
         SELECT 1 FROM jsonb_array_elements(coalesce(s.pauses, '[]'::jsonb)) pz
          WHERE (pz ->> 'debut')::timestamptz < g.horodatage
            AND (pz ->> 'fin')::timestamptz   > g.precedent)
 ORDER BY 1, g.horodatage;

\echo '=== Q7 — Écart avec les tracés connus (§ 4.4 ; points écartés exclus ; UTM 32 N) ==='
\echo '    À lancer AVANT que F6 n intègre ces collectes, ou contre la copie de Q0.'
WITH releves AS (
  SELECT s.id AS session_id, s.circuit_id, s.jour_tunis, s.engin_id,
         ST_Transform(ST_MakeLine(p.position ORDER BY p.rang), 32632) AS ligne,
         count(*) FILTER (WHERE NOT p.ecarte) AS points_gardes
    FROM :f7_sessions s
    JOIN terrain_points_trace p ON p.session_id = s.id AND NOT p.ecarte
   WHERE s.circuit_id IS NOT NULL
   GROUP BY s.id, s.circuit_id, s.jour_tunis, s.engin_id
  HAVING count(*) >= 2
), paires AS (
  SELECT r.*, c.nom AS circuit, ST_Transform(c.trace, 32632) AS connu
    FROM releves r
    JOIN circuits c ON c.id = r.circuit_id AND c.trace IS NOT NULL
)
SELECT jour_tunis, engin_id, circuit, left(session_id::text, 8) AS collecte, points_gardes,
       round(ST_Length(ligne))                     AS longueur_relevee_m,
       round(ST_Length(connu))                     AS longueur_connue_m,
       round(ST_HausdorffDistance(ligne, connu))   AS hausdorff_m,
       round(100 * ST_Length(ST_Intersection(ligne, ST_Buffer(connu, 25))) / nullif(ST_Length(ligne), 0)) AS releve_a_25m_pct,
       round(100 * ST_Length(ST_Intersection(connu, ST_Buffer(ligne, 25))) / nullif(ST_Length(connu), 0)) AS connu_couvert_25m_pct
  FROM paires
 ORDER BY jour_tunis, engin_id, circuit;

ROLLBACK;
