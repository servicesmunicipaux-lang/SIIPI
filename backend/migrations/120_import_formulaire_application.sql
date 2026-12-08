-- =============================================================================
-- 119 — Un XLSForm importé depuis l'application de terrain
--       (décision écrite de Karim Larguech du 30/11/2026, partie 2)
-- =============================================================================
--
-- L'agent de terrain importe un formulaire depuis son téléphone (bouton
-- « Importer un formulaire », sélecteur de fichiers du système, .xlsx ou .xls).
-- SIIPI lui applique le MÊME contrôle que le portail (lireXlsForm, F1) ; accepté,
-- le formulaire devient un formulaire COMMUNAL de la commune de l'agent, publié
-- aussitôt, donc en service pour elle seule. Le directeur le voit dans
-- « Formulaires de terrain », marqué « Importé depuis l'application », et peut le
-- retirer (le retrait de F1, inchangé).
--
-- 1. L'origine `import_application` s'ajoute à celles de la version.
-- 2. Le fichier d'origine peut être un .xls (Excel 97-2003) : le chemin rangé par
--    l'empreinte porte l'extension du format reconnu dans les octets (.xlsx ou
--    .xls), pour la version, pour l'import de l'éditeur (117) et pour la version
--    qui en part (116).
-- 3. LE DÉPOSANT N'EST PORTÉ QU'UNE FOIS, comme celui d'une collecte (111) :
--    `terrain_imports_formulaires.depose_par`, posé par la base, illisible par
--    l'API (aucun privilège sur la table). La version, le formulaire, la
--    publication n'ont aucun compte (televerse_par, cree_par, publie_par NULL) ;
--    le journal d'audit écrit par un agent de terrain n'a pas de compte (112).
--    Aucune vue, aucune fonction ne rend ce déposant ni ne compte par lui.
-- 4. La fonction `app.terrain_importer_formulaire` (SECURITY DEFINER) inscrit et
--    publie, sous verrou, pour la seule commune de l'agent appelant (relue par
--    app.terrain_commune). Le même fichier (même empreinte) déjà en service dans
--    la commune : « déjà en service », rien de créé. Un code déjà pris par un
--    formulaire conçu au portail, ou par un formulaire national en service dans
--    la commune, est refusé en mots : l'agent ne remplace jamais le formulaire du
--    directeur ni celui de la FNCT. Un formulaire né de l'application reçoit une
--    nouvelle version publiée (la précédente est retirée, « Remplacée par la
--    version n »).
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. L'origine
-- ---------------------------------------------------------------------------
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_origine;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_origine
  CHECK (origine IN ('televersement', 'copie', 'editeur', 'import_application'));

-- Une version importée depuis l'application est communale, sans auteur porté sur
-- elle ni sur sa publication : le déposant est dans terrain_imports_formulaires.
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_import_application;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_import_application CHECK (
  origine <> 'import_application'
  OR (commune_id IS NOT NULL AND televerse_par IS NULL AND publie_par IS NULL AND copie_de_version_id IS NULL)
);

COMMENT ON COLUMN formulaires_terrain_versions.origine IS
  'televersement : un fichier déposé ; copie : la copie d''une version d''un autre formulaire (F1.7), avec sa définition et son fichier ; '
  'editeur : conçue dans l''éditeur de SIIPI (F1b), le fichier étant le XLSForm que l''API en a écrit puis relu par le contrôle de F1 (migration 113) ; '
  'import_application : importée par un agent de terrain depuis l''application (décision du 30/11/2026), contrôlée par F1, publiée aussitôt dans sa commune, '
  'sans auteur sur la version (le déposant est dans terrain_imports_formulaires, illisible par l''API ; migration 120).';

-- ---------------------------------------------------------------------------
-- 2. Le fichier d'origine : .xlsx ou .xls
-- ---------------------------------------------------------------------------
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_fichier;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_fichier CHECK (
  fichier_sha256 ~ '^[0-9a-f]{64}$'
  AND fichier_taille > 0 AND fichier_taille <= 8 * 1024 * 1024
  AND fichier_chemin IN ('_formulaires_terrain/' || substr(fichier_sha256, 1, 2) || '/' || fichier_sha256 || '.xlsx',
                         '_formulaires_terrain/' || substr(fichier_sha256, 1, 2) || '/' || fichier_sha256 || '.xls')
  AND length(btrim(fichier_nom)) BETWEEN 1 AND 255);

ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_import;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_import CHECK (
  (importe_fichier_nom IS NULL AND importe_fichier_sha256 IS NULL AND importe_fichier_chemin IS NULL)
  OR (origine = 'editeur'
      AND importe_fichier_nom IS NOT NULL AND length(btrim(importe_fichier_nom)) BETWEEN 1 AND 255
      AND importe_fichier_sha256 ~ '^[0-9a-f]{64}$'
      AND importe_fichier_chemin IN ('_formulaires_terrain/' || left(importe_fichier_sha256, 2) || '/' || importe_fichier_sha256 || '.xlsx',
                                     '_formulaires_terrain/' || left(importe_fichier_sha256, 2) || '/' || importe_fichier_sha256 || '.xls'))
);

