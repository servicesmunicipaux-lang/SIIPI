import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { usePortail } from '../lib/portail';
import { api, type LigneGouvernorat, type StatutCommune } from '../lib/api';
import { useFormats } from '../lib/formats';
import { formaterNombre } from '../i18n';
import { BoutonExport } from '../composants/BoutonExport';
import { ModifierCommune, type SectionCommune } from '../composants/national/ModifierCommune';
import { PropositionsDecoupage } from '../composants/national/PropositionsDecoupage';
import { SuiviDeploiement } from '../composants/national/SuiviDeploiement';
import { KpiNational } from '../composants/national/KpiNational';
import { ModeDemo } from '../composants/national/ModeDemo';
import { ConservationPhotos } from '../composants/national/ConservationPhotos';
import { ParametresNationaux } from '../composants/national/ParametresNationaux';
import { AgregatsWapla } from '../composants/national/AgregatsWapla';
import { CarteCommunes } from '../composants/national/CarteCommunes';
import { CarteDeploiement } from '../composants/national/CarteDeploiement';
import { BibliothequeDonnees } from '../composants/national/BibliothequeDonnees';
import { SecteurInformelNational } from '../composants/national/SecteurInformelNational';
import { EtatExploitation } from '../composants/national/EtatExploitation';
import { Pastille } from '../composants/ui/Pastille';
import { IndicateursCommune } from '../composants/kpi/IndicateursCommune';
import { BarreLaterale, type EntreeNavigation } from '../composants/BarreLaterale';
import { FormulairesTerrain } from '../composants/terrain/FormulairesTerrain';
import {
  BadgeProvenance,
  BadgeStatut,
  BarreAdoption,
  CarteIndicateur,
  Chargement,
  Erreur,
  type Provenance,
  type Statut,
} from '../composants/Elements';

/* ---------------------------------------------------------------------------
   Colonnes triables du tableau par gouvernorat.
   Le tri par défaut porte sur l'adoption CROISSANTE : l'écran doit s'ouvrir sur
   ce qui manque, pas sur ce qui va bien. Un observatoire trié par ordre
   alphabétique oblige à chercher le problème ; trié par écart, il le montre.
   --------------------------------------------------------------------------- */

type Cle = keyof LigneGouvernorat;

const COLONNES: Array<{ cle: Cle; libelle: string; numerique: boolean; decimales?: number }> = [
  { cle: 'gouvernorat', libelle: 'gouvernorat', numerique: false },
  { cle: 'communes_actives', libelle: 'adoption', numerique: true },
  { cle: 'population', libelle: 'population', numerique: true },
  // Deux colonnes, jamais additionnées : le tonnage de référence ESTIMÉ et le
  // tonnage PESÉ (refonte, lot 4a).
  { cle: 'tonnage_jour_estime', libelle: 'tonnageEstime', numerique: true, decimales: 0 },
  { cle: 'tonnage_pese_12m_t', libelle: 'tonnagePese', numerique: true, decimales: 1 },
  { cle: 'taux_collecte', libelle: 'collecte', numerique: true, decimales: 1 },
  { cle: 'indice_proprete', libelle: 'proprete', numerique: true, decimales: 1 },
  { cle: 'pcgd_valides', libelle: 'pcgd', numerique: true },
  { cle: 'reclamations_30j', libelle: 'reclamations', numerique: true },
];

function valeurTri(ligne: LigneGouvernorat, cle: Cle): number | string {
  // L'adoption se compare en TAUX et non en nombre de communes : 0 commune
  // active sur 7 et 0 sur 31 sont deux situations différentes, et un tri sur
  // le compte brut les confondrait.
  if (cle === 'communes_actives') {
    return ligne.communes > 0 ? ligne.communes_actives / ligne.communes : 0;
  }
  const v = ligne[cle];
  if (v === null || v === undefined) return -Infinity;
  if (typeof v === 'number') return v;
  return String(v);
}

