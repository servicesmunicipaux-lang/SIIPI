-- =============================================================================
-- 111 — Jalon F, F6 : corrections de la relecture de la migration 110.
--
-- 1. LA LECTURE DES TRONÇONS SUIT CELLE DES CIRCUITS. La politique de 110
--    reposait sur app.can_read_commune(), qui ouvre au prestataire TOUTE sa
--    commune : sous son identité, une requête voyait 0 circuit mais tous les
--    tronçons, géométrie comprise. Un tronçon se lit désormais comme l'arrêt
--    de son circuit (points_collecte_select) : la commune et la FNCT, le
--    prestataire pour ses seuls circuits (app.mes_circuits()), jamais une
--    ligne supprimée.
--
-- 2. DEUX RÈGLES QUE SEULE L'API TENAIT passent dans la base : un point ne se
--    déplace qu'en Tunisie (app.releve_corriger), et un élément proposé ne se
--    décide plus sur une collecte rejetée ou intégrée (app.releve_decider_element),
--    où la décision n'aurait plus aucun effet sur le circuit.
--
-- 3. « ACCEPTÉ » VEUT DIRE « ENTRÉ AU REGISTRE DEPUIS LA PROPOSITION » (F6.5).
--    En 110, accepter et rapprocher ne se distinguaient pas : on pouvait
--    « accepter » un engin inscrit depuis des années. Un élément accepté est
--    désormais un élément créé APRÈS la réception de la collecte (circuit et
--    point : created_at ; engin, qui n'a pas de date de création : sa ligne
--    INSERT au journal d'audit). Un élément plus ancien se RAPPROCHE.
--
-- 4. REVENIR À LA DONNÉE REÇUE N'EST JAMAIS REFUSÉ POUR SES BORNES. Le dernier
--    tronçon d'une collecte peut arriver sans rang_fin (ouvert jusqu'au bout de
--    la trace) : 110 prenait ce NULL pour une borne et refusait le retour. Il
--    vaut la fin de la trace ; seul l'empiètement sur un voisin corrigé entre-temps
--    reste refusé, avec le tronçon à corriger d'abord.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. La lecture des tronçons
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS troncons_circuits_lecture ON troncons_circuits;
CREATE POLICY troncons_circuits_lecture ON troncons_circuits FOR SELECT USING (
  deleted_at IS NULL
  AND (app.can_write_commune(commune_id)
       OR (app.current_role_name() = 'gestionnaire_prestataire' AND circuit_id = ANY (app.mes_circuits()))));
COMMENT ON POLICY troncons_circuits_lecture ON troncons_circuits IS
  'Comme points_collecte_select : la commune (son périmètre réel) et la FNCT ; le prestataire pour ses seuls circuits ; jamais une ligne supprimée (migration 111).';

-- ---------------------------------------------------------------------------
-- 2 et 4. Les corrections : position en Tunisie, retour à la donnée reçue
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.releve_corriger(p_session uuid, p_nature text, p_objet uuid, p_retour_brut boolean,
                                               p_valeurs jsonb, p_motif text)
  RETURNS terrain_corrections
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  s          terrain_sessions;
  k          terrain_corrections;
  v_debut    integer;
  v_fin      integer;
  v_max      integer;
  v_lat      double precision;
  v_lng      double precision;
  v_t        terrain_troncons;
  v_voisin   record;
  v_brut     boolean := coalesce(p_retour_brut, false);
