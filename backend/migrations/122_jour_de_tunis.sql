-- =============================================================================
-- 122 — Le jour de Tunis, jamais celui de la session (JC-018, règle 1.3 de CLAUDE.md)
--
-- La session PostgreSQL de SIIPI est en UTC : CURRENT_DATE y donne le jour de Greenwich. Entre
-- minuit et 1 h, heure de Tunis, c'était la veille — une pesée datée du jour refusée « dans
-- l'avenir », un contrôle, un passage, un pointage ou une pesée saisis sans date rangés la veille,
-- les publications, les horaires et les échéances d'entretien calculés sur la veille, et le
-- 1er janvier, un numéro de demande de l'année précédente. Le défaut est invisible sur un poste en
-- journée : c'est pourquoi la règle passe par app.jour_tunis() (migration 092), qui ne dépend pas
-- du fuseau de la session, plutôt que par un réglage du serveur.
--
-- Les fonctions ci-dessous sont reprises TELLES QU'EN VIGUEUR (dernières définitions des
-- migrations 026 à 096) ; seul le jour change. Aucune donnée n'est modifiée : une ligne déjà datée
-- de la veille ne peut pas être distinguée d'une saisie vraiment faite la veille, elle reste telle.
-- Une nouvelle date par défaut ou une nouvelle fonction prend app.jour_tunis() :
-- scripts/verifier-dates.mjs le vérifie pour les migrations à partir de celle-ci.
-- =============================================================================

-- Les valeurs par défaut : une ligne saisie sans date prend le jour de Tunis.
ALTER TABLE controles_terrain ALTER COLUMN date_controle SET DEFAULT app.jour_tunis();
ALTER TABLE declarations_passage ALTER COLUMN date_passage SET DEFAULT app.jour_tunis();
ALTER TABLE incidents ALTER COLUMN date_incident SET DEFAULT app.jour_tunis();
ALTER TABLE circuits ALTER COLUMN date_debut SET DEFAULT app.jour_tunis();
ALTER TABLE circuit_equipe ALTER COLUMN date_debut SET DEFAULT app.jour_tunis();
ALTER TABLE presences ALTER COLUMN jour SET DEFAULT app.jour_tunis();
ALTER TABLE pesees ALTER COLUMN date_pesee SET DEFAULT app.jour_tunis();
ALTER TABLE plans_entretien ALTER COLUMN reference_date SET DEFAULT app.jour_tunis();

-- Les fonctions, reprises telles qu'en vigueur ; seul le jour change.

