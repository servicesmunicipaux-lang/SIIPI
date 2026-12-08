-- =============================================================================
-- 110 — Jalon F, F2 : le rôle « agent de terrain », l'API terrain et la zone de
-- dépôt (docs/specs_metier/SPEC_F_releve_terrain.md § F2 ; cadrage F0, §§ 1, 4,
-- 5 et 6 : docs/specs_metier/jalon_f/F0_CADRAGE.md ; contrat de l'API :
-- docs/specs_metier/jalon_f/API_TERRAIN.md).
--
-- LE RÔLE (F2.1, point ouvert 5 construit dans la variante du cadrage § 1.3).
-- `agent_terrain` est un rôle communal, créé par le directeur de sa commune. Il
-- reste HORS de app.can_read_commune() et app.can_write_commune() (option B) :
-- il ne lit aucune table métier. Les vingt-six politiques ouvertes par
-- app.is_authenticated() (référentiels, paramètres nationaux, communes…) se
-- ferment à lui d'un seul geste : app.is_authenticated() ne le compte plus
-- comme « authentifié » au sens des tables de SIIPI. Ce qu'il lit — sa
-- commune, ses formulaires, ses trois listes — passe par des fonctions qui ne
-- rendent que cela, pour sa commune, et relisent son compte (is_active) à
-- chaque appel : un téléphone perdu cesse d'agir dès que le directeur
-- désactive le compte, sans attendre l'expiration du jeton.
--
-- LA ZONE DE DÉPÔT (F2.5). Sept tables séparées des tables métier, dans la même
-- base, aux noms du cadrage § 5.1. Rien n'y est compté par aucun indicateur, et
-- rien n'en sort vers une table métier avant la validation par la commune (F6).
-- Les identifiants sont ceux du téléphone : un envoi rejoué retrouve sa ligne
-- et ne crée rien (F2.4).
--
-- LA TRACE ET LA PERSONNE (lignes rouges, DECISIONS_2026-11-12.md § 3, points
-- ouverts 1 et 2, non tranchés ; variante B du cadrage § 1.4). Le déposant
-- n'est porté qu'UNE fois, par la session (`depose_par`), posé par la base et
-- jamais par le téléphone. Aucun point de trace, aucun point relevé, aucun
-- média ne porte de compte. La colonne `depose_par` n'est lisible par aucune
-- requête de l'API (privilège de colonne retiré) : seules les politiques s'en
-- servent (« ses envois »). Aucune vue ni aucune fonction ne joint `depose_par`
-- aux points de trace — la campagne `api-terrain` le vérifie sur pg_views et
-- pg_proc. Les positions ne passent pas au journal d'audit (option B du cadrage
-- § 1.4) : seule la réception d'une session y entre.
--
-- L'HEURE (point ouvert 4, variante C du cadrage § 5.4) : des instants avec
-- décalage, gardés en TIMESTAMPTZ ; le jour métier est calculé par la base, à
-- Tunis.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Le rôle
-- ---------------------------------------------------------------------------
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check;
ALTER TABLE users ADD CONSTRAINT users_role_check CHECK (role IN (
    'super_admin_fnct',         -- FNCT / ANGeD — portail national, tutelle, validation
    'admin_commune',            -- Directeur des services municipaux — portail municipal complet
    'gestionnaire_prestataire', -- Entreprise privée de collecte sous contrat — accès restreint à sa commune/zone
    'citoyen',                  -- Citoyen — application mobile
    'agent_terrain'             -- Agent de terrain — application de collecte (jalon F), rien d'autre
));
COMMENT ON COLUMN users.role IS
  'Rôle RBAC : super_admin_fnct | admin_commune | gestionnaire_prestataire | citoyen | agent_terrain. agent_terrain (jalon F, migration 111) ne lit aucune table métier : il télécharge les formulaires et les listes de sa commune et envoie ses collectes, par le seul groupe de routes /terrain.';

-- Un agent de terrain appartient à une commune, toujours : ses formulaires,
-- ses listes et sa zone de dépôt sont ceux de cette commune.
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_agent_terrain_commune;
ALTER TABLE users ADD CONSTRAINT users_agent_terrain_commune CHECK (role <> 'agent_terrain' OR commune_id IS NOT NULL);

-- Les politiques ouvertes à « tout compte connecté » ne s'ouvrent pas à
-- l'agent de terrain (cadrage § 1.3, option B, relue politique par politique :
-- toutes sont des lectures de référentiels ou de paramètres dont la collecte
-- n'a pas l'usage).
CREATE OR REPLACE FUNCTION app.is_authenticated() RETURNS boolean
  LANGUAGE sql STABLE AS
$$ SELECT app.current_user_id() IS NOT NULL AND app.current_role_name() IS DISTINCT FROM 'agent_terrain' $$;
COMMENT ON FUNCTION app.is_authenticated() IS
  'Un compte connecté de SIIPI, hors agent de terrain (migration 111) : l''agent ne lit rien des tables de SIIPI, seulement ce que les fonctions app.terrain_* lui rendent.';