BEGIN
  s := app.releve_verrouiller(p_session);
  IF s.etat NOT IN ('recue', 'validee') THEN
    RAISE EXCEPTION 'RELEVE_ETAT: une collecte « % » ne se corrige plus.', s.etat USING ERRCODE = 'P0001';
  END IF;
  IF p_nature LIKE '%point' THEN
    IF NOT EXISTS (SELECT 1 FROM terrain_points_releves p WHERE p.id = p_objet AND p.session_id = p_session) THEN
      RAISE EXCEPTION 'RELEVE_OBJET: ce point n''appartient pas à cette collecte.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT * INTO v_t FROM terrain_troncons t WHERE t.id = p_objet AND t.session_id = p_session;
    IF v_t.id IS NULL THEN
      RAISE EXCEPTION 'RELEVE_OBJET: ce tronçon n''appartient pas à cette collecte.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Un point se déplace sur le territoire : la même borne que la route, tenue
  -- ici pour qu'aucun autre chemin ne l'oublie. La position REÇUE, elle, n'est
  -- jamais refusée (un retour brut ne porte aucune valeur).
  IF p_nature = 'position_point' AND NOT v_brut THEN
    v_lat := (p_valeurs ->> 'latitude')::double precision;
    v_lng := (p_valeurs ->> 'longitude')::double precision;
    IF v_lat IS NULL OR v_lng IS NULL OR v_lat NOT BETWEEN 30 AND 38 OR v_lng NOT BETWEEN 7 AND 12 THEN
      RAISE EXCEPTION 'RELEVE_POSITION: un point ne se déplace qu''en Tunisie (latitude 30 à 38, longitude 7 à 12) : vérifiez la position choisie.'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Un découpage corrigé reste un découpage : dans la trace, sans empiéter sur
  -- les tronçons voisins tels qu'ils sont en vigueur.
  IF p_nature = 'bornes_troncon' THEN
    SELECT max(rang) INTO v_max FROM terrain_points_trace WHERE session_id = p_session;
    IF v_brut THEN
      -- La valeur reçue : un tronçon sans rang_fin court jusqu'au bout de la trace.
      v_debut := v_t.rang_debut; v_fin := coalesce(v_t.rang_fin, v_max, v_t.rang_debut);
    ELSE
      v_debut := (p_valeurs ->> 'rang_debut')::integer; v_fin := (p_valeurs ->> 'rang_fin')::integer;
      IF v_debut IS NULL OR v_fin IS NULL OR v_debut < 1 OR v_fin < v_debut OR v_fin > coalesce(v_max, 0) THEN
        RAISE EXCEPTION 'RELEVE_BORNES: les bornes d''un tronçon sont des rangs de la trace (1 à %), le début avant la fin.', coalesce(v_max, 0)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
    FOR v_voisin IN
      SELECT t.rang, b.rang_debut, coalesce(b.rang_fin, v_max) AS rang_fin
        FROM terrain_troncons t CROSS JOIN LATERAL app.releve_bornes_troncon(t.id) b
       WHERE t.session_id = p_session AND t.id <> p_objet
    LOOP
      IF v_voisin.rang_debut <= v_fin AND v_voisin.rang_fin >= v_debut THEN
        RAISE EXCEPTION 'RELEVE_BORNES: ces bornes (% à %) empiètent sur le tronçon % (% à %) : corrigez d''abord sa borne.',
          v_debut, v_fin, v_voisin.rang, v_voisin.rang_debut, v_voisin.rang_fin USING ERRCODE = 'P0001';
      END IF;
    END LOOP;
  END IF;

  INSERT INTO terrain_corrections (session_id, commune_id, nature, point_releve_id, troncon_id, retour_brut,
                                   latitude, longitude, type_point, rang_debut, rang_fin, mode_collecte, ecarte, motif)
  VALUES (p_session, s.commune_id, p_nature,
          CASE WHEN p_nature LIKE '%point' THEN p_objet END,
          CASE WHEN p_nature LIKE '%troncon' THEN p_objet END,
          v_brut,
          CASE WHEN NOT v_brut THEN (p_valeurs ->> 'latitude')::double precision END,
          CASE WHEN NOT v_brut THEN (p_valeurs ->> 'longitude')::double precision END,
          CASE WHEN NOT v_brut THEN p_valeurs ->> 'type_point' END,
          CASE WHEN NOT v_brut THEN (p_valeurs ->> 'rang_debut')::integer END,
          CASE WHEN NOT v_brut THEN (p_valeurs ->> 'rang_fin')::integer END,
          CASE WHEN NOT v_brut THEN p_valeurs ->> 'mode_collecte' END,
          CASE WHEN NOT v_brut THEN (p_valeurs ->> 'ecarte')::boolean END,
          nullif(btrim(p_motif), ''))
  RETURNING * INTO k;
  RETURN k;
