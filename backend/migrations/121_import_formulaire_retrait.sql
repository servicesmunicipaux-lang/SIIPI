-- =============================================================================
-- 120 — L'import depuis l'application respecte le retrait du directeur
--       (relecture de la migration 120, décision du 30/11/2026, partie 2)
-- =============================================================================
--
-- 1. LE RETRAIT TIENT. La migration 120 ne cherchait « le même fichier » que
--    parmi les versions publiées, et ne refusait un nouvel import que pour un
--    formulaire conçu dans SIIPI : un formulaire né de l'application, retiré par
--    le directeur, revenait en service au premier import suivant (même fichier,
--    ou tout fichier de même form_id), pour tous les téléphones de la commune.
--    Or la commune décide : un formulaire né de l'application dont aucune version
--    n'est en service et dont une version a été retirée est refusé
--    (IMPORT_REFUSE). Seul un remplacement par un import publie la version
--    suivante dans la même transaction : un formulaire de cette origine sans
--    version publiée ne l'est devenu que par un retrait
--    (app.retirer_version_formulaire).
-- 2. LA RÉPONSE NOMME LE FORMULAIRE TROUVÉ. Le même fichier déjà en service peut
--    l'être sous un autre code (un fichier renommé, sans form_id : le code vient
--    du nom). La fonction rend le code et les titres du formulaire qu'elle a
--    trouvé ou inscrit, et la route les renvoie tels quels.
-- 3. LE TITRE SUIT LA VERSION. Une nouvelle version importée d'un formulaire né de
--    l'application porte le titre de son fichier : le formulaire le prend, sans
--    quoi la liste du téléphone et « Formulaires de terrain » garderaient celui
--    du premier import.
--
-- Le type de retour change : DROP puis CREATE, et le GRANT qui suit.
-- =============================================================================

DROP FUNCTION IF EXISTS app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer);
CREATE FUNCTION app.terrain_importer_formulaire(
    p_code text, p_titre_fr text, p_titre_ar text, p_definition jsonb, p_avis jsonb, p_version_xlsform text,
    p_fichier_nom text, p_fichier_chemin text, p_fichier_sha256 text, p_fichier_taille integer)
  RETURNS TABLE (formulaire_id uuid, version_id uuid, numero integer, publie_le timestamptz, deja_en_service boolean,
                 code text, titre_fr text, titre_ar text)
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
#variable_conflict use_column
DECLARE
  v_commune text := app.terrain_commune();
  v_form    formulaires_terrain;
  v_version formulaires_terrain_versions;
  v_numero  integer;