-- L'agent de terrain de la requête, relu en base : sa commune s'il est actif,
-- non retiré, et toujours agent de terrain ; NULL sinon. Toute fonction et
-- toute politique du groupe terrain passe par elle.
CREATE OR REPLACE FUNCTION app.terrain_commune() RETURNS text
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT u.commune_id
    FROM users u
    JOIN communes c ON c.id = u.commune_id AND c.deleted_at IS NULL
   WHERE app.current_role_name() = 'agent_terrain'
     AND u.id = app.current_user_id()
     AND u.role = 'agent_terrain' AND u.is_active AND u.deleted_at IS NULL
$$;
GRANT EXECUTE ON FUNCTION app.terrain_commune() TO siipi_app;
COMMENT ON FUNCTION app.terrain_commune() IS
  'La commune de l''agent de terrain appelant, relue dans users à chaque appel (actif, non retiré, rôle agent_terrain) ; NULL pour tout autre appelant ou un compte désactivé (F2.1).';

-- ---------------------------------------------------------------------------
-- 2. Ce que l'agent télécharge (F2.2)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.terrain_contexte()
  RETURNS TABLE (id text, code_municipalite integer, nom text, nom_ar text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT c.id, c.code_municipalite, c.name, c.name_ar
    FROM communes c WHERE c.id = app.terrain_commune()
$$;
GRANT EXECUTE ON FUNCTION app.terrain_contexte() TO siipi_app;
COMMENT ON FUNCTION app.terrain_contexte() IS
  'La commune de l''agent de terrain (identifiant, code municipal, noms) : les colonnes commune:… des fichiers externes d''un formulaire. Aucune personne.';

-- Les versions publiées en service dans la commune de l'agent : la fonction de
-- F1 (sous les droits de son propriétaire, ici), pour la seule commune de l'agent.
CREATE OR REPLACE FUNCTION app.terrain_formulaires()
  RETURNS TABLE (version_id uuid, formulaire_id uuid, code text, numero integer, titre_fr text, titre_ar text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT e.version_id, e.formulaire_id, e.code, e.numero, e.titre_fr, e.titre_ar
    FROM app.formulaires_terrain_en_service(app.terrain_commune()) e
   WHERE app.terrain_commune() IS NOT NULL
$$;
GRANT EXECUTE ON FUNCTION app.terrain_formulaires() TO siipi_app;
COMMENT ON FUNCTION app.terrain_formulaires() IS
  'Les versions publiées en service dans la commune de l''agent de terrain : les formulaires de sa commune et les nationaux qui lui sont affectés (ou à toutes).';

CREATE OR REPLACE FUNCTION app.terrain_definition(p_version uuid) RETURNS jsonb
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT v.definition FROM formulaires_terrain_versions v
   WHERE v.id = p_version AND v.id IN (SELECT t.version_id FROM app.terrain_formulaires() t)
$$;
GRANT EXECUTE ON FUNCTION app.terrain_definition(uuid) TO siipi_app;
COMMENT ON FUNCTION app.terrain_definition(uuid) IS
  'La définition d''une version en service dans la commune de l''agent ; NULL sinon (introuvable, jamais « refusée »).';

-- Une collecte s'accepte sous une version qui a été publiée pour la commune de
-- l'agent, même retirée depuis (cadrage § 6 : refuser ferait perdre une donnée
-- de terrain pour une raison de calendrier) ; elle est alors marquée.
CREATE OR REPLACE FUNCTION app.terrain_version_admise(p_version uuid)
  RETURNS TABLE (formulaire_id uuid, etat text, definition jsonb)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT v.formulaire_id, v.etat, v.definition
    FROM formulaires_terrain_versions v
    JOIN formulaires_terrain f ON f.id = v.formulaire_id AND f.deleted_at IS NULL
   WHERE v.id = p_version AND v.publie_le IS NOT NULL
     AND app.terrain_commune() IS NOT NULL
     AND (f.commune_id = app.terrain_commune()
          OR (f.commune_id IS NULL AND EXISTS (
                SELECT 1 FROM formulaires_terrain_affectations a
                 WHERE a.formulaire_id = f.id AND (a.commune_id IS NULL OR a.commune_id = app.terrain_commune()))))
$$;
GRANT EXECUTE ON FUNCTION app.terrain_version_admise(uuid) TO siipi_app;
COMMENT ON FUNCTION app.terrain_version_admise(uuid) IS
  'La version sous laquelle une collecte est reçue : publiée un jour pour la commune de l''agent (la sienne, ou nationale affectée, affectation close comprise). Son état dit si elle est retirée depuis.';

-- Les trois listes servies (cadrage § 4.2 ; DEFINITION_FORMULAIRE.md § 4).
-- AUCUN NOM DE PERSONNE : ni driver_name (un nom de chauffeur), ni chauffeur_nom
-- ou prestataire_nom ; ni observation ni attributs (contenus libres). Les
-- valeurs partent en texte, comme dans un fichier CSV ; une valeur absente est
-- null, jamais 0. siipi_personnel est réservée et NON SERVIE (point ouvert 2) :
-- la fonction le dit, elle ne rend pas une liste vide.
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
  'Une liste servie à l''agent de terrain pour sa commune (siipi_engins, siipi_circuits, siipi_points), en texte, avec sa version (empreinte du contenu). Aucun nom de personne. siipi_personnel : refus LISTE_NON_SERVIE (point ouvert 2). Autre nom : aucune ligne.';

-- Un engin ou un circuit désigné par une collecte est-il de la commune de
-- l'agent ? (Un engin sorti du service depuis la synchronisation l'est encore.)
CREATE OR REPLACE FUNCTION app.terrain_reference_connue(p_nature text, p_id text) RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT CASE p_nature
    WHEN 'engin' THEN EXISTS (SELECT 1 FROM vehicules v WHERE v.id = p_id AND v.commune_id = app.terrain_commune())
    WHEN 'circuit' THEN EXISTS (SELECT 1 FROM circuits c WHERE c.id::text = p_id AND c.commune_id = app.terrain_commune())
    ELSE false END
