-- =============================================================================
-- 105 — Jalon F, F1 : les formulaires de terrain dans SIIPI
-- (docs/specs_metier/SPEC_F_releve_terrain.md § F1 ; cadrage F0, §§ 3 et 4 :
-- docs/specs_metier/jalon_f/F0_CADRAGE.md).
--
-- UN FORMULAIRE, DES VERSIONS NUMÉROTÉES. Chaque téléversement d'un XLSForm crée
-- une version (1, 2, 3…) : brouillon, publiée, retirée. UNE VERSION PUBLIÉE NE SE
-- MODIFIE PLUS — la base le tient (déclencheur), pas seulement l'écran : sa
-- définition, son fichier et son numéro sont figés, seul son retrait s'inscrit.
-- Publier une version retire la précédente publiée (une seule en service par
-- formulaire) : une collecte commencée sous l'ancienne se termine avec elle
-- (cadrage § 6), et la version retirée reste lisible.
--
-- LA DÉFINITION JSON EST LA SEULE FORME QUE LIT L'APPLICATION. Le service
-- `src/services/xlsform.ts` la produit à partir du classeur ; son format est le
-- contrat de docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md. Le fichier
-- d'origine est gardé tel quel sur le volume de stockage, rangé par son
-- empreinte (`_formulaires_terrain/<2 premiers caractères>/<sha256>.xlsx`), pour
-- être rouvert dans Kobo : la table `fichiers` exige une commune, qu'un
-- formulaire national n'a pas. Un même fichier n'est écrit qu'une fois.
--
-- NATIONAL OU COMMUNAL. Un formulaire de la FNCT (commune_id NULL) s'affecte à
-- toutes les communes ou à une liste ; un formulaire conçu par une commune reste
-- dans sa commune, et la FNCT le lit sans le modifier (la commune décide). Un
-- formulaire « type » est national : la bibliothèque où toute commune lit, et
-- copie ; la copie est un formulaire à part, avec ses propres versions.
--
-- RIEN NE S'EFFACE : un formulaire n'a pas de suppression, une version se
-- retire avec un motif, une affectation se clôt (retire_le).
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Le formulaire
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS formulaires_terrain (
    id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    commune_id            TEXT REFERENCES communes(id) ON DELETE CASCADE,
    code                  TEXT NOT NULL,
    titre_fr              TEXT NOT NULL,
    titre_ar              TEXT,
    est_type              BOOLEAN NOT NULL DEFAULT false,
    copie_de_version_id   UUID,
    cree_par              UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at            TIMESTAMPTZ,
    deleted_by            UUID REFERENCES users(id) ON DELETE SET NULL,
    CONSTRAINT formulaires_terrain_code_valide CHECK (code ~ '^[A-Za-z_][A-Za-z0-9_.-]{0,99}$'),
    CONSTRAINT formulaires_terrain_titre CHECK (length(btrim(titre_fr)) BETWEEN 1 AND 200 AND (titre_ar IS NULL OR length(titre_ar) <= 200)),
    -- La bibliothèque des formulaires types est nationale : une commune n'impose
    -- pas son formulaire aux autres ; la FNCT le reprend par une copie.
    CONSTRAINT formulaires_terrain_type_national CHECK (NOT est_type OR commune_id IS NULL)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_formulaires_terrain_code
  ON formulaires_terrain (COALESCE(commune_id, ''), code) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS ix_formulaires_terrain_commune ON formulaires_terrain (commune_id);

COMMENT ON TABLE formulaires_terrain IS
  'Jalon F, F1 : un formulaire de terrain (XLSForm). National (commune_id NULL, la FNCT) ou communal (la commune, dans sa commune seulement). Ses versions sont dans formulaires_terrain_versions ; jamais supprimé.';
COMMENT ON COLUMN formulaires_terrain.commune_id IS
  'La commune qui a conçu le formulaire ; NULL pour un formulaire de la FNCT, qui s''affecte (formulaires_terrain_affectations).';
COMMENT ON COLUMN formulaires_terrain.code IS
  'Identifiant du formulaire dans SIIPI, unique dans son périmètre (une commune, ou le national). Pris du form_id du premier fichier ; une copie le garde ou en reçoit un autre.';
COMMENT ON COLUMN formulaires_terrain.est_type IS
  'Formulaire type (F1.7) : de la bibliothèque nationale, lisible par toute commune, qui le copie pour l''adapter. National seulement.';
COMMENT ON COLUMN formulaires_terrain.copie_de_version_id IS
  'La version dont ce formulaire est la copie (F1.7) ; NULL pour un formulaire né d''un téléversement.';

-- ---------------------------------------------------------------------------
-- 2. Les versions
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS formulaires_terrain_versions (
    id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    formulaire_id         UUID NOT NULL REFERENCES formulaires_terrain(id) ON DELETE CASCADE,
    commune_id            TEXT REFERENCES communes(id) ON DELETE CASCADE,
    numero                INTEGER NOT NULL,
    etat                  TEXT NOT NULL DEFAULT 'brouillon',
    origine               TEXT NOT NULL,
    definition            JSONB NOT NULL,
    avis                  JSONB NOT NULL DEFAULT '[]'::jsonb,
    version_xlsform       TEXT,
    fichier_nom           TEXT NOT NULL,
    fichier_chemin        TEXT NOT NULL,
    fichier_sha256        TEXT NOT NULL,
    fichier_taille        INTEGER NOT NULL,
    copie_de_version_id   UUID REFERENCES formulaires_terrain_versions(id) ON DELETE SET NULL,
    televerse_par         UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    publie_le             TIMESTAMPTZ,
    publie_par            UUID REFERENCES users(id) ON DELETE SET NULL,
    retire_le             TIMESTAMPTZ,
    retire_par            UUID REFERENCES users(id) ON DELETE SET NULL,
    motif_retrait         TEXT,
    CONSTRAINT formulaires_terrain_versions_numero UNIQUE (formulaire_id, numero),
    CONSTRAINT formulaires_terrain_versions_numero_positif CHECK (numero >= 1),
    CONSTRAINT formulaires_terrain_versions_etat CHECK (etat IN ('brouillon', 'publie', 'retire')),
    CONSTRAINT formulaires_terrain_versions_origine CHECK (origine IN ('televersement', 'copie')),
    CONSTRAINT formulaires_terrain_versions_copie CHECK (origine = 'copie' OR copie_de_version_id IS NULL),
    CONSTRAINT formulaires_terrain_versions_definition CHECK (jsonb_typeof(definition) = 'object' AND definition ? 'format' AND definition ? 'questions'),
    CONSTRAINT formulaires_terrain_versions_avis CHECK (jsonb_typeof(avis) = 'array'),
    CONSTRAINT formulaires_terrain_versions_fichier CHECK (
      fichier_sha256 ~ '^[0-9a-f]{64}$'
      AND fichier_taille > 0 AND fichier_taille <= 8 * 1024 * 1024
      AND fichier_chemin = '_formulaires_terrain/' || substr(fichier_sha256, 1, 2) || '/' || fichier_sha256 || '.xlsx'
      AND length(btrim(fichier_nom)) BETWEEN 1 AND 255),
    -- Les dates disent l'état : un brouillon n'a été ni publié ni retiré, une
    -- version publiée l'a été, une version retirée porte son motif.
    CONSTRAINT formulaires_terrain_versions_dates CHECK (
      CASE etat
        WHEN 'brouillon' THEN publie_le IS NULL AND retire_le IS NULL AND motif_retrait IS NULL
        WHEN 'publie'    THEN publie_le IS NOT NULL AND retire_le IS NULL AND motif_retrait IS NULL
        ELSE retire_le IS NOT NULL AND length(btrim(coalesce(motif_retrait, ''))) BETWEEN 3 AND 500
      END)
);
-- Une seule version en service par formulaire : celle que télécharge le téléphone.
CREATE UNIQUE INDEX IF NOT EXISTS uq_formulaires_terrain_version_publiee
  ON formulaires_terrain_versions (formulaire_id) WHERE etat = 'publie';
CREATE INDEX IF NOT EXISTS ix_formulaires_terrain_versions_commune ON formulaires_terrain_versions (commune_id);

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'formulaires_terrain_copie_de_fk') THEN
    ALTER TABLE formulaires_terrain ADD CONSTRAINT formulaires_terrain_copie_de_fk
      FOREIGN KEY (copie_de_version_id) REFERENCES formulaires_terrain_versions(id) ON DELETE SET NULL;
  END IF;