BEGIN
  IF v_commune IS NULL THEN
    RAISE EXCEPTION 'TERRAIN_REFUSE: seul un agent de terrain actif importe un formulaire depuis l''application.' USING ERRCODE = 'P0001';
  END IF;
  IF p_definition IS NULL OR jsonb_typeof(p_definition) <> 'object' OR NOT (p_definition ? 'format') OR NOT (p_definition ? 'questions') THEN
    RAISE EXCEPTION 'IMPORT_REFUSE: la définition du formulaire est absente.' USING ERRCODE = 'P0001';
  END IF;

  -- Deux imports du même code dans la même commune se suivent.
  PERFORM pg_advisory_xact_lock(hashtext('terrain_import:' || v_commune || ':' || p_code));

  -- Le même fichier, déjà en service dans la commune : rien de créé, et la réponse
  -- nomme le formulaire qui le porte (son code peut différer de p_code).
  SELECT v.* INTO v_version
    FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id
   WHERE f.commune_id = v_commune AND f.deleted_at IS NULL AND v.etat = 'publie' AND v.fichier_sha256 = p_fichier_sha256
   ORDER BY v.publie_le DESC LIMIT 1;
  IF v_version.id IS NOT NULL THEN
    SELECT f.* INTO v_form FROM formulaires_terrain f WHERE f.id = v_version.formulaire_id;
    RETURN QUERY SELECT v_form.id, v_version.id, v_version.numero, v_version.publie_le, true,
                        v_form.code, v_form.titre_fr, v_form.titre_ar;
    RETURN;
  END IF;

  -- Un formulaire national de ce code est en service dans la commune : le téléphone
  -- range un formulaire par son code, l'un cacherait l'autre.
  IF EXISTS (SELECT 1 FROM app.formulaires_terrain_en_service(v_commune) e WHERE e.code = p_code AND e.provenance = 'nationale') THEN
    RAISE EXCEPTION 'IMPORT_REFUSE: un formulaire de la FNCT de code « % » est déjà en service dans votre commune. Changez form_id dans la feuille settings, puis importez de nouveau.', p_code
      USING ERRCODE = 'P0001';
  END IF;

  SELECT f.* INTO v_form FROM formulaires_terrain f
   WHERE f.commune_id = v_commune AND f.code = p_code AND f.deleted_at IS NULL;
  IF v_form.id IS NOT NULL THEN
    -- Le formulaire conçu par le directeur (portail, éditeur, copie) n'est jamais
    -- remplacé depuis un téléphone : la commune décide.
    IF EXISTS (SELECT 1 FROM formulaires_terrain_versions v WHERE v.formulaire_id = v_form.id AND v.origine <> 'import_application') THEN
      RAISE EXCEPTION 'IMPORT_REFUSE: le formulaire « % » de votre commune a été conçu dans SIIPI : seul le directeur le met à jour. Changez form_id dans la feuille settings pour importer un formulaire à part, ou voyez le directeur.', p_code
        USING ERRCODE = 'P0001';
    END IF;
    -- Retiré, il le reste : aucune version en service et une version retirée, c'est
    -- un retrait de la commune (un remplacement publie la suivante dans la même
    -- transaction). Un import ne le remet jamais en service.
    IF NOT EXISTS (SELECT 1 FROM formulaires_terrain_versions v WHERE v.formulaire_id = v_form.id AND v.etat = 'publie')
       AND EXISTS (SELECT 1 FROM formulaires_terrain_versions v WHERE v.formulaire_id = v_form.id AND v.etat = 'retire') THEN
      RAISE EXCEPTION 'IMPORT_REFUSE: le formulaire « % » a été retiré par votre commune : un import ne le remet pas en service. Voyez le directeur, ou changez form_id dans la feuille settings pour importer un formulaire à part.', p_code
        USING ERRCODE = 'P0001';
    END IF;
  ELSE
    INSERT INTO formulaires_terrain (commune_id, code, titre_fr, titre_ar, cree_par)
    VALUES (v_commune, p_code, p_titre_fr, NULLIF(btrim(coalesce(p_titre_ar, '')), ''), NULL)
    RETURNING * INTO v_form;
  END IF;

  -- La numérotation sous le verrou du formulaire, comme au portail.
  PERFORM pg_advisory_xact_lock(hashtext('formulaire_terrain:' || v_form.id::text));
  SELECT COALESCE(max(v.numero), 0) + 1 INTO v_numero FROM formulaires_terrain_versions v WHERE v.formulaire_id = v_form.id;

  INSERT INTO formulaires_terrain_versions
    (formulaire_id, numero, origine, definition, avis, version_xlsform, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille,
     copie_de_version_id, televerse_par)
  VALUES (v_form.id, v_numero, 'import_application', p_definition, COALESCE(p_avis, '[]'::jsonb), p_version_xlsform,
          p_fichier_nom, p_fichier_chemin, p_fichier_sha256, p_fichier_taille, NULL, NULL)
  RETURNING * INTO v_version;

  -- La version publiée jusque-là (née de l'application) est remplacée, avec son motif.
  UPDATE formulaires_terrain_versions v
     SET etat = 'retire', retire_le = now(), retire_par = NULL,
         motif_retrait = 'Remplacée par la version ' || v_numero || ' (importée depuis l''application).'
   WHERE v.formulaire_id = v_form.id AND v.etat = 'publie';

  UPDATE formulaires_terrain_versions v
     SET etat = 'publie', publie_le = now(), publie_par = NULL
   WHERE v.id = v_version.id
  RETURNING * INTO v_version;

  -- Le titre est celui de la version en service.
  UPDATE formulaires_terrain f
     SET titre_fr = p_titre_fr, titre_ar = NULLIF(btrim(coalesce(p_titre_ar, '')), ''), updated_at = now()
   WHERE f.id = v_form.id
  RETURNING * INTO v_form;

  INSERT INTO terrain_imports_formulaires (commune_id, version_id, fichier_sha256, depose_par)
  VALUES (v_commune, v_version.id, p_fichier_sha256, app.current_user_id());

  RETURN QUERY SELECT v_form.id, v_version.id, v_version.numero, v_version.publie_le, false,
                      v_form.code, v_form.titre_fr, v_form.titre_ar;
END;
$$;
REVOKE ALL ON FUNCTION app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer) TO siipi_app;
COMMENT ON FUNCTION app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer) IS
  'Décision du 30/11/2026, partie 2 (migrations 120, 121) : un XLSForm contrôlé par F1 (l''API l''a lu), inscrit en formulaire communal de la commune de '
  'l''agent de terrain appelant et publié aussitôt. Même empreinte déjà en service : rendu, rien de créé (deja_en_service), avec le code et les titres '
  'du formulaire trouvé. Refusé (IMPORT_REFUSE) : le code d''un formulaire conçu dans SIIPI, d''un formulaire national en service, ou d''un formulaire '
  'né de l''application que la commune a retiré. Un formulaire né de l''application reçoit sinon une nouvelle version, publiée, qui remplace la '
  'précédente et donne son titre au formulaire. Le déposant n''est porté que par terrain_imports_formulaires.';
