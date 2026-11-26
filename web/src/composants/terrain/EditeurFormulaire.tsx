// L'éditeur simple de formulaires de terrain (jalon F, F1b) : concevoir dans SIIPI
// les formulaires courants, sans passer par Kobo.
//
// UN ARBRE DE LA DÉFINITION, RIEN D'AUTRE. L'éditeur manipule les nœuds du format
// `siipi-formulaire/1` (docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md) ; il ne
// juge pas le formulaire. « Contrôler » et « Enregistrer » envoient l'arbre à l'API,
// qui l'écrit en XLSForm et le relit par le contrôle du téléversement (F1) : les
// refus sont ceux de F1, rattachés ici à la question qu'ils visent. Un éditeur qui
// aurait ses propres règles finirait par accepter ce que le téléphone refuserait.
//
// LES BLOCS DE SIIPI sont posés prêts à l'emploi : le trajet (la trace de la
// session et ses deux réglages), le tronçon, le point, et les listes servies
// siipi_engins, siipi_circuits, siipi_points. La liste du personnel n'est PAS
// proposée : aucun nom d'agent n'est servi au téléphone tant que la FNCT n'a pas
// tranché (DECISIONS_2026-11-12.md § 3, point ouvert 2). Un élément neutralisé
// venu d'un formulaire de la FNCT reste à sa place, verrouillé, avec son motif.
//
// LA LOGIQUE SIMPLE SE CHOISIT PAR DES MENUS : obligatoire, et « afficher si » une
// autre question a telle réponse. Une condition écrite dans Kobo, que les menus ne
// savent pas dire, est gardée telle quelle et montrée en clair ; on peut l'effacer.
//
// LA LOGIQUE AVANCÉE (F8.1) — contraintes, calculs, listes en cascade — se choisit
// aussi par des menus (LogiqueAvancee.tsx), que l'API écrit en expression XLSForm ;
// un éditeur d'expression en texte reste ouvert, contrôlé par le serveur.
//
// UN XLSFORM S'OUVRE DANS L'ÉDITEUR (F8.2) : importé, ou une version déjà gardée.
// L'API dit s'il s'enregistrerait à l'identique ; un écart est montré avant
// d'enregistrer, jamais corrigé en silence.