END $$;

COMMENT ON TABLE formulaires_terrain_versions IS
  'Jalon F, F1.4 : les versions numérotées d''un formulaire de terrain. Brouillon → publiée → retirée (ou brouillon → retirée). Publiée, elle ne se modifie plus (déclencheur trg_formulaires_terrain_versions_figee) ; une seule publiée par formulaire.';
COMMENT ON COLUMN formulaires_terrain_versions.commune_id IS
  'Recopiée du formulaire à l''inscription (déclencheur) : le cloisonnement se lit sur la ligne même. NULL pour un formulaire national.';
COMMENT ON COLUMN formulaires_terrain_versions.definition IS
  'La définition JSON, seule forme que lit l''application mobile (format siipi-formulaire/1, docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md). Figée dès la publication.';
COMMENT ON COLUMN formulaires_terrain_versions.avis IS
  'Les avis du contrôle (ce qui est accepté mais mérite d''être dit : libellé arabe absent, contrainte sans message, style Kobo ignoré…), gardés avec la version.';
COMMENT ON COLUMN formulaires_terrain_versions.version_xlsform IS
  'La valeur « version » de la feuille settings du fichier, telle quelle. Le numéro de SIIPI est « numero ».';
COMMENT ON COLUMN formulaires_terrain_versions.fichier_chemin IS
  'Le fichier d''origine, sur le volume de stockage, rangé par son empreinte : rouvert dans Kobo, jamais réécrit. Une copie pointe sur le même fichier.';