$$;
GRANT EXECUTE ON FUNCTION app.terrain_reference_connue(text, text) TO siipi_app;
COMMENT ON FUNCTION app.terrain_reference_connue(text, text) IS
  'Vrai si l''engin ou le circuit désigné par une collecte appartient à la commune de l''agent de terrain appelant.';

-- ---------------------------------------------------------------------------
-- 3. La zone de dépôt (F2.5)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS terrain_sessions (
    id                     UUID PRIMARY KEY,
    commune_id             TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    formulaire_id          UUID NOT NULL REFERENCES formulaires_terrain(id),
    formulaire_version_id  UUID NOT NULL REFERENCES formulaires_terrain_versions(id),
    version_retiree        BOOLEAN NOT NULL DEFAULT false,
    engin_id               TEXT REFERENCES vehicules(id),
    engin_propose          BOOLEAN NOT NULL DEFAULT false,
    circuit_id             UUID REFERENCES circuits(id),
    circuit_propose        BOOLEAN NOT NULL DEFAULT false,
    voyage                 SMALLINT,
    commence_le            TIMESTAMPTZ NOT NULL,
    termine_le             TIMESTAMPTZ NOT NULL,
    jour_tunis             DATE NOT NULL,
    recu_le                TIMESTAMPTZ NOT NULL DEFAULT now(),
    etat                   TEXT NOT NULL DEFAULT 'recue',
    depose_par             UUID REFERENCES users(id) ON DELETE SET NULL,
    trace_question         TEXT,
    trace_reglage          JSONB,
    trace_commencee_le     TIMESTAMPTZ,
    trace_arretee_le       TIMESTAMPTZ,
    trace_pauses           JSONB,
    trace_batterie         JSONB,
    avis                   JSONB NOT NULL DEFAULT '[]'::jsonb,
    empreinte_envoi        TEXT NOT NULL,
    CONSTRAINT terrain_sessions_etat CHECK (etat IN ('recue', 'validee', 'rejetee', 'integree')),
    CONSTRAINT terrain_sessions_voyage CHECK (voyage IS NULL OR voyage BETWEEN 1 AND 20),
    CONSTRAINT terrain_sessions_engin CHECK (NOT (engin_propose AND engin_id IS NOT NULL)),
    CONSTRAINT terrain_sessions_circuit CHECK (NOT (circuit_propose AND circuit_id IS NOT NULL)),
    CONSTRAINT terrain_sessions_avis CHECK (jsonb_typeof(avis) = 'array'),
    CONSTRAINT terrain_sessions_empreinte CHECK (empreinte_envoi ~ '^[0-9a-f]{64}$')
);
CREATE INDEX IF NOT EXISTS ix_terrain_sessions_commune ON terrain_sessions (commune_id, jour_tunis);
COMMENT ON TABLE terrain_sessions IS
  'Jalon F, F2.5 — zone de dépôt : une collecte reçue d''un téléphone (une session). Identifiant tiré sur le téléphone : un envoi rejoué ne crée rien. N''entre dans aucune table métier ni aucun indicateur avant la validation par la commune (F6).';
COMMENT ON COLUMN terrain_sessions.depose_par IS
  'Le compte qui a déposé la collecte, porté UNE fois ici et jamais sur un point (cadrage § 1.4, variante B) ; posé par la base. Illisible par l''API (privilège de colonne retiré) : seules les politiques s''en servent (« ses envois »). Aucune vue ni fonction ne le joint aux points de trace.';
COMMENT ON COLUMN terrain_sessions.version_retiree IS
  'La version du formulaire était retirée à la réception : la collecte, commencée sous elle, est acceptée et marquée (cadrage § 6).';
COMMENT ON COLUMN terrain_sessions.engin_id IS
  'L''engin désigné dans la liste siipi_engins (réponse d''une question qui la sert) ; NULL s''il est proposé (« autre », terrain_elements_proposes) ou s''il n''est pas de la commune (avis).';
COMMENT ON COLUMN terrain_sessions.jour_tunis IS
  'Le jour métier, calculé par la base à Tunis depuis commence_le (point ouvert 4, variante C) — jamais celui du téléphone.';
COMMENT ON COLUMN terrain_sessions.avis IS
  'Ce que la réception a constaté sans rien corriger : horodatage hors des bornes (avant 2020, ou plus de 10 minutes après la réception), engin ou circuit inconnu de la commune, points hors de Tunisie…';
COMMENT ON COLUMN terrain_sessions.empreinte_envoi IS
  'SHA-256 du corps reçu : un renvoi au contenu différent est reconnu « déjà reçu » et le dit (contenu_different), sans rien réécrire.';
COMMENT ON COLUMN terrain_sessions.etat IS
  'recue à l''arrivée ; validee, rejetee, integree par la commune (F6).';

