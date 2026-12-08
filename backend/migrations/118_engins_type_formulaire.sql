-- 117 — engins.csv : la catégorie du formulaire de la FNCT (essai du 27/11/2026)
--
-- Le formulaire de la FNCT filtre sa liste « Engin » par « benne » ou « tracteur »
-- (type_engin=${Type_d_engin}, type_engin=${type_engin}). engins.csv servait dans
-- type_engin le type SIIPI de l'engin (benne_tasseuse, camion, tracteur_remorque…) :
-- seuls les engins de type « tracteur » passaient le filtre, et une benne tasseuse
-- n'apparaissait jamais — l'agent ne pouvait désigner aucun engin, et le trajet
-- était refusé. siipi_engins gagne la colonne type_formulaire, que xlsform.ts sert
-- dans type_engin.
--
-- La correspondance est écrite ici, en clair, parce qu'elle est celle du formulaire
-- de la FNCT et d'aucun autre : un engin qu'elle ne range ni en benne ni en tracteur
-- (niveleuse, chargeuse, balayeuse, remorque seule…) a type_formulaire NULL, et
-- l'agent le désigne par « Autre » et son matricule — SIIPI ne le range pas d'office.
-- Une remorque n'est pas l'engin de travail : c'est le tracteur qui la tire.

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
             'type_formulaire', CASE
               WHEN v.type IN ('benne_tasseuse', 'camion', 'camion_ampliroll', 'camion_remorque') THEN 'benne'
               WHEN v.type IN ('tracteur', 'tracteur_remorque') THEN 'tracteur'
             END,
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
  'Une liste servie à l''agent de terrain pour sa commune (siipi_engins, siipi_circuits, siipi_points), en texte, avec sa version (empreinte du contenu). Aucun nom de personne. siipi_engins porte type_formulaire, la catégorie du formulaire de la FNCT (benne, tracteur, sinon NULL ; migration 118). siipi_personnel : refus LISTE_NON_SERVIE (point ouvert 2). Autre nom : aucune ligne.';
