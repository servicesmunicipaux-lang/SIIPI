-- =============================================================================
-- 118 — Jalon F : l'engin DÉCRIT (décision de Karim Larguech du 30/11/2026).
-- docs/specs_metier/DECISIONS_2026-11-12.md § 3, point ouvert 1 (tranché le
-- 30/11/2026) ; DEFINITION_FORMULAIRE.md § 5.1 ; API_TERRAIN.md §§ 2.2 et 2.5.
-- =============================================================================
--
-- Dans la branche « Collecte depuis le terrain » du formulaire de la FNCT,
-- l'application n'affiche aucune liste d'engin : l'agent choisit le TYPE d'engin
-- et saisit les CHIFFRES du matricule, et le trajet part. L'engin est alors
-- DÉCRIT : la collecte est acceptée sans engin désigné (engin_id NULL,
-- engin_propose vrai), et la description entre dans la zone de dépôt comme un
-- élément proposé de nature « engin », qui porte le type et les chiffres.
--
-- SIIPI PROPOSE, LA COMMUNE DÉCIDE. Dans « Relevés de terrain » (F6), SIIPI
-- montre les engins de la commune dont l'immatriculation se termine par ces
-- chiffres (app.engins_candidats_decrits) : tous, quand il y en a plusieurs,
-- aucun choisi ; le type n'en écarte aucun, il est dit (concorde, diffère,
-- inconnu). Le directeur rapproche l'élément d'un engin (celui qu'on lui montre
-- ou un autre) ou le rejette, par app.releve_decider_element (migration 115),
-- inchangée : rien n'est rattaché d'office.