CREATE TABLE IF NOT EXISTS terrain_troncons (
    id            UUID PRIMARY KEY,
    session_id    UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id    TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    rang          INTEGER NOT NULL,
    rang_debut    INTEGER NOT NULL,
    rang_fin      INTEGER,
    ouvert_le     TIMESTAMPTZ NOT NULL,
    ferme_le      TIMESTAMPTZ,
    CONSTRAINT terrain_troncons_rang UNIQUE (session_id, rang),
    CONSTRAINT terrain_troncons_bornes CHECK (rang >= 1 AND rang_debut >= 1 AND (rang_fin IS NULL OR rang_fin >= rang_debut))
);
COMMENT ON TABLE terrain_troncons IS
  'Zone de dépôt : les tronçons d''une trace (rangs de points, bornes comprises). Un dernier tronçon sans point n''a pas de rang_fin. Leurs réponses sont dans terrain_reponses (porteur troncon).';

CREATE TABLE IF NOT EXISTS terrain_points_trace (
    session_id    UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id    TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    rang          INTEGER NOT NULL,
    horodatage    TIMESTAMPTZ NOT NULL,
    latitude      DOUBLE PRECISION NOT NULL,
    longitude     DOUBLE PRECISION NOT NULL,
    geom          geometry(Point, 4326) GENERATED ALWAYS AS (ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)) STORED,
    altitude      DOUBLE PRECISION,
    precision_m   DOUBLE PRECISION,
    vitesse_kmh   DOUBLE PRECISION,
    cap           DOUBLE PRECISION,
    ecarte        BOOLEAN NOT NULL,
    motif_ecart   TEXT,
    PRIMARY KEY (session_id, rang),
    CONSTRAINT terrain_points_trace_bornes CHECK (
      rang >= 1 AND latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180
      AND (precision_m IS NULL OR precision_m >= 0) AND (vitesse_kmh IS NULL OR vitesse_kmh >= 0)
      AND (cap IS NULL OR (cap >= 0 AND cap <= 360)))
);
COMMENT ON TABLE terrain_points_trace IS
  'Zone de dépôt : les points de la trace d''une session. Une trace appartient à la session, donc à son engin et à son circuit — JAMAIS à un compte (aucune colonne de personne ; cadrage § 1.4). Un point écarté pour sa précision reste, marqué (ecarte). Une valeur absente reste absente (ni vitesse 0 ni précision 0 à sa place). Hors du journal d''audit.';

CREATE TABLE IF NOT EXISTS terrain_points_releves (
    id              UUID PRIMARY KEY,
    session_id      UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id      TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    troncon_id      UUID REFERENCES terrain_troncons(id) ON DELETE CASCADE,
    repetition      TEXT NOT NULL,
    rang            INTEGER NOT NULL,
    rang_trace      INTEGER,
    horodatage      TIMESTAMPTZ,
    latitude        DOUBLE PRECISION,
    longitude       DOUBLE PRECISION,
    altitude        DOUBLE PRECISION,
    precision_m     DOUBLE PRECISION,
    geom            geometry(Point, 4326) GENERATED ALWAYS AS (
                      CASE WHEN latitude IS NULL OR longitude IS NULL THEN NULL
                           ELSE ST_SetSRID(ST_MakePoint(longitude, latitude), 4326) END) STORED,
    source_position TEXT,
    CONSTRAINT terrain_points_releves_position CHECK (
      (latitude IS NULL) = (longitude IS NULL) AND (latitude IS NULL) = (source_position IS NULL)
      AND (latitude IS NULL OR (latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180))),
    CONSTRAINT terrain_points_releves_source CHECK (source_position IS NULL OR source_position IN ('pose_sur_carte', 'reponse_geopoint')),
    CONSTRAINT terrain_points_releves_rang CHECK (rang >= 1)
);
COMMENT ON TABLE terrain_points_releves IS
  'Zone de dépôt : les instances de la répétition des points (definition.point), une par point relevé ; identifiant de l''instance tiré sur le téléphone. Position posée sur la carte (pose_sur_carte) ou, à défaut, lue dans la réponse geopoint de l''instance ; aucune sinon, jamais 0. Leurs réponses sont dans terrain_reponses (porteur instance).';

