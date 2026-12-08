-- =============================================================================
-- 116 — Jalon F, F8 : corrections de la relecture (version 0.15.105).
-- docs/specs_metier/SPEC_F_releve_terrain.md § F8 ; migration 116.
--
-- 1. L'IMPORT DANS L'ÉDITEUR EST INSCRIT (imports_editeur). Jusqu'ici, une version
--    de l'éditeur se disait partie d'un fichier par un nom et une empreinte envoyés
--    par l'écran : toute empreinte d'un fichier du volume passait — celui d'une autre
--    commune, celui du formulaire type —, le nom était libre (« nimporte.xlsx » pour un
--    fichier déposé « exp.xlsx »), et un 409 ou un 201 disait si une empreinte donnée
--    existait sur le volume. Désormais POST /formulaires-terrain/editeur/import inscrit
--    l'import — sa commune (ou le national), le nom tel que déposé, l'empreinte, l'auteur —
--    et écrit le fichier dans la même transaction : un fichier importé a toujours sa
--    ligne. La version nomme l'import par son identifiant (importe_id), d'une commune de
--    son périmètre, et la base vérifie que la provenance recopiée est bien la sienne.
--
-- 2. LA PROVENANCE NE S'EFFACE PLUS. La migration 116 laissait passer un UPDATE qui
--    remettait edite_depuis_version_id à NULL (pour ON DELETE SET NULL). Une version
--    n'est jamais effacée (aucun droit DELETE) : la clé passe en ON DELETE RESTRICT, et
--    tout changement de la provenance est refusé, NULL compris.
-- =============================================================================

CREATE TABLE IF NOT EXISTS imports_editeur (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    commune_id  TEXT REFERENCES communes(id) ON DELETE CASCADE,
    nom         TEXT NOT NULL CHECK (length(btrim(nom)) BETWEEN 1 AND 255),
    sha256      TEXT NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    chemin      TEXT NOT NULL,
    taille      INTEGER NOT NULL CHECK (taille > 0),
    cree_par    UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT imports_editeur_chemin CHECK (chemin = '_formulaires_terrain/' || left(sha256, 2) || '/' || sha256 || '.xlsx')
);
CREATE INDEX IF NOT EXISTS ix_imports_editeur_commune ON imports_editeur (commune_id);

COMMENT ON TABLE imports_editeur IS
  'Jalon F, F8.2 : un XLSForm ouvert dans l''éditeur de formulaires (POST /formulaires-terrain/editeur/import), inscrit avec son fichier, dans la même transaction. '
  'Une version de l''éditeur qui en part le nomme (formulaires_terrain_versions.importe_id). Jamais modifié, jamais effacé par l''application (migration 117).';
COMMENT ON COLUMN imports_editeur.commune_id IS
  'La commune qui a importé (son directeur) ; NULL : la FNCT, pour un formulaire national. Une version ne part que d''un import de son périmètre.';
COMMENT ON COLUMN imports_editeur.nom IS 'Le nom du fichier tel que déposé (nomFichier), recopié dans la version qui en part.';
COMMENT ON COLUMN imports_editeur.sha256 IS 'L''empreinte SHA-256 du fichier ; le fichier est rangé par elle sur le volume (chemin).';
COMMENT ON COLUMN imports_editeur.chemin IS 'Le fichier sur le volume de stockage, rangé par son empreinte (_formulaires_terrain/xx/<sha256>.xlsx) : jamais réécrit.';
COMMENT ON COLUMN imports_editeur.taille IS 'La taille du fichier, en octets.';
COMMENT ON COLUMN imports_editeur.cree_par IS 'Le compte qui a importé (NULL s''il a été effacé depuis).';

-- Figé : seul cree_par peut passer à NULL, quand le compte est effacé (ON DELETE SET NULL).
CREATE OR REPLACE FUNCTION app.import_editeur_fige() RETURNS trigger
  LANGUAGE plpgsql AS
$$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.commune_id IS DISTINCT FROM OLD.commune_id OR NEW.nom IS DISTINCT FROM OLD.nom
     OR NEW.sha256 IS DISTINCT FROM OLD.sha256 OR NEW.chemin IS DISTINCT FROM OLD.chemin OR NEW.taille IS DISTINCT FROM OLD.taille
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR (NEW.cree_par IS DISTINCT FROM OLD.cree_par AND NEW.cree_par IS NOT NULL) THEN
    RAISE EXCEPTION 'VERSION_FIGEE: un import de l''éditeur ne change jamais.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
COMMENT ON FUNCTION app.import_editeur_fige() IS 'F8.2 : un import de l''éditeur ne change jamais ; seul son auteur passe à NULL quand le compte est effacé (migration 117).';
DROP TRIGGER IF EXISTS trg_import_editeur_fige ON imports_editeur;
CREATE TRIGGER trg_import_editeur_fige BEFORE UPDATE ON imports_editeur FOR EACH ROW EXECUTE FUNCTION app.import_editeur_fige();

