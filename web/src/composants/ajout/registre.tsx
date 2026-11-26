// Le registre des formulaires d'ajout (refonte ; SPEC_refonte § 2.2).
//
// UN COMPOSANT PAR TYPE D'OBJET, LE MÊME PARTOUT. Le bouton « Ajouter un
// engin » de l'écran Parc, le catalogue « + Ajouter » et, au lot 3, le panneau
// « ce qui manque » d'un indicateur ouvrent le même formulaire. Sinon, le jour
// où un champ s'ajoute, il s'ajoute à un seul des deux, et deux portes
// d'entrée enregistrent deux choses différentes sous le même nom.
//
// La règle est vérifiée, pas seulement écrite : `appels-creation.json` dit
// quel appel d'API crée chaque type, et `scripts/verifier-ajout.mjs` (lancé
// par `npm run lint`) refuse qu'un de ces appels vive ailleurs que dans un
// seul fichier de ce dossier.
//
// DEUX SORTES D'ENTRÉES. Un FORMULAIRE se remplit où qu'on soit. Un ÉCRAN, lui,
// demande un contexte que le catalogue n'a pas — une pesée se rattache à un
// voyage attendu, une action planifiée à une sélection de points, un secteur
// à une proposition de découpage : l'entrée y conduit plutôt que de faire
// semblant de le remplacer.

import type { ComponentType } from 'react';
import type { NomRegistreSaisi } from '../../lib/api';
import appels from './appels-creation.json';
import { FormulaireAgent } from './FormulaireAgent';
import { FormulaireBoitierGps } from './FormulaireBoitierGps';
import { FormulaireCampagnePesee } from './FormulaireCampagnePesee';
import { FormulaireCaracterisation } from './FormulaireCaracterisation';
import { FormulaireCircuit } from './FormulaireCircuit';
import { FormulaireConstatAssimile } from './FormulaireConstatAssimile';
import { FormulaireContact } from './FormulaireContact';
import { FormulaireConvention } from './FormulaireConvention';
import { FormulaireDensite } from './FormulaireDensite';
import { FormulaireDesserte } from './FormulaireDesserte';
import { FormulaireDocument, type TypeDocumentEmis } from './FormulaireDocument';
import { FormulaireEngin } from './FormulaireEngin';
import { FormulaireEtablissement } from './FormulaireEtablissement';
import { FormulaireGrilleTarifaire } from './FormulaireGrilleTarifaire';
import { FormulaireLieu } from './FormulaireLieu';
import { FormulairePcgd } from './FormulairePcgd';
import { FormulairePoint } from './FormulairePoint';
import { FormulairePublication } from './FormulairePublication';
import { FormulaireRapport } from './FormulaireRapport';
import { FormulaireRegistre } from './FormulaireRegistre';
import { FormulaireSortieCarnet } from './FormulaireSortieCarnet';
import { ImportEtablissements } from './ImportEtablissements';
import { ImportLevees } from './ImportLevees';
import { ImportPesees } from './ImportPesees';
import { ImportContacts, ImportParc, ImportPersonnel } from './ImportsCsv';

/** Les rubriques du catalogue, dans l'ordre où le directeur les cherche (SPEC § 2.2). */
export const RUBRIQUES = ['equipe', 'moyens', 'territoire', 'references', 'actions', 'registres', 'partenaires', 'imports'] as const;
export type Rubrique = (typeof RUBRIQUES)[number];

/** Les types qui ont un formulaire : ceux d'`appels-creation.json`, et eux seuls. */
export type TypeFormulaire = keyof typeof appels;

/** Les écrans du portail communal vers lesquels une entrée peut conduire. */
export type EcranAjout = 'pesees' | 'points' | 'registres' | 'decoupage' | 'comptes' | 'circuits' | 'levees' | 'campagnesPesee';
export type TypeEcran =
  | 'pesee'
  | 'action-planifiee'
  | 'campagne-nettoyage'
  | 'secteur'
  | 'prestataire'
  | 'import-geographique'
  | 'levee'
  | 'pesee-campagne';

export type TypeAjout = TypeFormulaire | TypeEcran;

/**
 * Ce qu'un écran sait déjà de l'objet à créer : une proposition du terrain
 * acceptée (jalon F, F6.5) ouvre le formulaire rempli avec la saisie de
 * l'agent. Le formulaire reste celui du registre ; la commune corrige avant
 * d'enregistrer.
 */
export type Prerempli = {
  nom?: string;
  immatriculation?: string;
  circuitId?: string;
  position?: { lat: number; lng: number };
};

