// Espace du directeur de la propreté.
//
// L'ordre des onglets est celui de sa journée : l'accueil d'abord (ce qui va bien,
// ce qui demande une action), le constat du matin ensuite,
// les réclamations ensuite, la preuve quand il doit rendre des comptes, les
// circuits seulement quand l'organisation change, les comptes en dernier —
// on n'ouvre pas des accès tous les jours.
//
// LA COMMUNE AFFICHÉE. Pour un agent communal, c'est la sienne, et la question
// ne se pose pas. Pour la FNCT, elle se choisit : l'administrateur national a
// accès aux 350 communes, et la base le lui accordait déjà — c'est cet écran
// qui l'en empêchait, en ne lisant que la commune de rattachement du compte.
// Créer un compte par commune pour contourner cela aurait été une réponse à
// une question qui ne se posait pas, et ingérable à 350.

import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { BandeauCommune } from '../composants/communal/BandeauCommune';
import { useAuth } from '../lib/auth';
import { api } from '../lib/api';
import { Accueil } from '../composants/communal/Accueil';
import { ConstatDuJour } from '../composants/communal/ConstatDuJour';
import { Reclamations } from '../composants/communal/Reclamations';
import { Preuve } from '../composants/communal/Preuve';
import { Circuits } from '../composants/communal/Circuits';
import { CarteCommunale } from '../composants/communal/CarteCommunale';
import { Comptes } from '../composants/communal/Comptes';
import { CarnetCarburant } from '../composants/communal/CarnetCarburant';
import { Declassement } from '../composants/communal/Declassement';
import { RegistreDocuments } from '../composants/communal/RegistreDocuments';
import { Parc } from '../composants/communal/Parc';
import { IntegrationGps } from '../composants/communal/IntegrationGps';
import { Personnel } from '../composants/communal/Personnel';
import { Communication } from '../composants/communal/Communication';
import { Pesees } from '../composants/communal/Pesees';
import { PointsSuggeres } from '../composants/communal/PointsSuggeres';
import { RapportsEtudes } from '../composants/communal/RapportsEtudes';
import { MesReferences } from '../composants/communal/MesReferences';
import { CoutComplet } from '../composants/communal/CoutComplet';
import { CoutCollecte } from '../composants/communal/CoutCollecte';
import { ActeursInformels } from '../composants/communal/ActeursInformels';
import { Contacts } from '../composants/communal/Contacts';
import { TableauPoints } from '../composants/communal/TableauPoints';
import { DecoupageCommune } from '../composants/communal/DecoupageCommune';
import { IndicateursCommune } from '../composants/kpi/IndicateursCommune';
import { Registres } from '../composants/registres/Registres';
import { BarreLaterale, type EntreeNavigation } from '../composants/BarreLaterale';
import { Catalogue } from '../composants/ajout/Catalogue';
import { MaCommune } from '../composants/communal/MaCommune';
import { EcranWapla } from '../composants/wapla/EcranWapla';
import { GrillesTarifaires } from '../composants/communal/GrillesTarifaires';
import { Etablissements } from '../composants/communal/Etablissements';
import { Conventions } from '../composants/communal/Conventions';
import { Levees } from '../composants/communal/Levees';
import { CampagnesPesee } from '../composants/communal/CampagnesPesee';
import { ManquementsAssimiles } from '../composants/communal/ManquementsAssimiles';
import { TableauAssimiles } from '../composants/communal/TableauAssimiles';
import { FormulairesTerrain } from '../composants/terrain/FormulairesTerrain';
import { RelevesTerrain } from '../composants/terrain/RelevesTerrain';
import type { EcranAjout } from '../composants/ajout/registre';