-- Le directeur importe et lit pour sa commune (son périmètre réel) ; la FNCT, pour le
-- national, et lit tout. Ni prestataire, ni citoyen, ni agent de terrain.
ALTER TABLE imports_editeur ENABLE ROW LEVEL SECURITY;
ALTER TABLE imports_editeur FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS imports_editeur_select ON imports_editeur;
CREATE POLICY imports_editeur_select ON imports_editeur FOR SELECT USING (
  app.is_fnct() OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id)));
DROP POLICY IF EXISTS imports_editeur_insert ON imports_editeur;
CREATE POLICY imports_editeur_insert ON imports_editeur FOR INSERT WITH CHECK (
  cree_par = app.current_user_id()
  AND ((commune_id IS NULL AND app.is_fnct()) OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id))));
GRANT SELECT, INSERT ON imports_editeur TO siipi_app;
REVOKE UPDATE, DELETE, TRUNCATE ON imports_editeur FROM siipi_app;

DO $$
BEGIN
  EXECUTE 'DROP TRIGGER IF EXISTS trg_audit_imports_editeur ON imports_editeur';
  EXECUTE 'CREATE TRIGGER trg_audit_imports_editeur AFTER INSERT OR UPDATE OR DELETE ON imports_editeur FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement()';
END $$;

-- ---------------------------------------------------------------------------
-- La version nomme l'import ; la provenance ne change jamais, NULL compris
-- ---------------------------------------------------------------------------
ALTER TABLE formulaires_terrain_versions
  ADD COLUMN IF NOT EXISTS importe_id UUID;
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_importe_id_fkey;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_importe_id_fkey
  FOREIGN KEY (importe_id) REFERENCES imports_editeur(id) ON DELETE RESTRICT;
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_importe_id;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_importe_id CHECK (
  importe_id IS NULL OR importe_fichier_sha256 IS NOT NULL);
COMMENT ON COLUMN formulaires_terrain_versions.importe_id IS
  'F8.2 : l''import de l''éditeur (imports_editeur) dont cette version est partie, de son périmètre ; nom, empreinte et chemin (importe_fichier_*) en sont recopiés. '
  'Obligatoire pour toute version inscrite avec un fichier importé depuis la migration 117. Ne change jamais.';
COMMENT ON COLUMN formulaires_terrain_versions.importe_fichier_nom IS
  'F8.2 : le nom du XLSForm importé dans l''éditeur dont cette version est partie (origine editeur), tel que déposé — recopié de l''import (importe_id). Ne change jamais.';

-- Une version n'est jamais effacée : sa version de départ non plus.
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_edite_depuis_version_id_fkey;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_edite_depuis_version_id_fkey
  FOREIGN KEY (edite_depuis_version_id) REFERENCES formulaires_terrain_versions(id) ON DELETE RESTRICT;
COMMENT ON COLUMN formulaires_terrain_versions.edite_depuis_version_id IS
  'F8.2 : la version du même formulaire que l''éditeur a ouverte pour en faire celle-ci (origine editeur). Null pour une version partie de rien, '
  'd''un formulaire type (voir formulaires_terrain.copie_de_version_id) ou d''un fichier importé. Ne change jamais, NULL compris (migration 117) ; '
  'la version de départ ne s''efface pas (ON DELETE RESTRICT).';

CREATE OR REPLACE FUNCTION app.formulaire_terrain_version_provenance() RETURNS trigger
  LANGUAGE plpgsql AS
$$
DECLARE
  v_commune TEXT;
  v_import  RECORD;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- Aucune exception : la remise à NULL qu'admettait la migration 116 effaçait la provenance.
    IF NEW.edite_depuis_version_id IS DISTINCT FROM OLD.edite_depuis_version_id
       OR NEW.importe_id IS DISTINCT FROM OLD.importe_id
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
  -- Un fichier importé se dit par son import, du périmètre du formulaire, recopié tel quel.
  -- (Ce déclencheur passe avant celui qui pose commune_id : la commune se lit au formulaire.)
  IF NEW.importe_fichier_sha256 IS NOT NULL OR NEW.importe_id IS NOT NULL THEN
    SELECT f.commune_id INTO v_commune FROM formulaires_terrain f WHERE f.id = NEW.formulaire_id;
    SELECT i.commune_id, i.nom, i.sha256, i.chemin INTO v_import FROM imports_editeur i WHERE i.id = NEW.importe_id;
    IF NEW.importe_id IS NULL OR NOT FOUND
       OR v_import.commune_id IS DISTINCT FROM v_commune
       OR v_import.nom IS DISTINCT FROM NEW.importe_fichier_nom
       OR v_import.sha256 IS DISTINCT FROM NEW.importe_fichier_sha256
       OR v_import.chemin IS DISTINCT FROM NEW.importe_fichier_chemin THEN
      RAISE EXCEPTION 'VERSION_FIGEE: une version part d''un fichier importé dans l''éditeur de son périmètre, nommé par son import (importe_id), son nom et son empreinte recopiés tels quels.'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
COMMENT ON FUNCTION app.formulaire_terrain_version_provenance() IS
  'F8.2 : la version qu''ouvre l''éditeur est du même formulaire ; un fichier importé se dit par son import, du périmètre du formulaire, recopié tel quel ; '
  'la provenance d''une version (edite_depuis_version_id, importe_id, importe_fichier_*) ne change jamais, NULL compris (migrations 116 et 117).';
