-- =============================================================================
-- 106 — Jalon F, F1 (corrections de la relecture) : un formulaire type a une
-- version publiée.
--
-- Un formulaire national marqué « type » sans version publiée apparaissait dans
-- la liste de chaque commune, qui ne pouvait ni lire ses versions (les brouillons
-- lui sont cachés) ni le copier (aucune version publiée). La route le refuse en
-- mots ; la base le tient aussi. La règle ne porte que sur le passage à « type » :
-- le retrait ultérieur de la version publiée suit sa propre règle (une version
-- retirée reste lisible).
-- =============================================================================

CREATE OR REPLACE FUNCTION app.formulaire_terrain_type_controle() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS
$$
BEGIN
  IF NEW.est_type AND (TG_OP = 'INSERT' OR NOT OLD.est_type)
     AND NOT EXISTS (SELECT 1 FROM formulaires_terrain_versions WHERE formulaire_id = NEW.id AND etat = 'publie') THEN
    RAISE EXCEPTION 'TYPE_REFUSE: publiez une version de ce formulaire avant d''en faire un formulaire type.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_formulaires_terrain_type_controle ON formulaires_terrain;
CREATE TRIGGER trg_formulaires_terrain_type_controle BEFORE INSERT OR UPDATE OF est_type ON formulaires_terrain
  FOR EACH ROW EXECUTE FUNCTION app.formulaire_terrain_type_controle();

COMMENT ON FUNCTION app.formulaire_terrain_type_controle() IS
  'Refuse qu''un formulaire devienne « type » sans version publiée : chaque commune le verrait sans pouvoir le lire ni le copier (migration 106).';