COMMENT ON COLUMN formulaires_terrain_versions.origine IS
  'televersement : un fichier déposé ; copie : la copie d''une version d''un autre formulaire (F1.7), avec sa définition et son fichier.';

-- La commune de la version est celle de son formulaire, jamais une autre.
CREATE OR REPLACE FUNCTION app.formulaire_terrain_version_commune() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
BEGIN
  SELECT commune_id INTO NEW.commune_id FROM formulaires_terrain WHERE id = NEW.formulaire_id;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_formulaires_terrain_versions_commune ON formulaires_terrain_versions;
CREATE TRIGGER trg_formulaires_terrain_versions_commune BEFORE INSERT ON formulaires_terrain_versions
  FOR EACH ROW EXECUTE FUNCTION app.formulaire_terrain_version_commune();

-- UNE VERSION PUBLIÉE NE SE MODIFIE PLUS. Ce qui naît avec la version ne change
-- jamais ; la définition d'un brouillon peut être remplacée (l'éditeur de F1b
-- le fera), plus après sa publication ; l'état n'avance que dans un sens.
CREATE OR REPLACE FUNCTION app.formulaire_terrain_version_figee() RETURNS trigger
  LANGUAGE plpgsql AS
$$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.formulaire_id IS DISTINCT FROM OLD.formulaire_id
     OR NEW.commune_id IS DISTINCT FROM OLD.commune_id OR NEW.numero IS DISTINCT FROM OLD.numero
     OR NEW.origine IS DISTINCT FROM OLD.origine OR NEW.fichier_nom IS DISTINCT FROM OLD.fichier_nom
     OR NEW.fichier_chemin IS DISTINCT FROM OLD.fichier_chemin OR NEW.fichier_sha256 IS DISTINCT FROM OLD.fichier_sha256
     OR NEW.fichier_taille IS DISTINCT FROM OLD.fichier_taille OR NEW.copie_de_version_id IS DISTINCT FROM OLD.copie_de_version_id
     OR NEW.televerse_par IS DISTINCT FROM OLD.televerse_par OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'VERSION_FIGEE: le numéro, le fichier et l''origine d''une version ne changent jamais. Téléversez une nouvelle version.'
      USING ERRCODE = 'P0001';
  END IF;
  IF OLD.etat <> 'brouillon' AND (NEW.definition IS DISTINCT FROM OLD.definition OR NEW.avis IS DISTINCT FROM OLD.avis
                                  OR NEW.version_xlsform IS DISTINCT FROM OLD.version_xlsform) THEN
    RAISE EXCEPTION 'VERSION_FIGEE: la version % est %, sa définition ne se modifie plus. Téléversez une nouvelle version.',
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
DROP TRIGGER IF EXISTS trg_formulaires_terrain_versions_figee ON formulaires_terrain_versions;
CREATE TRIGGER trg_formulaires_terrain_versions_figee BEFORE UPDATE ON formulaires_terrain_versions
  FOR EACH ROW EXECUTE FUNCTION app.formulaire_terrain_version_figee();