CREATE OR REPLACE FUNCTION app.clore_affectations_agent_retire()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL THEN
    UPDATE circuit_equipe
       SET date_fin = app.jour_tunis()
     WHERE personnel_id = NEW.id AND date_fin IS NULL;
  END IF;
  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION app.confrontation_passages(p_commune text DEFAULT NULL::text, p_depuis date DEFAULT (app.jour_tunis() - 30), p_jusqua date DEFAULT app.jour_tunis())
 RETURNS TABLE(circuit_id uuid, circuit_nom text, commune_id text, prestataire_nom text, jour date, voyage smallint, voyages_attendus smallint, declaration text, constat text, incident text, situation text, mode_saisie text, position_source text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH circuits_vus AS (
    SELECT c.*, u.full_name AS prestataire_nom
      FROM circuits c
      LEFT JOIN users u ON u.id = c.prestataire_id
     WHERE c.deleted_at IS NULL
       AND c.actif
       AND (p_commune IS NULL OR c.commune_id = p_commune)
       AND (app.is_fnct()
            OR app.can_write_commune(c.commune_id)
            OR (c.prestataire_id = app.current_user_id()
                AND c.commune_id = ANY (app.mes_communes())))
  ),
  attendus AS (
    SELECT cv.id, cv.nom, cv.commune_id, cv.prestataire_nom,
           j.jour::date AS jour,
           v.voyage::smallint AS voyage,
           cv.voyages_par_jour
      FROM circuits_vus cv
      CROSS JOIN generate_series(
             GREATEST(p_depuis, cv.date_debut),
             LEAST(p_jusqua, COALESCE(cv.date_fin, p_jusqua)),
             interval '1 day') AS j(jour)
      CROSS JOIN generate_series(1, cv.voyages_par_jour) AS v(voyage)
     WHERE EXTRACT(ISODOW FROM j.jour)::smallint = ANY (cv.jours_passage)
  )
  SELECT
    a.id, a.nom, a.commune_id, a.prestataire_nom, a.jour, a.voyage, a.voyages_par_jour,
    d.statut, ct.etat, i.type,
    CASE
      WHEN d.statut IS NULL AND ct.etat IS NULL THEN 'silence'
      WHEN d.statut IS NULL                     THEN 'non_declare'
      WHEN ct.etat  IS NULL                     THEN 'non_controle'
      WHEN (d.statut = 'effectue'   AND ct.etat = 'fait')
        OR (d.statut = 'partiel'    AND ct.etat = 'partiel')
        OR (d.statut = 'impossible' AND ct.etat = 'non_fait') THEN 'concordant'
      ELSE 'divergent'
    END,
    d.mode_saisie, d.position_source
  FROM attendus a
  LEFT JOIN declarations_passage d
         ON d.circuit_id = a.id AND d.date_passage = a.jour
        AND d.voyage = a.voyage AND d.deleted_at IS NULL
  LEFT JOIN controles_terrain ct
         ON ct.circuit_id = a.id AND ct.date_controle = a.jour
        AND ct.voyage = a.voyage AND ct.deleted_at IS NULL
  LEFT JOIN LATERAL (
    SELECT x.type FROM incidents x
     WHERE x.circuit_id = a.id AND x.commune_id = a.commune_id AND x.date_incident = a.jour AND x.deleted_at IS NULL
     ORDER BY x.created_at LIMIT 1
  ) i ON true
  ORDER BY a.jour DESC, a.nom, a.voyage;
$function$
;

CREATE OR REPLACE FUNCTION app.controler_pesee()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_commune_circuit TEXT;
  v_commune_engin   TEXT;
  v_voyages         SMALLINT;
BEGIN
  IF NEW.circuit_id IS NOT NULL THEN
    SELECT c.commune_id, c.voyages_par_jour INTO v_commune_circuit, v_voyages
      FROM circuits c WHERE c.id = NEW.circuit_id;

    IF v_commune_circuit IS DISTINCT FROM NEW.commune_id THEN
      RAISE EXCEPTION 'PESEE_CIRCUIT_HORS_COMMUNE'
        USING ERRCODE = 'check_violation',
              HINT = 'Le circuit indiqué ne relève pas de cette commune.';
    END IF;

    -- Un circuit qui fait deux voyages par jour ne peut pas en produire un
    -- troisième. Si l'organisation a changé, c'est la fiche du circuit qu'il
    -- faut corriger — pas la pesée qu'il faut forcer.
    IF v_voyages IS NOT NULL AND NEW.voyage > v_voyages THEN
      RAISE EXCEPTION 'PESEE_VOYAGE_HORS_FICHE'
        USING ERRCODE = 'check_violation',
              DETAIL = format('La fiche du circuit annonce %s voyage(s) par jour ; pesée saisie pour le voyage %s.',
                              v_voyages, NEW.voyage),
              HINT = 'Corriger le voyage, ou mettre la fiche du circuit à jour.';
    END IF;
  END IF;

  IF NEW.vehicule_id IS NOT NULL THEN
    SELECT v.commune_id INTO v_commune_engin FROM vehicules v WHERE v.id = NEW.vehicule_id;
    IF v_commune_engin IS DISTINCT FROM NEW.commune_id THEN
      RAISE EXCEPTION 'PESEE_ENGIN_HORS_COMMUNE'
        USING ERRCODE = 'check_violation',
              HINT = 'L''engin indiqué ne relève pas de cette commune.';
    END IF;
  END IF;

  -- Une pesée datée de demain est une faute de frappe, pas une prévision.
  IF NEW.date_pesee > app.jour_tunis() THEN
    RAISE EXCEPTION 'PESEE_DANS_LE_FUTUR'
      USING ERRCODE = 'check_violation',
            HINT = 'Une pesée se constate, elle ne s''anticipe pas.';
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END $function$
;

CREATE OR REPLACE FUNCTION app.echeances_entretien(p_commune text)
 RETURNS TABLE(plan_id uuid, vehicule_id text, registration text, type_engin text, type text, libelle text, derniere_date date, dernier_km integer, km_actuel integer, km_releve_le date, echeance_date date, echeance_km integer, jours_restants integer, km_restants integer, statut text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH base AS (
    SELECT p.*, v.registration, v.type AS type_engin, v.kilometrage AS km_actuel, v.kilometrage_le,
           derniere.date_intervention, derniere.kilometrage AS km_intervention
      FROM plans_entretien p
      JOIN vehicules v ON v.id = p.vehicule_id AND v.deleted_at IS NULL AND v.etat <> 'reforme'
      LEFT JOIN LATERAL (
        SELECT i.date_intervention, i.kilometrage
          FROM interventions_maintenance i
         WHERE i.vehicule_id = p.vehicule_id
           AND i.type = p.type
           AND i.deleted_at IS NULL
           AND i.date_intervention >= p.reference_date
         ORDER BY i.date_intervention DESC, i.kilometrage DESC NULLS LAST
         LIMIT 1
      ) derniere ON true
     WHERE p.deleted_at IS NULL AND p.commune_id = p_commune
  ),
  calcul AS (
    SELECT b.*,
           COALESCE(b.date_intervention, b.reference_date) AS d_date,
           -- Une intervention saisie SANS kilométrage rend l'échéance au
           -- kilomètre inconnue (l'écran le dit) : repartir de l'ancienne
           -- référence la ferait tomber trop tôt, à partir d'un point faux.
           CASE WHEN b.date_intervention IS NULL THEN b.reference_km ELSE b.km_intervention END AS d_km
      FROM base b
  ),
  echeance AS (
    SELECT c.*,
           CASE WHEN c.intervalle_jours IS NOT NULL THEN c.d_date + c.intervalle_jours END AS e_date,
           CASE WHEN c.intervalle_km IS NOT NULL AND c.d_km IS NOT NULL THEN c.d_km + c.intervalle_km END AS e_km
      FROM calcul c
  ),
  statut AS (
    SELECT e.*,
           CASE
             WHEN (e.e_date IS NOT NULL AND e.e_date < app.jour_tunis())
               OR (e.e_km IS NOT NULL AND e.km_actuel IS NOT NULL AND e.km_actuel > e.e_km)
               THEN 'en_retard'
             WHEN (e.e_date IS NOT NULL AND e.e_date - app.jour_tunis() <= e.seuil_alerte_jours)
               OR (e.e_km IS NOT NULL AND e.km_actuel IS NOT NULL AND e.e_km - e.km_actuel <= e.seuil_alerte_km)
               THEN 'a_prevoir'
             -- Un plan au kilomètre qu'on ne peut pas évaluer — aucun relevé de
             -- compteur, ou dernière intervention saisie sans kilométrage — ne
             -- se dit pas « à jour » : ce serait rassurer sans rien savoir.
             WHEN e.intervalle_km IS NOT NULL AND (e.e_km IS NULL OR e.km_actuel IS NULL)
               THEN 'a_verifier'
             ELSE 'a_jour'
           END AS s
      FROM echeance e
  )
  SELECT e.id, e.vehicule_id, e.registration, e.type_engin, e.type, e.libelle,
         e.d_date, e.d_km, e.km_actuel, e.kilometrage_le,
         e.e_date, e.e_km,
         (e.e_date - app.jour_tunis())::integer,
         CASE WHEN e.e_km IS NOT NULL AND e.km_actuel IS NOT NULL THEN e.e_km - e.km_actuel END,
         e.s
    FROM statut e
   ORDER BY array_position(ARRAY['en_retard', 'a_prevoir', 'a_verifier', 'a_jour'], e.s),
            e.e_date NULLS LAST, e.registration
$function$
;

CREATE OR REPLACE FUNCTION app.equipes_du_jour(p_commune text, p_jour date DEFAULT app.jour_tunis())
 RETURNS TABLE(circuit_id uuid, circuit text, taille_prevue smallint, affectes bigint, presents bigint, absents bigint, chauffeur boolean, membres jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT c.id, c.nom, c.taille_equipe,
         count(ce.id),
         count(*) FILTER (WHERE pr.present),
         count(*) FILTER (WHERE pr.id IS NOT NULL AND NOT pr.present),
         bool_or(ce.role = 'chauffeur'),
         -- coalesce : un circuit sans personne rend un tableau vide, jamais
         -- NULL. Côté écran, « rien » et « pas encore chargé » ne doivent pas
         -- se ressembler.
         coalesce(
           jsonb_agg(
             jsonb_build_object(
               'affectation_id', ce.id,
               'personnel_id',   p.id,
               'nom_complet',    p.nom_complet,
               'matricule',      p.matricule,
               'fonction',       p.fonction,
               'role',           ce.role,
               'depuis',         ce.date_debut,
               -- true / false / null : pointé présent, pointé absent, ou pas
               -- encore pointé. Les trois états sont distincts et l'écran du
               -- matin repose entièrement sur cette distinction.
               'present',        pr.present
             )
             ORDER BY CASE ce.role WHEN 'chef_equipe' THEN 0
                                   WHEN 'chauffeur'   THEN 1
                                   ELSE 2 END, p.nom_complet
           ) FILTER (WHERE ce.id IS NOT NULL),
           '[]'::jsonb
         )
    FROM circuits c
    LEFT JOIN circuit_equipe ce
           ON ce.circuit_id = c.id
          AND ce.date_debut <= p_jour
          AND (ce.date_fin IS NULL OR ce.date_fin >= p_jour)
    LEFT JOIN personnel p
           ON p.id = ce.personnel_id AND p.deleted_at IS NULL
    LEFT JOIN presences pr
           ON pr.personnel_id = ce.personnel_id AND pr.jour = p_jour
   WHERE c.commune_id = p_commune AND c.deleted_at IS NULL AND c.actif
     AND c.date_debut <= p_jour
     AND (c.date_fin IS NULL OR c.date_fin >= p_jour)
   GROUP BY c.id, c.nom, c.taille_equipe
   ORDER BY c.nom
$function$
;

CREATE OR REPLACE FUNCTION app.etat_du_parc(p_commune text DEFAULT NULL::text)
 RETURNS TABLE(commune_id text, total bigint, en_service bigint, en_panne bigint, a_reformer bigint, reforme bigint, remorques bigint, taux_disponibilite double precision, age_moyen_annees double precision, valeur_parc_tnd numeric, immobilises_sans_motif bigint, inventaire_le date)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT v.commune_id,
         count(*)::bigint,
         count(*) FILTER (WHERE v.etat = 'en_service')::bigint,
         count(*) FILTER (WHERE v.etat = 'en_panne')::bigint,
         count(*) FILTER (WHERE v.etat = 'a_reformer')::bigint,
         count(*) FILTER (WHERE v.etat = 'reforme')::bigint,
         count(*) FILTER (WHERE v.categorie = 'remorque')::bigint,
         CASE WHEN count(*) FILTER (WHERE v.categorie IS DISTINCT FROM 'remorque'
                                      AND v.etat <> 'reforme') = 0 THEN NULL
              ELSE round(
                (count(*) FILTER (WHERE v.etat = 'en_service'
                                    AND v.categorie IS DISTINCT FROM 'remorque')::numeric
                 / count(*) FILTER (WHERE v.categorie IS DISTINCT FROM 'remorque'
                                      AND v.etat <> 'reforme')) * 100, 1)::double precision END,
         round(avg(EXTRACT(year FROM age(app.jour_tunis(), v.date_premiere_circulation)))
               FILTER (WHERE v.date_premiere_circulation IS NOT NULL), 1)::double precision,
         sum(v.valeur_achat_tnd),
         -- Un engin immobilisé dont personne n'a écrit pourquoi est un engin
         -- que personne ne réparera : le compter, c'est rendre l'oubli visible.
         count(*) FILTER (WHERE v.etat IN ('en_panne', 'a_reformer')
                            AND (v.motif_immobilisation IS NULL
                                 OR btrim(v.motif_immobilisation) = ''))::bigint,
         -- Date du dernier inventaire connu. Un état du parc qu'on lit sans
         -- savoir de quand il date se prend pour l'état d'aujourd'hui, et l'on
         -- décide sur des pannes réparées depuis six mois.
         max(v.inventaire_le)
    FROM vehicules v
   WHERE v.deleted_at IS NULL
     AND (p_commune IS NULL OR v.commune_id = p_commune)
     AND (app.is_fnct() OR app.can_read_commune(v.commune_id))
   GROUP BY v.commune_id
$function$
;

CREATE OR REPLACE FUNCTION app.horaires_citoyen(p_jours integer DEFAULT 14)
 RETURNS TABLE(circuit_id uuid, circuit_nom text, type_dechet text, jours_passage smallint[], precision_source text, prochain_passage date, annonce_type text, annonce_message text, annonce_message_ar text, annonce_date date)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_citizen uuid;
  v_commune text;
  v_zone    uuid;
  v_precision text;
BEGIN
  v_citizen := app.my_citizen_id();
  IF v_citizen IS NULL THEN
    RETURN;
  END IF;

  SELECT c.commune_id, c.zone_id INTO v_commune, v_zone
    FROM citoyens c WHERE c.id = v_citizen;

  IF v_commune IS NULL THEN
    RETURN;  -- adresse non renseignée : le front doit la demander
  END IF;

  -- La zone ne compte que si des circuits y sont réellement rattachés :
  -- une zone dessinée mais non affectée renverrait une liste vide, et le
  -- citoyen conclurait qu'on ne passe jamais chez lui.
  IF v_zone IS NOT NULL AND EXISTS (
       SELECT 1 FROM circuits ci
        WHERE ci.zone_id = v_zone AND ci.actif AND ci.deleted_at IS NULL) THEN
    v_precision := 'zone';
  ELSE
    v_precision := 'commune';
    v_zone := NULL;
  END IF;

  RETURN QUERY
  WITH circuits_desservants AS (
    SELECT ci.id, ci.nom, ci.type_dechet, ci.jours_passage,
           ci.date_debut, ci.date_fin
      FROM circuits ci
     WHERE ci.commune_id = v_commune
       AND ci.actif
       AND ci.deleted_at IS NULL
       AND (v_zone IS NULL OR ci.zone_id = v_zone)
       -- Periode de service : un circuit qui ne demarre que le mois prochain,
       -- ou deja cloture, ne figure pas au calendrier d'un riverain.
       AND ci.date_debut <= app.jour_tunis() + p_jours
       AND (ci.date_fin IS NULL OR ci.date_fin >= app.jour_tunis())
  ),
  -- Jours calendaires à venir où chaque circuit est prévu. EXTRACT(isodow)
  -- rend 1 pour lundi et 7 pour dimanche, exactement la convention retenue
  -- pour circuits.jours_passage (migration 019).
  passages_prevus AS (
    SELECT cd.id,
           j::date AS jour
      FROM circuits_desservants cd
      CROSS JOIN generate_series(
             GREATEST(app.jour_tunis(), cd.date_debut),
             LEAST(app.jour_tunis() + p_jours, COALESCE(cd.date_fin, app.jour_tunis() + p_jours)),
             INTERVAL '1 day') AS j
     WHERE EXTRACT(isodow FROM j)::smallint = ANY (cd.jours_passage)
  ),
  -- Une suppression annoncée retire le passage du calendrier : sinon le
  -- citoyen lirait « demain » alors que la commune a justement annoncé
  -- l'inverse, et l'annonce servirait à rien.
  passages_effectifs AS (
    SELECT pp.id, pp.jour
      FROM passages_prevus pp
     WHERE NOT EXISTS (
       SELECT 1 FROM annonces_collecte a
        WHERE a.commune_id = v_commune
          AND a.deleted_at IS NULL AND a.publiee
          AND a.type IN ('suppression', 'report')
          AND (a.circuit_id IS NULL OR a.circuit_id = pp.id)
          AND pp.jour BETWEEN a.date_debut AND a.date_fin)
    UNION
    -- Un report crée un passage à sa nouvelle date.
    SELECT cd.id, a.date_report
      FROM circuits_desservants cd
      JOIN annonces_collecte a
        ON a.commune_id = v_commune
       AND a.deleted_at IS NULL AND a.publiee
       AND a.type IN ('report', 'ajout')
       AND (a.circuit_id IS NULL OR a.circuit_id = cd.id)
     WHERE a.date_report IS NOT NULL
       AND a.date_report >= app.jour_tunis()
       AND a.date_report >= cd.date_debut
       AND (cd.date_fin IS NULL OR a.date_report <= cd.date_fin)
  )
  SELECT cd.id,
         cd.nom,
         cd.type_dechet,
         cd.jours_passage,
         v_precision,
         (SELECT min(pe.jour) FROM passages_effectifs pe WHERE pe.id = cd.id),
         a.type,
         a.message_fr,
         a.message_ar,
         a.date_debut
    FROM circuits_desservants cd
    LEFT JOIN LATERAL (
      SELECT an.type, an.message_fr, an.message_ar, an.date_debut
        FROM annonces_collecte an
       WHERE an.commune_id = v_commune
         AND an.deleted_at IS NULL AND an.publiee
         AND (an.circuit_id IS NULL OR an.circuit_id = cd.id)
         AND an.date_fin >= app.jour_tunis()
       ORDER BY an.date_debut
       LIMIT 1
    ) a ON true
   ORDER BY cd.nom;
END;
$function$
;

CREATE OR REPLACE FUNCTION app.incoherences_communication(p_commune text)
 RETURNS TABLE(gravite text, domaine text, sujet text, sujet_id text, constat text, quoi_faire text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1. Une publication en ligne qui ne touche personne.
  SELECT 'bloquant', 'communication', p.titre_fr, p.id::text,
         'Publiée, mais son périmètre ne contient aucun citoyen inscrit.',
         'Élargir le périmètre, ou vérifier que les citoyens de ce secteur ont renseigné leur adresse.'
    FROM publications p
    CROSS JOIN LATERAL app.destinataires_publication(p.id) d
   WHERE p.commune_id = p_commune AND p.deleted_at IS NULL
     AND p.statut = 'publiee' AND NOT p.est_exemple
     AND d.joignables = 0

  UNION ALL

  -- 2. Beaucoup d'inscrits sans adresse : le ciblage géographique est aveugle
  --    pour eux, quoi qu'on fasse.
  SELECT 'avertissement', 'communication', 'Adresses citoyennes', p_commune,
         format('%s citoyen(s) inscrit(s) sur %s n''ont pas d''adresse : aucun ciblage par secteur ne les atteint.',
                count(*) FILTER (WHERE c.zone_id IS NULL AND c.position IS NULL),
                count(*)),
         'Inviter les citoyens à renseigner leur adresse, ou publier vers la commune entière.'
    FROM citoyens c
   WHERE c.commune_id = p_commune AND c.deleted_at IS NULL
  HAVING count(*) > 0
     AND count(*) FILTER (WHERE c.zone_id IS NULL AND c.position IS NULL) * 4 > count(*)

  UNION ALL

  -- 3. Un sondage clos que personne n'a dépouillé — sans réponse aucune.
  SELECT 'information', 'communication', p.titre_fr, p.id::text,
         'Sondage terminé sans aucune réponse.',
         'Vérifier le périmètre retenu et la période : un sondage sans réponse n''informe sur rien.'
    FROM publications p
   WHERE p.commune_id = p_commune AND p.deleted_at IS NULL
     AND p.type = 'sondage' AND NOT p.est_exemple
     AND (p.statut = 'close' OR (p.date_fin IS NOT NULL AND p.date_fin < app.jour_tunis()))
     AND NOT EXISTS (SELECT 1 FROM sondage_reponses r WHERE r.publication_id = p.id)

  ORDER BY 1, 3
$function$
;

CREATE OR REPLACE FUNCTION app.incoherences_pesees(p_commune text)
 RETURNS TABLE(gravite text, domaine text, sujet text, sujet_id text, constat text, quoi_faire text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1. Un tonnage au-dessus de ce que l'engin peut porter.
  SELECT 'bloquant', 'pesees',
         format('%s — %s', to_char(p.date_pesee, 'DD/MM/YYYY'), v.registration),
         p.id::text,
         format('%s kg pesés sur un engin de %s t de charge utile.',
                trim(to_char(p.poids_net_kg, '999999')), v.charge_utile_t),
         'Vérifier la saisie : une décimale déplacée donne ce résultat. S''il s''agit d''une surcharge réelle, elle engage la commune.'
    FROM pesees p
    JOIN vehicules v ON v.id = p.vehicule_id
   WHERE p.commune_id = p_commune AND p.deleted_at IS NULL
     AND v.charge_utile_t IS NOT NULL AND v.charge_utile_t > 0
     AND p.poids_net_kg > v.charge_utile_t * 1000

  UNION ALL

  -- 2. Une pesée un jour où le circuit n'est pas censé passer.
  --    Avertissement et non blocage : les rattrapages après jour férié
  --    existent, et ils sont légitimes.
  SELECT 'avertissement', 'pesees',
         format('%s — %s', to_char(p.date_pesee, 'DD/MM/YYYY'), c.nom),
         p.id::text,
         'Pesée un jour où ce circuit n''est pas programmé.',
         'Rattrapage ? Alors le noter en observation. Sinon, corriger la date ou les jours de passage du circuit.'
    FROM pesees p
    JOIN circuits c ON c.id = p.circuit_id
   WHERE p.commune_id = p_commune AND p.deleted_at IS NULL
     AND c.deleted_at IS NULL
     AND cardinality(c.jours_passage) > 0
     AND NOT (EXTRACT(isodow FROM p.date_pesee)::smallint = ANY (c.jours_passage))
     AND (p.observation IS NULL OR btrim(p.observation) = '')

  UNION ALL

  -- 3. Une pesée attribuée à un engin que l'inventaire dit immobilisé.
  SELECT 'avertissement', 'pesees',
         format('%s — %s', to_char(p.date_pesee, 'DD/MM/YYYY'), v.registration),
         p.id::text,
         format('Engin déclaré %s à l''inventaire%s.',
                CASE v.etat WHEN 'en_panne' THEN 'en panne'
                            WHEN 'a_reformer' THEN 'en panne, à réformer'
                            ELSE 'réformé' END,
                CASE WHEN v.etat_depuis IS NOT NULL
                     THEN ' depuis le ' || to_char(v.etat_depuis, 'DD/MM/YYYY')
                     ELSE '' END),
         'Soit l''engin est reparti et l''inventaire n''a pas suivi, soit la pesée porte sur un autre engin.'
    FROM pesees p
    JOIN vehicules v ON v.id = p.vehicule_id
   WHERE p.commune_id = p_commune AND p.deleted_at IS NULL
     AND v.deleted_at IS NULL AND v.etat <> 'en_service'
     AND (v.etat_depuis IS NULL OR p.date_pesee >= v.etat_depuis)

  UNION ALL

  -- 4. Une immatriculation écrite à la main qui ne correspond à aucun engin.
  --    Même comparaison indifférente à la ponctuation qu'en migration 033 :
  --    trois services écrivent la même plaque de trois façons.
  SELECT 'information', 'pesees',
         format('%s — %s', to_char(p.date_pesee, 'DD/MM/YYYY'), p.vehicule_immat),
         p.id::text,
         'Immatriculation saisie à la main, introuvable au parc.',
         'Engin loué ou d''un prestataire ? Alors c''est normal. Sinon, l''inscrire à l''inventaire.'
    FROM pesees p
   WHERE p.commune_id = p_commune AND p.deleted_at IS NULL
     AND p.vehicule_id IS NULL
     AND p.vehicule_immat IS NOT NULL AND btrim(p.vehicule_immat) <> ''
     AND NOT EXISTS (
       SELECT 1 FROM vehicules v
        WHERE v.commune_id = p_commune AND v.deleted_at IS NULL
          AND regexp_replace(v.registration, '\D', '', 'g')
              = regexp_replace(p.vehicule_immat, '\D', '', 'g'))

  UNION ALL

  -- 5. Un circuit qui tourne et dont aucun tonnage n'est jamais enregistré.
  --    C'est le trou le plus coûteux du registre : sans lui, le tonnage
  --    communal est faux et personne ne voit de quel côté.
  SELECT 'avertissement', 'pesees', c.nom, c.id::text,
         'Circuit actif, aucune pesée enregistrée depuis trente jours.',
         'Saisir les pesées de ce circuit, ou indiquer qu''il ne passe pas au pont-bascule.'
    FROM circuits c
   WHERE c.commune_id = p_commune AND c.deleted_at IS NULL AND c.actif
     AND c.date_debut <= app.jour_tunis() - 30
     AND (c.date_fin IS NULL OR c.date_fin >= app.jour_tunis())
     AND NOT EXISTS (
       SELECT 1 FROM pesees p
        WHERE p.circuit_id = c.id AND p.deleted_at IS NULL
          AND p.date_pesee >= app.jour_tunis() - 30)

  ORDER BY 1, 3
$function$
;

CREATE OR REPLACE FUNCTION app.numero_demande()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  IF NEW.numero IS NULL OR NEW.numero = '' THEN
    NEW.numero := 'ENL-' || to_char(app.jour_tunis(), 'YYYY') || '-' ||
                  lpad((floor(random() * 90000) + 10000)::int::text, 5, '0');
  END IF;
  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION app.performance_prestataires(p_commune text DEFAULT NULL::text, p_depuis date DEFAULT (app.jour_tunis() - 30), p_jusqua date DEFAULT app.jour_tunis())
 RETURNS TABLE(prestataire_id uuid, prestataire_nom text, commune_id text, circuits bigint, passages_attendus bigint, controles_saisis bigint, controles_fait bigint, controles_partiel bigint, controles_non_fait bigint, taux_realisation double precision, taux_couverture double precision, reclamations_transferees bigint, reclamations_traitees bigint, delai_moyen_heures double precision)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH circuits_vus AS (
    SELECT c.*
      FROM circuits c
     WHERE c.deleted_at IS NULL
       AND c.actif
       AND c.prestataire_id IS NOT NULL
       AND (p_commune IS NULL OR c.commune_id = p_commune)
       AND (app.is_fnct()
            OR app.can_write_commune(c.commune_id)
            OR (c.prestataire_id = app.current_user_id()
                AND c.commune_id = ANY (app.mes_communes())))
  ),
  attendus AS (
    SELECT cv.id AS circuit_id,
           count(*) * cv.voyages_par_jour AS passages
      FROM circuits_vus cv
      CROSS JOIN generate_series(
             GREATEST(p_depuis, cv.date_debut),
             LEAST(p_jusqua, COALESCE(cv.date_fin, p_jusqua)),
             interval '1 day') AS j(jour)
     WHERE EXTRACT(ISODOW FROM j.jour)::smallint = ANY (cv.jours_passage)
     GROUP BY cv.id, cv.voyages_par_jour
  ),
  constats AS (
    SELECT ct.circuit_id,
           count(*)                                        AS saisis,
           count(*) FILTER (WHERE ct.etat = 'fait')        AS fait,
           count(*) FILTER (WHERE ct.etat = 'partiel')     AS partiel,
           count(*) FILTER (WHERE ct.etat = 'non_fait')    AS non_fait
      FROM controles_terrain ct
     WHERE ct.deleted_at IS NULL
       AND ct.date_controle BETWEEN p_depuis AND p_jusqua
     GROUP BY ct.circuit_id
  ),
  reclamations AS (
    SELECT t.assigned_prestataire_id AS prestataire,
           t.commune_id,
           count(*)                                          AS transferees,
           count(*) FILTER (WHERE t.status = 'resolu')        AS traitees,
           avg(EXTRACT(EPOCH FROM (t.resolved_at - t.accepted_at)) / 3600.0)
             FILTER (WHERE t.resolved_at IS NOT NULL)         AS delai_h
      FROM tickets t
     WHERE t.deleted_at IS NULL
       AND t.assigned_prestataire_id IS NOT NULL
       AND t.created_at::date BETWEEN p_depuis AND p_jusqua
     GROUP BY t.assigned_prestataire_id, t.commune_id
  )
  SELECT
    cv.prestataire_id,
    u.full_name,
    cv.commune_id,
    count(DISTINCT cv.id)::bigint,
    COALESCE(sum(a.passages), 0)::bigint,
    COALESCE(sum(co.saisis), 0)::bigint,
    COALESCE(sum(co.fait), 0)::bigint,
    COALESCE(sum(co.partiel), 0)::bigint,
    COALESCE(sum(co.non_fait), 0)::bigint,
    CASE WHEN COALESCE(sum(co.saisis), 0) = 0 THEN NULL
         ELSE round(((COALESCE(sum(co.fait), 0) + 0.5 * COALESCE(sum(co.partiel), 0))
                     / sum(co.saisis)::numeric) * 100, 1)::double precision END,
    CASE WHEN COALESCE(sum(a.passages), 0) = 0 THEN NULL
         ELSE round((LEAST(COALESCE(sum(co.saisis), 0), sum(a.passages))
                     / sum(a.passages)::numeric) * 100, 1)::double precision END,
    COALESCE(max(r.transferees), 0)::bigint,
    COALESCE(max(r.traitees), 0)::bigint,
    round(max(r.delai_h)::numeric, 1)::double precision
  FROM circuits_vus cv
  JOIN users u          ON u.id = cv.prestataire_id
  LEFT JOIN attendus a  ON a.circuit_id = cv.id
  LEFT JOIN constats co ON co.circuit_id = cv.id
  LEFT JOIN reclamations r ON r.prestataire = cv.prestataire_id AND r.commune_id = cv.commune_id
  GROUP BY cv.prestataire_id, u.full_name, cv.commune_id
  ORDER BY u.full_name;
$function$
;

CREATE OR REPLACE FUNCTION app.pesees_attendues(p_commune text, p_jour date DEFAULT app.jour_tunis())
 RETURNS TABLE(circuit_id uuid, circuit text, voyage smallint, type_dechet text, vehicule_id text, vehicule_immat text, pesee_id uuid, poids_net_kg numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT c.id, c.nom, v.voyage::smallint, c.type_dechet,
         c.vehicule_id, COALESCE(vh.registration, c.vehicule_immat),
         p.id, p.poids_net_kg
    FROM circuits c
    CROSS JOIN LATERAL generate_series(1, GREATEST(COALESCE(c.voyages_par_jour, 1), 1)) AS v(voyage)
    LEFT JOIN vehicules vh ON vh.id = c.vehicule_id
    LEFT JOIN pesees p ON p.circuit_id = c.id
                      AND p.date_pesee = p_jour
                      AND p.voyage = v.voyage
                      AND p.deleted_at IS NULL
   WHERE c.commune_id = p_commune
     AND c.deleted_at IS NULL AND c.actif
     AND c.prestataire_id IS NULL
     AND c.date_debut <= p_jour
     AND (c.date_fin IS NULL OR c.date_fin >= p_jour)
     AND EXTRACT(isodow FROM p_jour)::smallint = ANY (c.jours_passage)
   ORDER BY c.nom, v.voyage
$function$
;

CREATE OR REPLACE FUNCTION app.publications_citoyen(p_type text DEFAULT NULL::text)
 RETURNS TABLE(id uuid, type text, titre_fr text, titre_ar text, contenu_fr text, contenu_ar text, date_debut date, date_fin date, projet_etat text, publiee_le timestamp with time zone, a_repondu boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p.id, p.type, p.titre_fr, p.titre_ar, p.contenu_fr, p.contenu_ar,
         p.date_debut, p.date_fin, p.projet_etat, p.publiee_le,
         EXISTS (SELECT 1 FROM sondage_reponses r
                  WHERE r.publication_id = p.id AND r.citoyen_id = app.my_citizen_id())
    FROM publications p
    JOIN citoyens c ON c.id = app.my_citizen_id()
   WHERE p.commune_id = c.commune_id
     AND p.deleted_at IS NULL
     AND p.statut = 'publiee'
     AND NOT p.est_exemple
     AND (p_type IS NULL OR p.type = p_type)
     AND (p.type <> 'projet' OR p.visible_citoyen)
     AND (p.date_debut IS NULL OR p.date_debut <= app.jour_tunis())
     AND (p.date_fin   IS NULL OR p.date_fin   >= app.jour_tunis())
     AND CASE p.perimetre_type
           WHEN 'commune'  THEN true
           WHEN 'zones'    THEN c.zone_id = ANY (p.zone_ids)
           WHEN 'circuits' THEN c.zone_id IN (SELECT ci.zone_id FROM circuits ci
                                               WHERE ci.id = ANY (p.circuit_ids)
                                                 AND ci.zone_id IS NOT NULL)
           WHEN 'polygone' THEN c.position IS NOT NULL
                                AND ST_Contains(p.perimetre, c.position)
           ELSE false
         END
     AND (p.cible_types IS NULL OR c.type_foyer IS NULL OR c.type_foyer = ANY (p.cible_types))
   ORDER BY p.publiee_le DESC NULLS LAST
$function$
;

CREATE OR REPLACE FUNCTION app.tonnages_commune(p_commune text, p_depuis date DEFAULT (app.jour_tunis() - 30), p_jusqua date DEFAULT app.jour_tunis())
 RETURNS TABLE(circuit_id uuid, circuit text, type_dechet text, pesees bigint, tonnage_t numeric, moyenne_t numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p.circuit_id,
         COALESCE(c.nom, 'Hors circuit'),
         p.type_dechet,
         count(*),
         round(sum(p.poids_net_kg) / 1000.0, 3),
         round(avg(p.poids_net_kg) / 1000.0, 3)
    FROM pesees p
    LEFT JOIN circuits c ON c.id = p.circuit_id
   WHERE p.commune_id = p_commune
     AND p.deleted_at IS NULL
     AND p.date_pesee BETWEEN p_depuis AND p_jusqua
   GROUP BY p.circuit_id, c.nom, p.type_dechet
   ORDER BY 5 DESC
$function$
;