CREATE TABLE IF NOT EXISTS terrain_reponses (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id     UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id     TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    porteur        TEXT NOT NULL,
    troncon_id     UUID REFERENCES terrain_troncons(id) ON DELETE CASCADE,
    repetition     TEXT,
    instance_id    UUID,
    rang_instance  INTEGER,
    question       TEXT NOT NULL,
    saisie_autre   BOOLEAN NOT NULL DEFAULT false,
    valeur         TEXT NOT NULL,
    CONSTRAINT terrain_reponses_porteur CHECK (CASE porteur
      WHEN 'session'  THEN troncon_id IS NULL AND instance_id IS NULL AND repetition IS NULL
      WHEN 'troncon'  THEN troncon_id IS NOT NULL AND instance_id IS NULL AND repetition IS NULL
      WHEN 'instance' THEN troncon_id IS NULL AND instance_id IS NOT NULL AND repetition IS NOT NULL AND rang_instance >= 1
      ELSE false END),
    CONSTRAINT terrain_reponses_valeur CHECK (length(valeur) BETWEEN 1 AND 20000)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_terrain_reponses
  ON terrain_reponses (session_id, porteur, COALESCE(troncon_id, instance_id), question, saisie_autre)
  WHERE porteur <> 'session';
CREATE UNIQUE INDEX IF NOT EXISTS uq_terrain_reponses_session
  ON terrain_reponses (session_id, question, saisie_autre) WHERE porteur = 'session';
COMMENT ON TABLE terrain_reponses IS
  'Zone de dépôt : les réponses d''une session, telles que le téléphone les envoie (texte ODK). Portées par la session, un tronçon ou une instance de répétition. saisie_autre : ce que l''agent a écrit après le choix « autre » d''une liste servie (clé <question>@autre). Une réponse absente n''a pas de ligne.';

CREATE TABLE IF NOT EXISTS terrain_medias (
    id                    UUID PRIMARY KEY,
    session_id            UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id            TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    nature                TEXT NOT NULL,
    libre                 BOOLEAN NOT NULL,
    question              TEXT,
    instance_id           UUID,
    troncon_id            UUID REFERENCES terrain_troncons(id) ON DELETE CASCADE,
    rang_trace            INTEGER,
    horodatage            TIMESTAMPTZ NOT NULL,
    latitude              DOUBLE PRECISION,
    longitude             DOUBLE PRECISION,
    altitude              DOUBLE PRECISION,
    precision_m           DOUBLE PRECISION,
    duree_s               NUMERIC(7, 2),
    texte                 TEXT,
    type_mime             TEXT,
    taille_declaree       INTEGER,
    sha256_telephone      TEXT,
    octets_recus          INTEGER NOT NULL DEFAULT 0,
    etat                  TEXT NOT NULL,
    motif_refus           TEXT,
    empreinte_ecartee_le  TIMESTAMPTZ,
    fichier_id            UUID REFERENCES fichiers(id),
    recu_le               TIMESTAMPTZ,
    CONSTRAINT terrain_medias_nature CHECK (nature IN ('photo', 'son', 'video', 'note')),
    CONSTRAINT terrain_medias_etat CHECK (etat IN ('attendu', 'recu', 'refuse')),
    CONSTRAINT terrain_medias_question CHECK (libre = (question IS NULL)),
    -- Une note porte un texte et aucun fichier ; un autre média, un fichier déclaré.
    CONSTRAINT terrain_medias_note CHECK (CASE WHEN nature = 'note'
      THEN libre AND texte IS NOT NULL AND length(texte) BETWEEN 1 AND 20000 AND type_mime IS NULL
           AND taille_declaree IS NULL AND sha256_telephone IS NULL AND fichier_id IS NULL AND etat = 'recu'
      ELSE texte IS NULL AND type_mime IS NOT NULL AND sha256_telephone ~ '^[0-9a-f]{64}$'
           AND taille_declaree > 0 AND taille_declaree <= (CASE nature WHEN 'video' THEN 50 ELSE 8 END) * 1024 * 1024 END),
    CONSTRAINT terrain_medias_types CHECK (type_mime IS NULL OR CASE nature
      WHEN 'photo' THEN type_mime IN ('image/jpeg', 'image/png')
      WHEN 'son'   THEN type_mime = 'audio/mp4'
      WHEN 'video' THEN type_mime IN ('video/mp4', 'video/3gpp', 'video/webm')
      ELSE false END),
    CONSTRAINT terrain_medias_progression CHECK (octets_recus >= 0 AND (taille_declaree IS NULL OR octets_recus <= taille_declaree)),
    CONSTRAINT terrain_medias_recu CHECK ((etat = 'recu' AND nature <> 'note') = (fichier_id IS NOT NULL)),
    CONSTRAINT terrain_medias_refus CHECK ((etat = 'refuse') = (motif_refus IS NOT NULL)),
    CONSTRAINT terrain_medias_position CHECK ((latitude IS NULL) = (longitude IS NULL)
      AND (latitude IS NULL OR (latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180)))
);
CREATE INDEX IF NOT EXISTS ix_terrain_medias_session ON terrain_medias (session_id);
COMMENT ON TABLE terrain_medias IS
  'Zone de dépôt : les médias d''une session — la réponse d''une question image (photo), ou un objet libre (note, son, photo, vidéo, F5). Envoyés par morceaux de 1 Mo (octets_recus, reprise) ; complets, leur empreinte (celle du téléphone, sha256_telephone) est vérifiée, leurs métadonnées retirées, puis ils entrent dans fichiers (usage terrain), sans déposant. Une note n''a pas de fichier.';
COMMENT ON COLUMN terrain_medias.sha256_telephone IS
  'L''empreinte calculée sur le téléphone : elle contrôle le transport. Celle du fichier stocké, nettoyé de ses métadonnées, est sur fichiers.sha256 (cadrage § 6, « Empreintes »).';
COMMENT ON COLUMN terrain_medias.empreinte_ecartee_le IS
  'Dernière fois qu''un envoi complet n''avait pas l''empreinte déclarée : les octets ont été écartés, l''envoi repart de zéro. Constaté, jamais corrigé.';

CREATE TABLE IF NOT EXISTS terrain_elements_proposes (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id    UUID NOT NULL REFERENCES terrain_sessions(id) ON DELETE CASCADE,
    commune_id    TEXT NOT NULL REFERENCES communes(id) ON DELETE CASCADE,
    nature        TEXT NOT NULL,
    liste_siipi   TEXT NOT NULL,
    question      TEXT NOT NULL,
    instance_id   UUID,
    valeur        TEXT NOT NULL,
    issue         TEXT NOT NULL DEFAULT 'en_attente',
    rapproche_de  TEXT,
    CONSTRAINT terrain_elements_proposes_nature CHECK (nature IN ('engin', 'circuit', 'point')),
    CONSTRAINT terrain_elements_proposes_issue CHECK (issue IN ('en_attente', 'accepte', 'rapproche', 'rejete')),
    CONSTRAINT terrain_elements_proposes_rapproche CHECK ((issue = 'rapproche') = (rapproche_de IS NOT NULL)),
    CONSTRAINT terrain_elements_proposes_valeur CHECK (length(btrim(valeur)) BETWEEN 1 AND 2000)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_terrain_elements_proposes
  ON terrain_elements_proposes (session_id, question, COALESCE(instance_id, '00000000-0000-0000-0000-000000000000'::uuid));
COMMENT ON TABLE terrain_elements_proposes IS
  'Zone de dépôt : ce que l''agent a saisi hors liste (choix « autre » d''une liste servie : engin, circuit, point). « Proposé » : il n''entre au registre que par le geste du directeur (F6.5). Aucune personne proposée (point ouvert 2, non tranché).';

-- ---------------------------------------------------------------------------
-- 4. Ce que la base pose elle-même
-- ---------------------------------------------------------------------------
-- La session : son déposant, sa commune et son jour de Tunis ne viennent jamais
-- du téléphone.
CREATE OR REPLACE FUNCTION app.terrain_session_avant_insertion() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
BEGIN
  NEW.depose_par := app.current_user_id();
  NEW.commune_id := app.terrain_commune();
  IF NEW.commune_id IS NULL THEN
    RAISE EXCEPTION 'TERRAIN_REFUSE: seul un agent de terrain actif dépose une collecte.' USING ERRCODE = 'insufficient_privilege';
  END IF;
  NEW.jour_tunis := (NEW.commence_le AT TIME ZONE 'Africa/Tunis')::date;
  NEW.recu_le := now();
  NEW.etat := 'recue';
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_terrain_session_avant_insertion ON terrain_sessions;
CREATE TRIGGER trg_terrain_session_avant_insertion BEFORE INSERT ON terrain_sessions
  FOR EACH ROW EXECUTE FUNCTION app.terrain_session_avant_insertion();

-- La donnée brute ne se modifie jamais (cadrage § 5.3) : une session reçue ne
-- change que d'état (F6), un média que de progression.
CREATE OR REPLACE FUNCTION app.terrain_session_figee() RETURNS trigger
  LANGUAGE plpgsql AS
$$
BEGIN
  IF to_jsonb(NEW) - 'etat' IS DISTINCT FROM to_jsonb(OLD) - 'etat' THEN
    RAISE EXCEPTION 'TERRAIN_FIGE: une collecte reçue ne se modifie pas ; seul son état change, par la commune.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_terrain_session_figee ON terrain_sessions;
CREATE TRIGGER trg_terrain_session_figee BEFORE UPDATE ON terrain_sessions
  FOR EACH ROW EXECUTE FUNCTION app.terrain_session_figee();

CREATE OR REPLACE FUNCTION app.terrain_media_fige() RETURNS trigger
  LANGUAGE plpgsql AS
$$
BEGIN
  IF to_jsonb(NEW) - ARRAY['octets_recus', 'etat', 'motif_refus', 'empreinte_ecartee_le', 'fichier_id', 'recu_le']
     IS DISTINCT FROM to_jsonb(OLD) - ARRAY['octets_recus', 'etat', 'motif_refus', 'empreinte_ecartee_le', 'fichier_id', 'recu_le'] THEN
    RAISE EXCEPTION 'TERRAIN_FIGE: la déclaration d''un média ne se modifie pas ; seul son envoi progresse.' USING ERRCODE = 'P0001';
  END IF;
  IF OLD.etat = 'recu' AND (NEW.etat <> 'recu' OR NEW.fichier_id IS DISTINCT FROM OLD.fichier_id) THEN
    RAISE EXCEPTION 'TERRAIN_FIGE: un média reçu le reste.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_terrain_media_fige ON terrain_medias;
CREATE TRIGGER trg_terrain_media_fige BEFORE UPDATE ON terrain_medias
  FOR EACH ROW EXECUTE FUNCTION app.terrain_media_fige();

-- La session de l'appelant ? (« ses envois »). Ne lit que terrain_sessions.
CREATE OR REPLACE FUNCTION app.terrain_session_a_moi(p_session uuid) RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT app.terrain_commune() IS NOT NULL AND EXISTS (
    SELECT 1 FROM terrain_sessions s
     WHERE s.id = p_session AND s.depose_par = app.current_user_id() AND s.commune_id = app.terrain_commune())
$$;
GRANT EXECUTE ON FUNCTION app.terrain_session_a_moi(uuid) TO siipi_app;
COMMENT ON FUNCTION app.terrain_session_a_moi(uuid) IS
  'Vrai si la session a été déposée par l''agent de terrain appelant, actif, dans sa commune. Ne lit que terrain_sessions : elle ne joint le déposant à aucun point.';

-- Un identifiant de collecte déjà employé ? « a_moi » : l'envoi est rejoué,
-- rien n'est recréé ; « autre » : l'identifiant est pris par une collecte que
-- l'appelant ne voit pas (il n'apprend rien d'autre) ; NULL : libre.
CREATE OR REPLACE FUNCTION app.terrain_session_existe(p_session uuid) RETURNS text
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS
$$
  SELECT CASE WHEN app.terrain_session_a_moi(p_session) THEN 'a_moi' ELSE 'autre' END
    FROM terrain_sessions s WHERE s.id = p_session
$$;
GRANT EXECUTE ON FUNCTION app.terrain_session_existe(uuid) TO siipi_app;
COMMENT ON FUNCTION app.terrain_session_existe(uuid) IS
  'a_moi : la collecte de l''agent appelant est déjà reçue (envoi rejoué) ; autre : identifiant déjà employé ailleurs ; NULL : libre.';

-- Le fichier d'un média complet, vérifié et nettoyé par l'API : il entre dans
-- le stockage de SIIPI (usage « terrain »), SANS déposant — le déposant n'est
-- porté que par la session.
CREATE OR REPLACE FUNCTION app.terrain_inscrire_fichier(
    p_media uuid, p_fichier uuid, p_nom text, p_type text, p_taille integer, p_sha256 text, p_chemin text)
  RETURNS void
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
DECLARE
  m terrain_medias;
BEGIN
  SELECT * INTO m FROM terrain_medias WHERE id = p_media FOR UPDATE;
  IF m.id IS NULL OR NOT app.terrain_session_a_moi(m.session_id) THEN
    RAISE EXCEPTION 'TERRAIN_INTROUVABLE: média introuvable.' USING ERRCODE = 'P0001';
  END IF;
  IF m.etat <> 'attendu' OR m.octets_recus <> m.taille_declaree THEN
    RAISE EXCEPTION 'TERRAIN_FIGE: ce média n''attend pas son fichier.' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO fichiers (id, commune_id, nom_original, type_mime, taille_octets, sha256, chemin_relatif, visibilite, usage, televerse_par)
  VALUES (p_fichier, m.commune_id, p_nom, p_type, p_taille, p_sha256, p_chemin, 'commune', 'terrain', NULL);
  UPDATE terrain_medias SET fichier_id = p_fichier, etat = 'recu', recu_le = now() WHERE id = p_media;
END;
$$;
GRANT EXECUTE ON FUNCTION app.terrain_inscrire_fichier(uuid, uuid, text, text, integer, text, text) TO siipi_app;
COMMENT ON FUNCTION app.terrain_inscrire_fichier(uuid, uuid, text, text, integer, text, text) IS
  'Inscrit dans fichiers (usage terrain, sans déposant) le fichier d''un média complet de l''agent appelant, et le marque reçu.';

-- ---------------------------------------------------------------------------
-- 5. Le stockage des médias (F2.6) : l'usage « terrain »
-- ---------------------------------------------------------------------------
-- Les deux contraintes se réécrivent en entier : elles reprennent celles de la
-- migration 107 (jalon G, G7a : l'usage « constat_assimile », une photo JPEG,
-- PNG ou WebP), qui passe avant celle-ci, et y ajoutent l'usage « terrain ».
-- Les reprendre d'après 083 aurait retiré l'usage de G7a sans le dire.
ALTER TABLE fichiers DROP CONSTRAINT IF EXISTS fichiers_usage_valide;
ALTER TABLE fichiers ADD  CONSTRAINT fichiers_usage_valide CHECK (usage IS NULL OR usage IN (
  'reclamation', 'preuve_traitement', 'constat_terrain', 'passage',
  'incident', 'suggestion_point', 'document_projet', 'enlevement',
  'rapport_etude', 'declassement', 'logo_commune', 'constat_assimile', 'terrain', 'autre'));

ALTER TABLE fichiers DROP CONSTRAINT IF EXISTS fichiers_type_autorise;
ALTER TABLE fichiers ADD  CONSTRAINT fichiers_type_autorise CHECK (
  -- Un logo est une image, et rien d'autre ; le SVG n'est ouvert qu'à lui. La
  -- photo d'un constat est une photo : ni PDF, ni SVG.
  CASE WHEN usage = 'logo_commune'
       THEN type_mime IN ('image/jpeg', 'image/png', 'image/webp', 'image/svg+xml')
       WHEN usage = 'constat_assimile'
       THEN type_mime IN ('image/jpeg', 'image/png', 'image/webp')
       -- Le son et la vidéo ne sont ouverts qu'aux médias de terrain (jalon F).
       WHEN usage = 'terrain'
       THEN type_mime IN ('image/jpeg', 'image/png', 'audio/mp4', 'video/mp4', 'video/3gpp', 'video/webm')
       ELSE type_mime IN ('image/jpeg', 'image/png', 'image/webp', 'application/pdf')
         OR (usage = 'rapport_etude' AND type_mime IN (
               'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
               'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
               'application/vnd.openxmlformats-officedocument.presentationml.presentation'))
  END);

ALTER TABLE fichiers DROP CONSTRAINT IF EXISTS fichiers_taille_plausible;
ALTER TABLE fichiers ADD  CONSTRAINT fichiers_taille_plausible CHECK (
  taille_octets > 0
  AND taille_octets <= (CASE usage WHEN 'rapport_etude' THEN 50 * 1024 WHEN 'terrain' THEN 50 * 1024
                                   WHEN 'logo_commune' THEN 1024 ELSE 8 * 1024 END) * 1024);

COMMENT ON CONSTRAINT fichiers_type_autorise ON fichiers IS
  'Images et PDF pour tout usage ; documents Word/Excel/PowerPoint réservés à un rapport ou une étude (rapport_etude) ; un logo de commune (logo_commune) est une image — JPEG, PNG, WebP ou SVG statique ; la photo d''un constat (constat_assimile) est une image JPEG, PNG ou WebP ; un média de terrain (terrain, jalon F) est une photo (JPEG, PNG), un son (audio/mp4) ou une vidéo (MP4, 3GPP, WebM).';
COMMENT ON CONSTRAINT fichiers_taille_plausible ON fichiers IS
  '8 Mo par défaut ; 50 Mo pour un rapport ou une étude et pour un média de terrain (une vidéo ; la photo et le son sont tenus à 8 Mo par terrain_medias) ; 1 Mo pour un logo de commune.';

-- ---------------------------------------------------------------------------
-- 6. Cloisonnement : FORCE ROW LEVEL SECURITY
-- ---------------------------------------------------------------------------
-- L'agent de terrain dépose dans SA commune et relit SES sessions et leurs
-- médias (l'état de ses envois) ; il ne relit ni points de trace, ni points
-- relevés, ni réponses. Le directeur de la commune (son périmètre réel) et la
-- FNCT lisent la zone de dépôt de la commune (F6) ; ni prestataire ni citoyen.
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['terrain_sessions', 'terrain_troncons', 'terrain_points_trace', 'terrain_points_releves',
                           'terrain_reponses', 'terrain_medias', 'terrain_elements_proposes'] LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON %I FROM siipi_app', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I', t || '_lecture', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I', t || '_depot', t);
    IF t <> 'terrain_sessions' THEN
      EXECUTE format(
        'CREATE POLICY %I ON %I FOR INSERT WITH CHECK (app.terrain_session_a_moi(session_id) AND commune_id = app.terrain_commune())',
        t || '_depot', t);
      EXECUTE format('GRANT INSERT ON %I TO siipi_app', t);
    END IF;
    IF t NOT IN ('terrain_sessions', 'terrain_medias') THEN
      EXECUTE format('CREATE POLICY %I ON %I FOR SELECT USING (app.is_fnct() OR app.peut_emettre_document(commune_id))',
                     t || '_lecture', t);
      EXECUTE format('GRANT SELECT ON %I TO siipi_app', t);
    END IF;
  END LOOP;
END $$;

CREATE POLICY terrain_sessions_lecture ON terrain_sessions FOR SELECT USING (
  app.is_fnct() OR app.peut_emettre_document(commune_id)
  OR (app.current_role_name() = 'agent_terrain' AND depose_par = app.current_user_id() AND commune_id = app.terrain_commune()));
CREATE POLICY terrain_sessions_depot ON terrain_sessions FOR INSERT WITH CHECK (
  app.current_role_name() = 'agent_terrain' AND depose_par = app.current_user_id() AND commune_id = app.terrain_commune());
GRANT INSERT ON terrain_sessions TO siipi_app;
-- Toutes les colonnes sauf le déposant : aucune requête de l'API ne le lit.
GRANT SELECT (id, commune_id, formulaire_id, formulaire_version_id, version_retiree, engin_id, engin_propose, circuit_id,
              circuit_propose, voyage, commence_le, termine_le, jour_tunis, recu_le, etat, trace_question, trace_reglage,
              trace_commencee_le, trace_arretee_le, trace_pauses, trace_batterie, avis, empreinte_envoi)
  ON terrain_sessions TO siipi_app;

CREATE POLICY terrain_medias_lecture ON terrain_medias FOR SELECT USING (
  app.is_fnct() OR app.peut_emettre_document(commune_id) OR app.terrain_session_a_moi(session_id));
DROP POLICY IF EXISTS terrain_medias_envoi ON terrain_medias;
CREATE POLICY terrain_medias_envoi ON terrain_medias FOR UPDATE
  USING (app.terrain_session_a_moi(session_id)) WITH CHECK (app.terrain_session_a_moi(session_id));
GRANT SELECT ON terrain_medias TO siipi_app;
GRANT UPDATE (octets_recus, etat, motif_refus, empreinte_ecartee_le) ON terrain_medias TO siipi_app;

-- Le journal garde le geste (une collecte reçue), jamais une position : les
-- tables des points, des tronçons, des réponses et des médias n'y entrent pas.
DROP TRIGGER IF EXISTS trg_audit_terrain_sessions ON terrain_sessions;
CREATE TRIGGER trg_audit_terrain_sessions AFTER INSERT OR UPDATE OR DELETE ON terrain_sessions
  FOR EACH ROW EXECUTE FUNCTION app.enregistrer_changement('trace_reglage', 'trace_pauses', 'trace_batterie', 'avis');