/**
 * Compare sans tenir compte des accents.
 *
 * Les noms de communes tunisiennes en portent beaucoup — Dar Chaâbane El
 * Fehri, Béja, Kébili, Médenine, Aïn Draham — et personne ne les saisit dans
 * une barre de recherche. « chaabane » ne trouvait rien, et l'écran répondait
 * « aucune commune ne correspond » sur une commune qui existe : la recherche
 * paraissait cassée alors qu'elle était seulement littérale.
 */
function sansAccent(texte: string): string {
  return texte
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLocaleLowerCase('fr')
    .trim();
}

// L'observatoire tenait sur une seule page défilante : chapeau, indicateurs,
// performance, tableau par gouvernorat, puis l'annuaire des 350 communes tout en
// bas. Même défaut que les dix-sept onglets du portail communal — ce qu'on ne
// voit pas, on ne sait pas que ça existe — et même remède : la barre latérale.
type OngletNational = 'synthese' | 'communes' | 'performance' | 'bibliotheque' | 'deploiement' | 'wapla' | 'informel' | 'exploitation' | 'parametres' | 'formulaires' | 'conservation' | 'demo';

const ENTREES_NATIONAL: EntreeNavigation<OngletNational>[] = [
  { cle: 'synthese',    pole: 'cockpit' },
  // Les communes : l'annuaire et la carte (lot S0 : carte du conseiller SIG) dans la
  // même page — deux entrées de menu pour les mêmes 350 communes faisaient chercher
  // deux fois.
  { cle: 'communes',    pole: 'terrain' },
  { cle: 'performance', pole: 'pilotage' },
  // La bibliothèque des données (jalon D, lot D4) : ce que SIIPI capitalise, à côté des indicateurs.
  { cle: 'bibliotheque', pole: 'pilotage' },
  { cle: 'deploiement', pole: 'pilotage' },
  // Les bilans WaPla étayés, additionnés par territoire (lot W5) : sans rang.
  { cle: 'wapla',       pole: 'pilotage' },
  // Le secteur informel par gouvernorat (lot I3) : masqué sous 5 acteurs, sans rang.
  { cle: 'informel',    pole: 'pilotage' },
  // L'état de l'exploitation (chantier P, lot P5) : ce que la surveillance a constaté.
  { cle: 'exploitation', pole: 'pilotage' },
  // Le jumeau numérique (lot S1) : un outil de la FNCT, pas une donnée nationale.
  // Les paramètres nationaux datés (lot 17.3) : redevance ANGeD, en-têtes.
  { cle: 'parametres',  pole: 'administration' },
  // Les formulaires de terrain (jalon F, F1) : la bibliothèque nationale, ses versions et ses affectations.
  { cle: 'formulaires', pole: 'administration' },
  // La conservation des photos (D-FNCT-4) : passages de la tâche, restaurations.
  { cle: 'conservation', pole: 'administration' },
  { cle: 'demo',        pole: 'administration' },
];

