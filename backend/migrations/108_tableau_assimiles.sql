-- ============================================================================
-- 108 — Jalon G, lot G7b : le tableau de bord des assimilés, leur gisement, les
-- avis de « À vérifier »
--
-- Décision du 23 novembre 2026 (propositions G7 n° 8, 9 et 10, acceptées telles
-- quelles ; le reste de G7 est G7a, migration 107).
--
--   * G7b LIT, IL N'ÉCRIT RIEN. Aucune table nouvelle : des fonctions, toutes
--     SECURITY DEFINER, `jit = off` (des requêtes courtes sur peu de lignes, que la
--     compilation à la volée ralentissait de plusieurs secondes en 089 et 097),
--     sous la garde `app.can_write_commune` — celle des tables des assimilés : la
--     FNCT et le directeur ; un prestataire ou un citoyen n'en lit aucune ligne.
--
--   * UNE PÉRIODE, UNE DATE DE RÉFÉRENCE. Chaque fonction reçoit (commune, début,
--     fin) et calcule elle-même `d_ref = LEAST(fin, app.jour_tunis())` : rien ne se
--     compte après aujourd'hui, et l'horloge du serveur de l'API n'intervient pas.
--     Une date d'inscription ou de clôture (timestamptz) se compare en jour de Tunis.
--
--   * UNE DONNÉE MANQUANTE N'EST PAS UN ZÉRO (CLAUDE.md § 1.1). Sans établissement
--     inscrit, pas de chiffre d'en-tête ; sans constat, pas de tableau des
--     manquements ; un mois où le registre des levées de la commune n'est pas tenu
--     à sa fin (bornée à la veille) n'a ni réalisées, ni écart, ni verdict, et une
--     semaine d'avant la première levée n'est jugée ni au tableau ni pour l'avis de
--     fréquence (les prévues restent) ; sans ratio, sans proxy, un gisement « non
--     renseigné ». Un taux sans dénominateur est NULL.
--
--   * UNE SEULE DÉFINITION DE CHAQUE RÈGLE. Le conventionnement par catégorie
--     recopie les CTE de M2-2 (103, `app._mesures_kpi_auto_periode_base`, qui ne
--     change pas) en ajoutant la catégorie : la somme des catégories redonne M2-2,
--     la campagne le prouve. Le proxy des assimilés reprend l'expression de l'ODD
--     (097) dans le même ordre d'opérations ; l'ODD ne change pas. Les levées
--     prévues, jour par jour, ne se calculent qu'en un endroit
--     (`app._jours_levees`), pour le tableau et pour l'avis (b).
--
--   * AUCUN CLASSEMENT, AUCUNE SANCTION, AUCUN MONTANT. Un écart de levées est un
--     avis ; un tonnage estimé n'est jamais facturé ni additionné à une pesée ; les
--     assiettes et les impayés attendent le lot G6.
--
--   * « À VÉRIFIER » gagne une famille (`app.incoherences_assimiles`), domaines
--     `conventions` et `levees`, réunie à `app.incoherences_commune` (réémise mot
--     pour mot depuis 093, plus une ligne). Chaque texte a son modèle arabe dans
--     `backend/src/services/avisAr.ts` (campagne `avis-ar`). « À renouveler » reste
--     une pastille de l'écran Conventions (décision du 11/11/2026) : aucun avis.
--
-- Rejouable : CREATE OR REPLACE, ALTER FUNCTION … SET, REVOKE et GRANT.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1. Les établissements à la date de référence (chiffres d'en-tête)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app.etablissements_assimiles(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (date_reference date, inscrits integer, recenses integer, actifs integer, a_verifier integer,
                 fermes_depuis integer, conventionnes integer, convention_expiree integer)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH b AS (
    SELECT LEAST(p_fin, app.jour_tunis()) AS d_ref WHERE app.can_write_commune(p_commune)
  ),
  inscrits AS (
    SELECT c.id, c.statut, b.d_ref,
           NOT EXISTS (SELECT 1 FROM app._fermeture_au(c.id, b.d_ref)) AS ouvert
      FROM commerces c, b
     WHERE c.commune_id = p_commune AND c.deleted_at IS NULL
       AND (c.created_at AT TIME ZONE 'Africa/Tunis')::date <= b.d_ref
  ),
  r AS (
    SELECT i.*,
           EXISTS (SELECT 1 FROM conventions_comptees cv
                    WHERE cv.commerce_id = i.id AND cv.deleted_at IS NULL
                      AND cv.date_debut <= i.d_ref AND (cv.date_fin IS NULL OR cv.date_fin >= i.d_ref)) AS couvert
      FROM inscrits i
  )
  SELECT b.d_ref,
         (SELECT count(*) FROM r)::int,
         (SELECT count(*) FROM r WHERE r.ouvert)::int,
         (SELECT count(*) FROM r WHERE r.ouvert AND r.statut = 'actif')::int,
         (SELECT count(*) FROM r WHERE r.ouvert AND r.statut = 'a_verifier')::int,
         (SELECT count(*) FROM r WHERE r.ouvert AND r.statut = 'ferme')::int,
         (SELECT count(*) FROM r WHERE r.ouvert AND r.couvert)::int,
         -- « Expirée » comme l'état de l'écran Conventions (une convention signée dont
         -- la fin est passée ; une résiliée n'est pas « expirée »), à la date de
         -- référence, pour un établissement que rien ne couvre plus ce jour-là.
         (SELECT count(*) FROM r
           WHERE r.ouvert AND NOT r.couvert
             AND EXISTS (SELECT 1 FROM conventions_commerciales cv
                          WHERE cv.commerce_id = r.id AND cv.deleted_at IS NULL AND cv.nature = 'convention'
                            AND cv.statut = 'signee' AND cv.date_fin < r.d_ref))::int
    FROM b
   WHERE EXISTS (SELECT 1 FROM r)
$$;
REVOKE ALL ON FUNCTION app.etablissements_assimiles(text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.etablissements_assimiles(text, date, date) TO siipi_app;
COMMENT ON FUNCTION app.etablissements_assimiles(text, date, date) IS
  'Les établissements de la commune à la date de référence (fin de la période bornée au jour de Tunis) : inscrits (created_at, jour de Tunis), recensés (ouverts ce jour-là selon les périodes de fermeture datées de 107) = actifs + à vérifier + fermés depuis (statut courant, le seul connu : un établissement fermé après la date de référence y était ouvert), conventionnés au jour de référence (une ligne de conventions_comptees le couvre, registre sans fin compris), et ceux dont une convention signée a expiré sans que rien ne les couvre ce jour-là. Aucune ligne sans établissement inscrit (« non renseigné »), ni hors du périmètre (FNCT, directeur).';

-- ---------------------------------------------------------------------------
-- 2. Le conventionnement par catégorie : M2-2, réparti
-- ---------------------------------------------------------------------------
-- Les CTE `conventions_periode` et `commerces_actifs` de 103 (dernière définition
-- de app._mesures_kpi_auto_periode_base), recopiées avec la catégorie en plus et la
-- fin bornée au jour de Tunis. Les écrire autrement donnerait deux
-- conventionnements, et la somme des catégories ne redonnerait plus M2-2.
CREATE OR REPLACE FUNCTION app.conventionnement_par_categorie(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (categorie text, libelle_fr text, libelle_ar text, cible integer, conventionnes integer,
                 dont_a_verifier integer, taux numeric)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH bornes AS (
    SELECT p_debut AS debut, LEAST(p_fin, app.jour_tunis()) AS fin WHERE app.can_write_commune(p_commune)
  ),
  conventions_periode AS (
    SELECT DISTINCT c.id, c.statut, c.categorie_activite
      FROM conventions_comptees cv JOIN commerces c ON c.id = cv.commerce_id AND c.deleted_at IS NULL, bornes b
     WHERE c.commune_id = p_commune
       AND cv.deleted_at IS NULL AND cv.date_debut <= b.fin AND (cv.date_fin IS NULL OR cv.date_fin >= b.debut)
       AND c.statut IN ('actif', 'a_verifier')
       AND (c.created_at AT TIME ZONE 'Africa/Tunis')::date <= b.fin
  ),
  commerces_actifs AS (
    SELECT c.id, c.categorie_activite FROM commerces c, bornes b
     WHERE c.commune_id = p_commune AND c.deleted_at IS NULL AND c.statut = 'actif'
       AND (c.created_at AT TIME ZONE 'Africa/Tunis')::date <= b.fin
    UNION
    SELECT p.id, p.categorie_activite FROM conventions_periode p
  ),
  par_categorie AS (
    SELECT a.categorie_activite AS categorie, count(*)::int AS cible,
           count(p.id)::int AS conventionnes,
           count(p.id) FILTER (WHERE p.statut = 'a_verifier')::int AS dont_a_verifier
      FROM commerces_actifs a LEFT JOIN conventions_periode p ON p.id = a.id
     GROUP BY a.categorie_activite
  )
  SELECT pc.categorie, cat.libelle_fr, cat.libelle_ar, pc.cible, pc.conventionnes, pc.dont_a_verifier,
         pc.conventionnes::numeric / NULLIF(pc.cible, 0)
    FROM par_categorie pc
    LEFT JOIN LATERAL (
      SELECT e.libelle_fr, e.libelle_ar FROM elements_listes_nationales e
       WHERE e.liste = 'categories_activite_assimiles' AND e.code = pc.categorie AND e.retire_le IS NULL
       ORDER BY e.date_effet DESC NULLS LAST LIMIT 1) cat ON true
   ORDER BY pc.categorie NULLS LAST
$$;
REVOKE ALL ON FUNCTION app.conventionnement_par_categorie(text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.conventionnement_par_categorie(text, date, date) TO siipi_app;
COMMENT ON FUNCTION app.conventionnement_par_categorie(text, date, date) IS
  'M2-2 réparti par catégorie d''activité (fin bornée au jour de Tunis) : la cible (actifs inscrits au plus tard à la fin, plus les « à vérifier » sous convention pendant la période ; statut d''aujourd''hui, comme M2-2), les établissements sous convention pendant la période (conventions_comptees, registre compris) et parmi eux les « à vérifier ». La somme des catégories est la cible et la valeur de M2-2. Catégorie NULL : les établissements d''avant le jalon G, sans catégorie. Taux = conventionnés / cible, une fraction ; jamais de rang. Libellés : la liste nationale, l''élément non retiré le plus récent.';

-- ---------------------------------------------------------------------------
-- 3. Les levées prévues et réalisées
-- ---------------------------------------------------------------------------
-- Jour par jour, la seule définition des levées prévues : en SEPTIÈMES entiers (la
-- somme des fréquences hebdomadaires des termes du jour), divisés une fois, à la
-- fin, par l'appelant. Un prorata jour par jour arrondi chaque jour perdait des
-- dixièmes, et une semaine à cheval sur deux mois se partage d'elle-même.
--   septiemes : NULL hors de la période effective ; 0 un jour où l'établissement
--     est fermé (périodes datées de 107, évaluées d'abord) ou non desservi ;
--   realisees : les levées VALIDÉES de la convention ce jour-là, chaque voyage
--     compte (une proposée n'est pas réalisée ; une levée d'un jour de fermeture
--     reste réalisée : elle a eu lieu).
-- Écart connu, non corrigé ici : l'acceptation d'une levée (app._examiner_levee,
-- 105) juge la fermeture d'après le dernier statut de l'établissement, et ces
-- prévues d'après les périodes datées.
CREATE OR REPLACE FUNCTION app._jours_levees(p_convention uuid, p_debut date, p_fin date)
  RETURNS TABLE (jour date, septiemes integer, ferme boolean, desservi boolean, realisees integer)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH cv AS (
    SELECT c.id, c.commerce_id, c.date_debut,
           CASE WHEN c.date_resiliation IS NOT NULL THEN LEAST(c.date_fin, c.date_resiliation - 1) ELSE c.date_fin END AS fin_eff
      FROM conventions_commerciales c
     WHERE c.id = p_convention AND c.deleted_at IS NULL AND c.nature = 'convention' AND c.statut IN ('signee', 'resiliee')
  ),
  -- Des entiers ajoutés à une date : jamais un generate_series sur des timestamptz,
  -- qui dépendrait du fuseau de la session.
  j AS (SELECT p_debut + i AS jour FROM generate_series(0, p_fin - p_debut) AS i),
  faites AS (
    SELECT l.date_levee, count(*)::int AS n
      FROM levees l
     WHERE l.convention_id = p_convention AND l.statut = 'validee' AND l.date_levee BETWEEN p_debut AND p_fin
     GROUP BY l.date_levee
  )
  SELECT j.jour,
         CASE WHEN j.jour < cv.date_debut OR j.jour > cv.fin_eff THEN NULL
              WHEN x.ferme OR NOT x.desservi THEN 0
              -- Dans la période effective, une convention signée a toujours des
              -- termes ; le 0 ne remplace aucune donnée absente.
              ELSE (SELECT COALESCE(sum(t.levees_par_semaine), 0)::int FROM app.termes_convention(cv.id, j.jour) t) END,
         x.ferme, x.desservi, COALESCE(f.n, 0)
    FROM cv CROSS JOIN j
    CROSS JOIN LATERAL (
      SELECT EXISTS (SELECT 1 FROM app._fermeture_au(cv.commerce_id, j.jour)) AS ferme,
             EXISTS (SELECT 1 FROM app._desserte_a_la_date(cv.commerce_id, j.jour)) AS desservi) x
    LEFT JOIN faites f ON f.date_levee = j.jour
   ORDER BY j.jour
$$;
REVOKE ALL ON FUNCTION app._jours_levees(uuid, date, date) FROM PUBLIC;
COMMENT ON FUNCTION app._jours_levees(uuid, date, date) IS
  'Interne (ses appelants vérifient le périmètre). Par jour : les levées prévues en septièmes (somme des levées par semaine des termes du jour ; NULL hors de la période effective, 0 un jour fermé ou non desservi), fermé (périodes datées de 107), desservi, et les levées validées ce jour-là. Une seule définition, pour le tableau et pour l''avis de fréquence.';

-- Le registre des levées est « tenu » dès qu'une levée de la commune, quel que soit
-- son statut (proposée, validée, écartée, annulée), est datée au plus tard du jour
-- donné — la règle des manquements (app.etat_manquements), au niveau de la commune.
-- Sans lui, une convention desservie qui n'a aucune levée ne montre pas « 0
-- réalisée » ni « en dessous » : personne ne saisit encore les levées, et ce zéro
-- serait lu comme mesuré (CLAUDE.md § 1.1). Une seule levée, même écartée, dit que
-- la commune tient son registre : une convention sans levée y est alors un vrai 0.
-- Il se juge à la fin de CHAQUE mois du tableau (bornée à la veille) et au lundi de
-- CHAQUE semaine jugée, au tableau comme pour l'avis de fréquence : jugé une seule
-- fois à la fin d'une année, il rendait « mesurés » les zéros des mois d'avant la
-- première levée, que le même mois, demandé seul, disait non renseignés.
CREATE OR REPLACE FUNCTION app._registre_levees_tenu(p_commune text, p_jusqu_au date)
  RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  SELECT EXISTS (SELECT 1 FROM levees l WHERE l.commune_id = p_commune AND l.date_levee <= p_jusqu_au)
$$;
REVOKE ALL ON FUNCTION app._registre_levees_tenu(text, date) FROM PUBLIC;
COMMENT ON FUNCTION app._registre_levees_tenu(text, date) IS
  'Interne (ses appelants vérifient le périmètre). Le registre des levées de la commune est-il tenu à ce jour : une levée, tout statut, datée au plus tard ce jour-là. Il ne fait que passer de non tenu à tenu avec la date. Une seule définition : pour le tableau (app.levees_prevues_realisees, chaque mois à sa fin bornée à la veille et chaque semaine à son lundi ; app.etat_levees, la période) et pour l''avis de fréquence (chaque semaine à son lundi).';

-- Ce que la route rend à côté des lignes : sans ligne de levées, l'écran doit
-- encore savoir si c'est « non renseigné » ou un registre tenu sans convention, et
-- jusqu'à quel jour le tableau compte (levees_jusqu_au) — la veille pour la période
-- en cours, alors que le tonnage estimé compte déjà les levées du jour.
CREATE OR REPLACE FUNCTION app.etat_levees(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (registre_tenu boolean, date_reference date)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH b AS (SELECT LEAST(p_fin, app.jour_tunis() - 1) AS d_lev WHERE app.can_write_commune(p_commune))
  SELECT app._registre_levees_tenu(p_commune, b.d_lev), b.d_lev FROM b
$$;
REVOKE ALL ON FUNCTION app.etat_levees(text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.etat_levees(text, date, date) TO siipi_app;
COMMENT ON FUNCTION app.etat_levees(text, date, date) IS
  'Le drapeau de la période, et le jour où il est jugé (la route les rend en levees_registre_tenu et levees_jusqu_au) : le registre des levées est-il tenu à la date de référence des levées — la fin de la période bornée à la veille, jour de Tunis (pour une période passée, son dernier jour ; pour la période en cours, hier), le dernier jour que compte app.levees_prevues_realisees ? Une levée de la commune, tout statut, datée au plus tard ce jour-là. Non tenu : aucun mois de la période n''a de réalisées, d''écart ni de verdict (« non renseignés », jamais 0). Tenu, un mois d''avant la première levée reste non renseigné : app.levees_prevues_realisees juge chaque mois à sa propre fin. Ce drapeau ne commande pas les avis de fréquence, qui jugent leurs propres semaines. Une ligne, sous la garde des tables des assimilés.';

CREATE OR REPLACE FUNCTION app.levees_prevues_realisees(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (convention_id uuid, numero text, commerce_id uuid, etablissement text, mois text,
                 prevues numeric, realisees integer, ecart numeric, jours_ferme integer, jours_sans_desserte integer,
                 semaines_jugees integer, prevues_semaines numeric, realisees_semaines integer, verdict text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH b AS (
    -- Le jour même n'est pas encore prévu : ses levées peuvent encore venir.
    SELECT app.jour_tunis() AS jour, LEAST(p_fin, app.jour_tunis() - 1) AS d_lev
     WHERE app.can_write_commune(p_commune)
  ),
  cv AS (
    SELECT c.id, c.commerce_id, c.document_id, co.nom, b.jour,
           GREATEST(p_debut, c.date_debut) AS lo,
           LEAST(b.d_lev, CASE WHEN c.date_resiliation IS NOT NULL THEN LEAST(c.date_fin, c.date_resiliation - 1) ELSE c.date_fin END) AS hi,
           CASE WHEN c.date_resiliation IS NOT NULL THEN LEAST(c.date_fin, c.date_resiliation - 1) ELSE c.date_fin END AS fin_eff
      FROM conventions_commerciales c JOIN commerces co ON co.id = c.commerce_id, b
     WHERE c.commune_id = p_commune AND c.deleted_at IS NULL AND c.nature = 'convention' AND c.statut IN ('signee', 'resiliee')
  ),
  -- Les jours de la période, et ceux qui finissent la dernière semaine commencée
  -- dans la période (une semaine se rattache au mois de son lundi).
  j AS (
    SELECT cv.id, cv.lo, cv.hi, x.*
      FROM cv CROSS JOIN LATERAL app._jours_levees(cv.id, cv.lo, LEAST(cv.hi + 6, cv.fin_eff, cv.jour - 1)) x
     WHERE cv.lo <= cv.hi
  ),
  -- Une semaine n'est jugée que si le registre des levées de la commune était tenu
  -- dès son lundi : la règle de l'avis de fréquence, pour que la pastille et l'avis
  -- jugent les mêmes semaines. Tenu le lundi, il l'est les sept jours (il ne fait
  -- que passer de non tenu à tenu) : aucun jour jugé n'est un zéro que personne ne
  -- pouvait encore saisir.
  semaines AS (
    SELECT l.id, l.jour AS lundi, sum(s.septiemes) AS septiemes, sum(s.realisees) AS realisees
      FROM j l JOIN j s ON s.id = l.id AND s.jour BETWEEN l.jour AND l.jour + 6
     WHERE extract(isodow FROM l.jour) = 1 AND l.jour BETWEEN l.lo AND l.hi
     GROUP BY l.id, l.jour
    HAVING count(*) = 7 AND bool_and(s.septiemes IS NOT NULL AND s.desservi AND NOT s.ferme)
       AND app._registre_levees_tenu(p_commune, l.jour)
  ),
  par_semaines AS (
    SELECT s.id, to_char(s.lundi, 'YYYY-MM') AS mois, count(*)::int AS n,
           sum(s.septiemes) AS septiemes, sum(s.realisees)::int AS realisees,
           bool_or(7 * s.realisees < s.septiemes) AS en_dessous
      FROM semaines s GROUP BY s.id, to_char(s.lundi, 'YYYY-MM')
  ),
  par_mois AS (
    SELECT j.id, to_char(j.jour, 'YYYY-MM') AS mois, sum(j.septiemes) AS septiemes, sum(j.realisees)::int AS realisees,
           count(*) FILTER (WHERE j.ferme)::int AS jours_ferme,
           count(*) FILTER (WHERE NOT j.ferme AND NOT j.desservi)::int AS jours_sans_desserte
      FROM j WHERE j.jour BETWEEN j.lo AND j.hi
     GROUP BY j.id, to_char(j.jour, 'YYYY-MM')
  )
  -- Registre non tenu à la fin du mois : les prévues restent (elles viennent des
  -- termes), les réalisées, l'écart, les réalisées des semaines et le verdict sont
  -- NULL — « non renseigné », jamais 0.
  SELECT cv.id, d.numero_affiche, cv.commerce_id, cv.nom, m.mois,
         round(m.septiemes / 7.0, 1),
         CASE WHEN t.tenu THEN m.realisees END,
         CASE WHEN t.tenu THEN round(m.realisees - m.septiemes / 7.0, 1) END,
         m.jours_ferme, m.jours_sans_desserte,
         COALESCE(s.n, 0), round(s.septiemes / 7.0, 1),
         CASE WHEN t.tenu THEN s.realisees END,
         CASE WHEN NOT t.tenu THEN NULL WHEN s.en_dessous THEN 'en_dessous' WHEN s.n > 0 THEN 'conforme' END
    FROM par_mois m
    CROSS JOIN b
    -- Chaque mois se juge à sa propre fin, bornée à la date de référence des levées :
    -- dans une année, un mois rend exactement ce qu'il rend demandé seul. Jugé une
    -- fois pour toute la période, le registre tenu en fin d'année rendait « 0 réalisée,
    -- en dessous » pour les mois d'avant la première levée. `date + interval` donne un
    -- timestamp SANS fuseau : rien ne dépend de la session.
    CROSS JOIN LATERAL (
      SELECT app._registre_levees_tenu(p_commune,
               LEAST((to_date(m.mois, 'YYYY-MM') + interval '1 month')::date - 1, b.d_lev)) AS tenu
    ) t
    JOIN cv ON cv.id = m.id
    LEFT JOIN par_semaines s ON s.id = m.id AND s.mois = m.mois
    LEFT JOIN documents_emis d ON d.id = cv.document_id
   ORDER BY cv.nom, cv.id, m.mois
$$;
REVOKE ALL ON FUNCTION app.levees_prevues_realisees(text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.levees_prevues_realisees(text, date, date) TO siipi_app;
COMMENT ON FUNCTION app.levees_prevues_realisees(text, date, date) IS
  'Par convention signée ou résiliée et par mois de la période (bornée à la veille, jour de Tunis : le jour même n''est pas encore prévu), sur la période effective seulement : levées prévues au prorata du jour (somme des septièmes / 7, arrondie une fois au 0,1), réalisées (validées, chaque voyage compte), écart au prorata (neutre, « estimé au prorata »), jours fermé et jours sans desserte (jamais le même jour deux fois). Chaque mois se juge à sa propre fin, bornée à la veille : si le registre des levées de la commune n''y est pas tenu (app._registre_levees_tenu), ses réalisées, son écart, ses réalisées des semaines et son verdict sont NULL (« non renseigné », jamais 0) — un mois rend dans une période longue exactement ce qu''il rend demandé seul. Le verdict porte sur les semaines complètes jugées (lundi–dimanche, rattachées au mois de leur lundi, finies au plus tard la veille, les 7 jours dans la période effective, desservis et ouverts, le registre des levées de la commune tenu dès leur lundi — la règle de l''avis de fréquence) : « en_dessous » si une semaine a moins de levées validées que prévu, « conforme » sinon, NULL sans semaine à juger. Un écart est un avis, jamais une sanction.';

-- ---------------------------------------------------------------------------
-- 4. Le tonnage estimé : la fonction de 106, sans compilation à la volée
-- ---------------------------------------------------------------------------
-- La route l'appelle pour chaque convention de la période ; 106 n'est pas retouchée.
ALTER FUNCTION app.tonnage_estime_convention(uuid, date, date) SET jit = off;

-- ---------------------------------------------------------------------------
-- 5. Les manquements par type et par mois
-- ---------------------------------------------------------------------------
-- Le registre est « tenu » dès qu'un constat existe au plus tard à la date de
-- référence, annulés compris (une annulation dit une erreur de saisie : la commune
-- tenait bien son registre). Sans lui, aucune ligne : « non renseigné », jamais 0.
CREATE OR REPLACE FUNCTION app.etat_manquements(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (registre_tenu boolean, annules integer)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH b AS (SELECT LEAST(p_fin, app.jour_tunis()) AS d_ref WHERE app.can_write_commune(p_commune))
  SELECT EXISTS (SELECT 1 FROM constats_assimiles k WHERE k.commune_id = p_commune AND k.date_constat <= b.d_ref),
         (SELECT count(*) FROM constats_assimiles k
           WHERE k.commune_id = p_commune AND k.statut = 'annule' AND k.date_constat BETWEEN p_debut AND b.d_ref)::int
    FROM b
$$;
REVOKE ALL ON FUNCTION app.etat_manquements(text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.etat_manquements(text, date, date) TO siipi_app;
COMMENT ON FUNCTION app.etat_manquements(text, date, date) IS
  'Le registre des manquements est-il tenu à la date de référence (un constat daté au plus tard ce jour-là, annulés compris) ? Et combien de constats de la période sont annulés (comptés à part, hors du tableau). Une ligne, sous la garde des tables des assimilés.';

CREATE OR REPLACE FUNCTION app.manquements_par_mois(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (mois text, type text, nombre integer, leves integer, classes integer)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH b AS (SELECT LEAST(p_fin, app.jour_tunis()) AS d_ref WHERE app.can_write_commune(p_commune))
  SELECT to_char(k.date_constat, 'YYYY-MM'), k.type, count(*)::int,
         count(*) FILTER (WHERE k.statut = 'leve' AND k.leve_le <= b.d_ref)::int,
         count(*) FILTER (WHERE k.statut = 'classe' AND (k.classe_le AT TIME ZONE 'Africa/Tunis')::date <= b.d_ref)::int
    FROM constats_assimiles k, b
   WHERE k.commune_id = p_commune AND k.statut <> 'annule' AND k.date_constat BETWEEN p_debut AND b.d_ref
     AND EXISTS (SELECT 1 FROM constats_assimiles t WHERE t.commune_id = p_commune AND t.date_constat <= b.d_ref)
   GROUP BY to_char(k.date_constat, 'YYYY-MM'), k.type
   ORDER BY 1, 2
$$;
REVOKE ALL ON FUNCTION app.manquements_par_mois(text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.manquements_par_mois(text, date, date) TO siipi_app;
COMMENT ON FUNCTION app.manquements_par_mois(text, date, date) IS
  'Les constats de manquement de la période (fin bornée au jour de Tunis), hors annulés, par mois et par type : nombre, levés (statut levé, levée datée au plus tard à la date de référence) et classés (classement au plus tard ce jour-là, jour de Tunis) — la situation au jour de référence. Seulement les couples qui existent : un mois sans ligne est « aucun manquement saisi », jamais 0 ; aucune ligne si le registre n''est pas tenu.';

-- ---------------------------------------------------------------------------
-- 6. Le gisement des assimilés (WaCT, étape 3)
-- ---------------------------------------------------------------------------
-- Option 1, le proxy : l'expression de l'ODD (097, `_mesures_guide_periode`), dans
-- le même ordre d'opérations et en numeric sans précision imposée — un type
-- NUMERIC(p,s) arrondirait avant le round() et déplacerait un millième. La part se
-- lit à la date de référence ; la production ménagère est celle de 089, saison
-- comprise. L'ODD n'est pas redéfini : la campagne `indicateurs-odd` prouve
-- l'égalité des deux.
CREATE OR REPLACE FUNCTION app._gisement_proxy(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (menager_kg numeric, part numeric, assimile_kg numeric, jours integer,
                 population numeric, population_provenance text, population_saisonniere integer, jours_en_saison integer,
                 production_kg_hab_j numeric, production_source text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH b AS (SELECT LEAST(p_fin, app.jour_tunis()) AS d_ref),
  c AS (
    SELECT b.d_ref,
           app._production_theorique_kg(p_commune, p_debut, b.d_ref) AS menager_kg,
           (SELECT x.valeur_nombre FROM app.parametre_national('part_assimiles_proxy', b.d_ref) x) AS part
      FROM b
  )
  SELECT c.menager_kg, c.part, c.menager_kg * c.part / (100 - c.part), (c.d_ref - p_debut + 1)::int,
         pr.population, pr.provenance, pr.population_saisonniere,
         CASE WHEN pc.population_saisonniere IS NOT NULL THEN
           (SELECT count(*)::int FROM generate_series(0, c.d_ref - p_debut) AS i
             WHERE app.mois_en_saison(extract(month FROM p_debut + i)::int, pc.saison_debut_mois, pc.saison_fin_mois)) END,
         pc.production_theorique_kg_hab_j, pc.production_theorique_source
    FROM c
    CROSS JOIN LATERAL app._population_retenue(p_commune) pr
    LEFT JOIN parametres_commune pc ON pc.commune_id = p_commune
   WHERE c.menager_kg > 0 AND c.part IS NOT NULL
$$;
REVOKE ALL ON FUNCTION app._gisement_proxy(text, date, date) FROM PUBLIC;
COMMENT ON FUNCTION app._gisement_proxy(text, date, date) IS
  'Interne. Le proxy WaCT des assimilés (option 1, total communal) sur la période bornée au jour de Tunis : production ménagère théorique (app._production_theorique_kg, saison comprise), part nationale datée part_assimiles_proxy lue à la date de référence, assimilés = ménagers × part / (100 − part) (l''expression de l''ODD), nombre de jours, et les termes employés avec leur provenance (population retenue, population et jours de saison, production et sa source). Aucune ligne sans production ou sans part en vigueur.';

CREATE OR REPLACE FUNCTION app.gisement_assimiles(p_commune text, p_debut date, p_fin date)
  RETURNS TABLE (niveau text, categorie text, libelle_fr text, libelle_ar text, unite_echelle text, option text,
                 partielle boolean, etablissements integer, comptes integer, valeur_echelle numeric,
                 kg_jour numeric, kg_jour_min numeric, kg_jour_max numeric,
                 non_comptes_sans_echelle integer, non_comptes_autre_unite integer, a_verifier_non_comptes integer,
                 campagne_id uuid, campagne_intitule text, campagne_close_le date, campagne_n integer,
                 ratio_q1 numeric, ratio_mediane numeric, ratio_q3 numeric,
                 proxy_kg_jour numeric, proxy_t_periode numeric, proxy_jours integer, menager_kg numeric, part_pct numeric,
                 population numeric, population_provenance text, population_saisonniere integer, jours_en_saison integer,
                 production_kg_hab_j numeric, production_source text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH b AS (SELECT LEAST(p_fin, app.jour_tunis()) AS d_ref WHERE app.can_write_commune(p_commune)),
  -- Les établissements recensés à la date de référence : inscrits, ouverts ce jour-là
  -- (un établissement fermé depuis y était ouvert, il produisait).
  e AS (
    SELECT c.id, c.categorie_activite AS categorie, c.statut, c.unite_echelle, c.valeur_echelle
      FROM commerces c, b
     WHERE c.commune_id = p_commune AND c.deleted_at IS NULL
       AND (c.created_at AT TIME ZONE 'Africa/Tunis')::date <= b.d_ref
       AND NOT EXISTS (SELECT 1 FROM app._fermeture_au(c.id, b.d_ref))
  ),
  -- Le ratio de chaque (catégorie, unité) : celui de la dernière campagne close au
  -- seuil qui le porte. Une campagne récente sous le seuil ne cache pas une plus
  -- ancienne au seuil, et deux campagnes ne se mélangent jamais.
  ratios AS (
    SELECT DISTINCT ON (r.groupe, r.sous_groupe)
           r.groupe, r.sous_groupe, r.n, r.q1, r.mediane, r.q3,
           cp.id AS campagne_id, cp.intitule, (cp.close_le AT TIME ZONE 'Africa/Tunis')::date AS close_le
      FROM resultats_campagne r JOIN campagnes_pesee cp ON cp.id = r.campagne_id, b
     WHERE cp.commune_id = p_commune AND cp.objet = 'etablissements' AND cp.statut = 'close' AND cp.deleted_at IS NULL
       AND (cp.close_le AT TIME ZONE 'Africa/Tunis')::date <= b.d_ref
       AND r.indicateur = 'kg_jour_unite' AND r.seuil_atteint AND NOT r.masque
     ORDER BY r.groupe, r.sous_groupe, cp.close_le DESC, cp.id DESC
  ),
  -- Un « à vérifier » est un doublon probable : il serait compté deux fois.
  k AS (
    SELECT e.*, (ra.groupe IS NOT NULL AND e.valeur_echelle IS NOT NULL) AS a_ratio
      FROM e LEFT JOIN ratios ra ON ra.groupe = e.categorie AND ra.sous_groupe = e.unite_echelle
     WHERE e.statut <> 'a_verifier'
  ),
  unites AS (
    SELECT k.categorie, k.unite_echelle, count(*)::int AS n, sum(k.valeur_echelle) AS v,
           ra.n AS rn, ra.q1, ra.mediane, ra.q3, ra.campagne_id, ra.intitule, ra.close_le,
           sum(k.valeur_echelle) * ra.mediane AS med, sum(k.valeur_echelle) * ra.q1 AS bas, sum(k.valeur_echelle) * ra.q3 AS haut
      FROM k JOIN ratios ra ON ra.groupe = k.categorie AND ra.sous_groupe = k.unite_echelle
     WHERE k.a_ratio
     GROUP BY k.categorie, k.unite_echelle, ra.n, ra.q1, ra.mediane, ra.q3, ra.campagne_id, ra.intitule, ra.close_le
  ),
  cats AS (
    SELECT k.categorie, count(*)::int AS etablissements,
           count(*) FILTER (WHERE k.a_ratio)::int AS comptes,
           count(*) FILTER (WHERE k.valeur_echelle IS NULL)::int AS sans_echelle,
           count(*) FILTER (WHERE k.valeur_echelle IS NOT NULL AND NOT k.a_ratio)::int AS autre_unite,
           (SELECT count(*) FROM e WHERE e.statut = 'a_verifier' AND e.categorie IS NOT DISTINCT FROM k.categorie)::int AS a_verifier,
           (SELECT sum(u.med) FROM unites u WHERE u.categorie IS NOT DISTINCT FROM k.categorie) AS med,
           (SELECT sum(u.bas) FROM unites u WHERE u.categorie IS NOT DISTINCT FROM k.categorie) AS bas,
           (SELECT sum(u.haut) FROM unites u WHERE u.categorie IS NOT DISTINCT FROM k.categorie) AS haut
      FROM k GROUP BY k.categorie
  ),
  -- Option 3 pour la commune : toutes les catégories recensées échantillonnées,
  -- sans un seul établissement laissé de côté.
  commune AS (
    SELECT (count(*) > 0 AND bool_and(cats.comptes > 0 AND cats.sans_echelle = 0 AND cats.autre_unite = 0)) AS option3,
           sum(cats.med) AS med, sum(cats.bas) AS bas, sum(cats.haut) AS haut
      FROM cats
  ),
  libelles AS (
    SELECT DISTINCT ON (x.code) x.code, x.libelle_fr, x.libelle_ar
      FROM elements_listes_nationales x
     WHERE x.liste = 'categories_activite_assimiles' AND x.retire_le IS NULL
     ORDER BY x.code, x.date_effet DESC NULLS LAST
  )
  SELECT 'unite', u.categorie, l.libelle_fr, l.libelle_ar, u.unite_echelle, 'echantillonnage', false, NULL::int, u.n, u.v,
         round(u.med, 1), round(u.bas, 1), round(u.haut, 1), NULL::int, NULL::int, NULL::int,
         u.campagne_id, u.intitule, u.close_le, u.rn, u.q1, u.mediane, u.q3,
         NULL::numeric, NULL::numeric, NULL::int, NULL::numeric, NULL::numeric,
         NULL::numeric, NULL::text, NULL::int, NULL::int, NULL::numeric, NULL::text
    FROM unites u LEFT JOIN libelles l ON l.code = u.categorie
  UNION ALL
  SELECT 'categorie', c.categorie, l.libelle_fr, l.libelle_ar, NULL::text,
         CASE WHEN c.comptes > 0 THEN 'echantillonnage' END,
         (c.comptes > 0 AND c.sans_echelle + c.autre_unite > 0), c.etablissements, c.comptes, NULL::numeric,
         round(c.med, 1), round(c.bas, 1), round(c.haut, 1), c.sans_echelle, c.autre_unite, c.a_verifier,
         NULL::uuid, NULL::text, NULL::date, NULL::int, NULL::numeric, NULL::numeric, NULL::numeric,
         NULL::numeric, NULL::numeric, NULL::int, NULL::numeric, NULL::numeric,
         NULL::numeric, NULL::text, NULL::int, NULL::int, NULL::numeric, NULL::text
    FROM cats c LEFT JOIN libelles l ON l.code = c.categorie
  UNION ALL
  -- La ligne de la commune existe toujours : le gisement retenu, son option nommée,
  -- ou « non renseigné ». La somme partielle de l'option 3 n'y est jamais ajoutée
  -- au proxy : elle reste visible, catégorie par catégorie.
  SELECT 'commune', NULL::text, NULL::text, NULL::text, NULL::text,
         CASE WHEN co.option3 THEN 'echantillonnage' WHEN px.assimile_kg IS NOT NULL THEN 'proxy' END,
         false,
         (SELECT count(*) FROM k)::int, (SELECT count(*) FILTER (WHERE k.a_ratio) FROM k)::int, NULL::numeric,
         CASE WHEN co.option3 THEN round(co.med, 1) WHEN px.assimile_kg IS NOT NULL THEN round(px.assimile_kg / px.jours, 1) END,
         CASE WHEN co.option3 THEN round(co.bas, 1) END,
         CASE WHEN co.option3 THEN round(co.haut, 1) END,
         (SELECT count(*) FROM k WHERE k.valeur_echelle IS NULL)::int,
         (SELECT count(*) FROM k WHERE k.valeur_echelle IS NOT NULL AND NOT k.a_ratio)::int,
         (SELECT count(*) FROM e WHERE e.statut = 'a_verifier')::int,
         NULL::uuid, NULL::text, NULL::date, NULL::int, NULL::numeric, NULL::numeric, NULL::numeric,
         round(px.assimile_kg / px.jours, 1), round(px.assimile_kg / 1000, 3), px.jours, px.menager_kg, px.part,
         px.population, px.population_provenance, px.population_saisonniere, px.jours_en_saison,
         px.production_kg_hab_j, px.production_source
    FROM b CROSS JOIN commune co
    LEFT JOIN LATERAL app._gisement_proxy(p_commune, p_debut, p_fin) px ON true
$$;
REVOKE ALL ON FUNCTION app.gisement_assimiles(text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.gisement_assimiles(text, date, date) TO siipi_app;
COMMENT ON FUNCTION app.gisement_assimiles(text, date, date) IS
  'Le gisement des déchets assimilés produit par les établissements recensés à la date de référence (fin bornée au jour de Tunis), conventionnés ou non, en kg par jour. Niveau « unite » : par (catégorie, unité d''échelle) qui a un ratio — le kg/jour/unité (médiane, 1er et 3e quartiles) de la dernière campagne de pesée close au seuil au plus tard ce jour-là (jour de Tunis), × la somme des valeurs d''échelle (WaCT, option 3, échantillonnage direct). Niveau « categorie » : par catégorie recensée (au moins un établissement hors « à vérifier »), la somme de ses unités, et ce qui n''est pas compté (sans valeur d''échelle, unité sans ratio retenu — c''est dit, jamais extrapolé ; la ligne est alors partielle) ; option NULL sans aucun ratio (production déclarée attendue au recensement, G3 ; aucun ratio national n''est inventé). Niveau « commune » (toujours une ligne) : l''option 3 si toutes les catégories recensées l''ont sans aucun non compté, sinon le proxy WaCT (option 1, app._gisement_proxy : kg/jour sur la période, tonnes de la période au 0,001, part, production, population et leurs provenances), sinon NULL (« non renseigné »). Les « à vérifier » ne sont jamais comptés (doublons probables), leur nombre est rendu. Jamais additionné à une pesée, jamais facturé.';

-- ---------------------------------------------------------------------------
-- 7. « À vérifier » : la famille des assimilés
-- ---------------------------------------------------------------------------
-- Chaque branche porte la garde des tables des assimilés : sans contexte (la
-- commande recette:etat), la famille est muette, jamais un faux avis — une grille
-- « absente » parce que l'appelant ne la voit pas n'est pas une grille absente.
-- Le sujet est le nom de l'établissement, et le constat est invariant quand il le
-- peut : l'accueil regroupe « N × » les avis identiques. L'avis de fréquence (b)
-- porte ses propres nombres : il n'est pas regroupable, il vise une convention.
CREATE OR REPLACE FUNCTION app.incoherences_assimiles(p_commune text)
  RETURNS TABLE (gravite text, domaine text, sujet text, sujet_id text, constat text, quoi_faire text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  WITH j AS (
    SELECT app.jour_tunis() AS jour,
           app.jour_tunis() - (extract(isodow FROM app.jour_tunis())::int - 1) AS lundi
     WHERE app.can_write_commune(p_commune)
  ),
  -- Les établissements desservis aujourd'hui et ouverts.
  desservis AS (
    SELECT co.id, co.nom
      FROM commerces co, j
     WHERE co.commune_id = p_commune AND co.deleted_at IS NULL
       AND EXISTS (SELECT 1 FROM app._desserte_a_la_date(co.id, j.jour))
       AND NOT EXISTS (SELECT 1 FROM app._fermeture_au(co.id, j.jour))
  ),
  -- (d) Une convention signée expirée, sans renouvellement (un brouillon de
  -- renouvellement suffit : la règle de la pastille « à renouveler »), sans
  -- convention nouvelle après elle ni convention en vigueur aujourd'hui, pour un
  -- établissement toujours desservi : la plus récente, une ligne par établissement.
  expirees AS (
    SELECT DISTINCT ON (cv.commerce_id) cv.id, cv.commerce_id, d.nom
      FROM conventions_commerciales cv JOIN desservis d ON d.id = cv.commerce_id, j
     WHERE cv.commune_id = p_commune AND cv.deleted_at IS NULL AND cv.nature = 'convention' AND cv.statut = 'signee'
       AND cv.date_fin < j.jour
       AND NOT EXISTS (SELECT 1 FROM conventions_commerciales r WHERE r.convention_precedente_id = cv.id AND r.deleted_at IS NULL)
       AND NOT EXISTS (SELECT 1 FROM conventions_commerciales n
                        WHERE n.commerce_id = cv.commerce_id AND n.deleted_at IS NULL AND n.nature = 'convention'
                          AND n.date_debut > cv.date_fin)
       AND app._convention_a_la_date(cv.commerce_id, j.jour) IS NULL
     ORDER BY cv.commerce_id, cv.date_fin DESC, cv.id DESC
  ),
  -- (a) Desservi sans convention en vigueur, hors (d) : le même fait ne fait pas
  -- deux avis.
  sans_convention AS (
    SELECT d.id, d.nom,
           (SELECT a.id FROM conventions_commerciales a
             WHERE a.commerce_id = d.id AND a.deleted_at IS NULL AND a.nature = 'convention'
               AND a.statut = 'signee' AND a.date_debut > j.jour
             ORDER BY a.date_debut, a.id LIMIT 1) AS a_venir,
           app._registre_a_la_date(d.id, j.jour) AS registre
      FROM desservis d, j
     WHERE app._convention_a_la_date(d.id, j.jour) IS NULL
       AND d.id NOT IN (SELECT x.commerce_id FROM expirees x)
  ),
  -- (b) Les quatre dernières semaines complètes d'une convention en vigueur
  -- aujourd'hui : seules les semaines entièrement couvertes (termes, desserte,
  -- établissement ouvert, du lundi au dimanche) et dont le registre des levées de
  -- la commune était tenu dès le lundi sont jugées — la règle du tableau.
  frequence AS (
    SELECT cv.id, co.nom, sum(s.realisees)::int AS realisees, count(*)::int AS semaines, sum(s.septiemes) AS septiemes
      FROM conventions_commerciales cv JOIN commerces co ON co.id = cv.commerce_id, j
     CROSS JOIN LATERAL (
       SELECT x.jour - (extract(isodow FROM x.jour)::int - 1) AS lundi, sum(x.septiemes) AS septiemes, sum(x.realisees) AS realisees
         FROM app._jours_levees(cv.id, j.lundi - 28, j.lundi - 1) x
        GROUP BY 1
       -- Une semaine d'avant la première levée de la commune n'est pas jugée : ses
       -- zéros ne sont pas mesurés. Juger le seul registre à la fin de la fenêtre
       -- comptait encore, pendant les trois premières semaines d'usage du registre,
       -- les semaines d'avant la première levée à 0 réalisée. min(x.jour) est le
       -- lundi (la fenêtre commence un lundi, chaque groupe a ses sept jours) :
       -- PostgreSQL n'accepte pas l'alias `lundi` dans HAVING.
       HAVING count(*) = 7 AND bool_and(x.septiemes IS NOT NULL AND x.desservi AND NOT x.ferme)
          AND app._registre_levees_tenu(p_commune, min(x.jour))
     ) s
     WHERE cv.commune_id = p_commune AND cv.deleted_at IS NULL AND cv.nature = 'convention'
       AND app._convention_a_la_date(cv.commerce_id, j.jour) = cv.id
     GROUP BY cv.id, co.nom
    HAVING 7 * sum(s.realisees) < sum(s.septiemes)
  )
  SELECT 'avertissement'::text, 'conventions'::text, a.nom, a.a_venir::text,
         'Établissement desservi avant le début de sa convention signée : ses levées ne peuvent pas être enregistrées d''ici là.'::text,
         'Clore la desserte jusqu''au début de la convention, ou la laisser en sachant qu''aucune levée ne s''enregistre avant cette date.'::text
    FROM sans_convention a
   WHERE a.a_venir IS NOT NULL AND app.can_write_commune(p_commune)
  UNION ALL
  SELECT 'avertissement', 'conventions', a.nom, a.id::text,
         'Établissement desservi sous une convention du registre d''avant le jalon G, sans termes : ses levées ne peuvent pas être enregistrées.',
         'Reprendre la convention du registre en convention de propreté (instruire et signer), ou clore la desserte. SIIPI ne crée aucun constat de manquement à sa place.'
    FROM sans_convention a
   WHERE a.a_venir IS NULL AND a.registre AND app.can_write_commune(p_commune)
  UNION ALL
  SELECT 'avertissement', 'conventions', a.nom, a.id::text,
         'Établissement desservi sans convention en vigueur : ses levées ne peuvent pas être enregistrées.',
         'Instruire et signer une convention, ou clore la desserte. SIIPI ne crée aucun constat de manquement à sa place.'
    FROM sans_convention a
   WHERE a.a_venir IS NULL AND NOT a.registre AND app.can_write_commune(p_commune)
  UNION ALL
  SELECT 'information', 'levees', f.nom, f.id::text,
         format('%s levée(s) validée(s) sur %s semaine(s) complète(s), pour %s prévue(s) par la convention.',
                f.realisees, f.semaines, replace(trim_scale(round(f.septiemes / 7.0, 1))::text, '.', ',')),
         'Vérifier les levées proposées en attente ou la fréquence de la convention. Un écart est un avis, pas une sanction.'
    FROM frequence f
   WHERE app.can_write_commune(p_commune)
  UNION ALL
  SELECT 'avertissement', 'conventions', co.nom, cv.id::text,
         'Convention à instruire sans grille tarifaire approuvée en vigueur à sa date de début.',
         'Faire approuver une grille qui couvre cette date, ou corriger la date de début.'
    FROM conventions_commerciales cv JOIN commerces co ON co.id = cv.commerce_id
   WHERE cv.commune_id = p_commune AND cv.deleted_at IS NULL AND cv.nature = 'convention' AND cv.statut = 'brouillon'
     AND app.grille_en_vigueur(p_commune, cv.date_debut) IS NULL AND app.can_write_commune(p_commune)
  UNION ALL
  -- Une grille retirée, close ou remplacée après l'instruction. Un changement de
  -- catégorie de l'établissement seul n'est pas vu ici : la signature le refuse
  -- (GRILLE_CHANGEE), avec son motif.
  SELECT 'avertissement', 'conventions', co.nom, cv.id::text,
         'Convention instruite dont la grille tarifaire ne s''applique plus à sa date de début : elle ne pourra pas être signée.',
         'La reprendre en brouillon et l''instruire de nouveau avec la grille en vigueur à cette date, ou corriger la date de début.'
    FROM conventions_commerciales cv JOIN commerces co ON co.id = cv.commerce_id
   WHERE cv.commune_id = p_commune AND cv.deleted_at IS NULL AND cv.nature = 'convention' AND cv.statut = 'instruite'
     AND app.grille_en_vigueur(p_commune, cv.date_debut) IS DISTINCT FROM cv.grille_id AND app.can_write_commune(p_commune)
  UNION ALL
  SELECT 'avertissement', 'conventions', x.nom, x.id::text,
         'Convention expirée sans renouvellement ; l''établissement est toujours desservi.',
         'Renouveler la convention ou clore la desserte.'
    FROM expirees x
   WHERE app.can_write_commune(p_commune)
$$;
REVOKE ALL ON FUNCTION app.incoherences_assimiles(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.incoherences_assimiles(text) TO siipi_app;
COMMENT ON FUNCTION app.incoherences_assimiles(text) IS
  'Les avis des assimilés (jour de Tunis) : établissement desservi et ouvert sans convention en vigueur — avant le début de sa convention signée, sous le seul registre d''avant le jalon G, ou sans rien (avertissements, domaine conventions) ; convention en vigueur sous la fréquence prévue sur ses semaines complètes jugées parmi les quatre dernières — seules les semaines dont le registre des levées de la commune était tenu dès le lundi (une levée, tout statut, datée au plus tard ce lundi), la règle du tableau (information, domaine levees ; un avis, jamais une sanction ; propre à chaque convention, non regroupable) ; brouillon sans grille approuvée en vigueur à sa date de début, convention instruite dont la grille ne s''applique plus à cette date (avertissements) ; convention signée expirée sans renouvellement, l''établissement toujours desservi (avertissement, une par établissement, et pas aussi « sans convention »). Garde des tables des assimilés dans chaque branche : muette sans contexte. « À renouveler » n''est pas un avis.';

-- La définition de la migration 093, avec la famille des assimilés en plus — et
-- `jit = off`, comme toutes les fonctions de cette migration : l'union appelle
-- maintenant des fonctions qui parcourent les jours d'une période.
CREATE OR REPLACE FUNCTION app.incoherences_commune(p_commune text)
  RETURNS TABLE (gravite text, domaine text, sujet text, sujet_id text, constat text, quoi_faire text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp SET jit = off AS
$$
  SELECT gravite, domaine, sujet, sujet_id, constat, quoi_faire
    FROM (
      SELECT * FROM app.incoherences_registres(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_communication(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_pesees(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_seuils(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_kpi(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_carburant(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_declassement(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_acteurs_informels(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_engins(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_volumetrie(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_cartes_precollecteur(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_periode_transitoire(p_commune)
      UNION ALL
      SELECT * FROM app.incoherences_assimiles(p_commune)
    ) tout
   ORDER BY CASE gravite WHEN 'bloquant' THEN 0
                         WHEN 'avertissement' THEN 1
                         ELSE 2 END,
            domaine, sujet
$$;
GRANT EXECUTE ON FUNCTION app.incoherences_commune(text) TO siipi_app;