-- ---------------------------------------------------------------------------
-- 3. L'affectation d'un formulaire national
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS formulaires_terrain_affectations (
    id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    formulaire_id         UUID NOT NULL REFERENCES formulaires_terrain(id) ON DELETE CASCADE,
    commune_id            TEXT REFERENCES communes(id) ON DELETE CASCADE,
    affecte_par           UUID REFERENCES users(id) ON DELETE SET NULL,
    affecte_le            TIMESTAMPTZ NOT NULL DEFAULT now(),
    retire_le             TIMESTAMPTZ,
    retire_par            UUID REFERENCES users(id) ON DELETE SET NULL,
    CONSTRAINT formulaires_terrain_affectations_dates CHECK (retire_le IS NULL OR retire_le >= affecte_le)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_formulaires_terrain_affectation_en_cours
  ON formulaires_terrain_affectations (formulaire_id, COALESCE(commune_id, '*')) WHERE retire_le IS NULL;
CREATE INDEX IF NOT EXISTS ix_formulaires_terrain_affectations_commune ON formulaires_terrain_affectations (commune_id);

COMMENT ON TABLE formulaires_terrain_affectations IS
  'Jalon F, F1.5 : un formulaire national affecté à toutes les communes (commune_id NULL) ou à une commune. Par la FNCT seule ; une affectation se clôt (retire_le), jamais effacée. Un formulaire communal ne s''affecte pas : il reste dans sa commune.';
COMMENT ON COLUMN formulaires_terrain_affectations.commune_id IS
  'La commune à qui le formulaire est affecté ; NULL : toutes les communes.';

-- Une affectation vise un formulaire national, non retiré, qui a une version
-- publiée ; elle ne se modifie ensuite que pour se clore.
CREATE OR REPLACE FUNCTION app.formulaire_terrain_affectation_controle() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  v_f formulaires_terrain;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.formulaire_id IS DISTINCT FROM OLD.formulaire_id OR NEW.commune_id IS DISTINCT FROM OLD.commune_id
       OR NEW.affecte_le IS DISTINCT FROM OLD.affecte_le OR NEW.affecte_par IS DISTINCT FROM OLD.affecte_par
       OR (OLD.retire_le IS NOT NULL AND (NEW.retire_le IS DISTINCT FROM OLD.retire_le OR NEW.retire_par IS DISTINCT FROM OLD.retire_par)) THEN
      RAISE EXCEPTION 'AFFECTATION_FIGEE: une affectation ne se modifie pas, elle se clôt une fois.' USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
  END IF;
  SELECT * INTO v_f FROM formulaires_terrain WHERE id = NEW.formulaire_id;
  IF v_f.id IS NULL OR v_f.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'AFFECTATION_REFUSEE: formulaire introuvable.' USING ERRCODE = 'P0001';
  END IF;
  IF v_f.commune_id IS NOT NULL THEN
    RAISE EXCEPTION 'AFFECTATION_REFUSEE: un formulaire conçu par une commune reste dans cette commune ; il ne s''affecte pas à d''autres. La FNCT peut le copier en formulaire national.'
      USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM formulaires_terrain_versions WHERE formulaire_id = NEW.formulaire_id AND etat = 'publie') THEN
    RAISE EXCEPTION 'AFFECTATION_REFUSEE: le formulaire n''a aucune version publiée. Publiez une version, puis affectez-le.'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_formulaires_terrain_affectations_controle ON formulaires_terrain_affectations;