export function TableauDeBordNational() {
  const { t } = useTranslation();
  const f = useFormats();
  const tableauRef = useRef<HTMLDivElement>(null);
  const { ouvrirPortail } = usePortail();
  const [gouvernorats, setGouvernorats] = useState<LigneGouvernorat[] | null>(null);
  const [communes, setCommunes] = useState<StatutCommune[] | null>(null);
  // « Modifier » une commune (ses contacts, ses limites, son logo) s'ouvre à la
  // place de l'annuaire plutôt que par-dessus : une carte d'édition dans une
  // fenêtre superposée se manipule mal, et l'on y perd le fil de ce qu'on était
  // en train de faire.
  const [communeAModifier, setCommuneAModifier] = useState<{ id: string; section: SectionCommune } | null>(null);
  // La page « Communes » a deux vues : l'annuaire (la liste, où l'on modifie) et la carte.
  const [vueCommunes, setVueCommunes] = useState<'annuaire' | 'carte'>('annuaire');
  // A2.3 — « Visualiser » : les indicateurs d'une commune, en lecture et en
  // validation de sa fiche, sans ouvrir tout son portail.
  const [communeKpi, setCommuneKpi] = useState<string | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [triCle, setTriCle] = useState<Cle>('communes_actives');
  const [triAscendant, setTriAscendant] = useState(true);
  const [recherche, setRecherche] = useState('');
  const [onglet, setOnglet] = useState<OngletNational>('synthese');

  async function charger() {
    setErreur(null);
    try {
      const [g, c] = await Promise.all([api.gouvernorats(), api.deploiement()]);
      setGouvernorats(g);
      setCommunes(c);
    } catch (e) {
      setErreur(e instanceof Error ? e.message : t('commun.erreur'));
    }
  }

  useEffect(() => {
    void charger();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const totaux = useMemo(() => {
    if (!gouvernorats) return null;
    const somme = (f: (g: LigneGouvernorat) => number | null) =>
      gouvernorats.reduce((acc, g) => acc + (f(g) ?? 0), 0);
    return {
      communes: somme((g) => g.communes),
      actives: somme((g) => g.communes_actives),
      population: somme((g) => g.population),
      populationActive: 0, // renseigné plus bas, à partir du détail par commune
      // Le tonnage PESÉ seul : additionner des pesées entre elles a un sens,
      // y ajouter des estimations n'en a pas.
      tonnagePese: somme((g) => g.tonnage_pese_12m_t),
      communesPesees: somme((g) => g.communes_pesees),
      reclamations: somme((g) => g.reclamations_30j),
    };
  }, [gouvernorats]);

  const populationActive = useMemo(
    () =>
      (communes ?? [])
        .filter((c) => c.statut === 'active')
        .reduce((acc, c) => acc + (c.population ?? 0), 0),
    [communes]
  );

  const gouvernoratsTries = useMemo(() => {
    if (!gouvernorats) return [];
    const copie = [...gouvernorats];
    copie.sort((a, b) => {
      const va = valeurTri(a, triCle);
      const vb = valeurTri(b, triCle);
      const comparaison =
        typeof va === 'number' && typeof vb === 'number'
          ? va - vb
          : String(va).localeCompare(String(vb), 'fr');
      if (comparaison !== 0) return triAscendant ? comparaison : -comparaison;
      // À valeur égale — et au départ, 22 gouvernorats sont à zéro — on montre
      // d'abord les territoires les plus peuplés : c'est là que l'absence de
      // données coûte le plus cher.
      return b.population - a.population;
    });
    return copie;
  }, [gouvernorats, triCle, triAscendant]);

  const communesFiltrees = useMemo(() => {
    if (!communes) return [];
    const terme = sansAccent(recherche);
    if (!terme) return communes;
    return communes.filter(
      (c) =>
        sansAccent(c.name).includes(terme) ||
        sansAccent(c.gouvernorat).includes(terme) ||
        (c.name_ar ?? '').includes(recherche.trim())
    );
  }, [communes, recherche]);

  if (erreur) return <Erreur message={erreur} onReessayer={() => void charger()} />;
  if (!gouvernorats || !communes || !totaux) return <Chargement />;

  // Choisir un écran referme la vue ouverte en place (indicateurs d'une
  // commune, éditeur de découpage) : sans cela, un clic dans la barre
  // semblerait ne rien faire, l'ancienne vue restant affichée par-dessus.
  function choisirOnglet(o: OngletNational) {
    setCommuneKpi(null);
    setCommuneAModifier(null);
    setOnglet(o);
  }

  const coque = (contenu: ReactNode) => (
    <div className="mx-auto max-w-[1400px] px-4 py-6 sm:px-6 sm:py-8">
      {/* En colonne sur téléphone : la barre du menu AU-DESSUS du contenu. En
          ligne, elle se rangeait à côté et écrasait l'écran dans une colonne
          étroite. Côte à côte seulement en grand (lg), où la barre est posée. */}
      <div className="flex flex-col lg:flex-row lg:gap-4">
        <BarreLaterale
          entrees={ENTREES_NATIONAL}
          actif={onglet}
          onChoisir={choisirOnglet}
          libelle={t('national.navigation')}
          etiquette={(cle) => t(`national.onglets.${cle}`)}
          etiquettePole={(pole) => t(`national.poles.${pole}`, { defaultValue: t(`communal.poles.${pole}`) })}
        />
        <div className="min-w-0 flex-1">{contenu}</div>
      </div>
    </div>
  );

  if (communeKpi) {
    return coque(
      <div className="space-y-4">
        <button type="button" onClick={() => setCommuneKpi(null)} className="text-sm font-medium text-siipi-700 hover:underline">
          ← {t('national.retourObservatoire')}
        </button>
        <IndicateursCommune communeId={communeKpi} fnct />
      </div>
    );
  }

  if (communeAModifier) {
    const c = communes.find((x) => x.commune_id === communeAModifier.id);
    return coque(
      <ModifierCommune
        communeId={communeAModifier.id}
        nom={c?.name ?? communeAModifier.id}
        nomAr={c?.name_ar}
        section={communeAModifier.section}
        onSection={(section) => setCommuneAModifier({ id: communeAModifier.id, section })}
        onFermer={() => setCommuneAModifier(null)}
      />
    );
  }

  function basculerTri(cle: Cle) {
    if (cle === triCle) {
      setTriAscendant((v) => !v);
    } else {
      setTriCle(cle);
      // Un nom se lit de A à Z ; un indicateur s'ouvre sur le plus faible,
      // c'est-à-dire sur ce qui demande attention.
      setTriAscendant(true);
    }
  }

  const chapeau =
    totaux.actives === 0
      ? t('national.chapeauAucune')
      : t('national.chapeau', {
          count: totaux.actives,
          actives: formaterNombre(totaux.actives),
          total: formaterNombre(totaux.communes),
        });

  return coque(
    <>
      {onglet === 'synthese' && (
      <>
      {/* -------------------------------------------------------------------
          Une phrase, pas des chiffres. C'est l'indicateur numéro un du
          responsable national : combien de communes utilisent réellement la
          plateforme. Il doit être lisible depuis le couloir.
          ------------------------------------------------------------------- */}
      <section className="mb-8">
        <p className="text-sm font-medium text-siipi-700">{t('national.titre')}</p>
        <h1 className="mt-2 max-w-3xl text-2xl font-bold text-balance text-ardoise-900 sm:text-3xl">
          {chapeau}
        </h1>
        <p className="mt-2 max-w-2xl text-sm text-ardoise-500">{t('national.chapeauDetail')}</p>
      </section>

      {/* Une proposition qui attend bloque la commune : elle passe avant les chiffres.
          Le composant ne s'affiche que s'il y a quelque chose à instruire. */}
      <PropositionsDecoupage />

      {/* Les chiffres-clés d'abord (jalon D, lot D3b), puis la carte, puis le suivi
          mois par mois : de ce qu'on retient en un coup d'œil à ce qu'on vérifie. */}
      <section className="mb-10 grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4" aria-label={t('national.cartes.titre')}>
        <CarteIndicateur
          accent
          libelle={t('national.cartes.adoption')}
          valeur={formaterNombre(totaux.actives)}
          unite={`/ ${formaterNombre(totaux.communes)}`}
          detail={t('national.cartes.adoptionDetail')}
        />
        <CarteIndicateur
          libelle={t('national.cartes.population')}
          valeur={formaterNombre(populationActive)}
          detail={t('national.cartes.populationDetail')}
        />
        <CarteIndicateur
          libelle={t('national.cartes.tonnagePese')}
          absent={totaux.communesPesees === 0}
          marque={totaux.communesPesees > 0 ? <Pastille ton="mesure">{t('national.cartes.pese')}</Pastille> : undefined}
          valeur={totaux.communesPesees === 0 ? t('kpi.statuts.non_renseigne') : formaterNombre(totaux.tonnagePese, 0)}
          unite={totaux.communesPesees === 0 ? undefined : 't'}
          detail={
            totaux.communesPesees === 0
              ? t('national.cartes.tonnagePeseAucun')
              : t('national.cartes.tonnagePeseDetail', { n: totaux.communesPesees, total: totaux.communes })
          }
        />
        {/* Sans commune active, « 0 réclamation » se lirait « aucun problème » : personne ne
            les enregistre encore (règle 1.1). */}
        <CarteIndicateur
          libelle={t('national.cartes.reclamations')}
          absent={totaux.actives === 0}
          valeur={totaux.actives === 0 ? t('kpi.statuts.non_renseigne') : formaterNombre(totaux.reclamations)}
          detail={totaux.actives === 0 ? t('national.cartes.reclamationsAucune') : t('national.cartes.reclamationsDetail')}
        />
      </section>

      <CarteDeploiement />

      {/* Le suivi du déploiement mois par mois (refonte, lot 4b ; SPEC § 4). */}
      <SuiviDeploiement />

      </>
      )}

      {/* Jalon 8 : les 5 axes, la préparation au tri à la source et les
          alertes — avant le tableau par gouvernorat, qui montre le
          déploiement ; ceci montre la performance. */}
      {onglet === 'performance' && <KpiNational onOuvrirCommune={setCommuneKpi} />}
      {onglet === 'bibliotheque' && <BibliothequeDonnees />}
      {onglet === 'exploitation' && <EtatExploitation />}
      {onglet === 'demo' && <ModeDemo />}
      {onglet === 'parametres' && <ParametresNationaux />}
      {onglet === 'formulaires' && <FormulairesTerrain communeId={null} fnct />}
      {onglet === 'wapla' && <AgregatsWapla />}
      {onglet === 'informel' && <SecteurInformelNational />}
      {onglet === 'conservation' && <ConservationPhotos />}

      {onglet === 'deploiement' && (
      <>
      {/* -------------------------------------------------------------------
          Tableau par gouvernorat
          ------------------------------------------------------------------- */}
      <section className="mb-10">
        <div className="mb-3 flex flex-wrap items-baseline justify-between gap-2">
          <h2 className="text-lg font-semibold text-ardoise-900">{t('national.tableau.titre')}</h2>
          <p className="text-xs text-ardoise-500">{t('national.tableau.sousTitre')}</p>
          <BoutonExport
            chemin="/observatoire/gouvernorats"
            impression={{
              cible: tableauRef,
              titre: `${t('app.nomCourt')} — ${t('national.tableau.titre')}`,
              details: [
                t('app.organisation'),
                t('national.tableau.sousTitre'),
                f.date(new Date(), { heure: true }),
              ],
              paysage: true,
            }}
          />
        </div>

        <div ref={tableauRef} className="overflow-x-auto rounded-xl border border-ardoise-200 bg-white">
          <table className="w-full min-w-[900px] text-sm">
            <thead>
              <tr className="border-b border-ardoise-200 bg-ardoise-50 text-start">
                {COLONNES.map((colonne) => {
                  const actif = colonne.cle === triCle;
                  return (
                    <th
                      key={colonne.cle}
                      scope="col"
                      className={`px-3 py-2.5 font-semibold ${
                        colonne.numerique ? 'text-end' : 'text-start'
                      }`}
                      aria-sort={actif ? (triAscendant ? 'ascending' : 'descending') : 'none'}
                    >
                      <button
                        type="button"
                        onClick={() => basculerTri(colonne.cle)}
                        title={t('national.tableau.trierPar', {
                          colonne: t(`national.tableau.${colonne.libelle}`),
                        })}
                        className={`inline-flex items-center gap-1 rounded hover:text-siipi-700 ${
                          actif ? 'text-siipi-700' : 'text-ardoise-600'
                        }`}
                      >
                        {t(`national.tableau.${colonne.libelle}`)}
                        <span aria-hidden className="text-[10px] opacity-70">
                          {actif ? (triAscendant ? '▲' : '▼') : '⇅'}
                        </span>
                      </button>
                    </th>
                  );
                })}
              </tr>
            </thead>
            <tbody>
              {gouvernoratsTries.map((g) => (
                <tr
                  key={g.gouvernorat}
                  className="border-b border-ardoise-100 last:border-0 hover:bg-ardoise-50"
                >
                  <th scope="row" className="px-3 py-2.5 text-start font-medium text-ardoise-900">
                    {g.gouvernorat}
                    <span className="chiffres ms-2 text-xs font-normal text-ardoise-400">
                      {formaterNombre(g.communes)}
                    </span>
                  </th>
                  <td className="px-3 py-2.5">
                    <div className="flex justify-end">
                      <BarreAdoption actives={g.communes_actives} total={g.communes} />
                    </div>
                  </td>
                  <td className="chiffres px-3 py-2.5 text-end text-ardoise-700">
                    {formaterNombre(g.population)}
                  </td>
                  <td className="chiffres px-3 py-2.5 text-end text-ardoise-700">
                    {formaterNombre(g.tonnage_jour_estime, 0)}
                  </td>
                  <td className="chiffres px-3 py-2.5 text-end text-ardoise-700">
                    {formaterNombre(g.tonnage_pese_12m_t, 1)}
                    {g.communes_pesees > 0 && (
                      <span className="ms-1 text-xs text-ardoise-400">{t('national.tableau.surCommunes', { n: g.communes_pesees, total: g.communes })}</span>
                    )}
                  </td>
                  <td className="chiffres px-3 py-2.5 text-end text-ardoise-700">
                    {g.taux_collecte === null ? '—' : `${formaterNombre(g.taux_collecte, 1)} %`}
                  </td>
                  <td className="chiffres px-3 py-2.5 text-end text-ardoise-700">
                    {formaterNombre(g.indice_proprete, 1)}
                  </td>
                  <td className="chiffres px-3 py-2.5 text-end text-ardoise-700">
                    {formaterNombre(g.pcgd_valides)}
                    <span className="text-ardoise-400"> / {formaterNombre(g.communes)}</span>
                  </td>
                  <td className="chiffres px-3 py-2.5 text-end text-ardoise-700">
                    {formaterNombre(g.reclamations_30j)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>

      </>
      )}

      {onglet === 'communes' && (
      <>
      <div role="tablist" aria-label={t('national.communes.vues')} className="mb-4 flex flex-wrap gap-2">
        {(['annuaire', 'carte'] as const).map((v) => (
          <button
            key={v}
            type="button"
            role="tab"
            aria-selected={vueCommunes === v}
            onClick={() => setVueCommunes(v)}
            className={`min-h-11 rounded-lg border px-4 text-sm font-medium ${
              vueCommunes === v
                ? 'border-siipi-600 bg-siipi-600 text-white'
                : 'border-ardoise-300 bg-white text-ardoise-700 hover:bg-ardoise-100'
            }`}
          >
            {t(`national.communes.vue.${v}`)}
          </button>
        ))}
      </div>
      {vueCommunes === 'carte' && <CarteCommunes onOuvrirPortail={ouvrirPortail} />}
      {vueCommunes === 'annuaire' && (
      <>
      {/* -------------------------------------------------------------------
          Recherche dans les 350 communes
          ------------------------------------------------------------------- */}
      <section>
        <div className="mb-3 flex flex-wrap items-baseline justify-between gap-2">
          <h2 className="text-lg font-semibold text-ardoise-900">{t('national.communes.titre')}</h2>
          <BoutonExport chemin="/observatoire/deploiement" />
          <p className="chiffres text-xs text-ardoise-500">
            {t('national.communes.resultats', {
              count: communesFiltrees.length,
              n: formaterNombre(communesFiltrees.length),
            })}
          </p>
        </div>

        <input
          type="search"
          value={recherche}
          onChange={(e) => setRecherche(e.target.value)}
          placeholder={t('national.communes.recherche')}
          className="mb-3 w-full rounded-lg border border-ardoise-300 bg-white px-3 py-2.5 placeholder:text-ardoise-400 focus:border-siipi-500 focus:ring-2 focus:ring-siipi-200 sm:max-w-md"
        />

        {communesFiltrees.length === 0 ? (
          <p className="rounded-xl border border-ardoise-200 bg-white p-6 text-center text-sm text-ardoise-500">
            {t('national.communes.aucunResultat')}
          </p>
        ) : (
          <div className="max-h-[32rem] overflow-y-auto rounded-xl border border-ardoise-200 bg-white">
            <ul>
              {communesFiltrees.map((c) => (
                <li
                  key={c.commune_id}
                  className="flex flex-wrap items-center gap-x-4 gap-y-2 border-b border-ardoise-100 px-4 py-3 last:border-0 hover:bg-siipi-50"
                >
                  {/* Toute la ligne ouvre le portail : c'est le geste attendu
                      quand on vient de trouver une commune dans une liste de
                      350. Un bouton nommé l'accompagne, parce qu'une ligne
                      cliquable sans indice ne se devine pas. */}
                  <button
                    type="button"
                    onClick={() => ouvrirPortail(c.commune_id)}
                    className="min-w-0 flex-1 text-start"
                    title={t('national.communes.ouvrirPortailDe', { nom: c.name })}
                  >
                    <p className="flex flex-wrap items-center gap-2 font-medium text-ardoise-900">
                      {c.name}
                      {c.name_ar && (
                        <span lang="ar" dir="rtl" className="text-sm text-ardoise-500">
                          {c.name_ar}
                        </span>
                      )}
                      {c.is_pilot && (
                        <span className="rounded bg-siipi-100 px-1.5 py-0.5 text-[11px] font-semibold text-siipi-800">
                          {t('national.communes.pilote')}
                        </span>
                      )}
                    </p>
                    <p className="chiffres mt-0.5 text-xs text-ardoise-500">
                      {c.gouvernorat} · {formaterNombre(c.population)} {t('commun.habitants')}
                    </p>
                  </button>
                  <BadgeProvenance provenance={c.donnees_source as Provenance} />
                  <BadgeStatut statut={c.statut as Statut} />
                  <div className="flex gap-2">
                    <button
                      type="button"
                      onClick={() => ouvrirPortail(c.commune_id)}
                      className="min-h-11 rounded-lg bg-siipi-600 px-3 text-sm font-semibold text-white hover:bg-siipi-700"
                    >
                      {t('national.communes.ouvrirPortail')}
                    </button>
                    {/* Les indicateurs d'une commune se consultent dans son portail
                        (onglet « Indicateurs »), pas depuis une ligne de l'annuaire :
                        deux chemins vers le même écran, c'est un de trop. */}
                    {/* Un seul « Modifier » : les contacts de la commune, ses
                        limites et son logo (jalon D, D1), que la FNCT corrige en
                        secours de la commune. */}
                    <button
                      type="button"
                      onClick={() => setCommuneAModifier({ id: c.commune_id, section: 'coordonnees' })}
                      title={t('national.communes.modifierAide')}
                      className="min-h-11 rounded-lg border border-ardoise-300 bg-white px-3 text-sm font-medium text-ardoise-700 hover:bg-ardoise-100"
                    >
                      {t('national.communes.modifier')}
                    </button>
                  </div>
                </li>
              ))}
            </ul>
          </div>
        )}
      </section>
      </>
      )}
      </>
      )}
    </>
  );
}