ALTER TABLE imports_editeur DROP CONSTRAINT IF EXISTS imports_editeur_chemin;
ALTER TABLE imports_editeur ADD CONSTRAINT imports_editeur_chemin CHECK (
  chemin IN ('_formulaires_terrain/' || left(sha256, 2) || '/' || sha256 || '.xlsx',
             '_formulaires_terrain/' || left(sha256, 2) || '/' || sha256 || '.xls'));

COMMENT ON COLUMN formulaires_terrain_versions.fichier_chemin IS
  'Le fichier d''origine, sur le volume de stockage, rangé par son empreinte, avec l''extension du format reconnu dans ses octets (.xlsx, ou .xls Excel 97-2003 '
  'depuis la migration 120) : rouvert dans Kobo, jamais réécrit. Une copie pointe sur le même fichier. '
  'Un brouillon de l''éditeur (origine editeur) pointe sur le classeur de son dernier enregistrement ; les précédents restent sur le volume (migration 113).';
COMMENT ON COLUMN imports_editeur.chemin IS
  'Le fichier sur le volume de stockage, rangé par son empreinte (_formulaires_terrain/xx/<sha256>.xlsx, ou .xls depuis la migration 120) : jamais réécrit.';

-- ---------------------------------------------------------------------------
-- 3. Le déposant d'un import, porté une fois
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS terrain_imports_formulaires (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    commune_id       TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    version_id       UUID NOT NULL UNIQUE REFERENCES formulaires_terrain_versions(id) ON DELETE CASCADE,
    fichier_sha256   TEXT NOT NULL CHECK (fichier_sha256 ~ '^[0-9a-f]{64}$'),
    -- RESTRICT, comme terrain_sessions.depose_par (migration 112) : un compte qui a
    -- déposé ne s'efface pas, il se désactive.
    depose_par       UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    recu_le          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_terrain_imports_formulaires_commune ON terrain_imports_formulaires (commune_id);

COMMENT ON TABLE terrain_imports_formulaires IS
  'Décision du 30/11/2026, partie 2 (migration 120) : un XLSForm importé depuis l''application de terrain. Une ligne par version née d''un import ; '
  'écrite par app.terrain_importer_formulaire seule. Aucun privilège pour l''API : le déposant n''est jamais lu, affiché ni compté.';
COMMENT ON COLUMN terrain_imports_formulaires.depose_par IS
  'L''agent de terrain qui a importé, porté UNE fois ici, comme le déposant d''une collecte (terrain_sessions.depose_par) ; posé par la base. '
  'Illisible par l''API ; aucune vue ni fonction ne le rend ni ne compte par lui (lignes rouges, DECISIONS_2026-11-12.md § 3).';
COMMENT ON COLUMN terrain_imports_formulaires.fichier_sha256 IS
  'L''empreinte SHA-256 du fichier importé (celle de la version), pour reconnaître le même fichier déjà en service.';

-- Figée : rien ne s'y réécrit.
CREATE OR REPLACE FUNCTION app.terrain_import_formulaire_fige() RETURNS trigger
  LANGUAGE plpgsql AS
$$
BEGIN
  RAISE EXCEPTION 'VERSION_FIGEE: l''import d''un formulaire depuis l''application ne change jamais.' USING ERRCODE = 'P0001';
END;
$$;
DROP TRIGGER IF EXISTS trg_terrain_imports_formulaires_fige ON terrain_imports_formulaires;
CREATE TRIGGER trg_terrain_imports_formulaires_fige BEFORE UPDATE ON terrain_imports_formulaires
  FOR EACH ROW EXECUTE FUNCTION app.terrain_import_formulaire_fige();

ALTER TABLE terrain_imports_formulaires ENABLE ROW LEVEL SECURITY;
ALTER TABLE terrain_imports_formulaires FORCE ROW LEVEL SECURITY;
REVOKE ALL ON terrain_imports_formulaires FROM siipi_app;
-- Aucune politique : l'API ne lit ni n'écrit la table, la fonction seule y écrit.

-- ---------------------------------------------------------------------------
-- 4. L'import, inscrit et publié
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer);
CREATE FUNCTION app.terrain_importer_formulaire(
    p_code text, p_titre_fr text, p_titre_ar text, p_definition jsonb, p_avis jsonb, p_version_xlsform text,
    p_fichier_nom text, p_fichier_chemin text, p_fichier_sha256 text, p_fichier_taille integer)
  RETURNS TABLE (formulaire_id uuid, version_id uuid, numero integer, publie_le timestamptz, deja_en_service boolean)
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
#variable_conflict use_column
DECLARE
  v_commune text := app.terrain_commune();
  v_form    uuid;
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

  -- Le même fichier, déjà en service dans la commune : rien de créé.
  SELECT v.* INTO v_version
    FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id
   WHERE f.commune_id = v_commune AND f.deleted_at IS NULL AND v.etat = 'publie' AND v.fichier_sha256 = p_fichier_sha256
   ORDER BY v.publie_le DESC LIMIT 1;
  IF v_version.id IS NOT NULL THEN
    RETURN QUERY SELECT v_version.formulaire_id, v_version.id, v_version.numero, v_version.publie_le, true;
    RETURN;
  END IF;

  -- Un formulaire national de ce code est en service dans la commune : le téléphone
  -- range un formulaire par son code, l'un cacherait l'autre.
  IF EXISTS (SELECT 1 FROM app.formulaires_terrain_en_service(v_commune) e WHERE e.code = p_code AND e.provenance = 'nationale') THEN
    RAISE EXCEPTION 'IMPORT_REFUSE: un formulaire de la FNCT de code « % » est déjà en service dans votre commune. Changez form_id dans la feuille settings, puis importez de nouveau.', p_code
      USING ERRCODE = 'P0001';
  END IF;

  SELECT f.id INTO v_form FROM formulaires_terrain f
   WHERE f.commune_id = v_commune AND f.code = p_code AND f.deleted_at IS NULL;
  IF v_form IS NOT NULL THEN
    -- Le formulaire conçu par le directeur (portail, éditeur, copie) n'est jamais
    -- remplacé depuis un téléphone : la commune décide.
    IF EXISTS (SELECT 1 FROM formulaires_terrain_versions v WHERE v.formulaire_id = v_form AND v.origine <> 'import_application') THEN
      RAISE EXCEPTION 'IMPORT_REFUSE: le formulaire « % » de votre commune a été conçu dans SIIPI : seul le directeur le met à jour. Changez form_id dans la feuille settings pour importer un formulaire à part, ou voyez le directeur.', p_code
        USING ERRCODE = 'P0001';
    END IF;
  ELSE
    INSERT INTO formulaires_terrain (commune_id, code, titre_fr, titre_ar, cree_par)
    VALUES (v_commune, p_code, p_titre_fr, NULLIF(btrim(coalesce(p_titre_ar, '')), ''), NULL)
    RETURNING id INTO v_form;
  END IF;

  -- La numérotation sous le verrou du formulaire, comme au portail.
  PERFORM pg_advisory_xact_lock(hashtext('formulaire_terrain:' || v_form::text));
  SELECT COALESCE(max(v.numero), 0) + 1 INTO v_numero FROM formulaires_terrain_versions v WHERE v.formulaire_id = v_form;

  INSERT INTO formulaires_terrain_versions
    (formulaire_id, numero, origine, definition, avis, version_xlsform, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille,
     copie_de_version_id, televerse_par)
  VALUES (v_form, v_numero, 'import_application', p_definition, COALESCE(p_avis, '[]'::jsonb), p_version_xlsform,
          p_fichier_nom, p_fichier_chemin, p_fichier_sha256, p_fichier_taille, NULL, NULL)
  RETURNING * INTO v_version;

  -- La version publiée jusque-là (née de l'application) est remplacée, avec son motif.
  UPDATE formulaires_terrain_versions v
     SET etat = 'retire', retire_le = now(), retire_par = NULL,
         motif_retrait = 'Remplacée par la version ' || v_numero || ' (importée depuis l''application).'
   WHERE v.formulaire_id = v_form AND v.etat = 'publie';

  UPDATE formulaires_terrain_versions v
     SET etat = 'publie', publie_le = now(), publie_par = NULL
   WHERE v.id = v_version.id
  RETURNING * INTO v_version;

  UPDATE formulaires_terrain f SET updated_at = now() WHERE f.id = v_form;

  INSERT INTO terrain_imports_formulaires (commune_id, version_id, fichier_sha256, depose_par)
  VALUES (v_commune, v_version.id, p_fichier_sha256, app.current_user_id());

  RETURN QUERY SELECT v_form, v_version.id, v_version.numero, v_version.publie_le, false;
END;
$$;
REVOKE ALL ON FUNCTION app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer) TO siipi_app;
COMMENT ON FUNCTION app.terrain_importer_formulaire(text, text, text, jsonb, jsonb, text, text, text, text, integer) IS
  'Décision du 30/11/2026, partie 2 (migration 120) : un XLSForm contrôlé par F1 (l''API l''a lu), inscrit en formulaire communal de la commune de l''agent '
  'de terrain appelant et publié aussitôt. Même empreinte déjà en service : rendu, rien de créé (deja_en_service). Le code d''un formulaire conçu dans '
  'SIIPI ou d''un formulaire national en service est refusé (IMPORT_REFUSE). Le déposant n''est porté que par terrain_imports_formulaires.';
