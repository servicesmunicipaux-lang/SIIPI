import { useTranslation } from 'react-i18next';

// L'unité d'un indicateur vient du catalogue national (`indicateurs_kpi.unite`),
// écrite en français : elle y sert d'identifiant, et les exports la gardent telle
// quelle. L'écran, lui, la dit dans la langue de l'interface, accordée au nombre
// qu'elle suit — « 1 établissement », « 3 مؤسسات » — et jamais « 1 établissements »
// sur un écran arabe.
//
// La table nomme chaque unité connue du catalogue ; une unité ajoutée plus tard
// au catalogue sans entrée ici s'affiche telle que la base la donne, plutôt que de
// disparaître : l'ajouter ici et dans fr.json ET ar.json (`unitesIndicateurs`).
const CLES: Record<string, string> = {
  accidents: 'accidents',
  bennes: 'bennes',
  campagnes: 'campagnes',
  circuits: 'circuits',
  comités: 'comites',
  conteneurs: 'conteneurs',
  établissements: 'etablissements',
  événements: 'evenements',
  h: 'heures',
  jours: 'jours',
  'kg/hab/an': 'kgHabAn',
  'kg/hab/j': 'kgHabJ',
  'ml/j': 'mlJ',
  ouvriers: 'ouvriers',
  'par ouvrier': 'parOuvrier',
  points: 'points',
  réclamations: 'reclamations',
  secteurs: 'secteurs',
  t: 'tonnes',
  TND: 'tnd',
  'TND/t': 'tndParTonne',
};

/**
 * Le libellé d'une unité d'indicateur, dans la langue de l'interface.
 * Avec un nombre, le mot s'accorde à lui (pluriels i18next : deux formes en
 * français, six en arabe) ; sans nombre (en-tête, champ de saisie), c'est la
 * forme générale. `null` quand l'indicateur n'a pas d'unité.
 */
export function useUniteIndicateur() {
  const { t } = useTranslation();
  return (unite: string | null | undefined, nombre?: number | null): string | null => {
    if (unite == null || unite.trim() === '') return null;
    const cle = CLES[unite];
    if (!cle) return unite;
    // Une forme absente (le « many » du français, par exemple) retombe sur la
    // forme générale, qui porte la clé sans suffixe.
    return nombre == null || !Number.isFinite(nombre)
      ? t(`unitesIndicateurs.${cle}`)
      : t(`unitesIndicateurs.${cle}`, { count: nombre });
  };
}