CREATE TRIGGER trg_formulaires_terrain_affectations_controle BEFORE INSERT OR UPDATE ON formulaires_terrain_affectations
  FOR EACH ROW EXECUTE FUNCTION app.formulaire_terrain_affectation_controle();

-- Le formulaire national est-il affecté (aujourd'hui) à une commune du périmètre
-- de l'appelant, ou à toutes ? SECURITY DEFINER : la politique de lecture des
-- formulaires l'appelle, et lire les affectations sous leur propre politique
-- depuis là ferait dépendre l'une de l'autre.
CREATE OR REPLACE FUNCTION app.formulaire_terrain_affecte(p_formulaire uuid) RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT EXISTS (
    SELECT 1 FROM formulaires_terrain_affectations a
     WHERE a.formulaire_id = p_formulaire AND a.retire_le IS NULL
       AND (a.commune_id IS NULL OR a.commune_id = ANY (app.mes_communes())))
$$;
GRANT EXECUTE ON FUNCTION app.formulaire_terrain_affecte(uuid) TO siipi_app;
COMMENT ON FUNCTION app.formulaire_terrain_affecte(uuid) IS
  'Vrai si le formulaire national est affecté, sans clôture, à toutes les communes ou à une commune de app.mes_communes() (rattachements compris).';

-- ---------------------------------------------------------------------------
-- 4. Les gestes : publier, retirer
-- ---------------------------------------------------------------------------
-- SECURITY INVOKER : les politiques de l'appelant s'appliquent, la fonction ne
-- fait que tenir l'ordre des écritures sous un même verrou.
CREATE OR REPLACE FUNCTION app.publier_version_formulaire(p_version uuid) RETURNS formulaires_terrain_versions
  LANGUAGE plpgsql SET search_path = public, pg_temp AS
$$
DECLARE
  v formulaires_terrain_versions;
  v_publiee formulaires_terrain_versions;
BEGIN
  SELECT * INTO v FROM formulaires_terrain_versions WHERE id = p_version;
  IF v.id IS NULL THEN
    RAISE EXCEPTION 'VERSION_INTROUVABLE: version introuvable.' USING ERRCODE = 'P0001';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('formulaire_terrain:' || v.formulaire_id::text));
  SELECT * INTO v FROM formulaires_terrain_versions WHERE id = p_version;
  IF v.etat <> 'brouillon' THEN
    RAISE EXCEPTION 'VERSION_FIGEE: la version % est déjà %. Seul un brouillon se publie.',
      v.numero, CASE v.etat WHEN 'publie' THEN 'publiée' ELSE 'retirée' END USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_publiee FROM formulaires_terrain_versions WHERE formulaire_id = v.formulaire_id AND etat = 'publie';
  IF v_publiee.id IS NOT NULL AND v_publiee.numero > v.numero THEN
    RAISE EXCEPTION 'VERSION_FIGEE: la version %, plus récente, est déjà publiée. Téléversez une nouvelle version plutôt que de republier une ancienne.',
      v_publiee.numero USING ERRCODE = 'P0001';
  END IF;
  IF v_publiee.id IS NOT NULL THEN
    UPDATE formulaires_terrain_versions
       SET etat = 'retire', retire_le = now(), retire_par = app.current_user_id(),
           motif_retrait = 'Remplacée par la version ' || v.numero || '.'
     WHERE id = v_publiee.id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'VERSION_INTROUVABLE: version introuvable.' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  UPDATE formulaires_terrain_versions
     SET etat = 'publie', publie_le = now(), publie_par = app.current_user_id()
   WHERE id = p_version
  RETURNING * INTO v;
  IF v.id IS NULL THEN
    RAISE EXCEPTION 'VERSION_INTROUVABLE: version introuvable.' USING ERRCODE = 'P0001';
  END IF;
  UPDATE formulaires_terrain SET updated_at = now() WHERE id = v.formulaire_id;
  RETURN v;
