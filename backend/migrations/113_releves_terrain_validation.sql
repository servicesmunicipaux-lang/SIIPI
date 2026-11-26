-- =============================================================================
-- 113 — Jalon F, F6 : la validation des relevés de terrain et leur intégration
-- dans SIIPI (docs/specs_metier/SPEC_F_releve_terrain.md § F6, F6.1 à F6.8 ;
-- cadrage F0, §§ 5.2 et 5.3 : docs/specs_metier/jalon_f/F0_CADRAGE.md).
--
-- LA COMMUNE DÉCIDE, LA PLATEFORME PROPOSE (règle d'or 1.5). Une collecte reçue
-- (migration 110) reste dans la zone de dépôt tant que le directeur de la commune
-- ne l'a pas validée ; elle n'entre dans les tables métier (circuits, arrêts,
-- tronçons) que par son geste d'intégration. Chaque geste — valider, rejeter,
-- intégrer, corriger, rattacher, décider d'un élément proposé — est une FONCTION
-- de la base, réservée au directeur de la commune (son périmètre réel,
-- app.mes_communes()) : la FNCT lit, elle ne décide pas à la place d'une commune.
--
-- LA DONNÉE BRUTE NE SE MODIFIE JAMAIS (cadrage § 5.3). Une correction (déplacer
-- un point, corriger un découpage, écarter un tronçon) s'écrit À CÔTÉ, dans
-- terrain_corrections, ajoutée et jamais réécrite : la valeur en vigueur est la
-- dernière correction d'un objet, et « revenir à la donnée reçue » est une
-- correction de plus. Le rattachement d'un objet libre (F6.6) suit la même règle.
--
-- L'INTÉGRATION (F6.4) passe par LE MÊME SERVICE que l'import GPX/KML
-- (backend/src/services/poseReleve.ts, employé par /circuits/{id}/import-kml) :
-- arrêts et itinéraire se posent d'une seule façon. Deux règles s'y ajoutent
-- pour un relevé de terrain : la provenance `releve_terrain` (arrêts et tracé),
-- et un itinéraire PRÉVU (dessiné ou saisi) n'est jamais remplacé par un trajet
-- relevé (constat E4 du cadrage § 5.2) — le trajet relevé est alors gardé dans
-- les tronçons. Les tronçons entrent dans une table métier nouvelle,
-- troncons_circuits, avec leur type de collecte.
--
-- LES LIGNES ROUGES (DECISIONS_2026-11-12.md § 3, points ouverts 1 et 2, non
-- tranchés). Aucune table de ce lot ne porte le compte déposant. Le directeur lit
-- l'auteur d'UNE collecte, dans sa fiche, par app.releve_auteur() : la lecture
-- est journalisée (access_log.terrain_session_ids), et la fonction ne lit que la
-- session — jamais un point de trace. Aucune liste, aucun filtre, aucun agrégat
-- par auteur. Les tables de la zone de dépôt n'ajoutent aucune colonne de
-- compte, même celui du directeur : l'auteur de chaque geste est au journal
-- d'audit (changed_by), comme pour toute écriture de SIIPI.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. La provenance « relevé de terrain »
-- ---------------------------------------------------------------------------
ALTER TABLE circuits DROP CONSTRAINT IF EXISTS circuits_trace_source_valide;
ALTER TABLE circuits ADD  CONSTRAINT circuits_trace_source_valide
  CHECK (trace_source IS NULL OR trace_source IN ('kmz_prevu', 'gps_observe', 'saisie', 'releve_terrain'));
COMMENT ON COLUMN circuits.trace_source IS
  'kmz_prevu (tracé dessiné, itinéraire prévu) | gps_observe (relevé GPS importé) | saisie | releve_terrain (trajet relevé par l''application de terrain et intégré par la commune, jalon F, migration 113). Un itinéraire prévu (kmz_prevu, saisie) n''est jamais remplacé par un relevé de terrain. Le tracé sert à l''affichage, jamais à une règle métier.';

ALTER TABLE points_collecte DROP CONSTRAINT IF EXISTS points_collecte_source_valide;
ALTER TABLE points_collecte ADD  CONSTRAINT points_collecte_source_valide
  CHECK (source IN ('import_kml', 'saisie', 'suggestion_citoyen', 'releve_terrain'));
COMMENT ON COLUMN points_collecte.source IS
  'import_kml | saisie | suggestion_citoyen | releve_terrain (point relevé par l''application de terrain, intégré par la commune : jalon F, migration 113). Un arrêt proposé par un habitant n''a pas la même valeur de preuve qu''un relevé GPS du service : la colonne garde la différence lisible.';

-- ---------------------------------------------------------------------------
-- 2. Les tronçons d'un circuit (table métier)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS troncons_circuits (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    circuit_id          UUID NOT NULL REFERENCES circuits(id) ON DELETE CASCADE,
    commune_id          TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    rang                INTEGER NOT NULL,
    mode_collecte       TEXT,
    geom                geometry(LineString, 4326) NOT NULL,
    longueur_m          NUMERIC(10, 1) NOT NULL,
    debut               TIMESTAMPTZ,
    fin                 TIMESTAMPTZ,
    source              TEXT NOT NULL DEFAULT 'releve_terrain',
    terrain_session_id  UUID REFERENCES terrain_sessions(id) ON DELETE SET NULL,
    terrain_troncon_id  UUID REFERENCES terrain_troncons(id) ON DELETE SET NULL,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by          UUID REFERENCES users(id) ON DELETE SET NULL,
    deleted_at          TIMESTAMPTZ,
    deleted_by          UUID REFERENCES users(id) ON DELETE SET NULL,
    CONSTRAINT troncons_circuits_rang CHECK (rang >= 1),
    CONSTRAINT troncons_circuits_mode CHECK (mode_collecte IS NULL OR mode_collecte IN ('porte_a_porte', 'conteneurs', 'mixte')),
    CONSTRAINT troncons_circuits_source CHECK (source IN ('releve_terrain')),
    CONSTRAINT troncons_circuits_longueur CHECK (longueur_m >= 0),
    CONSTRAINT troncons_circuits_dates CHECK (debut IS NULL OR fin IS NULL OR fin >= debut)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_troncons_circuits_rang ON troncons_circuits (circuit_id, rang) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS ix_troncons_circuits_commune ON troncons_circuits (commune_id);
COMMENT ON TABLE troncons_circuits IS
  'Jalon F, F6.4 (migration 113) : les tronçons d''un circuit, avec leur type de collecte, nés de l''intégration d''un relevé de terrain validé par la commune. Le trajet relevé y est gardé même quand l''itinéraire prévu du circuit (circuits.trace) ne doit pas être remplacé. Suppression logique seulement.';
COMMENT ON COLUMN troncons_circuits.mode_collecte IS
  'Le type de collecte du tronçon (porte_a_porte, conteneurs, mixte) : la correction de la commune, sinon la réponse du groupe troncon du formulaire ; NULL : non renseigné, jamais deviné.';
COMMENT ON COLUMN troncons_circuits.longueur_m IS
  'Longueur du tronçon relevé, sur l''ellipsoïde (mètres), calculée à l''intégration.';
COMMENT ON COLUMN troncons_circuits.terrain_session_id IS
  'La collecte dont le tronçon est né (zone de dépôt). Elle ne porte aucun compte : le déposant reste sur terrain_sessions, illisible par l''API.';

ALTER TABLE troncons_circuits ENABLE ROW LEVEL SECURITY;
ALTER TABLE troncons_circuits FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS troncons_circuits_lecture ON troncons_circuits;
CREATE POLICY troncons_circuits_lecture ON troncons_circuits FOR SELECT USING (app.can_read_commune(commune_id));
DROP POLICY IF EXISTS troncons_circuits_ecriture ON troncons_circuits;
CREATE POLICY troncons_circuits_ecriture ON troncons_circuits FOR INSERT WITH CHECK (app.peut_emettre_document(commune_id));
DROP POLICY IF EXISTS troncons_circuits_retrait ON troncons_circuits;
CREATE POLICY troncons_circuits_retrait ON troncons_circuits FOR UPDATE
  USING (app.peut_emettre_document(commune_id)) WITH CHECK (app.peut_emettre_document(commune_id));
REVOKE ALL ON troncons_circuits FROM siipi_app;
GRANT SELECT, INSERT ON troncons_circuits TO siipi_app;
GRANT UPDATE (deleted_at, deleted_by) ON troncons_circuits TO siipi_app;

DROP TRIGGER IF EXISTS trg_audit_troncons_circuits ON troncons_circuits;
CREATE TRIGGER trg_audit_troncons_circuits AFTER INSERT OR UPDATE OR DELETE ON troncons_circuits
  FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement('geom');

-- ---------------------------------------------------------------------------
-- 3. Les décisions de la commune sur une collecte (F6.1, F6.8)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS terrain_decisions (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id   UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id   TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    etat_avant   TEXT NOT NULL,
    etat         TEXT NOT NULL,
    motif        TEXT,
    circuit_id   UUID REFERENCES circuits(id) ON DELETE SET NULL,
    bilan        JSONB,
    decide_le    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT terrain_decisions_etats CHECK (etat_avant IN ('recue', 'validee') AND etat IN ('validee', 'rejetee', 'integree')),
    CONSTRAINT terrain_decisions_motif CHECK (etat <> 'rejetee' OR length(btrim(motif)) BETWEEN 3 AND 2000),
    CONSTRAINT terrain_decisions_motif_long CHECK (motif IS NULL OR length(motif) <= 2000),
    CONSTRAINT terrain_decisions_integration CHECK ((etat = 'integree') = (bilan IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS ix_terrain_decisions_session ON terrain_decisions (session_id, decide_le);
COMMENT ON TABLE terrain_decisions IS
  'Jalon F, F6 (migration 113) : chaque décision de la commune sur une collecte reçue — validée, rejetée (avec son motif), intégrée (avec le circuit et le bilan de ce qui a été posé). Ajoutée, jamais réécrite ; l''état courant est sur terrain_sessions.etat, et le journal d''audit garde le changement (F6.8).';
COMMENT ON COLUMN terrain_decisions.bilan IS
  'À l''intégration : ce qui a été posé (arrêts créés et remplacés, tronçons, itinéraire posé ou gardé, avis).';

-- ---------------------------------------------------------------------------
-- 4. Les corrections (F6.3), à côté de la donnée brute
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS terrain_corrections (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ordre            BIGSERIAL,
    session_id       UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id       TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    nature           TEXT NOT NULL,
    point_releve_id  UUID REFERENCES terrain_points_releves(id) ON DELETE CASCADE,
    troncon_id       UUID REFERENCES terrain_troncons(id) ON DELETE CASCADE,
    retour_brut      BOOLEAN NOT NULL DEFAULT false,
    latitude         DOUBLE PRECISION,
    longitude        DOUBLE PRECISION,
    type_point       TEXT,
    rang_debut       INTEGER,
    rang_fin         INTEGER,
    mode_collecte    TEXT,
    ecarte           BOOLEAN,
    motif            TEXT,
    corrige_le       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT terrain_corrections_nature CHECK (nature IN
      ('position_point', 'type_point', 'ecarter_point', 'bornes_troncon', 'type_troncon', 'ecarter_troncon')),
    CONSTRAINT terrain_corrections_objet CHECK (CASE WHEN nature LIKE '%point'
      THEN point_releve_id IS NOT NULL AND troncon_id IS NULL
      ELSE troncon_id IS NOT NULL AND point_releve_id IS NULL END),
    -- Une correction porte sa seule valeur, ou rien quand elle revient à la donnée reçue.
    CONSTRAINT terrain_corrections_valeur CHECK (CASE
      WHEN retour_brut THEN latitude IS NULL AND longitude IS NULL AND type_point IS NULL AND rang_debut IS NULL
                            AND rang_fin IS NULL AND mode_collecte IS NULL AND ecarte IS NULL
      WHEN nature = 'position_point' THEN latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180
           AND type_point IS NULL AND rang_debut IS NULL AND rang_fin IS NULL AND mode_collecte IS NULL AND ecarte IS NULL
      WHEN nature = 'type_point' THEN type_point IN ('porte_a_porte', 'point_de_collecte', 'debut_collecte', 'fin_collecte',
             'point_noir', 'centre_transfert', 'hors_conteneur', 'parc_municipal', 'autre')
           AND latitude IS NULL AND longitude IS NULL AND rang_debut IS NULL AND rang_fin IS NULL AND mode_collecte IS NULL AND ecarte IS NULL
      WHEN nature IN ('ecarter_point', 'ecarter_troncon') THEN ecarte IS NOT NULL
           AND latitude IS NULL AND longitude IS NULL AND type_point IS NULL AND rang_debut IS NULL AND rang_fin IS NULL AND mode_collecte IS NULL
      WHEN nature = 'bornes_troncon' THEN rang_debut >= 1 AND rang_fin >= rang_debut
           AND latitude IS NULL AND longitude IS NULL AND type_point IS NULL AND mode_collecte IS NULL AND ecarte IS NULL
      WHEN nature = 'type_troncon' THEN mode_collecte IN ('porte_a_porte', 'conteneurs', 'mixte')
           AND latitude IS NULL AND longitude IS NULL AND type_point IS NULL AND rang_debut IS NULL AND rang_fin IS NULL AND ecarte IS NULL
      ELSE false END),
    CONSTRAINT terrain_corrections_motif CHECK (motif IS NULL OR length(motif) <= 2000)
);
CREATE INDEX IF NOT EXISTS ix_terrain_corrections_session ON terrain_corrections (session_id, ordre);
COMMENT ON TABLE terrain_corrections IS
  'Jalon F, F6.3 (migration 113) : les corrections de la commune sur une collecte reçue — déplacer un point, changer son type, l''écarter ; corriger les bornes d''un tronçon, son type, l''écarter. Écrites À CÔTÉ de la donnée brute, qui ne change jamais ; la valeur en vigueur d''un objet est sa dernière correction (ordre), retour_brut ramenant à la donnée reçue. Ajoutées, jamais réécrites.';
COMMENT ON COLUMN terrain_corrections.retour_brut IS
  'La correction annule les précédentes de même nature sur le même objet : la donnée reçue vaut de nouveau.';

-- ---------------------------------------------------------------------------
-- 5. Le rattachement des objets libres (F6.6)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS terrain_rattachements (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ordre              BIGSERIAL,
    media_id           UUID NOT NULL REFERENCES terrain_medias(id) ON DELETE CASCADE,
    session_id         UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id         TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    cible              TEXT NOT NULL,
    troncon_id         UUID REFERENCES terrain_troncons(id) ON DELETE CASCADE,
    point_releve_id    UUID REFERENCES terrain_points_releves(id) ON DELETE CASCADE,
    point_collecte_id  UUID REFERENCES points_collecte(id) ON DELETE CASCADE,
    proposition_suivie BOOLEAN NOT NULL DEFAULT false,
    rattache_le        TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT terrain_rattachements_cible CHECK (CASE cible
      WHEN 'troncon'      THEN troncon_id IS NOT NULL AND point_releve_id IS NULL AND point_collecte_id IS NULL
      WHEN 'point_releve' THEN point_releve_id IS NOT NULL AND troncon_id IS NULL AND point_collecte_id IS NULL
      WHEN 'arret'        THEN point_collecte_id IS NOT NULL AND troncon_id IS NULL AND point_releve_id IS NULL
      WHEN 'aucun'        THEN troncon_id IS NULL AND point_releve_id IS NULL AND point_collecte_id IS NULL
      ELSE false END)
);
CREATE INDEX IF NOT EXISTS ix_terrain_rattachements_media ON terrain_rattachements (media_id, ordre);
COMMENT ON TABLE terrain_rattachements IS
  'Jalon F, F6.6 (migration 113) : le rattachement, confirmé ou choisi par la commune, d''un objet libre (note, son, photo, vidéo) à un tronçon, un point relevé ou un arrêt. SIIPI propose le plus proche par la position et l''heure ; seule la commune rattache. Le dernier rattachement d''un média vaut (aucun : détaché). Ajouté, jamais réécrit.';
COMMENT ON COLUMN terrain_rattachements.proposition_suivie IS
  'Vrai si la commune a confirmé l''élément que SIIPI proposait ; faux si elle en a choisi un autre.';

-- ---------------------------------------------------------------------------
-- 6. Les éléments proposés : la décision de la commune (F6.5)
-- ---------------------------------------------------------------------------
ALTER TABLE terrain_elements_proposes ADD COLUMN IF NOT EXISTS registre_id TEXT;
ALTER TABLE terrain_elements_proposes ADD COLUMN IF NOT EXISTS motif TEXT;
ALTER TABLE terrain_elements_proposes ADD COLUMN IF NOT EXISTS decide_le TIMESTAMPTZ;
ALTER TABLE terrain_elements_proposes DROP CONSTRAINT IF EXISTS terrain_elements_proposes_decision;
ALTER TABLE terrain_elements_proposes ADD CONSTRAINT terrain_elements_proposes_decision CHECK (
  ((issue = 'accepte') = (registre_id IS NOT NULL))
  AND (issue <> 'rejete' OR length(btrim(motif)) BETWEEN 3 AND 2000)
  AND ((issue = 'en_attente') = (decide_le IS NULL)));
COMMENT ON COLUMN terrain_elements_proposes.registre_id IS
  'Accepté : l''élément entré au registre (engin, circuit, point) par le directeur depuis cette proposition (F6.5).';
COMMENT ON COLUMN terrain_elements_proposes.rapproche_de IS
  'Rapproché : l''élément existant du registre que la commune reconnaît dans la saisie.';
COMMENT ON COLUMN terrain_elements_proposes.motif IS
  'Rejeté : le motif, obligatoire.';

-- Les décisions sur la zone de dépôt se lisent au journal (F6.8).
DROP TRIGGER IF EXISTS trg_audit_terrain_elements_proposes ON terrain_elements_proposes;
CREATE TRIGGER trg_audit_terrain_elements_proposes AFTER UPDATE ON terrain_elements_proposes
  FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement();
DROP TRIGGER IF EXISTS trg_audit_terrain_decisions ON terrain_decisions;
CREATE TRIGGER trg_audit_terrain_decisions AFTER INSERT ON terrain_decisions
  FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement();
-- Une correction de position est une position : elle reste hors du journal,
-- comme les points de la zone de dépôt (cadrage § 1.4, option B).
DROP TRIGGER IF EXISTS trg_audit_terrain_corrections ON terrain_corrections;
CREATE TRIGGER trg_audit_terrain_corrections AFTER INSERT ON terrain_corrections
  FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement('latitude', 'longitude');
DROP TRIGGER IF EXISTS trg_audit_terrain_rattachements ON terrain_rattachements;
CREATE TRIGGER trg_audit_terrain_rattachements AFTER INSERT ON terrain_rattachements
  FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement();

-- ---------------------------------------------------------------------------
-- 7. Cloisonnement : la commune et la FNCT lisent ; seules les fonctions écrivent
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['terrain_decisions', 'terrain_corrections', 'terrain_rattachements'] LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON %I FROM siipi_app', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I', t || '_lecture', t);
    EXECUTE format('CREATE POLICY %I ON %I FOR SELECT USING (app.is_fnct() OR app.peut_emettre_document(commune_id))',
                   t || '_lecture', t);
    EXECUTE format('GRANT SELECT ON %I TO siipi_app', t);
  END LOOP;
END $$;
-- Les séquences d'ordre restent aux fonctions (propriétaire) : l'API n'écrit pas ces tables.

-- ---------------------------------------------------------------------------
-- 8. Les gestes du directeur
-- ---------------------------------------------------------------------------
-- La session, verrouillée pour le geste en cours, si l'appelant en est le
-- directeur ; sinon « introuvable » (un refus renseignerait sur son existence).
CREATE OR REPLACE FUNCTION app.releve_verrouiller(p_session uuid) RETURNS terrain_sessions
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  s terrain_sessions;
BEGIN
  SELECT * INTO s FROM terrain_sessions WHERE id = p_session FOR UPDATE;
  IF s.id IS NULL OR NOT app.peut_emettre_document(s.commune_id) THEN
    RAISE EXCEPTION 'RELEVE_INTROUVABLE: collecte introuvable.' USING ERRCODE = 'P0001';
  END IF;
  -- Le déposant ne sort jamais de cette fonction.
  s.depose_par := NULL;
  RETURN s;
END;
$$;
REVOKE ALL ON FUNCTION app.releve_verrouiller(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.releve_verrouiller(uuid) TO siipi_app;
COMMENT ON FUNCTION app.releve_verrouiller(uuid) IS
  'Verrouille une collecte reçue pour un geste du directeur de sa commune (valider, rejeter, intégrer, corriger, rattacher), et la rend sans son déposant ; RELEVE_INTROUVABLE sinon.';

-- Valider, rejeter, intégrer. recue → validee | rejetee ; validee → rejetee | integree.
-- Une collecte intégrée ou rejetée ne change plus.
CREATE OR REPLACE FUNCTION app.releve_decider(p_session uuid, p_etat text, p_motif text, p_circuit uuid, p_bilan jsonb)
  RETURNS terrain_decisions
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  s terrain_sessions;
  d terrain_decisions;
BEGIN
  s := app.releve_verrouiller(p_session);
  IF NOT ((s.etat = 'recue' AND p_etat IN ('validee', 'rejetee'))
          OR (s.etat = 'validee' AND p_etat IN ('rejetee', 'integree'))) THEN
    RAISE EXCEPTION 'RELEVE_ETAT: cette collecte est « % » : elle ne peut pas devenir « % ».', s.etat, p_etat USING ERRCODE = 'P0001';
  END IF;
  IF p_etat = 'integree' THEN
    IF p_circuit IS NULL OR NOT EXISTS (
         SELECT 1 FROM circuits c WHERE c.id = p_circuit AND c.commune_id = s.commune_id AND c.deleted_at IS NULL) THEN
      RAISE EXCEPTION 'RELEVE_CIRCUIT: le circuit d''intégration n''est pas un circuit de la commune.' USING ERRCODE = 'P0001';
    END IF;
  ELSIF p_circuit IS NOT NULL OR p_bilan IS NOT NULL THEN
    RAISE EXCEPTION 'RELEVE_CIRCUIT: seul un geste d''intégration porte un circuit.' USING ERRCODE = 'P0001';
  END IF;
  UPDATE terrain_sessions SET etat = p_etat WHERE id = p_session;
  INSERT INTO terrain_decisions (session_id, commune_id, etat_avant, etat, motif, circuit_id, bilan)
  VALUES (p_session, s.commune_id, s.etat, p_etat, nullif(btrim(p_motif), ''), p_circuit, p_bilan)
  RETURNING * INTO d;
  RETURN d;
END;
$$;
REVOKE ALL ON FUNCTION app.releve_decider(uuid, text, text, uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.releve_decider(uuid, text, text, uuid, jsonb) TO siipi_app;
COMMENT ON FUNCTION app.releve_decider(uuid, text, text, uuid, jsonb) IS
  'Le directeur de la commune valide, rejette (motif obligatoire) ou intègre (circuit et bilan) une collecte : recue → validee | rejetee ; validee → rejetee | integree. Inscrit la décision (terrain_decisions) ; le changement d''état entre au journal d''audit (F6.8).';

-- Les bornes en vigueur d'un tronçon : sa dernière correction, sinon la donnée reçue.
CREATE OR REPLACE FUNCTION app.releve_bornes_troncon(p_troncon uuid)
  RETURNS TABLE (rang_debut integer, rang_fin integer)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT CASE WHEN c.id IS NULL OR c.retour_brut THEN t.rang_debut ELSE c.rang_debut END,
         CASE WHEN c.id IS NULL OR c.retour_brut THEN t.rang_fin ELSE c.rang_fin END
    FROM terrain_troncons t
    LEFT JOIN LATERAL (SELECT * FROM terrain_corrections k WHERE k.troncon_id = t.id AND k.nature = 'bornes_troncon'
                        ORDER BY k.ordre DESC LIMIT 1) c ON true
   WHERE t.id = p_troncon
$$;
REVOKE ALL ON FUNCTION app.releve_bornes_troncon(uuid) FROM PUBLIC;

-- Une correction (F6.3). p_valeurs porte la valeur de la nature : latitude et
-- longitude, type_point, ecarte, rang_debut et rang_fin, mode_collecte ; vide
-- avec p_retour_brut.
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
  v_t        terrain_troncons;
  v_voisin   record;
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

  -- Un découpage corrigé reste un découpage : dans la trace, sans empiéter sur
  -- les tronçons voisins tels qu'ils sont en vigueur.
  IF p_nature = 'bornes_troncon' THEN
    IF p_retour_brut THEN
      v_debut := v_t.rang_debut; v_fin := v_t.rang_fin;
    ELSE
      v_debut := (p_valeurs ->> 'rang_debut')::integer; v_fin := (p_valeurs ->> 'rang_fin')::integer;
    END IF;
    SELECT max(rang) INTO v_max FROM terrain_points_trace WHERE session_id = p_session;
    IF v_debut IS NULL OR v_fin IS NULL OR v_debut < 1 OR v_fin < v_debut OR v_fin > coalesce(v_max, 0) THEN
      RAISE EXCEPTION 'RELEVE_BORNES: les bornes d''un tronçon sont des rangs de la trace (1 à %), le début avant la fin.', coalesce(v_max, 0)
        USING ERRCODE = 'P0001';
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
          coalesce(p_retour_brut, false),
          CASE WHEN NOT coalesce(p_retour_brut, false) THEN (p_valeurs ->> 'latitude')::double precision END,
          CASE WHEN NOT coalesce(p_retour_brut, false) THEN (p_valeurs ->> 'longitude')::double precision END,
          CASE WHEN NOT coalesce(p_retour_brut, false) THEN p_valeurs ->> 'type_point' END,
          CASE WHEN NOT coalesce(p_retour_brut, false) THEN (p_valeurs ->> 'rang_debut')::integer END,
          CASE WHEN NOT coalesce(p_retour_brut, false) THEN (p_valeurs ->> 'rang_fin')::integer END,
          CASE WHEN NOT coalesce(p_retour_brut, false) THEN p_valeurs ->> 'mode_collecte' END,
          CASE WHEN NOT coalesce(p_retour_brut, false) THEN (p_valeurs ->> 'ecarte')::boolean END,
          nullif(btrim(p_motif), ''))
  RETURNING * INTO k;
  RETURN k;
END;
$$;
REVOKE ALL ON FUNCTION app.releve_corriger(uuid, text, uuid, boolean, jsonb, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.releve_corriger(uuid, text, uuid, boolean, jsonb, text) TO siipi_app;
COMMENT ON FUNCTION app.releve_corriger(uuid, text, uuid, boolean, jsonb, text) IS
  'Le directeur corrige une collecte reçue ou validée (F6.3), à côté de la donnée brute : position, type ou écart d''un point relevé ; bornes, type ou écart d''un tronçon. Des bornes restent dans la trace et n''empiètent pas sur un tronçon voisin.';

-- Rattacher un objet libre (F6.6). La cible appartient à la collecte (tronçon,
-- point relevé) ou à la commune (arrêt).
CREATE OR REPLACE FUNCTION app.releve_rattacher(p_media uuid, p_cible text, p_id uuid, p_proposition boolean)
  RETURNS terrain_rattachements
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  m  terrain_medias;
  s  terrain_sessions;
  r  terrain_rattachements;
BEGIN
  SELECT * INTO m FROM terrain_medias WHERE id = p_media;
  IF m.id IS NULL THEN
    RAISE EXCEPTION 'RELEVE_INTROUVABLE: objet introuvable.' USING ERRCODE = 'P0001';
  END IF;
  s := app.releve_verrouiller(m.session_id);
  IF NOT m.libre THEN
    RAISE EXCEPTION 'RELEVE_OBJET: seul un objet libre se rattache ; ce média répond à une question.' USING ERRCODE = 'P0001';
  END IF;
  IF s.etat = 'rejetee' THEN
    RAISE EXCEPTION 'RELEVE_ETAT: une collecte rejetée ne se rattache plus.' USING ERRCODE = 'P0001';
  END IF;
  IF (p_cible = 'troncon' AND NOT EXISTS (SELECT 1 FROM terrain_troncons WHERE id = p_id AND session_id = m.session_id))
     OR (p_cible = 'point_releve' AND NOT EXISTS (SELECT 1 FROM terrain_points_releves WHERE id = p_id AND session_id = m.session_id))
     OR (p_cible = 'arret' AND NOT EXISTS (SELECT 1 FROM points_collecte WHERE id = p_id AND commune_id = s.commune_id AND deleted_at IS NULL))
     OR (p_cible = 'aucun' AND p_id IS NOT NULL)
     OR p_cible NOT IN ('troncon', 'point_releve', 'arret', 'aucun') THEN
    RAISE EXCEPTION 'RELEVE_OBJET: l''élément choisi n''appartient pas à cette collecte (ni, pour un arrêt, à la commune).' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO terrain_rattachements (media_id, session_id, commune_id, cible, troncon_id, point_releve_id, point_collecte_id,
                                     proposition_suivie)
  VALUES (p_media, m.session_id, s.commune_id, p_cible,
          CASE WHEN p_cible = 'troncon' THEN p_id END,
          CASE WHEN p_cible = 'point_releve' THEN p_id END,
          CASE WHEN p_cible = 'arret' THEN p_id END,
          coalesce(p_proposition, false))
  RETURNING * INTO r;
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION app.releve_rattacher(uuid, text, uuid, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.releve_rattacher(uuid, text, uuid, boolean) TO siipi_app;
COMMENT ON FUNCTION app.releve_rattacher(uuid, text, uuid, boolean) IS
  'Le directeur rattache un objet libre à un tronçon ou un point relevé de sa collecte, ou à un arrêt de la commune (aucun : le détache) ; proposition_suivie dit s''il a confirmé la proposition de SIIPI.';

-- Décider d'un élément proposé (F6.5) : accepté (entré au registre par le
-- directeur), rapproché d'un existant, rejeté avec motif. Une décision ne se
-- reprend pas : elle est au journal.
CREATE OR REPLACE FUNCTION app.releve_decider_element(p_element uuid, p_issue text, p_reference text, p_motif text)
  RETURNS terrain_elements_proposes
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  e  terrain_elements_proposes;
  s  terrain_sessions;
  v_existe boolean;
BEGIN
  SELECT * INTO e FROM terrain_elements_proposes WHERE id = p_element FOR UPDATE;
  IF e.id IS NULL THEN
    RAISE EXCEPTION 'RELEVE_INTROUVABLE: élément introuvable.' USING ERRCODE = 'P0001';
  END IF;
  s := app.releve_verrouiller(e.session_id);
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
  'Le directeur décide d''un élément proposé par le terrain (F6.5) : accepte (l''élément qu''il vient d''entrer au registre), rapproche (un élément existant), rejete (motif). Une décision ne se reprend pas.';

-- ---------------------------------------------------------------------------
-- 9. L'auteur d'une collecte : le directeur, dans la fiche, lecture journalisée
-- ---------------------------------------------------------------------------
ALTER TABLE access_log ADD COLUMN IF NOT EXISTS terrain_session_ids UUID[] NOT NULL DEFAULT ARRAY[]::uuid[];
COMMENT ON COLUMN access_log.terrain_session_ids IS
  'Collectes de terrain dont l''auteur a été lu par le directeur de la commune (jalon F, F6, migration 113).';

-- Ne lit que la session et le compte : jamais un point de trace, jamais une
-- liste (DECISIONS_2026-11-12.md § 3, point ouvert 1, variante B du cadrage).
CREATE OR REPLACE FUNCTION app.releve_auteur(p_session uuid) RETURNS text
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  v_commune text;
  v_nom     text;
BEGIN
  SELECT s.commune_id, u.full_name INTO v_commune, v_nom
    FROM terrain_sessions s LEFT JOIN users u ON u.id = s.depose_par
   WHERE s.id = p_session;
  IF v_commune IS NULL OR app.current_role_name() <> 'admin_commune' OR NOT app.peut_emettre_document(v_commune) THEN
    RAISE EXCEPTION 'RELEVE_INTROUVABLE: collecte introuvable.' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO access_log (user_id, user_role, commune_id, endpoint, records_count, communes_concernees, terrain_session_ids)
  VALUES (app.current_user_id(), app.current_role_name(), app.current_commune(), 'GET /releves-terrain/{id}/auteur', 1,
          ARRAY[v_commune], ARRAY[p_session]);
  RETURN v_nom;
END;
$$;
REVOKE ALL ON FUNCTION app.releve_auteur(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.releve_auteur(uuid) TO siipi_app;
COMMENT ON FUNCTION app.releve_auteur(uuid) IS
  'L''auteur d''UNE collecte, pour le seul directeur de sa commune (ni la FNCT, ni une liste) ; chaque lecture est journalisée dans access_log (terrain_session_ids). Ne lit que la session : aucune jointure aux points de trace (lignes rouges, DECISIONS_2026-11-12.md § 3).';