import { useEffect, useMemo, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import {
  api,
  ErreurApi,
  type ColonneLogique,
  type ConstatEditionFormulaire,
  type ControleEditionFormulaire,
  type DefinitionEditee,
  type ExpressionEditeur,
  type LogiqueEditeur,
} from '../../lib/api';
import { ApercuFormulaire, type DefinitionFormulaire } from './ApercuFormulaire';
import { LogiqueAvancee, type QuestionConnue } from './LogiqueAvancee';

type Libelle = { fr: string | null; ar: string | null };
export type NoeudEdite = {
  cle: string;
  type: string;
  nom: string;
  libelle?: Libelle | null;
  indice?: Libelle | null;
  requis?: boolean;
  message_requis?: Libelle | null;
  relevant?: string | null;
  contrainte?: string | null;
  message_contrainte?: Libelle | null;
  calcul?: string | null;
  filtre_choix?: string | null;
  defaut?: string | null;
  parametres?: Record<string, string>;
  liste?: string | null;
  liste_siipi?: string | null;
  fichier?: string | null;
  neutralise?: { motif_fr: string; motif_ar: string; point_ouvert: string } | null;
  enfants?: NoeudEdite[];
};
type Choix = { nom: string; libelle: Libelle; colonnes?: Record<string, string> };
type Etat = {
  formulaire: { id: string; titre: Libelle; version: string | null; langue_defaut: 'fr' | 'ar' };
  questions: NoeudEdite[];
  listes: Record<string, Choix[]>;
  trace: { reglage_kobo?: string | null } | null;
};
type Chemin = number[];

type Logiques = Record<string, Partial<Record<ColonneLogique, LogiqueEditeur | null>>>;
/** Ce que l'API dit d'une définition ouverte dans l'éditeur (F8.2). */
type Ouverture = { sansPerte: boolean; ecarts: string[]; logiques: Record<string, unknown> };

/** D'où part l'éditeur : un formulaire vide, une version d'un formulaire, un formulaire type, ou un XLSForm importé. */
export type DepartEditeur =
  | { mode: 'nouveau' }
  | { mode: 'version'; formulaireId: string; code: string; versionId: string; etat: string; origine: string; definition: unknown; ouverture?: Ouverture }
  | { mode: 'type'; versionId: string; definition: unknown; ouverture?: Ouverture }
  | { mode: 'import'; fichier: { id: string; nom: string; sha256: string }; definition: unknown; ouverture: Ouverture };

const LISTES_SERVIES = ['siipi_engins', 'siipi_circuits', 'siipi_points'] as const;
const TYPES_COURANTS = ['text', 'integer', 'decimal', 'date', 'datetime', 'select_one', 'select_multiple', 'image', 'audio', 'geopoint', 'note', 'calculate'] as const;
/** Les questions qui reçoivent une contrainte, un filtre de choix (le calcul est propre à « Calcul »). */
const AVEC_CONTRAINTE = new Set(['text', 'integer', 'decimal', 'date', 'datetime', 'select_one', 'select_multiple', 'select_one_from_file', 'geopoint']);
const AVEC_FILTRE = new Set(['select_one', 'select_multiple', 'select_one_from_file']);
const METADONNEES = new Set(['start', 'end', 'today']);
const REGLAGES_TRACE = new Set(['trajet_intervalle_s', 'trajet_distance_m']);

let compteur = 0;
const nouvelleCle = () => `n${++compteur}`;

/** Une définition reçue (gardée par SIIPI), ramenée à l'état de l'éditeur. */
function versEtat(def: unknown): Etat {
  const d = def as {
    formulaire: { id: string; titre: Libelle; version: string | null; langue_defaut?: 'fr' | 'ar' };
    questions: Omit<NoeudEdite, 'cle'>[];
    listes?: Record<string, Choix[]>;
    trace?: { reglage_kobo?: string | null } | null;
  };
  const cles = (q: Omit<NoeudEdite, 'cle'>): NoeudEdite => ({ ...q, cle: nouvelleCle(), ...(q.enfants ? { enfants: q.enfants.map(cles) } : {}) });
  return {
    formulaire: { id: d.formulaire.id, titre: d.formulaire.titre, version: null, langue_defaut: d.formulaire.langue_defaut ?? 'fr' },
    questions: d.questions.map(cles),
    listes: d.listes ?? {},
    trace: d.trace ? { reglage_kobo: d.trace.reglage_kobo ?? null } : null,
  };
}

function* tous(noeuds: NoeudEdite[]): Generator<NoeudEdite> {
  for (const q of noeuds) {
    yield q;
    if (q.enfants) yield* tous(q.enfants);
  }
}

/** L'état de l'éditeur, tel que l'API le reçoit : sans clé d'écran, avec les seules listes employées. */
function versDefinition(e: Etat): DefinitionEditee {
  const sansCle = ({ cle: _cle, neutralise: _n, enfants, ...q }: NoeudEdite): Record<string, unknown> => ({
    ...q,
    ...(enfants ? { enfants: enfants.map(sansCle) } : {}),
  });
  const employees = new Set([...tous(e.questions)].map((q) => q.liste).filter((l): l is string => !!l));
  return {
    formulaire: { ...e.formulaire, version: e.formulaire.version },
    questions: e.questions.map(sansCle),
    listes: Object.fromEntries(Object.entries(e.listes).filter(([l]) => employees.has(l))),
    trace: e.trace,
  };
}

// --- L'arbre, par chemins ----------------------------------------------------
function lire(noeuds: NoeudEdite[], c: Chemin): NoeudEdite | null {
  let liste = noeuds;
  let q: NoeudEdite | null = null;
  for (const i of c) {
    q = liste[i] ?? null;
    if (!q) return null;
    liste = q.enfants ?? [];
  }
  return q;
}
/** La liste qui contient le nœud au chemin c, modifiée par f ; le reste de l'arbre recopié tel quel. */
function changerListe(noeuds: NoeudEdite[], parent: Chemin, f: (l: NoeudEdite[]) => NoeudEdite[]): NoeudEdite[] {
  if (parent.length === 0) return f(noeuds);
  const [i, ...reste] = parent;
  return noeuds.map((q, k) => (k === i ? { ...q, enfants: changerListe(q.enfants ?? [], reste, f) } : q));
}
const parentDe = (c: Chemin) => c.slice(0, -1);
/** Le chemin de la question de ce nom ; null si elle n'est pas dans l'arbre. */
function cheminDe(noeuds: NoeudEdite[], nom: string, c: Chemin = []): Chemin | null {
  for (let i = 0; i < noeuds.length; i++) {
    if (noeuds[i].nom === nom) return [...c, i];
    const r = noeuds[i].enfants ? cheminDe(noeuds[i].enfants!, nom, [...c, i]) : null;
    if (r) return r;
  }
  return null;
}
const dernier = (c: Chemin) => c[c.length - 1];

export function EditeurFormulaire({
  communeId,
  fnct,
  depart,
  onFermer,
  onEnregistre,
}: {
  communeId: string | null;
  fnct: boolean;
  depart: DepartEditeur;
  onFermer: () => void;
  onEnregistre: (formulaireId: string, message: string) => void;
}) {
  const { t, i18n } = useTranslation();
  const ar = i18n.language.startsWith('ar');
  const [etat, setEtat] = useState<Etat>(() =>
    depart.mode === 'nouveau'
      ? { formulaire: { id: '', titre: { fr: '', ar: '' }, version: null, langue_defaut: 'fr' }, questions: [], listes: {}, trace: null }
      : versEtat(depart.definition)
  );
  const [selection, setSelection] = useState<Chemin | null>(null);
  const [controle, setControle] = useState<ControleEditionFormulaire | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [enCours, setEnCours] = useState(false);
  const [apercu, setApercu] = useState(false);
  // La logique relue, par la CLÉ d'écran de la question, pas par son nom : renommer une
  // question ne doit pas lui faire perdre son menu (elle s'afficherait « texte seulement »).
  const [logiques, setLogiques] = useState<Logiques>(() => {
    if (depart.mode === 'nouveau') return {};
    const parNom = (depart.ouverture?.logiques ?? {}) as Logiques;
    return Object.fromEntries([...tous(etat.questions)].filter((q) => parNom[q.nom]).map((q) => [q.cle, parNom[q.nom]]));
  });
  const ouverture = depart.mode === 'nouveau' ? null : depart.ouverture ?? null;
  const cadre = useRef<HTMLDivElement>(null);
  // Ouvert depuis le bas de l'écran (une version, un formulaire type) : il vient sous les yeux.
  // Entre accolades : scrollIntoView rend une promesse dans les navigateurs récents, et un
  // effet qui rend autre chose qu'une fonction fait tomber l'écran à sa fermeture.
  useEffect(() => {
    void cadre.current?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }, []);

  const existant = depart.mode === 'version';
  const brouillonEditeur = depart.mode === 'version' && depart.etat === 'brouillon' && depart.origine === 'editeur';
  const noms = useMemo(() => new Set([...tous(etat.questions)].map((q) => q.nom)), [etat.questions]);
  const choisi = selection ? lire(etat.questions, selection) : null;
  const texte = (l: Libelle | null | undefined) => (l ? (ar ? l.ar || l.fr : l.fr || l.ar) ?? '' : '');

  const modifier = (f: (e: Etat) => Etat) => {
    setEtat(f);
    setControle(null);
  };
  const nomLibre = (base: string, pris = noms) => {
    if (!pris.has(base)) return base;
    let i = 2;
    while (pris.has(`${base}_${i}`)) i++;
    return `${base}_${i}`;
  };

  // --- Poser un nœud : après la sélection, ou dans le groupe sélectionné ---------
  const poser = (nouveaux: NoeudEdite[], racine = false) => {
    let parent: Chemin = [];
    let indice = etat.questions.length;
    const sel = selection && !racine ? lire(etat.questions, selection) : null;
    if (sel && selection) {
      if (sel.type === 'groupe' || sel.type === 'repetition') {
        parent = selection;
        indice = (sel.enfants ?? []).length;
      } else {
        parent = parentDe(selection);
        indice = dernier(selection) + 1;
      }
    }
    modifier((e) => ({ ...e, questions: changerListe(e.questions, parent, (l) => [...l.slice(0, indice), ...nouveaux, ...l.slice(indice)]) }));
    setSelection([...parent, indice]);
  };
  const libelles = (cle: string): Libelle => ({ fr: t(`editeurFormulaire.defauts.${cle}`, { lng: 'fr' }), ar: t(`editeurFormulaire.defauts.${cle}`, { lng: 'ar' }) });

  const ajouterType = (type: string) => {
    const base = { calculate: 'calcul', text: 'texte', integer: 'entier', decimal: 'nombre', date: 'date', datetime: 'date_heure', select_one: 'choix', select_multiple: 'choix_multiples', image: 'photo', audio: 'son', geopoint: 'position', note: 'note', groupe: 'groupe', repetition: 'repetition' }[type] ?? type;
    const nom = nomLibre(base);
    // Un calcul n'a pas de libellé : l'agent ne le voit pas ; il se règle dans la logique avancée.
    const noeud: NoeudEdite = type === 'calculate' ? { cle: nouvelleCle(), type, nom } : { cle: nouvelleCle(), type, nom, libelle: libelles(`type_${type}`) };
    if (type === 'groupe' || type === 'repetition') noeud.enfants = [];
    if (type === 'select_one' || type === 'select_multiple') {
      noeud.liste = nom;
      modifier((e) => ({ ...e, listes: { ...e.listes, [nom]: [{ nom: 'oui', libelle: libelles('oui') }, { nom: 'non', libelle: libelles('non') }] } }));
    }
    poser([noeud]);
  };

  const ajouterBloc = (bloc: 'trajet' | 'troncon' | 'point' | (typeof LISTES_SERVIES)[number]) => {
    setErreur(null);
    if ((bloc === 'trajet' || bloc === 'troncon' || bloc === 'point') && noms.has(bloc)) {
      setErreur(t('editeurFormulaire.blocUnique', { bloc: t(`editeurFormulaire.blocs.${bloc}`) }));
      return;
    }
    if (bloc === 'trajet') {
      // À la racine : un trajet par session. Ses deux réglages sont des calculate réservés
      // (cadrage F0 § 4.3, option B, point toujours ouvert).
      poser(
        [
          { cle: nouvelleCle(), type: 'geotrace', nom: 'trajet', libelle: libelles('trajet') },
          { cle: nouvelleCle(), type: 'calculate', nom: 'trajet_intervalle_s', calcul: '5' },
          { cle: nouvelleCle(), type: 'calculate', nom: 'trajet_distance_m', calcul: "''" },
        ],
        true
      );
      return;
    }
    if (bloc === 'troncon') {
      const nom = nomLibre('etat_troncon');
      modifier((e) => ({ ...e, listes: { ...e.listes, [nom]: [{ nom: 'propre', libelle: libelles('propre') }, { nom: 'sale', libelle: libelles('sale') }] } }));
      poser(
        [{ cle: nouvelleCle(), type: 'groupe', nom: 'troncon', libelle: libelles('troncon'), enfants: [{ cle: nouvelleCle(), type: 'select_one', nom, liste: nom, requis: true, libelle: libelles('etat_troncon') }] }],
        true
      );
      return;
    }
    if (bloc === 'point') {
      const position = nomLibre('position_point');
      const type = nomLibre('type_point');
      const photo = nomLibre('photo_point');
      modifier((e) => ({
        ...e,
        listes: { ...e.listes, [type]: [{ nom: 'point_noir', libelle: libelles('point_noir') }, { nom: 'point_collecte', libelle: libelles('point_collecte') }] },
      }));
      poser(
        [
          {
            cle: nouvelleCle(), type: 'repetition', nom: 'point', libelle: libelles('point'),
            enfants: [
              { cle: nouvelleCle(), type: 'geopoint', nom: position, requis: true, libelle: libelles('position') },
              { cle: nouvelleCle(), type: 'select_one', nom: type, liste: type, requis: true, libelle: libelles('type_point') },
              { cle: nouvelleCle(), type: 'image', nom: photo, libelle: libelles('photo') },
            ],
          },
        ],
        true
      );
      return;
    }
    const base = { siipi_engins: 'engin', siipi_circuits: 'circuit', siipi_points: 'point_connu' }[bloc];
    poser([{ cle: nouvelleCle(), type: 'select_one_from_file', nom: nomLibre(base), fichier: `${bloc}.csv`, libelle: libelles(base) }]);
  };

  // --- Ordonner, dupliquer, supprimer ---------------------------------------
  const deplacer = (c: Chemin, sens: -1 | 1) => {
    const i = dernier(c);
    const voisins = lire(etat.questions, parentDe(c))?.enfants ?? (c.length === 1 ? etat.questions : []);
    const j = i + sens;
    if (j < 0 || j >= voisins.length) return;
    modifier((e) => ({
      ...e,
      questions: changerListe(e.questions, parentDe(c), (l) => {
        const copie = [...l];
        [copie[i], copie[j]] = [copie[j], copie[i]];
        return copie;
      }),
    }));
    setSelection([...parentDe(c), j]);
  };
  const dupliquer = (c: Chemin) => {
    const q = lire(etat.questions, c);
    if (!q) return;
    if (q.nom === 'trajet' || q.nom === 'troncon' || q.nom === 'point' || REGLAGES_TRACE.has(q.nom)) {
      setErreur(t('editeurFormulaire.blocUnique', { bloc: q.nom }));
      return;
    }
    const pris = new Set(noms);
    const listesCopiees: Record<string, Choix[]> = {};
    const copier = (n: NoeudEdite): NoeudEdite => {
      const nom = nomLibre(n.nom, pris);
      pris.add(nom);
      const copie: NoeudEdite = { ...n, cle: nouvelleCle(), nom, ...(n.enfants ? { enfants: n.enfants.map(copier) } : {}) };
      // Une liste de choix propre à la question se copie avec elle ; une liste partagée reste partagée.
      if (n.liste && n.liste === n.nom && etat.listes[n.liste]) {
        listesCopiees[nom] = etat.listes[n.liste].map((x) => ({ ...x }));
        copie.liste = nom;
      }
      return copie;
    };
    const copie = copier(q);
    modifier((e) => ({
      ...e,
      listes: { ...e.listes, ...listesCopiees },
      questions: changerListe(e.questions, parentDe(c), (l) => [...l.slice(0, dernier(c) + 1), copie, ...l.slice(dernier(c) + 1)]),
    }));
    setSelection([...parentDe(c), dernier(c) + 1]);
  };
  const supprimer = (c: Chemin) => {
    const q = lire(etat.questions, c);
    if (!q || !window.confirm(t('editeurFormulaire.confirmerSuppression', { nom: q.nom }))) return;
    modifier((e) => {
      let questions = changerListe(e.questions, parentDe(c), (l) => l.filter((_, k) => k !== dernier(c)));
      // Le trajet emporte ses réglages : sans lui, ils seraient sans effet.
      if (q.nom === 'trajet') questions = questions.filter((x) => !REGLAGES_TRACE.has(x.nom));
      return { ...e, questions };
    });
    setSelection(null);
  };
  const changer = (c: Chemin, champs: Partial<NoeudEdite>) =>
    modifier((e) => ({ ...e, questions: changerListe(e.questions, parentDe(c), (l) => l.map((q, k) => (k === dernier(c) ? { ...q, ...champs } : q))) }));

  // F8.1 : l'expression rendue par l'API est posée telle quelle ; le compteur d'une
  // répétition (nombre de répétitions) va dans sa répétition, s'il n'y est pas déjà.
  // Sans réponse (r nul), la colonne est effacée.
  const appliquerLogique = (cle: string, nom: string, colonne: ColonneLogique, r: ExpressionEditeur | null, message: Libelle | null) => {
    modifier((e) => {
      const c = cheminDe(e.questions, nom);
      if (!c) return e;
      const champs: Partial<NoeudEdite> = { [colonne]: r?.expression ?? null, ...(colonne === 'contrainte' ? { message_contrainte: r ? message : null } : {}) };
      let questions = changerListe(e.questions, parentDe(c), (l) => l.map((q, k) => (k === dernier(c) ? { ...q, ...champs } : q)));
      for (const a of r?.auxiliaires ?? []) {
        const noeud = a.noeud as Omit<NoeudEdite, 'cle'>;
        const repetition = cheminDe(questions, a.repetition);
        if (!repetition || cheminDe(questions, noeud.nom)) continue;
        questions = changerListe(questions, repetition, (l) => [...l, { ...noeud, cle: nouvelleCle() }]);
      }
      return { ...e, questions };
    });
    setLogiques((l) => ({ ...l, [cle]: { ...l[cle], [colonne]: (r?.logique ?? null) as LogiqueEditeur | null } }));
  };
  // Ce que les menus proposent : chaque question, et la répétition qui la contient.
  const questionsConnues = useMemo(() => {
    const sortie: QuestionConnue[] = [];
    const parcourir = (l: NoeudEdite[], repetition: string | null) => {
      for (const q of l) {
        if (!METADONNEES.has(q.type) && !q.neutralise && q.type !== 'note') sortie.push({ nom: q.nom, type: q.type, repetition, liste: q.liste ?? null });
        if (q.enfants) parcourir(q.enfants, q.type === 'repetition' ? q.nom : repetition);
      }
    };
    parcourir(etat.questions, null);
    return sortie;
  }, [etat.questions]);

  // --- Contrôler, enregistrer -----------------------------------------------
  const echec = (err: unknown) => setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
  const controler = async () => {
    setErreur(null);
    setEnCours(true);
    try {
      setControle(await api.controlerDefinitionFormulaire(versDefinition(etat)));
    } catch (err) {
      echec(err);
    } finally {
      setEnCours(false);
    }
  };
  const enregistrer = async () => {
    setErreur(null);
    setEnCours(true);
    try {
      const definition = versDefinition(etat);
      // Le contrôle d'abord : ses erreurs se rattachent aux questions, et rien n'est
      // enregistré. L'enregistrement le refait côté serveur de toute façon.
      const c = await api.controlerDefinitionFormulaire(definition);
      if (!c.valide) {
        setControle(c);
        return;
      }
      // La version dit d'où elle part (F8.2) : la version ouverte, ou le fichier importé.
      const r =
        depart.mode === 'version'
          ? brouillonEditeur
            ? await api.reenregistrerBrouillonEditeur(depart.versionId, definition)
            : await api.versionEditeurFormulaire(depart.formulaireId, { definition, editeDepuisVersionId: depart.versionId })
          : await api.creerFormulaireEditeur(fnct ? null : communeId, {
              definition,
              ...(depart.mode === 'type' ? { depuisVersionId: depart.versionId } : {}),
              ...(depart.mode === 'import' ? { importe: { id: depart.fichier.id } } : {}),
            });
      onEnregistre(r.formulaireId, t(brouillonEditeur ? 'editeurFormulaire.reenregistre' : 'editeurFormulaire.enregistre', { n: r.version.numero }));
    } catch (err) {
      echec(err);
    } finally {
      setEnCours(false);
    }
  };

  // Un constat mène à sa question : on la sélectionne.
  const allerA = (element: string | null) => {
    if (!element) return;
    const c = cheminDe(etat.questions, element);
    if (c) setSelection(c);
  };
  const constatsDe = (nom: string) => controle?.erreurs.filter((e) => e.element === nom) ?? [];

  // --- Rendu de l'arbre -------------------------------------------------------
  const ligne = (q: NoeudEdite, c: Chemin) => {
    const actif = selection?.join('.') === c.join('.');
    const fautes = constatsDe(q.nom).length;
    const meta = METADONNEES.has(q.type) || REGLAGES_TRACE.has(q.nom);
    return (
      <li key={q.cle}>
        <div
          className={`flex flex-wrap items-center gap-2 rounded-lg border px-2 py-1.5 text-sm ${actif ? 'border-siipi-500 bg-siipi-50' : 'border-ardoise-200 bg-white'} ${q.neutralise ? 'opacity-60' : ''}`}
        >
          <button type="button" onClick={() => setSelection(c)} className="min-h-9 flex-1 text-start">
            <span className="font-medium text-ardoise-900">{meta ? t(`editeurFormulaire.reglages.${REGLAGES_TRACE.has(q.nom) ? q.nom : q.type}`) : texte(q.libelle) || q.nom}</span>
            <span className="ms-2 font-mono text-xs text-ardoise-500">{q.nom}</span>
            <span className="ms-2 rounded bg-ardoise-100 px-1.5 py-0.5 text-xs text-ardoise-700">{t(`editeurFormulaire.types.${q.type}`, { defaultValue: q.type })}</span>
            {q.requis && <span className="ms-1 text-xs text-red-700">*</span>}
            {q.relevant && <span className="ms-1 text-xs text-ardoise-500">{t('editeurFormulaire.conditionnelle')}</span>}
            {q.neutralise && <span className="ms-1 text-xs text-amber-800">{t('editeurFormulaire.neutralise')}</span>}
            {fautes > 0 && <span className="ms-1 rounded bg-red-100 px-1.5 py-0.5 text-xs text-red-800">{t('editeurFormulaire.nErreurs', { n: fautes })}</span>}
          </button>
          <div className="flex gap-1">
            <button type="button" aria-label={t('editeurFormulaire.monter')} onClick={() => deplacer(c, -1)} className="min-h-9 min-w-9 rounded border border-ardoise-200 text-xs">↑</button>
            <button type="button" aria-label={t('editeurFormulaire.descendre')} onClick={() => deplacer(c, 1)} className="min-h-9 min-w-9 rounded border border-ardoise-200 text-xs">↓</button>
            <button type="button" onClick={() => dupliquer(c)} className="min-h-9 rounded border border-ardoise-200 px-2 text-xs">{t('editeurFormulaire.dupliquer')}</button>
            <button type="button" onClick={() => supprimer(c)} className="min-h-9 rounded border border-red-200 px-2 text-xs text-red-800">{t('editeurFormulaire.supprimer')}</button>
          </div>
        </div>
        {q.enfants && (
          <ul className="ms-6 mt-1 space-y-1 border-s-2 border-ardoise-100 ps-2">
            {q.enfants.length === 0 && <li className="text-xs text-ardoise-500">{t('editeurFormulaire.groupeVide')}</li>}
            {q.enfants.map((e, i) => ligne(e, [...c, i]))}
          </ul>
        )}
      </li>
    );
  };

  const autresQuestions = [...tous(etat.questions)].filter((q) => q !== choisi && !q.enfants && !METADONNEES.has(q.type) && q.type !== 'note' && q.type !== 'calculate' && !q.neutralise);

  return (
    <div ref={cadre} className="space-y-4 rounded-xl border border-siipi-300 bg-white p-4">
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="me-auto text-base font-semibold text-ardoise-900">
          {t(existant ? 'editeurFormulaire.titreModifier' : depart.mode === 'type' ? 'editeurFormulaire.titreDepuisType' : depart.mode === 'import' ? 'editeurFormulaire.titreImport' : 'editeurFormulaire.titreNouveau')}
        </h3>
        <button type="button" onClick={onFermer} className="min-h-9 rounded-lg px-3 text-xs text-ardoise-600">{t('commun.fermer')}</button>
      </div>
      <p className="text-sm text-ardoise-600">{t('editeurFormulaire.intro')}</p>
      {existant && !brouillonEditeur && <p className="text-xs text-ardoise-600">{t('editeurFormulaire.nouvelleVersion')}</p>}
      {depart.mode === 'import' && <p className="text-xs text-ardoise-600">{t('editeurFormulaire.importe', { nom: depart.fichier.nom })}</p>}
      {ouverture && !ouverture.sansPerte && (
        <div role="alert" className="rounded-lg border border-amber-300 bg-amber-50 px-3 py-2 text-sm text-amber-900">
          <p>{t('editeurFormulaire.ecarts')}</p>
          <ul className="mt-1 list-disc ps-6 font-mono text-xs" dir="ltr">
            {ouverture.ecarts.map((x, i) => <li key={i}>{x}</li>)}
          </ul>
        </div>
      )}
      {erreur && <p role="alert" className="rounded-lg border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-900">{erreur}</p>}

      <div className="grid gap-3 sm:grid-cols-3">
        <label className="text-sm">
          <span className="block text-ardoise-700">{t('editeurFormulaire.code')}</span>
          <input
            value={etat.formulaire.id}
            disabled={existant}
            onChange={(e) => modifier((x) => ({ ...x, formulaire: { ...x.formulaire, id: e.target.value.trim() } }))}
            placeholder="releve_circuit"
            dir="ltr"
            className="mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 px-3 font-mono text-sm"
          />
        </label>
        <label className="text-sm">
          <span className="block text-ardoise-700">{t('editeurFormulaire.titreFr')}</span>
          <input
            value={etat.formulaire.titre.fr ?? ''}
            onChange={(e) => modifier((x) => ({ ...x, formulaire: { ...x.formulaire, titre: { ...x.formulaire.titre, fr: e.target.value } } }))}
            dir="ltr"
            className="mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 px-3 text-sm"
          />
        </label>
        <label className="text-sm">
          <span className="block text-ardoise-700">{t('editeurFormulaire.titreAr')}</span>
          <input
            value={etat.formulaire.titre.ar ?? ''}
            onChange={(e) => modifier((x) => ({ ...x, formulaire: { ...x.formulaire, titre: { ...x.formulaire.titre, ar: e.target.value } } }))}
            dir="rtl"
            className="mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 px-3 text-sm"
          />
        </label>
      </div>

      <div className="space-y-2 rounded-lg border border-ardoise-200 p-3">
        <p className="text-xs font-semibold text-ardoise-700">{t('editeurFormulaire.typesCourants')}</p>
        <div className="flex flex-wrap gap-1">
          {TYPES_COURANTS.map((ty) => (
            <button key={ty} type="button" onClick={() => ajouterType(ty)} className="min-h-9 rounded-lg border border-ardoise-300 px-2 text-xs">
              + {t(`editeurFormulaire.types.${ty}`)}
            </button>
          ))}
        </div>
        <p className="text-xs font-semibold text-ardoise-700">{t('editeurFormulaire.structure')}</p>
        <div className="flex flex-wrap gap-1">
          {(['groupe', 'repetition'] as const).map((ty) => (
            <button key={ty} type="button" onClick={() => ajouterType(ty)} className="min-h-9 rounded-lg border border-ardoise-300 px-2 text-xs">
              + {t(`editeurFormulaire.types.${ty}`)}
            </button>
          ))}
        </div>
        <p className="text-xs font-semibold text-ardoise-700">{t('editeurFormulaire.blocsSiipi')}</p>
        <div className="flex flex-wrap gap-1">
          {(['trajet', 'troncon', 'point', ...LISTES_SERVIES] as const).map((b) => (
            <button key={b} type="button" onClick={() => ajouterBloc(b)} className="min-h-9 rounded-lg border border-siipi-300 bg-siipi-50 px-2 text-xs text-siipi-900">
              + {t(`editeurFormulaire.blocs.${b}`)}
            </button>
          ))}
        </div>
        <p className="text-xs text-ardoise-500">{t('editeurFormulaire.personnelNonServi')}</p>
        <p className="text-xs text-ardoise-500">{t('editeurFormulaire.ouAjouter')}</p>
      </div>

      <div className="grid gap-4 lg:grid-cols-2">
        <div>
          {etat.questions.length === 0 ? (
            <p className="rounded-lg border border-dashed border-ardoise-300 p-4 text-sm text-ardoise-600">{t('editeurFormulaire.vide')}</p>
          ) : (
            <ul className="space-y-1">{etat.questions.map((q, i) => ligne(q, [i]))}</ul>
          )}
        </div>
        <div>
          {choisi && selection ? (
            <PanneauQuestion
              q={choisi}
              listes={etat.listes}
              autres={autresQuestions}
              constats={constatsDe(choisi.nom)}
              onChanger={(champs) => changer(selection, champs)}
              onListe={(nom, choix) => modifier((e) => ({ ...e, listes: { ...e.listes, [nom]: choix } }))}
              logique={{
                connues: questionsConnues,
                lues: logiques[choisi.cle] ?? {},
                definition: () => versDefinition(etat),
                onAppliquer: (colonne, r, message) => appliquerLogique(choisi.cle, choisi.nom, colonne, r, message),
              }}
            />
          ) : (
            <p className="rounded-lg border border-dashed border-ardoise-300 p-4 text-sm text-ardoise-600">{t('editeurFormulaire.choisirQuestion')}</p>
          )}
        </div>
      </div>

      {controle && (
        <div className="space-y-2">
          <p className={`text-sm font-semibold ${controle.valide ? 'text-emerald-800' : 'text-red-800'}`}>
            {controle.valide ? t('editeurFormulaire.controleValide') : t('editeurFormulaire.controleRefuse', { n: controle.erreurs.length })}
          </p>
          {[{ liste: controle.erreurs, ton: 'erreur' as const }, { liste: controle.avis, ton: 'avis' as const }].map(({ liste, ton }) =>
            liste.length === 0 ? null : (
              <ul key={ton} className={`list-disc space-y-1 rounded-lg border p-3 ps-8 text-sm ${ton === 'erreur' ? 'border-red-300 bg-red-50 text-red-900' : 'border-amber-300 bg-amber-50 text-amber-900'}`}>
                {liste.map((c, i) => (
                  <li key={i}>
                    {c.element && (
                      <button type="button" onClick={() => allerA(c.element)} className="me-1 font-mono text-xs underline">
                        {c.element}
                      </button>
                    )}
                    {c.message}
                  </li>
                ))}
              </ul>
            )
          )}
        </div>
      )}

      <div className="flex flex-wrap gap-2">
        <button type="button" disabled={enCours} onClick={() => void controler()} className="min-h-11 rounded-lg border border-ardoise-300 px-4 text-sm">
          {t('editeurFormulaire.controler')}
        </button>
        {controle?.valide && controle.definition && (
          <button type="button" onClick={() => setApercu((v) => !v)} className="min-h-11 rounded-lg border border-ardoise-300 px-4 text-sm">
            {t('formulairesTerrain.voirApercu')}
          </button>
        )}
        <button type="button" disabled={enCours || !etat.formulaire.id || !etat.formulaire.titre.fr} onClick={() => void enregistrer()} className="min-h-11 rounded-lg bg-siipi-600 px-4 text-sm font-semibold text-white disabled:opacity-50">
          {t(brouillonEditeur ? 'editeurFormulaire.reenregistrer' : existant ? 'editeurFormulaire.enregistrerVersion' : 'editeurFormulaire.enregistrer')}
        </button>
      </div>
      {apercu && controle?.valide && controle.definition && <ApercuFormulaire definition={controle.definition as unknown as DefinitionFormulaire} />}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Le panneau d'une question
// ---------------------------------------------------------------------------
type Condition = { question: string; operateur: '=' | '!=' | '>' | '<' | 'selected'; valeur: string };

/** Une condition que les menus savent dire ; null si elle a été écrite autrement (Kobo). */
function lireCondition(relevant: string | null | undefined): Condition | null {
  if (!relevant) return null;
  const s = /^selected\(\s*\$\{([^}]+)\}\s*,\s*'([^']*)'\s*\)$/.exec(relevant.trim());
  if (s) return { question: s[1], operateur: 'selected', valeur: s[2] };
  const c = /^\$\{([^}]+)\}\s*(=|!=|>|<)\s*(?:'([^']*)'|(-?\d+(?:\.\d+)?))$/.exec(relevant.trim());
  if (c) return { question: c[1], operateur: c[2] as Condition['operateur'], valeur: c[3] ?? c[4] };
  return null;
}
function ecrireCondition(c: Condition, numerique: boolean): string {
  if (c.operateur === 'selected') return `selected(\${${c.question}}, '${c.valeur.replace(/'/g, '')}')`;
  const v = numerique && /^-?\d+(\.\d+)?$/.test(c.valeur) ? c.valeur : `'${c.valeur.replace(/'/g, '')}'`;
  return `\${${c.question}} ${c.operateur} ${v}`;
}

