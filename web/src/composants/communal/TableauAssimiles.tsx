// Le tableau de bord des assimilés (jalon G, lot G7b), au pôle Pilotage.
//
// UNE LECTURE, PAS UN CALCUL. Chaque chiffre vient de la base (migration 108), dans un
// seul instantané : l'écran ne fait aucune somme, aucun taux, aucune conversion de
// période. Il met en forme et il nomme — et une absence se dit en mots, jamais par un
// zéro ni par un « — » laissé seul : « 0 établissement conventionné » lu sur un registre
// que personne ne tient serait opposé un jour à la commune comme un fait.
//
// DEUX MOTS POUR DEUX COMPTES. « Conventionnés au JJ/MM » est la situation d'un jour ;
// « sous convention pendant la période » est le compte de l'indicateur M2-2, où une
// convention échue en cours de période compte encore. Les deux diffèrent souvent, et
// la légende le dit : présentés sous le même mot, ils se contrediraient à l'écran.
//
// AUCUN CLASSEMENT. Les catégories et les établissements s'affichent dans l'ordre
// alphabétique de la langue de l'écran ; un écart de levées est un avis, jamais une
// sanction ; rien n'est trié par taux ni par écart.
//
// L'ESTIMÉ NE SE MÊLE À RIEN. Le tonnage estimé des levées et le gisement sont des
// estimations, nommées comme telles (option WaCT sur chaque ligne) : jamais additionnés
// à une pesée, jamais facturés. Les assiettes et les impayés attendent le lot G6.
//
// La FNCT lit le même écran que la commune : il ne porte aucun geste.

import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import {
  api,
  ErreurApi,
  type CategorieGisement,
  type DensiteEmployee,
  type GisementCommune,
  type LigneLeveesAssimiles,
  type TableauAssimiles as Tableau,
} from '../../lib/api';
import { isolerLtr, useFormats } from '../../lib/formats';
import { formaterNombre } from '../../i18n';
import { TYPES_CONSTAT } from '../ajout/FormulaireConstatAssimile';
import { listeMois } from '../kpi/temps';
import { Chargement, Erreur } from '../Elements';
import { ChiffreCle } from '../ui/ChiffreCle';
import { Pastille } from '../ui/Pastille';
import { Coherence } from './Coherence';

// Le mois courant à Tunis (UTC+1, sans heure d'été) : la borne du sélecteur seulement — la
// date de référence du tableau, elle, vient de la base.
const moisCourant = () => new Date(Date.now() + 3_600_000).toISOString().slice(0, 7);

// Le mois en toutes lettres avec l'année entière : `libelleMois` (« nov. 26 ») est fait pour les
// axes des graphiques ; dans une ligne de tableau, « 26 » se lisait comme un jour du mois.
function moisEnClair(mois: string, langue: string): string {
  const [a, m] = mois.split('-').map(Number);
  return new Intl.DateTimeFormat(langue.startsWith('ar') ? 'ar-TN' : 'fr-TN', { month: 'long', year: 'numeric', timeZone: 'UTC' })
    .format(new Date(Date.UTC(a, m - 1, 1)));
}

// La première année que l'API accepte : l'écran ne propose aucune période qu'elle refuserait.
const PREMIERE_ANNEE = 2000;

// Les années offertes, de la courante à 2000 : une liste plutôt qu'un champ libre, parce
// qu'un champ numérique contrôlé rejetait chaque frappe intermédiaire (« 202 ») et qu'une
// liste ne peut proposer ni une année future ni une année mal formée.
const anneesOffertes = () => {
  const courante = Number(moisCourant().slice(0, 4));
  return Array.from({ length: courante - PREMIERE_ANNEE + 1 }, (_, i) => String(courante - i));
};

const CLE = 'communal.tableauAssimiles';
const carte = 'rounded-xl border border-ardoise-200 bg-white p-4';
const absent = 'text-sm text-amber-800';

// Les seuls domaines d'avis que ce tableau concerne : les autres ont leur écran.
const DOMAINES_ASSIMILES = ['conventions', 'levees'] as const;

/** Un effectif, avec son pluriel (six formes en arabe) et son nombre déjà formaté. */
function useEffectif() {
  const { t } = useTranslation();
  return (cle: string, n: number) => t(cle, { count: n, n: formaterNombre(n, 0) });
}

/** Le libellé d'une catégorie dans la langue de l'écran ; « sans catégorie » pour les inscrits d'avant le jalon G. */
function useLibelleCategorie() {
  const { t, i18n } = useTranslation();
  const arabe = i18n.language.startsWith('ar');
  return (l: { categorie: string | null; libelle_fr: string | null; libelle_ar: string | null }) =>
    l.categorie == null ? t(`${CLE}.sansCategorie`) : (arabe ? l.libelle_ar ?? l.libelle_fr : l.libelle_fr) ?? l.categorie;
}

/**
 * L'ordre alphabétique de la langue affichée, « sans catégorie » en dernier : c'est un
 * ordre de lecture, jamais un rang — trier par taux ferait un palmarès.
 */