type Onglet = 'accueil' | 'constat' | 'carte' | 'decoupage' | 'reclamations' | 'suggestions' | 'preuve' | 'indicateurs' | 'maCommune' | 'coutComplet' | 'coutCollecte' | 'grillesTarifaires' | 'etablissements' | 'conventions' | 'tableauAssimiles' | 'wapla' | 'circuits' | 'formulairesTerrain' | 'relevesTerrain' | 'points' | 'registres' | 'parc' | 'gps' | 'carburant' | 'declassement' | 'documents' | 'personnel' | 'pesees' | 'levees' | 'campagnesPesee' | 'manquements' | 'acteursInformels' | 'communication' | 'rapports' | 'references' | 'contacts' | 'comptes';

// LES CINQ PÔLES, ET CE QUI DÉCIDE DE L'AFFECTATION.
//
// Ce n'est pas la parenté technique qui range un écran, c'est le MOMENT où on
// l'ouvre et l'interlocuteur qu'on a en face. Les pesées vont au terrain parce
// qu'un tonnage se saisit le soir même, rattaché à la tournée qui l'a produit —
// pas au pilotage, où elles ne seraient relues qu'en fin de mois. Le personnel
// va au dépôt parce que c'est le même chef de parc qui répond des agents et des
// engins, au même endroit.
//
// « Administration » n'est pas un sixième pôle métier : c'est le tiroir des
// réglages, posé à part en bas. Forcer « Comptes » dans un pôle métier ferait
// chercher les accès là où personne ne les cherche.
const ENTREES: EntreeNavigation<Onglet>[] = [
  // L'écran d'arrivée (jalon D, lot D2) : il renvoie à tous les autres.
  { cle: 'accueil',       pole: 'cockpit' },
  { cle: 'constat',       pole: 'cockpit' },

  { cle: 'carte',         pole: 'terrain' },
  { cle: 'circuits',      pole: 'terrain' },
  { cle: 'points',        pole: 'terrain' },
  // Les formulaires de terrain (jalon F, F1) : ceux de la commune, les formulaires types, les nationaux affectés.
  { cle: 'formulairesTerrain', pole: 'terrain' },
  // Les collectes reçues du terrain, contrôlées puis intégrées par la commune (jalon F, F6).
  { cle: 'relevesTerrain', pole: 'terrain' },
  { cle: 'pesees',        pole: 'terrain' },
  // Les levées des établissements sous convention (jalon G, lot G5a) : elles se cochent le soir de la tournée, comme une pesée.
  { cle: 'levees',        pole: 'terrain' },
  // Les campagnes de pesée (jalon G, lot G5b) : on pèse chez l'établissement ou au ménage, sur le terrain, jour après jour.
  { cle: 'campagnesPesee', pole: 'terrain' },
  // Les manquements des établissements (jalon G, lot G7a) : constatés sur place, comme une levée ou une pesée.
  { cle: 'manquements',   pole: 'terrain' },
  { cle: 'acteursInformels', pole: 'terrain' },
  { cle: 'preuve',        pole: 'terrain' },

  { cle: 'reclamations',  pole: 'citoyens' },
  { cle: 'suggestions',   pole: 'citoyens' },
  { cle: 'communication', pole: 'citoyens' },
  { cle: 'decoupage',     pole: 'citoyens' },

  { cle: 'parc',          pole: 'flotte' },
  // Le connecteur GPS (lot 17.4) : la commune paramètre son fournisseur, la FNCT consulte.
  { cle: 'gps',           pole: 'flotte' },
  { cle: 'carburant',     pole: 'flotte' },
  { cle: 'declassement',  pole: 'flotte' },
  // Le registre des documents à numérotation scellée (lot 16.2) : imprimer, annuler, voir les trous.
  { cle: 'documents',     pole: 'flotte' },
  { cle: 'registres',     pole: 'flotte' },
  { cle: 'personnel',     pole: 'flotte' },

  { cle: 'maCommune',     pole: 'pilotage' },
  { cle: 'indicateurs',   pole: 'pilotage' },
  { cle: 'rapports',      pole: 'pilotage' },
  { cle: 'references',    pole: 'pilotage' },
  { cle: 'coutComplet',   pole: 'pilotage' },
  // Le coût de collecte que SIIPI calcule de ses registres (lot C), à côté de celui d'une étude.
  { cle: 'coutCollecte',  pole: 'pilotage' },
  // Les tarifs des conventions de propreté (jalon G, lot G1), arrêtés par la commune et approuvés par la tutelle.
  { cle: 'grillesTarifaires', pole: 'pilotage' },
  // Les établissements à conventionner (jalon G, lot G2a), jamais supprimés : fermés.
  { cle: 'etablissements', pole: 'pilotage' },
  { cle: 'conventions', pole: 'pilotage' },
  // Le tableau de bord des assimilés (jalon G, lot G7b) : il se lit en fin de mois, avec les
  // conventions et le coût, pas le soir de la tournée — d'où le pilotage, et pas le terrain.
  { cle: 'tableauAssimiles', pole: 'pilotage' },
  // La couche WaPla : des estimations de planification, à part de SIIPI.
  { cle: 'wapla',         pole: 'pilotage' },

  { cle: 'contacts',      pole: 'administration' },
  { cle: 'comptes',       pole: 'administration' },
];