END;
$$;
GRANT EXECUTE ON FUNCTION app.publier_version_formulaire(uuid) TO siipi_app;
COMMENT ON FUNCTION app.publier_version_formulaire(uuid) IS
  'Brouillon → publiée, sous le verrou du formulaire ; la version publiée jusque-là est retirée (« Remplacée par la version n »). Une version plus ancienne que la publiée ne se publie pas. Sous les politiques de l''appelant.';

CREATE OR REPLACE FUNCTION app.retirer_version_formulaire(p_version uuid, p_motif text) RETURNS formulaires_terrain_versions
  LANGUAGE plpgsql SET search_path = public, pg_temp AS
$$
DECLARE
  v formulaires_terrain_versions;
BEGIN
  SELECT * INTO v FROM formulaires_terrain_versions WHERE id = p_version;
  IF v.id IS NULL THEN
    RAISE EXCEPTION 'VERSION_INTROUVABLE: version introuvable.' USING ERRCODE = 'P0001';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('formulaire_terrain:' || v.formulaire_id::text));
  SELECT * INTO v FROM formulaires_terrain_versions WHERE id = p_version;
  IF v.etat = 'retire' THEN
    RAISE EXCEPTION 'VERSION_FIGEE: la version % est déjà retirée.', v.numero USING ERRCODE = 'P0001';
  END IF;
  IF length(btrim(coalesce(p_motif, ''))) < 3 THEN
    RAISE EXCEPTION 'MOTIF_REQUIS: un retrait se motive (3 caractères au moins).' USING ERRCODE = 'P0001';
  END IF;
  UPDATE formulaires_terrain_versions
     SET etat = 'retire', retire_le = now(), retire_par = app.current_user_id(), motif_retrait = btrim(p_motif)
   WHERE id = p_version
  RETURNING * INTO v;
  IF v.id IS NULL THEN
    RAISE EXCEPTION 'VERSION_INTROUVABLE: version introuvable.' USING ERRCODE = 'P0001';
  END IF;
  UPDATE formulaires_terrain SET updated_at = now() WHERE id = v.formulaire_id;
  RETURN v;
END;
$$;
GRANT EXECUTE ON FUNCTION app.retirer_version_formulaire(uuid, text) TO siipi_app;
COMMENT ON FUNCTION app.retirer_version_formulaire(uuid, text) IS
  'Brouillon ou publiée → retirée, avec un motif. La version reste lisible : une collecte faite sous elle s''accepte (cadrage F0 § 6).';

-- Les formulaires qu'une commune met en service aujourd'hui : les siens, publiés,
-- et les nationaux publiés qui lui sont affectés (ou à toutes). Ce que le
-- téléphone de ses agents téléchargera (F3).
CREATE OR REPLACE FUNCTION app.formulaires_terrain_en_service(p_commune text)
  RETURNS TABLE (formulaire_id uuid, version_id uuid, code text, titre_fr text, titre_ar text, numero integer,
                 version_xlsform text, publie_le timestamptz, provenance text)
  LANGUAGE sql STABLE SET search_path = public, pg_temp AS