function trierParLibelle<T extends { categorie: string | null }>(lignes: T[], libelle: (l: T) => string, langue: string): T[] {
  return [...lignes].sort((a, b) => {
    if ((a.categorie == null) !== (b.categorie == null)) return a.categorie == null ? 1 : -1;
    return libelle(a).localeCompare(libelle(b), langue);
  });
}

export function TableauAssimiles({ communeId }: { communeId: string }) {
  const { t } = useTranslation();
  const f = useFormats();
  const [annuelle, setAnnuelle] = useState(false);
  const [mois, setMois] = useState(moisCourant());
  const [annee, setAnnee] = useState(moisCourant().slice(0, 4));
  const [tableau, setTableau] = useState<Tableau | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  // « Réessayer » relance l'effet sans changer de période.
  const [essai, setEssai] = useState(0);
  const periode = annuelle ? annee : mois;

  // Le tableau est vidé à chaque période, et une réponse arrivée après un autre choix est
  // ignorée : sans cela, les chiffres d'un mois restaient affichés sous le nom du suivant
  // (et pour de bon si la nouvelle requête échouait), et une réponse lente arrivée en
  // dernier écrasait la plus récente.
  useEffect(() => {
    let perimee = false;
    setTableau(null);
    setErreur(null);
    api
      .tableauAssimiles(communeId, periode)
      .then((r) => {
        if (!perimee) setTableau(r);
      })
      .catch((err) => {
        if (!perimee) setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
      });
    return () => {
      perimee = true;
    };
  }, [communeId, periode, t, essai]);

  const selecteur = (
    <div className="flex flex-wrap items-center gap-3 text-sm text-ardoise-700">
      <div role="group" aria-label={t(`${CLE}.periode`)} className="inline-flex overflow-hidden rounded-lg border border-ardoise-300">
        {[false, true].map((a) => (
          <button
            key={String(a)}
            type="button"
            aria-pressed={annuelle === a}
            onClick={() => setAnnuelle(a)}
            className={`min-h-11 px-3 ${annuelle === a ? 'bg-siipi-700 text-white' : 'bg-white text-ardoise-700 hover:bg-ardoise-50'}`}
          >
            {t(a ? `${CLE}.annee` : `${CLE}.mois`)}
          </button>
        ))}
      </div>
      {annuelle ? (
        <select
          value={annee}
          aria-label={t(`${CLE}.annee`)}
          onChange={(e) => setAnnee(e.target.value)}
          className="chiffres min-h-11 rounded-lg border border-ardoise-300 bg-white px-3"
        >
          {anneesOffertes().map((a) => (
            <option key={a} value={a}>
              {a}
            </option>
          ))}
        </select>
      ) : (
        <input
          type="month"
          value={mois}
          min={`${PREMIERE_ANNEE}-01`}
          max={moisCourant()}
          aria-label={t(`${CLE}.mois`)}
          // Un mois futur tapé au clavier passe outre `max` : il n'est pas retenu. `min` n'a pas
          // cette garde : taper une année passe par des valeurs d'avant 2000 (0002, 0020, 0202
          // pour 2025), qu'elle refuserait, et React remettrait le champ à chaque touche — le
          // défaut qui a fait de l'année une liste. Un mois d'avant 2000 tapé en entier atteint
          // l'API, qui le refuse (400) en disant quoi corriger, sous ce sélecteur resté en place.
          onChange={(e) => e.target.value && e.target.value <= moisCourant() && setMois(e.target.value)}
          className="min-h-11 rounded-lg border border-ardoise-300 bg-white px-3"
        />
      )}
      {tableau && <span className="text-ardoise-600">{t(`${CLE}.situationAu`, { date: f.date(tableau.date_reference) })}</span>}
    </div>
  );

  // Le sélecteur reste en place pendant le chargement et sous une erreur : c'est lui qui
  // corrige une période refusée (400), et le démonter ferait perdre le focus au clavier.
  if (erreur)
    return (
      <section className="space-y-4">
        {selecteur}
        <Erreur message={erreur} onReessayer={() => setEssai((n) => n + 1)} />
      </section>
    );
  if (!tableau)
    return (
      <section className="space-y-4">
        {selecteur}
        <Chargement />
      </section>
    );

  return (
    <section className="space-y-4">
      {selecteur}
      <p className="rounded-lg border border-ardoise-200 bg-ardoise-50 p-3 text-sm text-ardoise-700">{t(`${CLE}.chapeau`)}</p>

      <Etablissements tableau={tableau} />
      <Levees
        lignes={tableau.levees}
        registreTenu={tableau.levees_registre_tenu}
        jusquAu={tableau.levees_jusqu_au}
        dateReference={tableau.date_reference}
        conventionsEnVigueur={tableau.conventions_en_vigueur}
      />
      <Tonnage tonnage={tableau.tonnage} />
      <Gisement gisement={tableau.gisement} dateReference={tableau.date_reference} />
      <Manquements tableau={tableau} />

      {/* Les avis de ces deux familles seulement, avec les préférences de chacun. */}
      <Coherence communeId={communeId} domaines={DOMAINES_ASSIMILES} />

      <div className="rounded-xl border border-dashed border-ardoise-300 bg-ardoise-50 p-4">
        <h2 className="font-semibold text-ardoise-900">{t(`${CLE}.assiettes.titre`)}</h2>
        <p className="mt-1 text-sm text-ardoise-600">{t(`${CLE}.assiettes.texte`)}</p>
      </div>
    </section>
  );
}

