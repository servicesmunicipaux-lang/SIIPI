-- =============================================================================
-- 112 — Jalon F, F8 : l'éditeur complet de formulaires.
-- docs/specs_metier/SPEC_F_releve_terrain.md § F8 ; format de la définition :
-- docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md (§ 9, la logique de l'éditeur).
--
-- LA LOGIQUE AVANCÉE (F8.1) NE CHANGE RIEN EN BASE. Une contrainte, un calcul ou
-- un filtre en cascade choisis par les menus sont écrits en expression XLSForm
-- (services/logiqueFormulaire.ts), et c'est ce texte que garde la définition : le
-- format siipi-formulaire/1 ne change pas, ni le contrôle de F1.
--
-- CE QUI CHANGE : D'OÙ PART UNE VERSION DE L'ÉDITEUR (F8.2). Un XLSForm s'ouvre
-- maintenant dans l'éditeur — importé (un fichier Kobo, un export de SIIPI), ou
-- déjà gardé comme version — et s'y modifie. La version enregistrée depuis
-- l'éditeur dit son point de départ :
--   - edite_depuis_version_id : la version du même formulaire que l'éditeur a ouverte ;
--   - importe_fichier_* : le fichier importé dans l'éditeur, gardé sur le volume et
--     rangé par son empreinte, comme un fichier téléversé (rien ne s'efface).
-- Les deux ne se cumulent pas, ne concernent que l'origine `editeur`, et ne
-- changent jamais : une provenance réécrite après coup ne dirait plus rien.
-- =============================================================================

ALTER TABLE formulaires_terrain_versions
  ADD COLUMN IF NOT EXISTS edite_depuis_version_id UUID REFERENCES formulaires_terrain_versions(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS importe_fichier_nom     TEXT,
  ADD COLUMN IF NOT EXISTS importe_fichier_sha256  TEXT,
  ADD COLUMN IF NOT EXISTS importe_fichier_chemin  TEXT;

COMMENT ON COLUMN formulaires_terrain_versions.edite_depuis_version_id IS
  'F8.2 : la version du même formulaire que l''éditeur a ouverte pour en faire celle-ci (origine editeur). Null pour une version partie de rien, '
  'd''un formulaire type (voir formulaires_terrain.copie_de_version_id) ou d''un fichier importé. Ne change jamais (migration 112).';
COMMENT ON COLUMN formulaires_terrain_versions.importe_fichier_nom IS
  'F8.2 : le nom du XLSForm importé dans l''éditeur dont cette version est partie (origine editeur), tel que déposé. Ne change jamais (migration 112).';
COMMENT ON COLUMN formulaires_terrain_versions.importe_fichier_sha256 IS
  'F8.2 : l''empreinte SHA-256 du XLSForm importé dans l''éditeur. Le fichier est gardé sur le volume, rangé par elle (importe_fichier_chemin).';
COMMENT ON COLUMN formulaires_terrain_versions.importe_fichier_chemin IS
  'F8.2 : le XLSForm importé, sur le volume de stockage, rangé par son empreinte (_formulaires_terrain/xx/<sha256>.xlsx) : jamais réécrit.';

ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_import;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_import CHECK (
  (importe_fichier_nom IS NULL AND importe_fichier_sha256 IS NULL AND importe_fichier_chemin IS NULL)
  OR (origine = 'editeur'
      AND importe_fichier_nom IS NOT NULL AND length(btrim(importe_fichier_nom)) BETWEEN 1 AND 255
      AND importe_fichier_sha256 ~ '^[0-9a-f]{64}$'
      AND importe_fichier_chemin = '_formulaires_terrain/' || left(importe_fichier_sha256, 2) || '/' || importe_fichier_sha256 || '.xlsx')
);
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_edite_depuis;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_edite_depuis CHECK (
  edite_depuis_version_id IS NULL OR (origine = 'editeur' AND importe_fichier_sha256 IS NULL AND edite_depuis_version_id <> id)
);

-- ---------------------------------------------------------------------------
-- La provenance : une version du même formulaire, et figée
-- ---------------------------------------------------------------------------
-- Un déclencheur à part de celui des migrations 105 et 109 (qui fige numéro,
-- origine, fichier et définition) : il ne reprend pas leur règle, il y ajoute la sienne.
CREATE OR REPLACE FUNCTION app.formulaire_terrain_version_provenance() RETURNS trigger
  LANGUAGE plpgsql AS
$$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- ON DELETE SET NULL (la version de départ effacée avec son formulaire) n'est pas une réécriture.
    IF (NEW.edite_depuis_version_id IS DISTINCT FROM OLD.edite_depuis_version_id AND NEW.edite_depuis_version_id IS NOT NULL)
       OR NEW.importe_fichier_nom IS DISTINCT FROM OLD.importe_fichier_nom
       OR NEW.importe_fichier_sha256 IS DISTINCT FROM OLD.importe_fichier_sha256
       OR NEW.importe_fichier_chemin IS DISTINCT FROM OLD.importe_fichier_chemin THEN
      RAISE EXCEPTION 'VERSION_FIGEE: le point de départ d''une version (version ouverte ou fichier importé) ne change jamais.'
        USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.edite_depuis_version_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM formulaires_terrain_versions d
        WHERE d.id = NEW.edite_depuis_version_id AND d.formulaire_id = NEW.formulaire_id) THEN
    RAISE EXCEPTION 'VERSION_FIGEE: une version s''édite depuis une version du même formulaire.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
COMMENT ON FUNCTION app.formulaire_terrain_version_provenance() IS
  'F8.2 : la version qu''ouvre l''éditeur est du même formulaire ; la provenance d''une version (edite_depuis_version_id, importe_fichier_*) ne change jamais (migration 112).';

DROP TRIGGER IF EXISTS trg_formulaire_terrain_version_provenance ON formulaires_terrain_versions;
CREATE TRIGGER trg_formulaire_terrain_version_provenance
  BEFORE INSERT OR UPDATE ON formulaires_terrain_versions
  FOR EACH ROW EXECUTE FUNCTION app.formulaire_terrain_version_provenance();