export function EspaceCommunal({
  /** Commune imposée par l'appelant — l'annuaire national, qui vient de la
      désigner. Absente pour un agent communal, qui n'en a qu'une. */
  communeImposee,
  onChangerCommune,
}: {
  communeImposee?: string | null;
  onChangerCommune?: (communeId: string) => void;
} = {}) {
  const { t } = useTranslation();
  const { utilisateur } = useAuth();
  const [onglet, setOnglet] = useState<Onglet>('accueil');
  // L'indicateur que l'accueil a désigné : l'écran des indicateurs s'ouvre sur son panneau.
  const [indicateurCible, setIndicateurCible] = useState<string | null>(null);
  // L'établissement qu'un constat « à revoir » fait ouvrir, sur ses périodes de fermeture.
  const [etablissementCible, setEtablissementCible] = useState<string | null>(null);
  // Le catalogue « + Ajouter » (refonte, lot 2b). Après un enregistrement,
  // l'écran ouvert se remonte (`version`) : sa liste montre la ligne ajoutée
  // sans qu'on ait à le recharger.
  const [catalogue, setCatalogue] = useState(false);
  const [version, setVersion] = useState(0);
  const [annonce, setAnnonce] = useState<string | null>(null);
  const ouvrirEcran = (ecran: EcranAjout) => {
    // Chaque écran vers lequel le catalogue conduit est un onglet du portail.
    const cible: Onglet = ecran;
    setCatalogue(false);
    setAnnonce(null);
    setEtablissementCible(null);
    setOnglet(cible);
  };

  const estFnct = utilisateur?.role === 'super_admin_fnct';

  // LE SECTEUR INFORMEL N'APPARAÎT PAS TANT QUE SON CADRE N'EST PAS EN VIGUEUR
  // (jalon 13, test de validation). Le projet de décret n'est pas publié : un
  // écran visible, même en lecture seule, le ferait passer pour une obligation
  // faite à la commune. Tant que l'état n'est pas connu, l'entrée reste
  // cachée — elle apparaît un instant plus tard plutôt qu'à tort.
  const [cadreInformelActif, setCadreInformelActif] = useState(false);
  useEffect(() => {
    void api
      .cadreSecteurInformel()
      .then((c) => setCadreInformelActif(c.actif))
      .catch(() => setCadreInformelActif(false));
  }, []);
  const entrees = cadreInformelActif ? ENTREES : ENTREES.filter((e) => e.cle !== 'acteursInformels');
  const [communes, setCommunes] = useState<{ id: string; name: string; gouvernorat?: string | null; activee?: boolean; est_demo?: boolean }[]>([]);
  const [nomCommune, setNomCommune] = useState<string | null>(null);

  useEffect(() => {
    if (!estFnct) return;
    // Avec la commune de démonstration (jumeau numérique) : la FNCT doit
    // pouvoir ouvrir son portail, que l'annuaire national ne montre pas.
    void api
      .communes(true)
      .then((liste) => setCommunes(liste as typeof communes))
      .catch(() => setCommunes([]));
  }, [estFnct]);

  const communeId = estFnct ? (communeImposee ?? null) : (utilisateur?.communeId ?? null);

  // Le nom de la commune ouverte, affiché en tête : sans lui, rien à l'écran
  // ne dit dans quelle commune on travaille, et l'on finit par saisir un
  // constat dans la mauvaise.
  useEffect(() => {
    // La liste des communes est déjà chargée pour le sélecteur : on y prend le
    // nom plutôt que d'ajouter un appel. Tant qu'elle arrive, le bandeau reste
    // sans nom — un instant, et jamais un nom faux.
    setNomCommune(communes.find((c) => c.id === communeId)?.name ?? null);
  }, [communeId, communes]);

  // Les communes pilotes d'abord : ce sont celles sur lesquelles on travaille,
  // et les faire chercher dans une liste de 350 n'a pas de sens.
  const demonstration = communes.filter((c) => c.est_demo);
  const pilotes = communes.filter((c) => c.activee && !c.est_demo);
  const autres = communes.filter((c) => !c.activee && !c.est_demo);
  const enDemo = communes.some((c) => c.id === communeId && c.est_demo);

  const selecteur = estFnct && (
    <div className="mb-6 flex flex-wrap items-end gap-3 rounded-xl border border-siipi-200 bg-siipi-50 p-3">
      <label className="min-w-64 flex-1">
        <span className="text-sm font-medium text-ardoise-700">
          {t('communal.choisirCommune')}
          {nomCommune && <span className="ms-2 font-semibold text-siipi-800">{nomCommune}</span>}
        </span>
        <select
          value={communeId ?? ''}
          onChange={(e) => e.target.value && onChangerCommune?.(e.target.value)}
          className="mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 bg-white px-3 text-base"
        >
          <option value="">{t('communal.aucuneCommune')}</option>
          {pilotes.length > 0 && (
            <optgroup label={t('communal.communesPilotes')}>
              {pilotes.map((c) => (
                <option key={c.id} value={c.id}>{c.name}</option>
              ))}
            </optgroup>
          )}
          {demonstration.length > 0 && (
            <optgroup label={t('communal.demo.groupe')}>
              {demonstration.map((c) => (
                <option key={c.id} value={c.id}>{c.name}</option>
              ))}
            </optgroup>
          )}
          {autres.length > 0 && (
            <optgroup label={t('communal.autresCommunes')}>
              {autres.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                  {c.gouvernorat ? ` — ${c.gouvernorat}` : ''}
                </option>
              ))}
            </optgroup>
          )}
        </select>
      </label>
      <p className="text-xs text-ardoise-600">{t('communal.choisirCommuneAide')}</p>
    </div>
  );

  if (!communeId) {
    return (
      <div className="mx-auto max-w-[1100px] px-4 py-6 sm:px-6">
        {selecteur}
        <p className="rounded-xl border border-amber-300 bg-amber-50 p-6 text-sm text-amber-900">
          {estFnct ? t('communal.choisirPourCommencer') : t('communal.sansCommune')}
        </p>
      </div>
    );
  }

  return (
    // Plus large qu'avant : la carte unifiée du pôle Terrain a besoin de place,
    // et la barre latérale en prend déjà une part sur poste fixe.
    <div className="mx-auto max-w-[1400px] px-4 py-6 sm:px-6">
      {selecteur}
      <BandeauCommune communeId={communeId} />
      {/* Sur CHAQUE écran du portail de démonstration, et collée en haut :
          une capture d'écran du jumeau ne doit jamais pouvoir passer pour
          les chiffres d'une commune réelle (FEUILLE_DE_ROUTE.md § 6bis). */}
      {enDemo && (
        <div
          role="status"
          className="sticky top-0 z-20 mb-4 rounded-xl border-2 border-amber-400 bg-amber-100 px-4 py-3 text-sm text-amber-950 shadow-sm"
        >
          <p className="font-bold">{t('communal.demo.banniereTitre')}</p>
          <p className="mt-0.5">{t('communal.demo.banniereTexte')}</p>
        </div>
      )}
      {/* En colonne sur téléphone : la barre du menu AU-DESSUS du contenu. En
          ligne, elle se rangeait à côté et écrasait l'écran dans une colonne
          étroite. Côte à côte seulement en grand (lg), où la barre est posée. */}
      <div className="flex flex-col lg:flex-row lg:gap-4">
        <BarreLaterale
          entrees={entrees}
          actif={onglet}
          onChoisir={(o) => {
            setAnnonce(null);
            setIndicateurCible(null);
            setEtablissementCible(null);
            setOnglet(o);
          }}
          libelle={t('communal.navigation')}
          etiquette={(cle) => t(`communal.onglets.${cle}`)}
        />
        {/* « isolate » : les cartes Leaflet (calques jusqu'à z-1000) restent
            sous le bouton flottant, le tiroir et le catalogue. */}
        <div className="isolate min-w-0 flex-1 pb-20 sm:pb-0">

      {/* « + Ajouter », toujours au même endroit : en tête du contenu, et, sur
          téléphone, en bouton flottant (à droite en français, à gauche en
          arabe — « end »). */}
      <div className="mb-3 flex flex-wrap items-center justify-end gap-3">
        {annonce && (
          <p role="status" className="me-auto rounded-lg border border-siipi-300 bg-siipi-50 px-3 py-2 text-sm text-siipi-900">
            {annonce}
          </p>
        )}
        <button
          type="button"
          onClick={() => setCatalogue(true)}
          className="hidden min-h-11 items-center gap-1 rounded-lg bg-siipi-600 px-4 text-sm font-semibold text-white shadow-sm hover:bg-siipi-700 sm:inline-flex"
        >
          <span aria-hidden="true">+</span> {t('ajout.catalogue.bouton')}
        </button>
      </div>

      {/* La clé force le remontage à chaque changement de commune : sans elle,
          un écran garderait les données de la commune précédente le temps de
          son rechargement, et on lirait Sfax sous le nom de Nabeul. */}
      <div key={`${communeId}-${version}`}>
        {onglet === 'accueil' && (
          <Accueil
            communeId={communeId}
            fnct={estFnct}
            // Chaque ligne de l'accueil mène à un écran du menu : une clé inconnue est ignorée.
            onOuvrirEcran={(ecran) => {
              const cible = entrees.find((e) => e.cle === ecran);
              if (!cible) return;
              // La cible d'un établissement ne vaut que pour le lien qui l'a posée.
              setEtablissementCible(null);
              setOnglet(cible.cle);
            }}
            onOuvrirIndicateur={(code) => {
              setIndicateurCible(code);
              setOnglet('indicateurs');
            }}
          />
        )}
        {onglet === 'constat' && <ConstatDuJour communeId={communeId} />}
        {onglet === 'carte' && <CarteCommunale communeId={communeId} />}
        {onglet === 'decoupage' && <DecoupageCommune communeId={communeId} />}
        {onglet === 'reclamations' && <Reclamations communeId={communeId} />}
        {onglet === 'suggestions' && <PointsSuggeres communeId={communeId} />}
        {onglet === 'preuve' && <Preuve communeId={communeId} />}
        {onglet === 'indicateurs' && (
          <IndicateursCommune
            communeId={communeId}
            fnct={estFnct}
            codeInitial={indicateurCible}
            // « Ce qui manque » peut conduire à un écran (pesées, parc…) : seule
            // une entrée du menu est acceptée.
            onOuvrirEcran={(ecran) => {
              const cible = entrees.find((e) => e.cle === ecran);
              if (!cible) return;
              // La cible d'un établissement ne vaut que pour le lien qui l'a posée.
              setEtablissementCible(null);
              setOnglet(cible.cle);
            }}
          />
        )}
        {onglet === 'maCommune' && (
          <MaCommune
            communeId={communeId}
            fnct={estFnct}
            onOuvrirEcran={(ecran) => {
              const cible = entrees.find((e) => e.cle === ecran);
              if (!cible) return;
              // La cible d'un établissement ne vaut que pour le lien qui l'a posée.
              setEtablissementCible(null);
              setOnglet(cible.cle);
            }}
          />
        )}
        {onglet === 'circuits' && <Circuits communeId={communeId} />}
        {onglet === 'points' && <TableauPoints communeId={communeId} />}
        {onglet === 'formulairesTerrain' && <FormulairesTerrain communeId={communeId} fnct={estFnct} />}
        {onglet === 'relevesTerrain' && <RelevesTerrain communeId={communeId} fnct={estFnct} />}
        {onglet === 'registres' && <Registres communeId={communeId} />}
        {onglet === 'parc' && <Parc communeId={communeId} />}
        {onglet === 'gps' && <IntegrationGps communeId={communeId} fnct={estFnct} />}
        {onglet === 'carburant' && <CarnetCarburant communeId={communeId} />}
        {onglet === 'declassement' && <Declassement communeId={communeId} />}
        {onglet === 'documents' && <RegistreDocuments communeId={communeId} />}
        {onglet === 'personnel' && <Personnel communeId={communeId} />}
        {onglet === 'pesees' && <Pesees communeId={communeId} />}
        {onglet === 'levees' && <Levees communeId={communeId} />}
        {onglet === 'campagnesPesee' && <CampagnesPesee communeId={communeId} />}
        {onglet === 'manquements' && (
          <ManquementsAssimiles
            communeId={communeId}
            onOuvrirEtablissement={(id) => {
              setEtablissementCible(id);
              setOnglet('etablissements');
            }}
          />
        )}
        {onglet === 'communication' && <Communication communeId={communeId} />}
        {onglet === 'rapports' && <RapportsEtudes communeId={communeId} />}
        {onglet === 'references' && <MesReferences communeId={communeId} fnct={estFnct} />}
        {onglet === 'coutComplet' && <CoutComplet communeId={communeId} />}
        {onglet === 'coutCollecte' && <CoutCollecte communeId={communeId} />}
        {onglet === 'grillesTarifaires' && <GrillesTarifaires communeId={communeId} />}
        {onglet === 'etablissements' && <Etablissements communeId={communeId} cibleId={etablissementCible} onCibleMontree={() => setEtablissementCible(null)} />}
        {onglet === 'conventions' && <Conventions communeId={communeId} />}
        {onglet === 'tableauAssimiles' && <TableauAssimiles communeId={communeId} />}
        {onglet === 'wapla' && <EcranWapla communeId={communeId} fnct={estFnct} />}
        {onglet === 'acteursInformels' && cadreInformelActif && <ActeursInformels communeId={communeId} />}
        {onglet === 'contacts' && <Contacts communeId={communeId} />}
        {onglet === 'comptes' && <Comptes communeId={communeId} />}
        </div>
        </div>
      </div>

      <button
        type="button"
        onClick={() => setCatalogue(true)}
        aria-label={t('ajout.catalogue.bouton')}
        className="fixed bottom-4 end-4 z-30 flex size-14 items-center justify-center rounded-full bg-siipi-600 text-3xl font-light text-white shadow-lg hover:bg-siipi-700 sm:hidden"
      >
        <span aria-hidden="true">+</span>
      </button>

      {catalogue && (
        <Catalogue
          communeId={communeId}
          role={utilisateur?.role}
          onFermer={() => setCatalogue(false)}
          onOuvrirEcran={ouvrirEcran}
          onEnregistre={(type, fermer) => {
            setVersion((v) => v + 1);
            setAnnonce(t('ajout.catalogue.enregistre', { objet: t(`ajout.types.${type}`) }));
            if (fermer) setCatalogue(false);
          }}
        />
      )}
    </div>
  );
}