$$
  SELECT f.id, v.id, f.code, f.titre_fr, f.titre_ar, v.numero, v.version_xlsform, v.publie_le,
         CASE WHEN f.commune_id IS NULL THEN 'nationale' ELSE 'commune' END
    FROM formulaires_terrain f
    JOIN formulaires_terrain_versions v ON v.formulaire_id = f.id AND v.etat = 'publie'
   WHERE f.deleted_at IS NULL
     AND (f.commune_id = p_commune
          OR (f.commune_id IS NULL AND EXISTS (
                SELECT 1 FROM formulaires_terrain_affectations a
                 WHERE a.formulaire_id = f.id AND a.retire_le IS NULL AND (a.commune_id IS NULL OR a.commune_id = p_commune))))
   ORDER BY f.titre_fr, f.code
$$;
GRANT EXECUTE ON FUNCTION app.formulaires_terrain_en_service(text) TO siipi_app;
COMMENT ON FUNCTION app.formulaires_terrain_en_service(text) IS
  'Les versions publiées en service dans une commune : ses formulaires et les nationaux qui lui sont affectés. Sous les politiques de l''appelant (SECURITY INVOKER).';

-- ---------------------------------------------------------------------------
-- 5. Cloisonnement et journal
-- ---------------------------------------------------------------------------
-- La FNCT écrit les formulaires nationaux et lit tout ; le directeur écrit ceux
-- de sa commune (app.peut_emettre_document : son périmètre réel) et lit les
-- nationaux types ou affectés ; ni prestataire ni citoyen ne voient rien. Les
-- brouillons d'un formulaire national restent à la FNCT.
ALTER TABLE formulaires_terrain ENABLE ROW LEVEL SECURITY;
ALTER TABLE formulaires_terrain FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS formulaires_terrain_select ON formulaires_terrain;
CREATE POLICY formulaires_terrain_select ON formulaires_terrain FOR SELECT USING (
  deleted_at IS NULL AND (
    app.is_fnct()
    OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id))
    OR (commune_id IS NULL AND app.current_role_name() = 'admin_commune' AND (est_type OR app.formulaire_terrain_affecte(id)))));
DROP POLICY IF EXISTS formulaires_terrain_insert ON formulaires_terrain;
CREATE POLICY formulaires_terrain_insert ON formulaires_terrain FOR INSERT WITH CHECK (
  (commune_id IS NULL AND app.is_fnct()) OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id)));
DROP POLICY IF EXISTS formulaires_terrain_update ON formulaires_terrain;
CREATE POLICY formulaires_terrain_update ON formulaires_terrain FOR UPDATE
  USING ((commune_id IS NULL AND app.is_fnct()) OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id)))
  WITH CHECK ((commune_id IS NULL AND app.is_fnct()) OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id)));
GRANT SELECT, INSERT ON formulaires_terrain TO siipi_app;
REVOKE UPDATE ON formulaires_terrain FROM siipi_app;
GRANT UPDATE (titre_fr, titre_ar, est_type, updated_at) ON formulaires_terrain TO siipi_app;
REVOKE DELETE, TRUNCATE ON formulaires_terrain FROM siipi_app;

ALTER TABLE formulaires_terrain_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE formulaires_terrain_versions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS formulaires_terrain_versions_select ON formulaires_terrain_versions;
CREATE POLICY formulaires_terrain_versions_select ON formulaires_terrain_versions FOR SELECT USING (
  app.is_fnct()
  OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id))
  OR (commune_id IS NULL AND etat <> 'brouillon'
      AND EXISTS (SELECT 1 FROM formulaires_terrain f WHERE f.id = formulaire_id)));