-- ---------------------------------------------------------------------------
-- 1. La description, sur l'élément proposé
-- ---------------------------------------------------------------------------
ALTER TABLE terrain_elements_proposes ADD COLUMN IF NOT EXISTS engin_type_decrit TEXT;
ALTER TABLE terrain_elements_proposes ADD COLUMN IF NOT EXISTS engin_matricule_decrit TEXT;
ALTER TABLE terrain_elements_proposes DROP CONSTRAINT IF EXISTS terrain_elements_proposes_engin_decrit;
ALTER TABLE terrain_elements_proposes ADD CONSTRAINT terrain_elements_proposes_engin_decrit CHECK (
  (engin_type_decrit IS NULL AND engin_matricule_decrit IS NULL)
  -- Les deux, ou rien : sans IS NOT NULL, un type seul passerait (une
  -- comparaison à NULL n'est pas fausse pour une contrainte CHECK).
  OR (nature = 'engin' AND liste_siipi = 'siipi_engins' AND instance_id IS NULL
      AND engin_type_decrit IS NOT NULL AND engin_matricule_decrit IS NOT NULL
      AND length(btrim(engin_type_decrit)) BETWEEN 1 AND 200
      AND engin_matricule_decrit ~ '^[0-9]{1,12}$'));
COMMENT ON COLUMN terrain_elements_proposes.engin_type_decrit IS
  'Engin décrit (décision du 30/11/2026) : le type choisi par l''agent, tel que le formulaire le nomme (benne, tracteur, OTHER…). NULL pour un élément saisi après « autre » ou un identifiant inconnu. Le type n''écarte aucun candidat : il est montré à côté (app.engins_candidats_decrits).';
COMMENT ON COLUMN terrain_elements_proposes.engin_matricule_decrit IS
  'Engin décrit : les chiffres du matricule saisis par l''agent (chiffres latins, 1 à 12 ; les chiffres arabes orientaux sont ramenés par l''API). SIIPI propose les engins de la commune dont l''immatriculation se termine par ces chiffres ; la commune rapproche ou rejette (F6), jamais d''office.';
COMMENT ON COLUMN terrain_sessions.engin_id IS
  'L''engin désigné dans la liste siipi_engins (réponse d''une question qui la sert) ; NULL s''il est proposé (« autre », ou décrit par son type et les chiffres de son matricule — décision du 30/11/2026 —, terrain_elements_proposes) ou s''il n''est pas de la commune (avis). Jamais posé d''office depuis une description.';

-- ---------------------------------------------------------------------------
-- 2. La catégorie du formulaire de la FNCT, en un seul endroit
-- ---------------------------------------------------------------------------
-- Écrite en clair à la migration 118 dans app.terrain_liste ; les candidats d'un
-- engin décrit la comparent au type choisi. Une seule définition, pour que la
-- liste servie et la proposition ne divergent jamais.
CREATE OR REPLACE FUNCTION app.type_formulaire_engin(p_type text) RETURNS text
  LANGUAGE sql IMMUTABLE PARALLEL SAFE AS
$$
  SELECT CASE
    WHEN p_type IN ('benne_tasseuse', 'camion', 'camion_ampliroll', 'camion_remorque') THEN 'benne'
    WHEN p_type IN ('tracteur', 'tracteur_remorque') THEN 'tracteur'
  END
$$;
GRANT EXECUTE ON FUNCTION app.type_formulaire_engin(text) TO siipi_app;
COMMENT ON FUNCTION app.type_formulaire_engin(text) IS
  'La catégorie du formulaire de la FNCT (benne, tracteur) d''un type d''engin de SIIPI, sinon NULL : un engin qu''elle ne range ni en benne ni en tracteur se désigne par « Autre ». Servie dans siipi_engins.type_formulaire (migration 118), comparée au type d''un engin décrit (migration 119).';

CREATE OR REPLACE FUNCTION app.terrain_liste(p_nom text)
  RETURNS TABLE (version text, lignes jsonb)
  LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  v_commune text := app.terrain_commune();
  v_lignes  jsonb;
BEGIN
  IF v_commune IS NULL THEN
    RETURN;
  END IF;
  IF p_nom = 'siipi_personnel' THEN
    RAISE EXCEPTION 'LISTE_NON_SERVIE: la liste siipi_personnel n''est pas servie : décision en attente (DECISIONS_2026-11-12.md § 3, point ouvert 2). Aucun nom d''agent ne part vers un téléphone.'
      USING ERRCODE = 'P0001';
  END IF;
  IF p_nom = 'siipi_engins' THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'name', v.id,
             'label', v.registration || coalesce(' — ' || ce.libelle_fr, ''),
             'immatriculation', v.registration,
             'type', v.type,
             'type_formulaire', app.type_formulaire_engin(v.type),
             'classe_collecte', v.classe_collecte,
             'capacite_m3', trim_scale(v.capacity_m3)::text)
           ORDER BY v.registration, v.id), '[]'::jsonb)
      INTO v_lignes
      FROM vehicules v
      LEFT JOIN classes_engins ce ON ce.code = v.classe_collecte
     WHERE v.commune_id = v_commune AND v.deleted_at IS NULL AND v.etat = 'en_service';
  ELSIF p_nom = 'siipi_circuits' THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'name', c.id::text,
             'label', c.nom || coalesce(' (' || nullif(c.code, '') || ')', ''),
             'code', c.code,
             'mode_collecte', c.mode_collecte,
             'poste', c.poste,
             'voyages_par_jour', c.voyages_par_jour::text,
             'vehicule_id', c.vehicule_id)
           ORDER BY c.nom, c.id), '[]'::jsonb)
      INTO v_lignes
      FROM circuits c
     WHERE c.commune_id = v_commune AND c.deleted_at IS NULL AND c.actif
       AND (c.date_debut IS NULL OR c.date_debut <= app.jour_tunis())
       AND (c.date_fin IS NULL OR c.date_fin >= app.jour_tunis());
  ELSIF p_nom = 'siipi_points' THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'name', p.id::text,
             'label', coalesce(nullif(p.nom, ''), p.type || ' ' || p.ordre),
             'circuit_id', p.circuit_id::text,
             'voyage', p.voyage::text,
             'ordre', p.ordre::text,
             'type', p.type,
             'lat', round(ST_Y(p.geom)::numeric, 6)::text,
             'lng', round(ST_X(p.geom)::numeric, 6)::text)
           ORDER BY p.circuit_id, p.voyage, p.ordre, p.id), '[]'::jsonb)
      INTO v_lignes
      FROM points_collecte p
      JOIN circuits c ON c.id = p.circuit_id AND c.deleted_at IS NULL AND c.actif
                     AND (c.date_debut IS NULL OR c.date_debut <= app.jour_tunis())
                     AND (c.date_fin IS NULL OR c.date_fin >= app.jour_tunis())
     WHERE p.commune_id = v_commune AND c.commune_id = v_commune AND p.deleted_at IS NULL AND p.actif;
  ELSE
    RETURN;
  END IF;
  -- La version est l'empreinte du contenu : elle ne change que si une ligne
  -- servie change, et le téléphone ne retélécharge que ce qui a changé.
  RETURN QUERY SELECT substr(md5(v_lignes::text), 1, 16), v_lignes;