function PanneauQuestion({
  q,
  listes,
  autres,
  constats,
  onChanger,
  onListe,
  logique,
}: {
  q: NoeudEdite;
  listes: Record<string, Choix[]>;
  autres: NoeudEdite[];
  constats: ConstatEditionFormulaire[];
  onChanger: (champs: Partial<NoeudEdite>) => void;
  onListe: (nom: string, choix: Choix[]) => void;
  logique: {
    connues: QuestionConnue[];
    lues: Partial<Record<ColonneLogique, LogiqueEditeur | null>>;
    definition: () => DefinitionEditee;
    onAppliquer: (colonne: ColonneLogique, r: ExpressionEditeur | null, message: Libelle | null) => void;
  };
}) {
  const { t, i18n } = useTranslation();
  const ar = i18n.language.startsWith('ar');
  // Les choix d'une condition se lisent dans la langue de l'écran, comme partout ailleurs.
  const texteChoix = (c: Choix) => (ar ? c.libelle.ar || c.libelle.fr : c.libelle.fr || c.libelle.ar) || c.nom;
  const verrouille = !!q.neutralise;
  const condition = lireCondition(q.relevant);
  const source = condition ? autres.find((x) => x.nom === condition.question) ?? null : null;
  const champTexte = (cle: 'libelle' | 'indice', langue: 'fr' | 'ar') => (
    <label className="block text-sm">
      <span className="block text-ardoise-700">{t(`editeurFormulaire.${cle}_${langue}`)}</span>
      <input
        value={q[cle]?.[langue] ?? ''}
        disabled={verrouille}
        dir={langue === 'ar' ? 'rtl' : 'ltr'}
        onChange={(e) => {
          const l = { fr: q[cle]?.fr ?? null, ar: q[cle]?.ar ?? null, [langue]: e.target.value || null };
          onChanger({ [cle]: l.fr || l.ar ? l : null });
        }}
        className="mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 px-3 text-sm"
      />
    </label>
  );

  if (q.nom === 'trajet_intervalle_s' || q.nom === 'trajet_distance_m') {
    const intervalle = q.nom === 'trajet_intervalle_s';
    const valeur = (q.calcul ?? '').replace(/^'(.*)'$/, '$1');
    return (
      <div className="space-y-2 rounded-lg border border-ardoise-200 p-3">
        <p className="text-sm font-semibold text-ardoise-900">{t(`editeurFormulaire.reglages.${q.nom}`)}</p>
        <p className="text-xs text-ardoise-600">{t(intervalle ? 'editeurFormulaire.aideIntervalle' : 'editeurFormulaire.aideDistance')}</p>
        <input
          type="number"
          min={intervalle ? 1 : 5}
          max={intervalle ? 60 : 100}
          value={valeur}
          onChange={(e) => onChanger({ calcul: e.target.value === '' ? (intervalle ? '5' : "''") : e.target.value })}
          className="min-h-11 w-32 rounded-lg border border-ardoise-300 px-3 text-sm"
        />
        <p className="text-xs text-ardoise-500">{t('editeurFormulaire.reglageOuvert')}</p>
      </div>
    );
  }

  const choix = q.liste ? listes[q.liste] ?? [] : [];
  return (
    <div className="space-y-3 rounded-lg border border-ardoise-200 p-3">
      {verrouille && (
        <p className="rounded border border-amber-300 bg-amber-50 p-2 text-xs text-amber-900">
          {t('editeurFormulaire.neutraliseAide', { motif: q.neutralise!.motif_fr, point: q.neutralise!.point_ouvert })}
        </p>
      )}
      {constats.length > 0 && (
        <ul className="list-disc rounded border border-red-300 bg-red-50 p-2 ps-6 text-xs text-red-900">
          {constats.map((c, i) => <li key={i}>{c.message}</li>)}
        </ul>
      )}
      <label className="block text-sm">
        <span className="block text-ardoise-700">{t('editeurFormulaire.nom')}</span>
        <input
          value={q.nom}
          disabled={verrouille || q.nom === 'trajet' || q.nom === 'troncon' || q.nom === 'point'}
          dir="ltr"
          onChange={(e) => onChanger({ nom: e.target.value.replace(/\s+/g, '_') })}
          className="mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 px-3 font-mono text-sm"
        />
        <span className="text-xs text-ardoise-500">{t('editeurFormulaire.aideNom')}</span>
      </label>
      {!METADONNEES.has(q.type) && q.type !== 'calculate' && (
        <>
          <div className="grid gap-2 sm:grid-cols-2">
            {champTexte('libelle', 'fr')}
            {champTexte('libelle', 'ar')}
          </div>
          <div className="grid gap-2 sm:grid-cols-2">
            {champTexte('indice', 'fr')}
            {champTexte('indice', 'ar')}
          </div>
        </>
      )}
      {!q.enfants && q.type !== 'note' && q.type !== 'calculate' && !METADONNEES.has(q.type) && (
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={!!q.requis} disabled={verrouille} onChange={(e) => onChanger({ requis: e.target.checked })} />
          {t('editeurFormulaire.obligatoire')}
        </label>
      )}

      {q.type === 'select_one_from_file' && !verrouille && (
        <label className="block text-sm">
          <span className="block text-ardoise-700">{t('editeurFormulaire.listeServie')}</span>
          <select
            value={(q.fichier ?? '').replace(/\.csv$/, '')}
            onChange={(e) => onChanger({ fichier: `${e.target.value}.csv`, liste_siipi: null })}
            className="mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 px-3 text-sm"
          >
            {/* engins.csv (formulaire de la FNCT) reste choisi tel quel s'il l'était. */}
            {q.fichier && !LISTES_SERVIES.some((l) => `${l}.csv` === q.fichier) && <option value={q.fichier.replace(/\.csv$/, '')}>{q.fichier}</option>}
            {LISTES_SERVIES.map((l) => (
              <option key={l} value={l}>{t(`editeurFormulaire.blocs.${l}`)}</option>
            ))}
          </select>
        </label>
      )}

      {(q.type === 'select_one' || q.type === 'select_multiple') && q.liste && (
        <div className="space-y-2">
          <p className="text-sm text-ardoise-700">{t('editeurFormulaire.choix', { liste: q.liste })}</p>
          {choix.map((c, i) => (
            <div key={i} className="grid grid-cols-[1fr_1fr_1fr_auto] gap-1">
              <input
                value={c.nom}
                disabled={verrouille}
                dir="ltr"
                aria-label={t('editeurFormulaire.choixNom')}
                onChange={(e) => onListe(q.liste!, choix.map((x, k) => (k === i ? { ...x, nom: e.target.value.replace(/\s+/g, '_') } : x)))}
                className="min-h-9 rounded border border-ardoise-300 px-2 font-mono text-xs"
              />
              <input
                value={c.libelle.fr ?? ''}
                disabled={verrouille}
                dir="ltr"
                aria-label={t('editeurFormulaire.libelle_fr')}
                onChange={(e) => onListe(q.liste!, choix.map((x, k) => (k === i ? { ...x, libelle: { ...x.libelle, fr: e.target.value || null } } : x)))}
                className="min-h-9 rounded border border-ardoise-300 px-2 text-xs"
              />
              <input
                value={c.libelle.ar ?? ''}
                disabled={verrouille}
                dir="rtl"
                aria-label={t('editeurFormulaire.libelle_ar')}
                onChange={(e) => onListe(q.liste!, choix.map((x, k) => (k === i ? { ...x, libelle: { ...x.libelle, ar: e.target.value || null } } : x)))}
                className="min-h-9 rounded border border-ardoise-300 px-2 text-xs"
              />
              <button type="button" disabled={verrouille} onClick={() => onListe(q.liste!, choix.filter((_, k) => k !== i))} className="min-h-9 rounded border border-red-200 px-2 text-xs text-red-800">
                ×
              </button>
            </div>
          ))}
          <button
            type="button"
            disabled={verrouille}
            onClick={() => onListe(q.liste!, [...choix, { nom: `choix_${choix.length + 1}`, libelle: { fr: '', ar: null } }])}
            className="min-h-9 rounded-lg border border-ardoise-300 px-3 text-xs"
          >
            + {t('editeurFormulaire.ajouterChoix')}
          </button>
        </div>
      )}

      {!METADONNEES.has(q.type) && q.type !== 'calculate' && q.nom !== 'trajet' && (
        <div className="space-y-2 rounded border border-ardoise-100 p-2">
          <p className="text-sm text-ardoise-700">{t('editeurFormulaire.condition')}</p>
          {q.relevant && !condition ? (
            <div className="text-xs text-ardoise-600">
              <p>{t('editeurFormulaire.conditionAvancee')}</p>
              <code dir="ltr" className="block break-all rounded bg-ardoise-50 p-1">{q.relevant}</code>
              {!verrouille && (
                <button type="button" onClick={() => onChanger({ relevant: null })} className="mt-1 min-h-9 rounded border border-ardoise-300 px-2">
                  {t('editeurFormulaire.effacerCondition')}
                </button>
              )}
            </div>
          ) : (
            <div className="grid gap-1 sm:grid-cols-3">
              <select
                value={condition?.question ?? ''}
                disabled={verrouille}
                aria-label={t('editeurFormulaire.conditionQuestion')}
                onChange={(e) => {
                  // L'opérateur suit la question choisie : sur un choix multiple, « = » ne serait
                  // vrai que pour une seule case cochée, et le menu n'offre que « a coché », qui
                  // ne déclenche aucun changement quand il est seul.
                  const nouvelle = autres.find((x) => x.nom === e.target.value) ?? null;
                  const multiple = nouvelle?.type === 'select_multiple';
                  const precedent = condition?.operateur ?? '=';
                  const operateur: Condition['operateur'] = multiple ? 'selected' : precedent === 'selected' ? '=' : precedent;
                  const numerique = nouvelle?.type === 'integer' || nouvelle?.type === 'decimal';
                  onChanger({
                    relevant: e.target.value ? ecrireCondition({ question: e.target.value, operateur, valeur: condition?.valeur ?? '' }, numerique) : null,
                  });
                }}
                className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm"
              >
                <option value="">{t('editeurFormulaire.toujours')}</option>
                {autres.map((x) => (
                  <option key={x.cle} value={x.nom}>{x.nom}</option>
                ))}
              </select>
              {condition && (
                <>
                  <select
                    value={condition.operateur}
                    disabled={verrouille}
                    aria-label={t('editeurFormulaire.conditionOperateur')}
                    onChange={(e) => onChanger({ relevant: ecrireCondition({ ...condition, operateur: e.target.value as Condition['operateur'] }, source?.type === 'integer' || source?.type === 'decimal') })}
                    className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm"
                  >
                    {(source?.type === 'select_multiple' ? (['selected'] as const) : (['=', '!=', '>', '<'] as const)).map((o) => (
                      <option key={o} value={o}>{t(`editeurFormulaire.operateurs.${o === '=' ? 'egal' : o === '!=' ? 'different' : o === '>' ? 'superieur' : o === '<' ? 'inferieur' : 'coche'}`)}</option>
                    ))}
                  </select>
                  {source?.liste && listes[source.liste] ? (
                    <select
                      value={condition.valeur}
                      disabled={verrouille}
                      aria-label={t('editeurFormulaire.conditionValeur')}
                      onChange={(e) => onChanger({ relevant: ecrireCondition({ ...condition, valeur: e.target.value }, false) })}
                      className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm"
                    >
                      <option value="" />
                      {listes[source.liste].map((c) => (
                        <option key={c.nom} value={c.nom}>{texteChoix(c)}</option>
                      ))}
                    </select>
                  ) : (
                    <input
                      value={condition.valeur}
                      disabled={verrouille}
                      aria-label={t('editeurFormulaire.conditionValeur')}
                      onChange={(e) => onChanger({ relevant: ecrireCondition({ ...condition, valeur: e.target.value }, source?.type === 'integer' || source?.type === 'decimal') })}
                      className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm"
                    />
                  )}
                </>
              )}
            </div>
          )}
        </div>
      )}

      {(() => {
        // F8.1 : la logique avancée, colonne par colonne, là où elle a un sens.
        const colonnes: ColonneLogique[] = [
          ...(AVEC_CONTRAINTE.has(q.type) ? (['contrainte'] as const) : []),
          ...(q.type === 'calculate' ? (['calcul'] as const) : []),
          ...(AVEC_FILTRE.has(q.type) ? (['filtre_choix'] as const) : []),
        ];
        const ici = logique.connues.find((x) => x.nom === q.nom) ?? { nom: q.nom, type: q.type, repetition: null, liste: q.liste ?? null };
        return colonnes.map((colonne) => (
          <LogiqueAvancee
            key={`${q.cle}-${colonne}`}
            colonne={colonne}
            ici={ici}
            expression={q[colonne]}
            message={q.message_contrainte}
            logiqueLue={logique.lues[colonne]}
            questions={logique.connues}
            listes={listes}
            verrouille={verrouille}
            definition={logique.definition}
            onAppliquer={(r, message) => logique.onAppliquer(colonne, r, message)}
            onEffacer={() => logique.onAppliquer(colonne, null, null)}
          />
        ));
      })()}
      {/* Un calcul posé ailleurs que sur « Calcul », ou une valeur par défaut : montrés, gardés tels quels. */}
      {((q.calcul && q.type !== 'calculate') || q.defaut) && (
        <div className="text-xs text-ardoise-600">
          <p>{t('editeurFormulaire.reglagesAvances')}</p>
          {[q.type !== 'calculate' ? q.calcul : null, q.defaut].filter(Boolean).map((x, i) => (
            <code key={i} dir="ltr" className="mt-1 block break-all rounded bg-ardoise-50 p-1">{x}</code>
          ))}
        </div>
      )}
    </div>
  );
}