DROP POLICY IF EXISTS formulaires_terrain_versions_insert ON formulaires_terrain_versions;
CREATE POLICY formulaires_terrain_versions_insert ON formulaires_terrain_versions FOR INSERT WITH CHECK (
  (commune_id IS NULL AND app.is_fnct()) OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id)));
DROP POLICY IF EXISTS formulaires_terrain_versions_update ON formulaires_terrain_versions;
CREATE POLICY formulaires_terrain_versions_update ON formulaires_terrain_versions FOR UPDATE
  USING ((commune_id IS NULL AND app.is_fnct()) OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id)))
  WITH CHECK ((commune_id IS NULL AND app.is_fnct()) OR (commune_id IS NOT NULL AND app.peut_emettre_document(commune_id)));
GRANT SELECT, INSERT ON formulaires_terrain_versions TO siipi_app;
REVOKE UPDATE ON formulaires_terrain_versions FROM siipi_app;
-- Le reste passe par app.publier_version_formulaire et app.retirer_version_formulaire.
GRANT UPDATE (etat, definition, avis, version_xlsform, publie_le, publie_par, retire_le, retire_par, motif_retrait)
  ON formulaires_terrain_versions TO siipi_app;
REVOKE DELETE, TRUNCATE ON formulaires_terrain_versions FROM siipi_app;

ALTER TABLE formulaires_terrain_affectations ENABLE ROW LEVEL SECURITY;
ALTER TABLE formulaires_terrain_affectations FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS formulaires_terrain_affectations_select ON formulaires_terrain_affectations;
CREATE POLICY formulaires_terrain_affectations_select ON formulaires_terrain_affectations FOR SELECT USING (
  app.is_fnct()
  OR (app.current_role_name() = 'admin_commune' AND (commune_id IS NULL OR commune_id = ANY (app.mes_communes()))));
DROP POLICY IF EXISTS formulaires_terrain_affectations_insert ON formulaires_terrain_affectations;
CREATE POLICY formulaires_terrain_affectations_insert ON formulaires_terrain_affectations FOR INSERT WITH CHECK (app.is_fnct());
DROP POLICY IF EXISTS formulaires_terrain_affectations_update ON formulaires_terrain_affectations;
CREATE POLICY formulaires_terrain_affectations_update ON formulaires_terrain_affectations FOR UPDATE
  USING (app.is_fnct()) WITH CHECK (app.is_fnct());
GRANT SELECT, INSERT ON formulaires_terrain_affectations TO siipi_app;
REVOKE UPDATE ON formulaires_terrain_affectations FROM siipi_app;
GRANT UPDATE (retire_le, retire_par) ON formulaires_terrain_affectations TO siipi_app;
REVOKE DELETE, TRUNCATE ON formulaires_terrain_affectations FROM siipi_app;

-- Le journal garde les gestes ; la définition et les avis, recopiés d'un fichier
-- conservé, n'y sont pas répétés.
DO $$
BEGIN
  EXECUTE 'DROP TRIGGER IF EXISTS trg_audit_formulaires_terrain ON formulaires_terrain';
  EXECUTE 'CREATE TRIGGER trg_audit_formulaires_terrain AFTER INSERT OR UPDATE OR DELETE ON formulaires_terrain FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement()';
  EXECUTE 'DROP TRIGGER IF EXISTS trg_audit_formulaires_terrain_versions ON formulaires_terrain_versions';
  EXECUTE 'CREATE TRIGGER trg_audit_formulaires_terrain_versions AFTER INSERT OR UPDATE OR DELETE ON formulaires_terrain_versions FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement(''definition'', ''avis'')';
  EXECUTE 'DROP TRIGGER IF EXISTS trg_audit_formulaires_terrain_affectations ON formulaires_terrain_affectations';
  EXECUTE 'CREATE TRIGGER trg_audit_formulaires_terrain_affectations AFTER INSERT OR UPDATE OR DELETE ON formulaires_terrain_affectations FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement()';
END $$;