END;
$$;
GRANT EXECUTE ON FUNCTION app.terrain_liste(text) TO siipi_app;
COMMENT ON FUNCTION app.terrain_liste(text) IS
  'Une liste servie à l''agent de terrain pour sa commune (siipi_engins, siipi_circuits, siipi_points), en texte, avec sa version (empreinte du contenu). Aucun nom de personne. siipi_engins porte type_formulaire, la catégorie du formulaire de la FNCT (app.type_formulaire_engin : benne, tracteur, sinon NULL ; migrations 118 et 119). siipi_personnel : refus LISTE_NON_SERVIE (point ouvert 2). Autre nom : aucune ligne.';

-- ---------------------------------------------------------------------------
-- 3. Les engins que SIIPI propose pour un engin décrit
-- ---------------------------------------------------------------------------
-- Les engins de la commune de la collecte (non supprimés, en service ou non : un
-- engin parti en réparation a pu rouler ce jour-là) dont l'immatriculation, lue
-- en chiffres seulement, se termine par les chiffres saisis. Plusieurs : tous,
-- aucun choisi ; aucun : aucune ligne, jamais un engin au hasard. Le type ne
-- retire aucun candidat : l'agent a pu se tromper de type comme de chiffre, et
-- la commune juge (concorde vrai, faux, ou NULL quand l'engin n'a pas de
-- catégorie). Les droits de l'appelant (SECURITY INVOKER) : le directeur de la
-- commune et la FNCT, comme la zone de dépôt.
CREATE OR REPLACE FUNCTION app.engins_candidats_decrits(p_element uuid)
  RETURNS TABLE (id text, immatriculation text, type text, type_formulaire text, etat text, type_concorde boolean)
  LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public, pg_temp AS
$$
  SELECT v.id, v.registration, v.type, app.type_formulaire_engin(v.type), v.etat,
         CASE WHEN app.type_formulaire_engin(v.type) IS NULL THEN NULL
              ELSE app.type_formulaire_engin(v.type) = e.engin_type_decrit END
    FROM terrain_elements_proposes e
    JOIN terrain_sessions s ON s.id = e.session_id
    JOIN vehicules v ON v.commune_id = s.commune_id AND v.deleted_at IS NULL
   WHERE e.id = p_element
     AND e.engin_matricule_decrit IS NOT NULL
     AND right(regexp_replace(translate(coalesce(v.registration, ''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '[^0-9]', '', 'g'),
               length(e.engin_matricule_decrit)) = e.engin_matricule_decrit
   ORDER BY CASE WHEN app.type_formulaire_engin(v.type) = e.engin_type_decrit THEN 0
                 WHEN app.type_formulaire_engin(v.type) IS NULL THEN 1 ELSE 2 END,
            v.registration, v.id
$$;
REVOKE ALL ON FUNCTION app.engins_candidats_decrits(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.engins_candidats_decrits(uuid) TO siipi_app;
COMMENT ON FUNCTION app.engins_candidats_decrits(uuid) IS
  'Les engins que SIIPI propose pour un engin décrit (décision du 30/11/2026) : ceux de la commune de la collecte dont l''immatriculation, lue en chiffres, se termine par les chiffres saisis ; tous, aucun choisi ; le type dit s''il concorde (vrai, faux, NULL sans catégorie), sans écarter personne. Le directeur décide par app.releve_decider_element. Migration 119.';
