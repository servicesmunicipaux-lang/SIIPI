-- =============================================================================
-- 108 — Jalon F, F2 : corrections de la relecture de la zone de dépôt
-- (migration 107 ; contrat docs/specs_metier/jalon_f/API_TERRAIN.md).
--
-- 1. LE DÉPOSANT ET LE JOURNAL D'AUDIT (lignes rouges, DECISIONS_2026-11-12.md
--    § 3, points ouverts 1 et 2, non tranchés). Le déclencheur d'audit de
--    terrain_sessions écrivait la ligne entière dans audit_log, `depose_par`
--    compris, et le compte de l'agent dans `changed_by` : le directeur, qui lit
--    le journal de sa commune, retrouvait le déposant que le privilège de
--    colonne lui cachait, et le joignait aux points de trace par record_id =
--    session_id. Le même chemin passait par le journal de `fichiers` (le
--    fichier d'un média, inscrit sous l'identité de l'agent, mène à sa session
--    par terrain_medias.fichier_id). Désormais : `depose_par` n'entre plus au
--    journal, et un geste d'agent de terrain y entre SANS compte (le rôle
--    reste : « une collecte reçue », jamais « reçue de qui »). Le déposant
--    n'est porté que par la session, illisible par l'API.
--    Les lignes déjà écrites sont expurgées de la même façon : ce n'est pas un
--    historique qu'on réécrit, c'est une donnée qui n'aurait jamais dû y entrer
--    (aucune commune réelle n'a encore déposé de collecte).
-- 2. UN COMPTE DÉPOSANT NE S'EFFACE PAS (ON DELETE RESTRICT). `ON DELETE SET
--    NULL` était contredit par terrain_session_figee, qui refuse toute mise à
--    jour hors de l'état : l'effacement échouait sur « TERRAIN_FIGE », un motif
--    qui ne dit rien. Rien ne s'efface (règle d'or 1.4) : un compte se désactive
--    ou se retire (deleted_at) ; l'effacement physique est refusé en le disant.
-- 3. UNE NOTE VALIDE N'EST PLUS REFUSÉE PAR LA BASE. L'API admet 2 000
--    caractères affichés (graphèmes) et 40 000 unités UTF-16 ; la contrainte
--    en comptait 20 000 points de code : une note arabe aux diacritiques empilés
--    passait l'API et tombait sur la contrainte. Alignée sur l'API.
-- 4. UNE QUESTION, UN MÉDIA. Deux médias ne répondent pas à la même question
--    dans la même instance : la base le refuse aussi.
-- 5. LA DURÉE n'appartient qu'à un son ou une vidéo, et reste dans NUMERIC(7,2).
-- 6. UN RENVOI AU CONTENU DIFFÉRENT EST CONSIGNÉ (règle d'or 1.5). Une collecte
--    reçue ne se réécrit pas ; mais quand l'accusé s'est perdu et que l'agent a
--    modifié la collecte avant de la renvoyer, l'écart était seulement dit au
--    téléphone, et rien n'en restait chez SIIPI. Il est gardé, daté, avec
--    l'empreinte du corps reçu, pour la commune (F6). Aucun compte n'y est porté.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Le déposant hors du journal
-- ---------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_audit_terrain_sessions ON terrain_sessions;
CREATE TRIGGER trg_audit_terrain_sessions AFTER INSERT OR UPDATE OR DELETE ON terrain_sessions
  FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement('trace_reglage', 'trace_pauses', 'trace_batterie', 'avis', 'depose_par');

-- Un geste d'agent de terrain entre au journal sans son compte, quelle que soit
-- la table (terrain_sessions, fichiers, et toute table qu'un sous-jalon lui
-- ouvrirait) : sans cela, `changed_by` rejoindrait la session par record_id, et
-- la session ses points. Posé sur audit_log même, pour qu'aucun déclencheur
-- d'audit à venir ne puisse l'oublier.
CREATE OR REPLACE FUNCTION app.audit_sans_agent_terrain() RETURNS trigger
  LANGUAGE plpgsql AS
$$
BEGIN
  IF NEW.changed_by_role = 'agent_terrain' THEN
    NEW.changed_by := NULL;
  END IF;
  IF NEW.table_name = 'terrain_sessions' THEN
    NEW.old_data := NEW.old_data - 'depose_par';
    NEW.new_data := NEW.new_data - 'depose_par';
  END IF;
  RETURN NEW;
END;
$$;
COMMENT ON FUNCTION app.audit_sans_agent_terrain() IS
  'Jalon F (migration 108) : une ligne de journal écrite par un agent de terrain ne porte pas son compte (changed_by NULL, le rôle reste), et le déposant d''une session n''y entre jamais. Le déposant n''est porté que par terrain_sessions.depose_par, illisible par l''API (lignes rouges, DECISIONS_2026-11-12.md § 3).';
DROP TRIGGER IF EXISTS trg_audit_sans_agent_terrain ON audit_log;
CREATE TRIGGER trg_audit_sans_agent_terrain BEFORE INSERT ON audit_log
  FOR EACH ROW EXECUTE FUNCTION app.audit_sans_agent_terrain();

UPDATE audit_log SET changed_by = NULL WHERE changed_by_role = 'agent_terrain' AND changed_by IS NOT NULL;
UPDATE audit_log SET old_data = old_data - 'depose_par', new_data = new_data - 'depose_par'
 WHERE table_name = 'terrain_sessions' AND (old_data ? 'depose_par' OR new_data ? 'depose_par');

-- ---------------------------------------------------------------------------
-- 2. Un compte déposant ne s'efface pas
-- ---------------------------------------------------------------------------
ALTER TABLE terrain_sessions DROP CONSTRAINT IF EXISTS terrain_sessions_depose_par_fkey;
ALTER TABLE terrain_sessions ADD CONSTRAINT terrain_sessions_depose_par_fkey
  FOREIGN KEY (depose_par) REFERENCES users(id) ON DELETE RESTRICT;
COMMENT ON CONSTRAINT terrain_sessions_depose_par_fkey ON terrain_sessions IS
  'ON DELETE RESTRICT (migration 108) : un compte qui a déposé une collecte ne s''efface pas physiquement (règle d''or 1.4) ; il se désactive ou se retire. Une collecte reçue ne se modifie pas (terrain_session_figee) : SET NULL aurait échoué sur TERRAIN_FIGE.';

-- ---------------------------------------------------------------------------
-- 3 à 5. Les médias
-- ---------------------------------------------------------------------------
ALTER TABLE terrain_medias DROP CONSTRAINT IF EXISTS terrain_medias_note;
ALTER TABLE terrain_medias ADD CONSTRAINT terrain_medias_note CHECK (CASE WHEN nature = 'note'
  THEN libre AND texte IS NOT NULL AND length(texte) BETWEEN 1 AND 40000 AND type_mime IS NULL
       AND taille_declaree IS NULL AND sha256_telephone IS NULL AND fichier_id IS NULL AND etat = 'recu'
  ELSE texte IS NULL AND type_mime IS NOT NULL AND sha256_telephone ~ '^[0-9a-f]{64}$'
       AND taille_declaree > 0 AND taille_declaree <= (CASE nature WHEN 'video' THEN 50 ELSE 8 END) * 1024 * 1024 END);
COMMENT ON CONSTRAINT terrain_medias_note ON terrain_medias IS
  'Une note porte un texte (2 000 caractères affichés au plus, contrôlés par l''API ; la base borne à 40 000 points de code, ce que 40 000 unités UTF-16 ne dépassent jamais) et aucun fichier ; un autre média, un fichier déclaré.';

ALTER TABLE terrain_medias DROP CONSTRAINT IF EXISTS terrain_medias_duree;
ALTER TABLE terrain_medias ADD CONSTRAINT terrain_medias_duree CHECK (
  duree_s IS NULL OR (nature IN ('son', 'video') AND duree_s >= 0));
COMMENT ON COLUMN terrain_medias.duree_s IS
  'La durée d''un son ou d''une vidéo, mesurée par le téléphone (secondes) ; jamais pour une photo ni une note. Absente : non mesurée, jamais 0.';

CREATE UNIQUE INDEX IF NOT EXISTS uq_terrain_medias_question
  ON terrain_medias (session_id, question, COALESCE(instance_id, '00000000-0000-0000-0000-000000000000'::uuid))
  WHERE NOT libre;
COMMENT ON INDEX uq_terrain_medias_question IS
  'Une question photo ou son a une réponse, donc un média, par instance (migration 108).';

-- ---------------------------------------------------------------------------
-- 6. Les renvois au contenu différent
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS terrain_renvois_differents (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id       UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id       TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    empreinte_envoi  TEXT NOT NULL,
    recu_le          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT terrain_renvois_differents_empreinte CHECK (empreinte_envoi ~ '^[0-9a-f]{64}$'),
    CONSTRAINT terrain_renvois_differents_unique UNIQUE (session_id, empreinte_envoi)
);
COMMENT ON TABLE terrain_renvois_differents IS
  'Zone de dépôt (migration 108) : une collecte déjà reçue, renvoyée sous un autre contenu (l''accusé du premier envoi s''était perdu, l''agent l''a modifiée depuis). Rien n''est réécrit (cadrage § 5.3) : l''écart est consigné, daté, avec l''empreinte du corps reçu — une ligne par contenu différent, à sa première arrivée — pour que la commune le voie (F6). Aucun compte n''y est porté.';
COMMENT ON COLUMN terrain_renvois_differents.empreinte_envoi IS
  'SHA-256 du corps renvoyé ; celle du premier envoi est sur terrain_sessions.empreinte_envoi.';

-- La base pose la commune et l'heure ; le téléphone ne pose rien.
CREATE OR REPLACE FUNCTION app.terrain_renvoi_avant_insertion() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
BEGIN
  NEW.commune_id := app.terrain_commune();
  NEW.recu_le := now();
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_terrain_renvoi_avant_insertion ON terrain_renvois_differents;
CREATE TRIGGER trg_terrain_renvoi_avant_insertion BEFORE INSERT ON terrain_renvois_differents
  FOR EACH ROW EXECUTE FUNCTION app.terrain_renvoi_avant_insertion();

ALTER TABLE terrain_renvois_differents ENABLE ROW LEVEL SECURITY;
ALTER TABLE terrain_renvois_differents FORCE ROW LEVEL SECURITY;
REVOKE ALL ON terrain_renvois_differents FROM siipi_app;
DROP POLICY IF EXISTS terrain_renvois_differents_depot ON terrain_renvois_differents;
CREATE POLICY terrain_renvois_differents_depot ON terrain_renvois_differents FOR INSERT
  WITH CHECK (app.terrain_session_a_moi(session_id) AND commune_id = app.terrain_commune());
DROP POLICY IF EXISTS terrain_renvois_differents_lecture ON terrain_renvois_differents;
CREATE POLICY terrain_renvois_differents_lecture ON terrain_renvois_differents FOR SELECT
  USING (app.is_fnct() OR app.peut_emettre_document(commune_id));
GRANT INSERT, SELECT ON terrain_renvois_differents TO siipi_app;
