-- =============================================================================
-- 112 — Jalon F, F1b : l'éditeur simple de formulaires dans SIIPI.
-- docs/specs_metier/SPEC_F_releve_terrain.md § F1b ; format de la définition :
-- docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md.
--
-- L'ÉDITEUR NE FAIT PAS UN SECOND FORMAT. Ce qu'il construit est écrit en
-- XLSForm par l'API (services/xlsformEcriture.ts), puis RELU par le même
-- contrôle que le téléversement (services/xlsform.ts) : la définition gardée
-- est celle que le contrôle de F1 produit, et le classeur écrit est le
-- « fichier d'origine » de la version, celui qu'on rouvre dans Kobo. Une
-- définition éditée qui sort du sous-ensemble du cadrage est refusée comme un
-- fichier qui en sortirait.
--
-- 1. UNE TROISIÈME ORIGINE : `editeur`. Une version née de l'éditeur, à côté
--    du téléversement et de la copie (F1.7). Elle suit le même cycle :
--    brouillon → publiée → retirée, une seule publiée par formulaire.
-- 2. UN BROUILLON DE L'ÉDITEUR SE RÉENREGISTRE. On enregistre plusieurs fois
--    en concevant un formulaire : chaque enregistrement ne doit pas créer une
--    version. Un brouillon `editeur` reçoit donc une nouvelle définition ET le
--    classeur qui va avec (nom, chemin, empreinte, taille), tant qu'il est
--    brouillon ; le classeur précédent reste sur le volume (rangé par son
--    empreinte, rien ne s'efface). Un brouillon téléversé ou copié garde son
--    fichier : sa définition et son fichier diraient sinon deux choses
--    différentes ; l'éditeur en fait une version nouvelle. Une version publiée
--    ou retirée ne change plus, quelle que soit son origine.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. L'origine `editeur`
-- ---------------------------------------------------------------------------
ALTER TABLE formulaires_terrain_versions DROP CONSTRAINT IF EXISTS formulaires_terrain_versions_origine;
ALTER TABLE formulaires_terrain_versions ADD CONSTRAINT formulaires_terrain_versions_origine
  CHECK (origine IN ('televersement', 'copie', 'editeur'));

COMMENT ON COLUMN formulaires_terrain_versions.origine IS
  'televersement : un fichier déposé ; copie : la copie d''une version d''un autre formulaire (F1.7), avec sa définition et son fichier ; '
  'editeur : conçue dans l''éditeur de SIIPI (F1b), le fichier étant le XLSForm que l''API en a écrit puis relu par le contrôle de F1 (migration 113).';
COMMENT ON COLUMN formulaires_terrain_versions.fichier_chemin IS
  'Le fichier d''origine, sur le volume de stockage, rangé par son empreinte : rouvert dans Kobo, jamais réécrit. Une copie pointe sur le même fichier. '
  'Un brouillon de l''éditeur (origine editeur) pointe sur le classeur de son dernier enregistrement ; les précédents restent sur le volume (migration 113).';

-- ---------------------------------------------------------------------------
-- 2. Le brouillon de l'éditeur se réenregistre
-- ---------------------------------------------------------------------------
-- Reprise de la fonction de la migration 109 : seule change la règle du fichier,
-- qui suit la définition d'un brouillon de l'éditeur.
CREATE OR REPLACE FUNCTION app.formulaire_terrain_version_figee() RETURNS trigger
  LANGUAGE plpgsql AS
$$
DECLARE
  -- Un brouillon de l'éditeur : son classeur est écrit d'après sa définition, il la suit.
  v_fichier_suit boolean := OLD.etat = 'brouillon' AND OLD.origine = 'editeur' AND NEW.etat = 'brouillon';
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.formulaire_id IS DISTINCT FROM OLD.formulaire_id
     OR NEW.commune_id IS DISTINCT FROM OLD.commune_id OR NEW.numero IS DISTINCT FROM OLD.numero
     OR NEW.origine IS DISTINCT FROM OLD.origine OR NEW.copie_de_version_id IS DISTINCT FROM OLD.copie_de_version_id
     OR NEW.televerse_par IS DISTINCT FROM OLD.televerse_par OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'VERSION_FIGEE: le numéro et l''origine d''une version ne changent jamais. Enregistrez une nouvelle version.'
      USING ERRCODE = 'P0001';
  END IF;
  IF NOT v_fichier_suit
     AND (NEW.fichier_nom IS DISTINCT FROM OLD.fichier_nom OR NEW.fichier_chemin IS DISTINCT FROM OLD.fichier_chemin
          OR NEW.fichier_sha256 IS DISTINCT FROM OLD.fichier_sha256 OR NEW.fichier_taille IS DISTINCT FROM OLD.fichier_taille) THEN
    RAISE EXCEPTION 'VERSION_FIGEE: le fichier d''une version ne change pas (seul celui d''un brouillon de l''éditeur suit sa définition). Enregistrez une nouvelle version.'
      USING ERRCODE = 'P0001';
  END IF;
  IF NOT v_fichier_suit AND OLD.origine = 'editeur' AND OLD.etat = 'brouillon'
     AND (NEW.definition IS DISTINCT FROM OLD.definition OR NEW.avis IS DISTINCT FROM OLD.avis) THEN
    -- Une définition qui changerait au moment même de la publication ou du retrait :
    -- la version publiée ne serait pas celle que l'on a relue.
    RAISE EXCEPTION 'VERSION_FIGEE: une définition ne change pas en même temps que l''état de sa version.' USING ERRCODE = 'P0001';
  END IF;
  IF OLD.etat <> 'brouillon' AND (NEW.definition IS DISTINCT FROM OLD.definition OR NEW.avis IS DISTINCT FROM OLD.avis
                                  OR NEW.version_xlsform IS DISTINCT FROM OLD.version_xlsform) THEN
    RAISE EXCEPTION 'VERSION_FIGEE: la version % est %, sa définition ne se modifie plus. Enregistrez une nouvelle version.',
      OLD.numero, CASE OLD.etat WHEN 'publie' THEN 'publiée' ELSE 'retirée' END USING ERRCODE = 'P0001';
  END IF;
  IF NEW.etat IS DISTINCT FROM OLD.etat
     AND NOT ((OLD.etat = 'brouillon' AND NEW.etat IN ('publie', 'retire')) OR (OLD.etat = 'publie' AND NEW.etat = 'retire')) THEN
    RAISE EXCEPTION 'VERSION_FIGEE: une version % ne devient pas %. Une version retirée le reste ; publiez une nouvelle version.',
      OLD.etat, NEW.etat USING ERRCODE = 'P0001';
  END IF;
  IF (OLD.publie_le IS NOT NULL AND (NEW.publie_le IS DISTINCT FROM OLD.publie_le OR NEW.publie_par IS DISTINCT FROM OLD.publie_par))
     OR (OLD.retire_le IS NOT NULL AND (NEW.retire_le IS DISTINCT FROM OLD.retire_le OR NEW.retire_par IS DISTINCT FROM OLD.retire_par
                                        OR NEW.motif_retrait IS DISTINCT FROM OLD.motif_retrait)) THEN
    RAISE EXCEPTION 'VERSION_FIGEE: une publication ou un retrait inscrit ne se réécrit pas.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
-- Le déclencheur de la migration 109 appelle déjà cette fonction ; il est reposé
-- pour que la migration se suffise.
DROP TRIGGER IF EXISTS trg_formulaires_terrain_versions_figee ON formulaires_terrain_versions;
CREATE TRIGGER trg_formulaires_terrain_versions_figee BEFORE UPDATE ON formulaires_terrain_versions
  FOR EACH ROW EXECUTE FUNCTION app.formulaire_terrain_version_figee();

COMMENT ON FUNCTION app.formulaire_terrain_version_figee() IS
  'Une version publiée ne se modifie plus ; le numéro, l''origine et l''auteur ne changent jamais ; le fichier ne change pas, sauf celui d''un '
  'brouillon de l''éditeur, qui suit sa définition (migrations 109 et 113).';

-- Le fichier d'un brouillon de l'éditeur se remplace : le privilège de colonne
-- le permet, le déclencheur ci-dessus dit quand.
GRANT UPDATE (fichier_nom, fichier_chemin, fichier_sha256, fichier_taille) ON formulaires_terrain_versions TO siipi_app;