/** L'objet créé, rendu à l'écran qui a ouvert le formulaire (il en a besoin pour s'y référer). */
export type ObjetCree = { id: string };

export type PropsFormulaireAjout = {
  communeId: string;
  onFait: (cree?: ObjetCree) => void | Promise<void>;
  onAnnuler: () => void;
  prerempli?: Prerempli;
};

type Commun = {
  rubrique: Rubrique;
  /** Les rôles qui peuvent ajouter cet objet — ceux que l'API accepte. */
  roles: readonly string[];
};

export type EntreeFormulaire = Commun & { type: TypeFormulaire; Formulaire: ComponentType<PropsFormulaireAjout> };
export type EntreeEcran = Commun & { type: TypeEcran; ecran: EcranAjout };
export type EntreeAjout = EntreeFormulaire | EntreeEcran;

const COMMUNE_ET_FNCT = ['admin_commune', 'super_admin_fnct'] as const;
// La commune tient son PCGD et ses études ; la FNCT les lit (la base le tient).
const COMMUNE = ['admin_commune'] as const;

const registre = (nom: NomRegistreSaisi) => {
  const Formulaire = (p: PropsFormulaireAjout) => <FormulaireRegistre nom={nom} {...p} />;
  Formulaire.displayName = `FormulaireRegistre(${nom})`;
  return Formulaire;
};
const FormulaireProjet = (p: PropsFormulaireAjout) => <FormulairePublication type="projet" {...p} />;
// Les documents à numérotation scellée (lot 16.2) : un seul formulaire, tiré du
// gabarit de chaque type. Émettre est réservé à la commune (la base le tient).
const document = (type: TypeDocumentEmis) => {
  const Formulaire = (p: PropsFormulaireAjout) => <FormulaireDocument type={type} {...p} />;
  Formulaire.displayName = `FormulaireDocument(${type})`;
  return Formulaire;
};

// `Record<TypeFormulaire, …>` : un type d'`appels-creation.json` sans
// formulaire ne compile pas.
const FORMULAIRES: Record<TypeFormulaire, Omit<EntreeFormulaire, 'type'>> = {
  agent: { rubrique: 'equipe', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireAgent },
  engin: { rubrique: 'moyens', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireEngin },
  circuit: { rubrique: 'territoire', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireCircuit },
  point: { rubrique: 'territoire', roles: COMMUNE_ET_FNCT, Formulaire: FormulairePoint },
  lieu: { rubrique: 'territoire', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireLieu },
  pcgd: { rubrique: 'references', roles: COMMUNE, Formulaire: FormulairePcgd },
  caracterisation: { rubrique: 'references', roles: COMMUNE, Formulaire: FormulaireCaracterisation },
  rapport: { rubrique: 'references', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireRapport },
  projet: { rubrique: 'actions', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireProjet },
  'plein-carburant': { rubrique: 'registres', roles: COMMUNE_ET_FNCT, Formulaire: registre('carburant') },
  'fin-de-poste': { rubrique: 'registres', roles: COMMUNE_ET_FNCT, Formulaire: registre('fins-de-poste') },
  'carnet-de-bord': { rubrique: 'registres', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireSortieCarnet },
  incident: { rubrique: 'registres', roles: COMMUNE_ET_FNCT, Formulaire: registre('incidents') },
  'dotation-epi': { rubrique: 'registres', roles: COMMUNE_ET_FNCT, Formulaire: registre('epi') },
  contact: { rubrique: 'partenaires', roles: COMMUNE_ET_FNCT, Formulaire: FormulaireContact },
  // Un établissement (jalon G, lot G2a) : la commune l'inscrit, la FNCT le lit.
  commerce: { rubrique: 'partenaires', roles: COMMUNE, Formulaire: FormulaireEtablissement },
  // Une convention de propreté (jalon G, lot G4a) : la commune la rédige, la FNCT la lit.
  convention: { rubrique: 'partenaires', roles: COMMUNE, Formulaire: FormulaireConvention },
  // Une desserte (jalon G, lot G5a) : l'établissement rattaché à un point d'arrêt d'un circuit ; la FNCT la lit.
  desserte: { rubrique: 'partenaires', roles: COMMUNE, Formulaire: FormulaireDesserte },
  'import-contacts': { rubrique: 'imports', roles: COMMUNE_ET_FNCT, Formulaire: ImportContacts },
  'import-parc': { rubrique: 'imports', roles: COMMUNE_ET_FNCT, Formulaire: ImportParc },
  'import-personnel': { rubrique: 'imports', roles: COMMUNE_ET_FNCT, Formulaire: ImportPersonnel },
  // La liste TCL ou un jeu open data, tels qu'ils sont (jalon G, lot G2b) : le directeur importe, la FNCT lit.
  'import-etablissements': { rubrique: 'imports', roles: COMMUNE, Formulaire: ImportEtablissements },
  // L'export Kobo des levées (lot G5a) : ses lignes deviennent des propositions que la commune valide.
  'import-levees': { rubrique: 'imports', roles: COMMUNE, Formulaire: ImportLevees },
  'ordre-mission': { rubrique: 'equipe', roles: COMMUNE, Formulaire: document('ordre_mission') },
  'bon-travail': { rubrique: 'moyens', roles: COMMUNE, Formulaire: document('bon_travail') },
  'declaration-panne': { rubrique: 'moyens', roles: COMMUNE, Formulaire: document('declaration_panne') },
  // Le connecteur GPS (lot 17.4) : la commune seule rattache un boîtier ; la FNCT lit.
  'boitier-gps': { rubrique: 'moyens', roles: COMMUNE, Formulaire: FormulaireBoitierGps },
  // Les grilles tarifaires des conventions (jalon G, lot G1) : un acte de la commune ; la FNCT lit.
  'grille-tarifaire': { rubrique: 'references', roles: COMMUNE, Formulaire: FormulaireGrilleTarifaire },
  // Une campagne de pesée des assimilés ou des ménages (jalon G, lot G5b) : la commune la mène, la FNCT lit ses résultats.
  'campagne-pesee': { rubrique: 'actions', roles: COMMUNE, Formulaire: FormulaireCampagnePesee },
  // Une densité saisie d'après le guide TADAEEM ou par défaut, avec sa pièce ; celle d'une campagne s'adopte depuis la campagne.
  'densite-assimiles': { rubrique: 'references', roles: COMMUNE, Formulaire: FormulaireDensite },
  // L'export Kobo des pesées d'une campagne d'établissements ouverte : le catalogue fait choisir la campagne.
  'import-pesees': { rubrique: 'imports', roles: COMMUNE, Formulaire: ImportPesees },
  // Un manquement d'un établissement (jalon G, lot G7a) : la commune constate un fait, la FNCT lit.
  'constat-assimile': { rubrique: 'registres', roles: COMMUNE, Formulaire: FormulaireConstatAssimile },
};