END;
$$;
REVOKE ALL ON FUNCTION app.releve_corriger(uuid, text, uuid, boolean, jsonb, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.releve_corriger(uuid, text, uuid, boolean, jsonb, text) TO siipi_app;
COMMENT ON FUNCTION app.releve_corriger(uuid, text, uuid, boolean, jsonb, text) IS
  'Le directeur corrige une collecte reçue ou validée (F6.3), à côté de la donnée brute : position (en Tunisie seulement), type ou écart d''un point relevé ; bornes, type ou écart d''un tronçon. Des bornes restent dans la trace et n''empiètent pas sur un tronçon voisin ; revenir à la donnée reçue n''est refusé que pour un empiètement (un tronçon reçu sans rang_fin court jusqu''au bout de la trace). Migration 111.';

-- ---------------------------------------------------------------------------
-- 2 et 3. Décider d'un élément proposé
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.releve_decider_element(p_element uuid, p_issue text, p_reference text, p_motif text)
  RETURNS terrain_elements_proposes
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  e  terrain_elements_proposes;
  s  terrain_sessions;
  v_existe boolean;
  v_nouveau boolean;
BEGIN
  SELECT * INTO e FROM terrain_elements_proposes WHERE id = p_element FOR UPDATE;
  IF e.id IS NULL THEN
    RAISE EXCEPTION 'RELEVE_INTROUVABLE: élément introuvable.' USING ERRCODE = 'P0001';
  END IF;
  s := app.releve_verrouiller(e.session_id);
  IF s.etat IN ('rejetee', 'integree') THEN
    RAISE EXCEPTION 'RELEVE_ETAT: la collecte est « % » : ses éléments proposés ne se décident plus.', s.etat USING ERRCODE = 'P0001';
  END IF;
  IF e.issue <> 'en_attente' THEN
    RAISE EXCEPTION 'RELEVE_ETAT: cet élément est déjà « % » : une décision ne se reprend pas.', e.issue USING ERRCODE = 'P0001';
  END IF;
  IF p_issue NOT IN ('accepte', 'rapproche', 'rejete') THEN
    RAISE EXCEPTION 'RELEVE_OBJET: une décision est accepte, rapproche ou rejete.' USING ERRCODE = 'P0001';
  END IF;
  IF p_issue IN ('accepte', 'rapproche') THEN
    v_existe := CASE e.nature
      WHEN 'engin'   THEN EXISTS (SELECT 1 FROM vehicules v WHERE v.id = p_reference AND v.commune_id = s.commune_id AND v.deleted_at IS NULL)
      WHEN 'circuit' THEN EXISTS (SELECT 1 FROM circuits c WHERE c.id::text = p_reference AND c.commune_id = s.commune_id AND c.deleted_at IS NULL)
      WHEN 'point'   THEN EXISTS (SELECT 1 FROM points_collecte p WHERE p.id::text = p_reference AND p.commune_id = s.commune_id AND p.deleted_at IS NULL)
      ELSE false END;
    IF NOT coalesce(v_existe, false) THEN
      RAISE EXCEPTION 'RELEVE_OBJET: « % » n''est pas un % du registre de la commune.', p_reference, e.nature USING ERRCODE = 'P0001';
    END IF;
  END IF;
  IF p_issue = 'accepte' THEN
    -- Accepter, c'est avoir ENTRÉ la proposition au registre : l'élément est né
    -- après la réception de la collecte. Un élément plus ancien existait déjà :
    -- la commune le rapproche.
    v_nouveau := CASE e.nature
      WHEN 'engin'   THEN EXISTS (SELECT 1 FROM audit_log a WHERE a.table_name = 'vehicules' AND a.operation = 'INSERT'
                                    AND a.record_id = p_reference AND a.changed_at > s.recu_le)
      WHEN 'circuit' THEN EXISTS (SELECT 1 FROM circuits c WHERE c.id::text = p_reference AND c.created_at > s.recu_le)
      WHEN 'point'   THEN EXISTS (SELECT 1 FROM points_collecte p WHERE p.id::text = p_reference AND p.created_at > s.recu_le)
      ELSE false END;
    IF NOT coalesce(v_nouveau, false) THEN
      RAISE EXCEPTION 'RELEVE_OBJET: « % » était au registre avant la réception de la collecte : rapprochez-le (accepter, c''est entrer la proposition au registre).', p_reference
        USING ERRCODE = 'P0001';
    END IF;
  END IF;
  UPDATE terrain_elements_proposes
     SET issue = p_issue,
         registre_id = CASE WHEN p_issue = 'accepte' THEN p_reference END,
         rapproche_de = CASE WHEN p_issue = 'rapproche' THEN p_reference END,
         motif = nullif(btrim(p_motif), ''),
         decide_le = now()
   WHERE id = p_element
  RETURNING * INTO e;
  RETURN e;
END;
$$;
REVOKE ALL ON FUNCTION app.releve_decider_element(uuid, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.releve_decider_element(uuid, text, text, text) TO siipi_app;
COMMENT ON FUNCTION app.releve_decider_element(uuid, text, text, text) IS
  'Le directeur décide d''un élément proposé par le terrain (F6.5), sur une collecte reçue ou validée : accepte (l''élément qu''il vient d''entrer au registre depuis la proposition, créé après la réception de la collecte), rapproche (un élément existant), rejete (motif). Une décision ne se reprend pas. Migration 111.';
COMMENT ON COLUMN terrain_elements_proposes.registre_id IS
  'Accepté : l''élément entré au registre (engin, circuit, point) par le directeur depuis cette proposition, créé après la réception de la collecte (F6.5, migration 111).';