// ---------------------------------------------------------------------------
// Établissements et conventionnement
// ---------------------------------------------------------------------------
// Le dénominateur à côté du chiffre (« 12 » seul ne dit pas sur combien), mais HORS du
// ChiffreCle : son plongement de gauche à droite collait en arabe le dénominateur au
// chiffre (« 12 30 أصل من », lu « من أصل 30 12 »). À côté, il suit le sens de la page.
function ChiffreSur({ valeur, sur }: { valeur: number; sur: number }) {
  const { t } = useTranslation();
  return (
    <p className="flex flex-wrap items-baseline gap-x-1">
      <ChiffreCle valeur={formaterNombre(valeur, 0)} />
      <span className="text-base text-ardoise-500">{t(`${CLE}.etab.sur`, { n: formaterNombre(sur, 0) })}</span>
    </p>
  );
}

function Etablissements({ tableau }: { tableau: Tableau }) {
  const { t, i18n } = useTranslation();
  const f = useFormats();
  const libelle = useLibelleCategorie();
  const effectif = useEffectif();
  const e = tableau.etablissements;
  const date = f.date(tableau.date_reference);
  const categories = trierParLibelle(tableau.conventionnement, libelle, i18n.language);

  return (
    <div className={`${carte} space-y-4`}>
      <h2 className="font-semibold text-ardoise-900">{t(`${CLE}.etab.titre`)}</h2>
      {e == null ? (
        <p className={absent}>{t(`${CLE}.etab.nonRenseigne`, { date })}</p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-3">
          <div>
            <p className="text-sm text-ardoise-600">{t(`${CLE}.etab.recenses`, { date })}</p>
            <ChiffreCle valeur={formaterNombre(e.recenses, 0)} />
            <p className="mt-1 text-xs text-ardoise-500">
              {t(`${CLE}.etab.detailRecenses`, {
                actifs: formaterNombre(e.actifs, 0),
                aVerifier: formaterNombre(e.a_verifier, 0),
                fermes: formaterNombre(e.fermes_depuis, 0),
              })}
            </p>
            {e.inscrits > e.recenses && (
              <p className="mt-1 text-xs text-ardoise-500">
                {t(`${CLE}.etab.fermesAuJour`, {
                  inscrits: effectif(`${CLE}.etab.inscritsRegistre`, e.inscrits),
                  fermes: effectif(`${CLE}.etab.fermesCeJour`, e.inscrits - e.recenses),
                })}
              </p>
            )}
          </div>
          <div>
            <p className="text-sm text-ardoise-600">{t(`${CLE}.etab.conventionnes`, { date })}</p>
            <ChiffreSur valeur={e.conventionnes} sur={e.recenses} />
          </div>
          <div>
            <p className="text-sm text-ardoise-600">{t(`${CLE}.etab.expiree`, { date })}</p>
            <ChiffreSur valeur={e.convention_expiree} sur={e.recenses} />
          </div>
        </div>
      )}

      <div className="space-y-2">
        <h3 className="text-sm font-medium text-ardoise-900">{t(`${CLE}.categories.titre`)}</h3>
        {categories.length === 0 ? (
          <p className={absent}>{t(`${CLE}.categories.aucune`)}</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="bg-ardoise-50 text-xs text-ardoise-600">
                <tr>
                  <th className="p-2 text-start">{t(`${CLE}.categories.colCategorie`)}</th>
                  <th className="p-2 text-end">{t(`${CLE}.categories.colSousConvention`)}</th>
                  <th className="p-2 text-end">{t(`${CLE}.categories.colDontAVerifier`)}</th>
                  <th className="p-2 text-end">{t(`${CLE}.categories.colTaux`)}</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-ardoise-200">
                {categories.map((c) => (
                  <tr key={c.categorie ?? ''}>
                    <td className="p-2 text-ardoise-900">{libelle(c)}</td>
                    {/* Pas de `chiffres` ici : la cellule porte une phrase, et son sens forcé de gauche
                        à droite rangeait en arabe « 12 30 أصل من », lu « من أصل 30 12 ». Dans le sens de
                        la page, elle se lit « 12 من أصل 30 » ; les chiffres restent latins. */}
                    <td className="whitespace-nowrap p-2 text-end tabular-nums">
                      {t(`${CLE}.categories.sur`, { conventionnes: formaterNombre(c.conventionnes, 0), cible: formaterNombre(c.cible, 0) })}
                    </td>
                    <td className="chiffres p-2 text-end tabular-nums">{formaterNombre(c.dont_a_verifier, 0)}</td>
                    <td className="p-2 text-end">
                      {c.taux == null ? (
                        <span className="text-xs text-amber-800">{t(`${CLE}.categories.tauxNonRenseigne`)}</span>
                      ) : (
                        <span className="chiffres tabular-nums">{formaterNombre(c.taux * 100, 1)} %</span>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <p className="text-xs text-ardoise-500">{t(`${CLE}.categories.legende`, { date })}</p>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Levées prévues et réalisées
// ---------------------------------------------------------------------------
// L'écart du mois se calcule au prorata des jours : une convention d'une levée par semaine
// « prévoit » 4,4 levées en janvier et en a 4 sans le moindre manquement. Il s'affiche donc
// sans jugement ; seul le verdict, qui ne lit que des semaines complètes, porte une pastille.
const signe = (v: number) => (v > 0 ? `+${formaterNombre(v, 1)}` : formaterNombre(v, 1));

// Un mois où la commune ne tenait pas encore son registre des levées ne dit pas « 0
// réalisée » : la base, qui juge chaque mois à sa fin (bornée à la veille), rend alors
// réalisées, écart et verdict à null, et l'écran l'écrit en mots (règle 1.1).
function Levees({
  lignes,
  registreTenu,
  jusquAu,
  dateReference,
  conventionsEnVigueur,
}: {
  lignes: LigneLeveesAssimiles[];
  registreTenu: boolean;
  /** Le dernier jour compté par ce tableau (la veille pour la période en cours) ; null : état des levées illisible. */
  jusquAu: string | null;
  /** Le dernier jour compté par le tonnage : aujourd'hui pour la période en cours. */
  dateReference: string;
  conventionsEnVigueur: number;
}) {
  const { t, i18n } = useTranslation();
  const f = useFormats();
  const effectif = useEffectif();
  const nonRenseigne = <span className="text-xs text-amber-800">{t(`${CLE}.levees.nonRenseigne`)}</span>;
  const triees = [...lignes].sort(
    (a, b) => a.etablissement.localeCompare(b.etablissement, i18n.language) || a.convention_id.localeCompare(b.convention_id) || a.mois.localeCompare(b.mois)
  );

  return (
    <div className={`${carte} space-y-2`}>
      <h2 className="font-semibold text-ardoise-900">{t(`${CLE}.levees.titre`)}</h2>
      {/* Ce tableau s'arrête à la veille, le tonnage à aujourd'hui : sans cette phrase, les
          levées validées du jour, comptées au tonnage, manquaient aux réalisées sans que rien
          le dise, et l'un des deux chiffres passait pour faux. Une période passée s'arrête à
          sa fin pour les deux : les dates sont égales, il n'y a rien à dire. */}
      {triees.length > 0 && jusquAu != null && jusquAu !== dateReference && (
        <p className="text-xs text-ardoise-600">{t(`${CLE}.levees.jusquAu`, { date: f.date(jusquAu) })}</p>
      )}
      {/* Daté du jour où le registre est jugé : sans date, la phrase affirmait « aucune levée
          sur cette période » le jour même où la commune saisissait sa première levée, que le
          tonnage comptait déjà. Sans ce jour (état illisible, ce que la garde exclut dès qu'il
          y a des lignes), aucune phrase plutôt qu'une date supposée : chaque cellule dit déjà
          « Non renseigné ». */}
      {triees.length > 0 && !registreTenu && jusquAu != null && (
        <p className={absent}>{t(`${CLE}.levees.registreNonTenu`, { date: f.date(jusquAu) })}</p>
      )}
      {/* Registre tenu à la fin de la période, mais pas à la fin de chacun de ses mois : les
          mois d'avant la première levée restent non renseignés. La phrase du registre non tenu
          serait fausse ici ; sans phrase, ces « Non renseigné » sous un registre tenu ne
          s'expliquaient pas. */}
      {registreTenu && triees.some((l) => l.realisees == null) && <p className={absent}>{t(`${CLE}.levees.moisAvantPremiere`)}</p>}
      {triees.length === 0 ? (
        // Le tableau s'arrête à la veille : vide le 1er du mois, ou pour une convention qui
        // commence aujourd'hui. Ce vide-là n'est pas « aucune convention ».
        <p className={absent}>{t(conventionsEnVigueur > 0 ? `${CLE}.levees.rienAvantAujourdhui` : `${CLE}.levees.aucune`)}</p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="bg-ardoise-50 text-xs text-ardoise-600">
              <tr>
                <th className="p-2 text-start">{t(`${CLE}.levees.colConvention`)}</th>
                <th className="p-2 text-start">{t(`${CLE}.levees.colMois`)}</th>
                <th className="p-2 text-end">{t(`${CLE}.levees.colPrevues`)}</th>
                <th className="p-2 text-end">{t(`${CLE}.levees.colRealisees`)}</th>
                <th className="p-2 text-end">{t(`${CLE}.levees.colEcart`)}</th>
                <th className="p-2 text-start">{t(`${CLE}.levees.colSemaines`)}</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-ardoise-200">
              {triees.map((l) => (
                <tr key={`${l.convention_id}-${l.mois}`} className="align-top">
                  <td className="p-2">
                    <span className="font-medium text-ardoise-900">{l.etablissement}</span>
                    <span className="chiffres block text-xs text-ardoise-500">{l.numero ? isolerLtr(l.numero) : t(`${CLE}.levees.sansNumero`)}</span>
                  </td>
                  <td className="p-2 whitespace-nowrap">{moisEnClair(l.mois, i18n.language)}</td>
                  <td className="chiffres p-2 text-end tabular-nums">{formaterNombre(l.prevues, 1)}</td>
                  <td className="p-2 text-end">
                    {l.realisees == null ? nonRenseigne : <span className="chiffres tabular-nums">{formaterNombre(l.realisees, 0)}</span>}
                  </td>
                  <td className="p-2 text-end">
                    {/* Rien de prévu parce que l'établissement n'était pas desservi : ce n'est pas un écart. */}
                    {l.prevues === 0 && l.jours_sans_desserte > 0 ? (
                      <span className="text-xs text-ardoise-600">{t(`${CLE}.levees.aucunePrevue`)}</span>
                    ) : l.ecart == null ? (
                      nonRenseigne
                    ) : (
                      <span className="chiffres tabular-nums text-ardoise-700">{signe(l.ecart)}</span>
                    )}
                  </td>
                  <td className="space-y-1 p-2">
                    {l.realisees == null ? (
                      <span className="block">{nonRenseigne}</span>
                    ) : l.verdict == null ? (
                      <span className="block text-xs text-ardoise-600">{t(`${CLE}.levees.aucuneSemaine`)}</span>
                    ) : (
                      <>
                        <Pastille ton={l.verdict === 'en_dessous' ? 'attention' : 'mesure'}>{t(`${CLE}.levees.verdicts.${l.verdict}`)}</Pastille>
                        {l.realisees_semaines != null && l.prevues_semaines != null && (
                          <span className="block text-xs text-ardoise-600">
                            {t(`${CLE}.levees.semaines`, {
                              realisees: effectif(`${CLE}.levees.realiseesSemaines`, l.realisees_semaines),
                              prevues: t(`${CLE}.levees.prevuesSemaines`, { count: l.prevues_semaines, n: formaterNombre(l.prevues_semaines, 1) }),
                              semaines: effectif(`${CLE}.levees.nbSemaines`, l.semaines_jugees),
                            })}
                          </span>
                        )}
                      </>
                    )}
                    {l.jours_ferme > 0 && <span className="block text-xs text-ardoise-500">{effectif(`${CLE}.levees.joursFerme`, l.jours_ferme)}</span>}
                    {l.jours_sans_desserte > 0 && (
                      <span className="block text-xs text-ardoise-500">{effectif(`${CLE}.levees.joursSansDesserte`, l.jours_sans_desserte)}</span>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <p className="text-xs text-ardoise-500">{t(`${CLE}.levees.avis`)}</p>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Tonnage estimé des levées validées
// ---------------------------------------------------------------------------
function Densites({ densites }: { densites: DensiteEmployee[] }) {
  const { t } = useTranslation();
  const f = useFormats();
  if (densites.length === 0) return null;
  return (
    <div className="space-y-1">
      <p className="text-xs font-medium text-ardoise-700">{t(`${CLE}.tonnage.densites`)}</p>
      <ul className="space-y-0.5 text-xs text-ardoise-600">
        {densites.map((d) => (
          <li key={d.id}>
            {t(`${CLE}.tonnage.densite`, {
              source: d.source,
              portee: t(d.portee === 'nationale' ? 'communal.conventions.tonnage.densitePays' : 'communal.conventions.tonnage.densiteCommune'),
              min: formaterNombre(d.densite_min, 0),
              max: formaterNombre(d.densite_max, 0),
              date: f.date(d.date_effet),
            })}
          </li>
        ))}
      </ul>
    </div>
  );
}

function Tonnage({ tonnage }: { tonnage: Tableau['tonnage'] }) {
  const { t, i18n } = useTranslation();
  const f = useFormats();
  const effectif = useEffectif();
  const conventions = [...tonnage.conventions].sort(
    (a, b) => a.etablissement.localeCompare(b.etablissement, i18n.language) || a.convention_id.localeCompare(b.convention_id)
  );
  // L'API rend des kg ; l'écran les montre dans l'unité de masse de chacun, comme tout tonnage du portail.
  const fourchette = (min: number, max: number) => t(`${CLE}.tonnage.fourchette`, { min: f.masse(min / 1000, 3), max: f.masse(max / 1000, 3) });

  return (
    <div className={`${carte} space-y-3`}>
      <h2 className="font-semibold text-ardoise-900">{t(`${CLE}.tonnage.titre`)}</h2>
      {tonnage.total_kg_min != null && tonnage.total_kg_max != null ? (
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-lg font-semibold text-ardoise-900">{fourchette(tonnage.total_kg_min, tonnage.total_kg_max)}</span>
          <Pastille ton="neutre">{t('communal.conventions.tonnage.estime')}</Pastille>
          {tonnage.levees_total != null && (
            <span className="text-sm text-ardoise-600">{effectif('communal.conventions.tonnage.levees', tonnage.levees_total)}</span>
          )}
        </div>
      ) : tonnage.raison === 'donnees_manquantes' ? (
        <p className={absent}>
          {t(`${CLE}.tonnage.nonRenseigne`)}
          {tonnage.sans_volume != null && tonnage.sans_volume > 0 && ` — ${effectif('communal.conventions.tonnage.sansVolume', tonnage.sans_volume)}`}
          {tonnage.sans_densite != null && tonnage.sans_densite > 0 && ` — ${effectif('communal.conventions.tonnage.sansDensite', tonnage.sans_densite)}`}
        </p>
      ) : (
        <p className={absent}>{t(`${CLE}.tonnage.aucuneLevee`)}</p>
      )}

      {conventions.length > 0 && (
        <ul className="divide-y divide-ardoise-100 text-sm">
          {conventions.map((c) => (
            <li key={c.convention_id} className="flex flex-wrap items-baseline justify-between gap-2 py-1.5">
              <span>
                <span className="text-ardoise-900">{c.etablissement}</span>
                {c.numero && <span className="chiffres ms-2 text-xs text-ardoise-500">{isolerLtr(c.numero)}</span>}
              </span>
              {c.kg_min != null && c.kg_max != null ? (
                <span className="text-ardoise-700">
                  {fourchette(c.kg_min, c.kg_max)} · {effectif('communal.conventions.tonnage.levees', c.levees)}
                </span>
              ) : c.levees === 0 ? (
                <span className="text-xs text-ardoise-600">{t(`${CLE}.tonnage.conventionAucuneLevee`)}</span>
              ) : (
                <span className="text-xs text-amber-800">
                  {t('communal.conventions.tonnage.nonRenseigne')}
                  {c.sans_volume > 0 && ` — ${effectif('communal.conventions.tonnage.sansVolume', c.sans_volume)}`}
                  {c.sans_densite > 0 && ` — ${effectif('communal.conventions.tonnage.sansDensite', c.sans_densite)}`}
                </span>
              )}
            </li>
          ))}
        </ul>
      )}
      <Densites densites={tonnage.densites} />
      <p className="text-xs text-ardoise-500">{t('communal.conventions.tonnage.jamaisFacture')}</p>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Gisement des assimilés (WaCT, étape 3)
// ---------------------------------------------------------------------------
// JAMAIS UN CHIFFRE SANS LE NOM DE SON OPTION. Un gisement échantillonné (option 3) et un
// proxy (option 1) ne se valent pas ; écrits sans leur nom, ils se liraient pareil.
const kg = (v: number) => formaterNombre(v, 1);

function NonComptes({ l }: { l: Pick<CategorieGisement, 'non_comptes_sans_echelle' | 'non_comptes_autre_unite' | 'a_verifier_non_comptes'> }) {
  const effectif = useEffectif();
  const textes = [
    l.non_comptes_sans_echelle > 0 && effectif(`${CLE}.gisement.sansEchelle`, l.non_comptes_sans_echelle),
    l.non_comptes_autre_unite > 0 && effectif(`${CLE}.gisement.autreUnite`, l.non_comptes_autre_unite),
    l.a_verifier_non_comptes > 0 && effectif(`${CLE}.gisement.aVerifier`, l.a_verifier_non_comptes),
  ].filter(Boolean);
  if (textes.length === 0) return null;
  return <p className="text-xs text-ardoise-600">{textes.join(' · ')}</p>;
}

function LigneCategorie({ c }: { c: CategorieGisement }) {
  const { t } = useTranslation();
  const f = useFormats();
  const effectif = useEffectif();
  const libelle = useLibelleCategorie();
  return (
    <li className="space-y-1 py-2">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <span className="font-medium text-ardoise-900">{libelle(c)}</span>
        <span className="text-xs text-ardoise-500">{effectif(`${CLE}.gisement.etablissements`, c.etablissements)}</span>
      </div>
      {c.option === 'echantillonnage' && c.kg_jour != null ? (
        <>
          <div className="flex flex-wrap items-center gap-2 text-sm">
            <Pastille ton="neutre">{t(`${CLE}.gisement.options.echantillonnage`)}</Pastille>
            {c.partielle && <Pastille ton="attention">{t(`${CLE}.gisement.partielle`)}</Pastille>}
            <span className="text-ardoise-800">
              {c.kg_jour_min != null && c.kg_jour_max != null
                ? t(`${CLE}.gisement.valeurFourchette`, { valeur: kg(c.kg_jour), min: kg(c.kg_jour_min), max: kg(c.kg_jour_max) })
                : t(`${CLE}.gisement.valeur`, { valeur: kg(c.kg_jour) })}
            </span>
          </div>
          <p className="text-xs text-ardoise-600">
            {t(`${CLE}.gisement.comptes`, { count: c.comptes, n: formaterNombre(c.comptes, 0), etablissements: formaterNombre(c.etablissements, 0) })}
          </p>
          <ul className="space-y-0.5 text-xs text-ardoise-600">
            {c.unites.map((u) => (
              <li key={u.unite_echelle}>
                {t(`${CLE}.gisement.unite`, {
                  valeur: formaterNombre(u.valeur_echelle, Number.isInteger(u.valeur_echelle) ? 0 : 1),
                  unite: t(`national.parametres.assimiles.unites.${u.unite_echelle}`),
                  mediane: formaterNombre(u.ratio.mediane, 3),
                  q1: formaterNombre(u.ratio.q1, 3),
                  q3: formaterNombre(u.ratio.q3, 3),
                  resultat: kg(u.kg_jour),
                })}{' '}
                {t(`${CLE}.gisement.campagne`, { intitule: u.campagne.intitule, date: f.date(u.campagne.close_le), n: formaterNombre(u.ratio.n, 0) })}
              </li>
            ))}
          </ul>
        </>
      ) : (
        <p className="text-sm text-amber-800">{t(`${CLE}.gisement.options.attendue`)}</p>
      )}
      <NonComptes l={c} />
    </li>
  );
}

function TermesProxy({ proxy }: { proxy: NonNullable<GisementCommune['proxy']> }) {
  const { t } = useTranslation();
  const f = useFormats();
  const effectif = useEffectif();
  const provenance = (p: string | null) => (p == null ? t(`${CLE}.gisement.termes.sansProvenance`) : p === 'recensement' ? t(`${CLE}.gisement.termes.recensement`) : p);
  return (
    <ul className="space-y-0.5 text-xs text-ardoise-600">
      <li>{t(`${CLE}.gisement.termes.formule`)}</li>
      <li>{t(`${CLE}.gisement.termes.part`, { part: formaterNombre(proxy.part_pct, 1) })}</li>
      <li>{t(`${CLE}.gisement.termes.menager`, { masse: f.masse(proxy.menager_kg / 1000, 3), jours: effectif(`${CLE}.gisement.joursGenitif`, proxy.jours) })}</li>
      <li>
        {proxy.population == null
          ? t(`${CLE}.gisement.termes.populationAbsente`)
          : t(`${CLE}.gisement.termes.population`, { population: formaterNombre(proxy.population, 0), provenance: provenance(proxy.population_provenance) })}
        {/* La population de saison n'est employée que les jours de la période en saison : hors
            saison, elle n'est pas un terme du calcul, et « dont 0 jour en saison » ne disait rien
            (en arabe, « منها لا يوم في الموسم » ne se construit pas). */}
        {proxy.population_saisonniere != null &&
          proxy.jours_en_saison != null &&
          proxy.jours_en_saison > 0 &&
          ` ${t(`${CLE}.gisement.termes.saison`, {
            jours: effectif(`${CLE}.gisement.jours`, proxy.jours_en_saison),
            population: formaterNombre(proxy.population_saisonniere, 0),
          })}`}
      </li>
      <li>
        {proxy.production_kg_hab_j == null
          ? t(`${CLE}.gisement.termes.productionAbsente`)
          : t(`${CLE}.gisement.termes.production`, { valeur: formaterNombre(proxy.production_kg_hab_j, 3), source: provenance(proxy.production_source) })}
      </li>
    </ul>
  );
}

function Gisement({ gisement, dateReference }: { gisement: Tableau['gisement']; dateReference: string }) {
  const { t, i18n } = useTranslation();
  const f = useFormats();
  const effectif = useEffectif();
  const libelle = useLibelleCategorie();
  const date = f.date(dateReference);
  const categories = trierParLibelle(gisement.categories, libelle, i18n.language);
  const c = gisement.commune;

  return (
    <div className={`${carte} space-y-3`}>
      <h2 className="font-semibold text-ardoise-900">{t(`${CLE}.gisement.titre`)}</h2>
      <p className="text-sm text-ardoise-600">{t(`${CLE}.gisement.chapeau`, { date })}</p>

      <div className="space-y-1">
        <h3 className="text-sm font-medium text-ardoise-900">{t(`${CLE}.gisement.categoriesTitre`)}</h3>
        {categories.length === 0 ? (
          // Un « à vérifier » est recensé mais jamais compté : dire « aucun recensé » contredirait
          // le chiffre « Recensés » de la carte des établissements.
          <p className={absent}>
            {c != null && c.a_verifier_non_comptes > 0
              ? t(`${CLE}.gisement.aucuneCategorieAVerifier`, { date, count: c.a_verifier_non_comptes, n: formaterNombre(c.a_verifier_non_comptes, 0) })
              : t(`${CLE}.gisement.aucuneCategorie`, { date })}
          </p>
        ) : (
          <ul className="divide-y divide-ardoise-100">
            {categories.map((x) => (
              <LigneCategorie key={x.categorie ?? ''} c={x} />
            ))}
          </ul>
        )}
      </div>

      <div className="space-y-2 rounded-lg border border-ardoise-200 bg-ardoise-50 p-3">
        <h3 className="text-sm font-medium text-ardoise-900">{t(`${CLE}.gisement.communeTitre`)}</h3>
        {c == null || c.option == null || c.kg_jour == null ? (
          // Sans catégorie, il n'y a rien à échantillonner : seul le proxy manque, et le dire.
          <p className={absent}>{t(categories.length === 0 ? `${CLE}.gisement.communeNonRenseigneSansCategorie` : `${CLE}.gisement.communeNonRenseigne`)}</p>
        ) : c.option === 'echantillonnage' ? (
          <>
            <div className="flex flex-wrap items-center gap-2">
              <ChiffreCle valeur={kg(c.kg_jour)} unite={t(`${CLE}.unites.kgJour`)} taille="md" />
              <Pastille ton="neutre">{t(`${CLE}.gisement.options.echantillonnage`)}</Pastille>
            </div>
            {c.kg_jour_min != null && c.kg_jour_max != null && (
              <p className="text-xs text-ardoise-600">{t(`${CLE}.gisement.quartiles`, { min: kg(c.kg_jour_min), max: kg(c.kg_jour_max) })}</p>
            )}
            <p className="text-xs text-ardoise-600">{t(`${CLE}.gisement.communeOption3`)}</p>
            {/* Le proxy reste lisible pour mémoire, à part : il ne s'ajoute à rien. */}
            {c.proxy && (
              <p className="text-xs text-ardoise-500">
                {t(`${CLE}.gisement.proxyMemoire`, { valeur: kg(c.proxy.kg_jour), option: t(`${CLE}.gisement.options.proxy`) })}
              </p>
            )}
          </>
        ) : (
          <>
            <div className="flex flex-wrap items-center gap-2">
              <ChiffreCle valeur={kg(c.kg_jour)} unite={t(`${CLE}.unites.kgJour`)} taille="md" />
              <Pastille ton="attention">{t(`${CLE}.gisement.options.proxy`)}</Pastille>
            </div>
            {c.proxy && (
              <>
                <p className="text-xs text-ardoise-600">
                  {t(`${CLE}.gisement.proxyPeriode`, { masse: f.masse(c.proxy.t_periode, 3), jours: effectif(`${CLE}.gisement.jours`, c.proxy.jours) })}
                </p>
                <TermesProxy proxy={c.proxy} />
              </>
            )}
            {categories.length > 0 && <p className="text-xs text-ardoise-600">{t(`${CLE}.gisement.pourquoiProxy`)}</p>}
          </>
        )}
        {c && <NonComptes l={c} />}
      </div>
      <p className="text-xs text-ardoise-500">{t(`${CLE}.gisement.jamaisAdditionne`)}</p>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Manquements par mois et par type
// ---------------------------------------------------------------------------
function Manquements({ tableau }: { tableau: Tableau }) {
  const { t, i18n } = useTranslation();
  const f = useFormats();
  const effectif = useEffectif();
  const date = f.date(tableau.date_reference);
  const lignes = tableau.manquements;

  // Tous les mois de la période jusqu'à la date de référence : un mois sans ligne se voit,
  // et se lit « aucun manquement saisi » — pas un mois oublié par l'écran.
  const mois = listeMois(tableau.debut.slice(0, 7), tableau.date_reference.slice(0, 7));
  // Les seuls types qui ont au moins un constat : six colonnes vides sur téléphone ne disent rien de plus.
  const types = lignes ? TYPES_CONSTAT.filter((ty) => lignes.some((l) => l.type === ty)) : [];
  const cellule = (m: string, ty: string) => lignes?.find((l) => l.mois === m && l.type === ty);

  return (
    <div className={`${carte} space-y-2`}>
      <h2 className="font-semibold text-ardoise-900">{t(`${CLE}.manquements.titre`)}</h2>
      {lignes == null ? (
        <p className={absent}>{t(`${CLE}.manquements.nonTenu`, { date })}</p>
      ) : lignes.length === 0 ? (
        <p className="text-sm text-ardoise-600">{t(`${CLE}.manquements.aucun`)}</p>
      ) : (
        <>
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="bg-ardoise-50 text-xs text-ardoise-600">
                <tr>
                  <th className="p-2 text-start">{t(`${CLE}.manquements.colMois`)}</th>
                  {types.map((ty) => (
                    <th key={ty} className="p-2 text-end">
                      {t(`constats.types.${ty}`)}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-ardoise-200">
                {mois.map((m) => (
                  <tr key={m} className="align-top">
                    <td className="whitespace-nowrap p-2">{moisEnClair(m, i18n.language)}</td>
                    {types.map((ty) => {
                      const x = cellule(m, ty);
                      return (
                        <td key={ty} className="p-2 text-end">
                          {x ? (
                            <>
                              <span className="chiffres tabular-nums text-ardoise-900">{formaterNombre(x.nombre, 0)}</span>
                              <span className="block text-xs text-ardoise-500">
                                {t(`${CLE}.manquements.suite`, { leves: formaterNombre(x.leves, 0), classes: formaterNombre(x.classes, 0) })}
                              </span>
                            </>
                          ) : (
                            // aria-label n'est pas lu sur un span sans rôle : le tiret est caché au lecteur
                            // d'écran, qui lit la phrase à sa place.
                            <>
                              <span className="text-ardoise-400" aria-hidden="true">
                                —
                              </span>
                              <span className="sr-only">{t(`${CLE}.manquements.aucunSaisi`)}</span>
                            </>
                          )}
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p className="text-xs text-ardoise-500">{t(`${CLE}.manquements.legende`, { date })}</p>
        </>
      )}
      {tableau.manquements_annules != null && tableau.manquements_annules > 0 && (
        <p className="text-xs text-ardoise-500">{effectif(`${CLE}.manquements.annules`, tableau.manquements_annules)}</p>
      )}
    </div>
  );
}