const ECRANS: Record<TypeEcran, Omit<EntreeEcran, 'type'>> = {
  secteur: { rubrique: 'territoire', roles: COMMUNE_ET_FNCT, ecran: 'decoupage' },
  'campagne-nettoyage': { rubrique: 'actions', roles: COMMUNE_ET_FNCT, ecran: 'registres' },
  'action-planifiee': { rubrique: 'actions', roles: COMMUNE_ET_FNCT, ecran: 'points' },
  pesee: { rubrique: 'registres', roles: COMMUNE_ET_FNCT, ecran: 'pesees' },
  // Une levée se coche sur la feuille du jour d'un circuit : un formulaire isolé n'aurait ni le jour, ni le voyage.
  levee: { rubrique: 'registres', roles: COMMUNE, ecran: 'levees' },
  // Une pesée de campagne vise un établissement ou un ménage de l'échantillon, dans la période d'une campagne ouverte.
  'pesee-campagne': { rubrique: 'registres', roles: COMMUNE, ecran: 'campagnesPesee' },
  prestataire: { rubrique: 'partenaires', roles: COMMUNE_ET_FNCT, ecran: 'comptes' },
  'import-geographique': { rubrique: 'imports', roles: COMMUNE_ET_FNCT, ecran: 'circuits' },
};

/** Le catalogue entier, rangé par rubrique (l'ordre d'écriture fait foi dans une rubrique). */
export const CATALOGUE: readonly EntreeAjout[] = [
  ...Object.entries(FORMULAIRES).map(([type, e]) => ({ ...e, type }) as EntreeFormulaire),
  ...Object.entries(ECRANS).map(([type, e]) => ({ ...e, type }) as EntreeEcran),
].sort((a, b) => RUBRIQUES.indexOf(a.rubrique) - RUBRIQUES.indexOf(b.rubrique));

/** Le catalogue que voit un rôle : un prestataire ne voit que ce qu'il a le droit d'ajouter. */
export const catalogueDuRole = (role: string | undefined) =>
  CATALOGUE.filter((e) => role !== undefined && e.roles.includes(role));

export function formulaireAjout(type: TypeFormulaire): EntreeFormulaire {
  return { ...FORMULAIRES[type], type };
}
