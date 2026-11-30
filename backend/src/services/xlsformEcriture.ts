// L'écriture d'un XLSForm d'après une définition (jalon F, F1b : l'éditeur simple
// de formulaires, et l'export vers Kobo).
//
// L'ÉDITEUR N'A PAS DE FORMAT À LUI. Ce qu'il construit est un arbre de nœuds de
// la définition (DEFINITION_FORMULAIRE.md § 2). Cet arbre est écrit ici en
// XLSForm — survey, choices, settings —, puis le classeur est RELU par
// `lireXlsForm`, le même contrôle que le téléversement (F1). La définition gardée
// est donc celle que ce contrôle produit, jamais celle que l'écran a envoyée :
// une définition éditée qui sort du sous-ensemble est refusée avec les mêmes
// messages qu'un fichier qui en sortirait, et le classeur écrit est celui qu'on
// rouvre dans Kobo (F1b.7). Deux écritures du sous-ensemble feraient deux règles.
//
// CE QUI EST ÉCRIT, ET RIEN D'AUTRE : les colonnes du sous-ensemble (cadrage
// F0 § 3), les libellés en français et en arabe (`label::Français (fr)`,
// `label::العربية (ar)`), une colonne de langue n'étant posée que si un texte
// l'emploie. Les éléments NEUTRALISÉS (§ 8) sont réécrits tels qu'ils étaient :
// la relecture les neutralise de nouveau, le formulaire reste celui de son
// auteur. Le réglage du trajet écrit par Kobo dans `default` (`reglage_kobo`)
// est rendu à sa place, sans quoi un formulaire de la FNCT perdrait son
// intervalle en passant par l'éditeur.
//
// UNE FONCTION PURE : une définition en entrée, des octets et la table des lignes
// en sortie. La même définition donne toujours les mêmes octets (date fixe des
// entrées du classeur) : l'export d'une version de l'éditeur est son fichier
// d'origine, à l'octet près. Pour une version téléversée, l'export n'est qu'une
// réécriture d'après la définition : son fichier d'origine se télécharge à part.

import { classeurTexte, zip } from './export.js';
import {
  CORRESPONDANCES_FICHIERS,
  enginDecritDe,
  lireXlsForm,
  type Choix,
  type Constat,
  type Definition,
  type Libelle,
  type ResultatXlsForm,
} from './xlsform.js';

/** Un nœud tel que l'éditeur l'envoie : les champs de la définition, ceux qu'il ne remplit pas étant absents. */
export type NoeudSaisi = {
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
  enfants?: NoeudSaisi[];
};

export type DefinitionSaisie = {
  formulaire: { id: string; titre: Libelle; version?: string | null; langue_defaut?: 'fr' | 'ar' };
  questions: NoeudSaisi[];
  listes?: Record<string, Array<{ nom: string; libelle: Libelle; colonnes?: Record<string, string> }>>;
  trace?: { reglage_kobo?: string | null } | null;
};

const FR = 'Français (fr)';
const AR = 'العربية (ar)';
/** La date des entrées du classeur : fixe, pour qu'une définition donne toujours les mêmes octets. */
const DATE_FIXE = new Date(2026, 0, 1, 12, 0, 0);

const TRADUITES = [
  ['libelle', 'label'],
  ['indice', 'hint'],
  ['message_requis', 'required_message'],
  ['message_contrainte', 'constraint_message'],
] as const;

function* parcourir(noeuds: NoeudSaisi[]): Generator<NoeudSaisi> {
  for (const q of noeuds) {
    yield q;
    if (q.enfants) yield* parcourir(q.enfants);
  }
}

const rempli = (t: string | null | undefined) => typeof t === 'string' && t.trim() !== '';

/** La ligne de type XLSForm d'un nœud. */
function typeXls(q: NoeudSaisi): string {
  if (q.type === 'select_one' || q.type === 'select_multiple') return `${q.type} ${q.liste ?? ''}`.trim();
  if (q.type === 'select_one_from_file') {
    const fichier = q.fichier ?? (q.liste_siipi ? `${q.liste_siipi}.csv` : '');
    return `select_one_from_file ${fichier}`.trim();
  }
  return q.type;
}

export type ClasseurEcrit = {
  octets: Buffer;
  /** Ligne du tableur → ce qu'elle porte (le nom de la question ; « liste › choix » pour un choix). */
  elements: { survey: Record<number, string>; choices: Record<number, string> };
};

/** La définition, écrite en XLSForm. */
export function ecrireXlsForm(def: DefinitionSaisie): ClasseurEcrit {
  const tous = [...parcourir(def.questions)];
  const listes = def.listes ?? {};

  // Les colonnes de langue réellement employées : une colonne arabe vide ferait
  // croire au contrôle que le formulaire est bilingue.
  const employees = new Set<string>();
  for (const q of tous) {
    for (const [champ, colonne] of TRADUITES) {
      const l = q[champ];
      if (rempli(l?.fr)) employees.add(`${colonne}:fr`);
      if (rempli(l?.ar)) employees.add(`${colonne}:ar`);
    }
  }
  const arabeDansChoix = Object.values(listes).some((l) => l.some((c) => rempli(c.libelle?.ar)));
  // label en français est toujours posé : la plupart des types l'exigent, et le contrôle le dira.
  employees.add('label:fr');

  const colonnesTraduites: Array<{ entete: string; champ: (typeof TRADUITES)[number][0]; langue: 'fr' | 'ar' }> = [];
  for (const [champ, colonne] of TRADUITES) {
    if (employees.has(`${colonne}:fr`)) colonnesTraduites.push({ entete: `${colonne}::${FR}`, champ, langue: 'fr' });
    if (employees.has(`${colonne}:ar`) || (colonne === 'label' && arabeDansChoix)) {
      colonnesTraduites.push({ entete: `${colonne}::${AR}`, champ, langue: 'ar' });
    }
  }
  const simples = [
    ['required', (q: NoeudSaisi) => (q.requis ? 'yes' : '')],
    ['relevant', (q: NoeudSaisi) => q.relevant ?? ''],
    ['constraint', (q: NoeudSaisi) => q.contrainte ?? ''],
    ['calculation', (q: NoeudSaisi) => q.calcul ?? ''],
    ['choice_filter', (q: NoeudSaisi) => q.filtre_choix ?? ''],
    ['default', (q: NoeudSaisi) => q.defaut ?? ''],
    ['parameters', (q: NoeudSaisi) => Object.entries(q.parametres ?? {}).map(([k, v]) => `${k}=${v}`).join(' ')],
  ] as const;
  const colonnesSimples = simples.filter(([, f]) => tous.some((q) => f(q) !== ''));

  // Le réglage du trajet écrit par Kobo dans default : rendu à la question trajet
  // quand aucun calculate trajet_intervalle_s ne le remplace.
  const reglageKobo = def.trace?.reglage_kobo && !tous.some((q) => q.nom === 'trajet_intervalle_s') ? def.trace.reglage_kobo : null;
  const avecDefaut = colonnesSimples.some(([c]) => c === 'default') || !!reglageKobo;
  const colonnes = [
    ...colonnesSimples.filter(([c]) => c !== 'default'),
    ...(avecDefaut ? simples.filter(([c]) => c === 'default') : []),
  ];

  const enTetes = ['type', 'name', ...colonnesTraduites.map((c) => c.entete), ...colonnes.map(([c]) => c)];
  const survey: string[][] = [enTetes];
  const lignesSurvey: Record<number, string> = {};
  const rangee = (q: NoeudSaisi, type: string, vide = false): string[] => [
    type,
    vide ? '' : q.nom,
    ...colonnesTraduites.map((c) => (vide ? '' : (q[c.champ]?.[c.langue] ?? '').trim())),
    ...colonnes.map(([c, f]) => {
      if (vide) return '';
      if (c === 'default' && q.nom === 'trajet' && q.type === 'geotrace' && reglageKobo && !rempli(q.defaut)) return reglageKobo;
      return f(q);
    }),
  ];
  const ecrire = (noeuds: NoeudSaisi[]) => {
    for (const q of noeuds) {
      if (q.type === 'groupe' || q.type === 'repetition') {
        const debut = q.type === 'groupe' ? 'begin_group' : 'begin_repeat';
        survey.push(rangee(q, debut));
        lignesSurvey[survey.length] = q.nom;
        ecrire(q.enfants ?? []);
        survey.push(rangee(q, q.type === 'groupe' ? 'end_group' : 'end_repeat', true));
        lignesSurvey[survey.length] = q.nom;
      } else {
        survey.push(rangee(q, typeXls(q)));
        lignesSurvey[survey.length] = q.nom;
      }
    }
  };
  ecrire(def.questions);

  // Les choix : les colonnes supplémentaires (colonnes de filtre) de toutes les listes.
  const extra = [...new Set(Object.values(listes).flatMap((l) => l.flatMap((c) => Object.keys(c.colonnes ?? {}))))].filter(
    (k) => !['list_name', 'name', 'label'].includes(k) && !k.startsWith('label::')
  );
  const choices: string[][] = [['list_name', 'name', `label::${FR}`, ...(arabeDansChoix ? [`label::${AR}`] : []), ...extra]];
  const lignesChoix: Record<number, string> = {};
  for (const [liste, choix] of Object.entries(listes)) {
    for (const c of choix) {
      choices.push([
        liste,
        c.nom,
        (c.libelle?.fr ?? '').trim(),
        ...(arabeDansChoix ? [(c.libelle?.ar ?? '').trim()] : []),
        ...extra.map((k) => c.colonnes?.[k] ?? ''),
      ]);
      lignesChoix[choices.length] = `${liste} › ${c.nom}`;
    }
  }

  const settings: string[][] = [
    ['form_title', 'form_id', 'version', 'default_language'],
    [(def.formulaire.titre.fr ?? '').trim(), def.formulaire.id, def.formulaire.version ?? '', def.formulaire.langue_defaut === 'ar' ? AR : FR],
  ];

  const feuilles = [{ nom: 'survey', rangees: survey }];
  if (choices.length > 1) feuilles.push({ nom: 'choices', rangees: choices });
  feuilles.push({ nom: 'settings', rangees: settings });
  return { octets: classeurTexte(feuilles, DATE_FIXE), elements: { survey: lignesSurvey, choices: lignesChoix } };
}

export type ConstatSitue = Constat & { element: string | null };
export type ResultatEdition = Omit<ResultatXlsForm, 'erreurs' | 'avis'> & {
  erreurs: ConstatSitue[];
  avis: ConstatSitue[];
  octets: Buffer;
};

/**
 * Le contrôle d'une définition éditée : écrite en XLSForm, puis relue par le
 * contrôle de F1. Chaque constat est rattaché à l'élément qu'il vise (le nom de
 * la question, ou « liste › choix ») : la ligne du classeur écrit ne dit rien à
 * qui travaille dans l'éditeur.
 */
export function controlerDefinition(def: DefinitionSaisie): ResultatEdition {
  const ecrit = ecrireXlsForm(def);
  const r = lireXlsForm(ecrit.octets, {
    nomFichier: `${def.formulaire.id}.xlsx`,
    code: def.formulaire.id,
    titre: { fr: def.formulaire.titre.fr, ar: def.formulaire.titre.ar },
  });
  const situer = (c: Constat): ConstatSitue => ({
    ...c,
    element:
      c.ligne === null ? null : c.feuille === 'survey' ? ecrit.elements.survey[c.ligne] ?? null : c.feuille === 'choices' ? ecrit.elements.choices[c.ligne] ?? null : null,
  });
  // Le titre arabe n'est pas écrit dans settings (pyxform ne lit pas form_title traduit) :
  // il est rendu par les options de lecture, et la définition le porte.
  return { ...r, erreurs: r.erreurs.map(situer), avis: r.avis.map(situer), octets: ecrit.octets };
}

/** Une définition gardée, ramenée à ce que l'éditeur envoie (l'export la réécrit ainsi). */
export function versSaisie(def: Definition): DefinitionSaisie {
  const nettoyer = (q: Definition['questions'][number]): NoeudSaisi => ({
    type: q.type,
    nom: q.nom,
    libelle: q.libelle,
    indice: q.indice,
    requis: q.requis,
    message_requis: q.message_requis,
    relevant: q.relevant,
    contrainte: q.contrainte,
    message_contrainte: q.message_contrainte,
    calcul: q.calcul,
    filtre_choix: q.filtre_choix,
    defaut: q.defaut,
    parametres: q.parametres,
    liste: q.liste,
    liste_siipi: q.liste_siipi,
    fichier: q.fichier,
    ...(q.enfants ? { enfants: q.enfants.map(nettoyer) } : {}),
  });
  return {
    formulaire: { id: def.formulaire.id, titre: def.formulaire.titre, version: def.formulaire.version, langue_defaut: def.formulaire.langue_defaut },
    questions: def.questions.map(nettoyer),
    listes: Object.fromEntries(Object.entries(def.listes).map(([l, c]) => [l, c.map((x: Choix) => ({ nom: x.nom, libelle: x.libelle, colonnes: x.colonnes }))])),
    trace: def.trace ? { reglage_kobo: def.trace.reglage_kobo } : null,
  };
}

/**
 * Les fichiers que nomment les seuls éléments NEUTRALISÉS (personnel.csv) : la
 * définition ne les compte pas parmi ses fichiers, puisqu'ils ne sont jamais servis.
 * Kobo exige pourtant chaque fichier qu'un formulaire nomme : sans lui, l'export du
 * formulaire type de la FNCT ne se déploierait pas. Ils sont joints vides — leurs
 * en-têtes, aucune ligne, donc aucun nom (DECISIONS_2026-11-12 § 3, point ouvert 2).
 * Colonnes : name et label, plus celles que lit un pulldata.
 */
function fichiersNeutralises(def: Definition): Map<string, Set<string>> {
  const servis = new Set(def.fichiers.map((f) => f.fichier.toLowerCase()));
  const vus = new Map<string, Set<string>>();
  const noter = (fichier: string, colonnes: string[]) => {
    if (servis.has(fichier.toLowerCase())) return;
    const c = vus.get(fichier) ?? new Set(['name', 'label']);
    for (const x of colonnes) if (/^[A-Za-z_][A-Za-z0-9_]*$/.test(x)) c.add(x);
    vus.set(fichier, c);
  };
  const parcourirDef = (noeuds: Definition['questions']) => {
    for (const q of noeuds) {
      if (q.neutralise) {
        if (q.type === 'select_one_from_file' && q.fichier && /\.csv$/i.test(q.fichier)) noter(q.fichier, []);
        for (const t of [q.calcul, q.relevant, q.contrainte, q.defaut, q.filtre_choix]) {
          for (const m of (t ?? '').matchAll(/pulldata\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]*)['"]\s*,\s*['"]([^'"]*)['"]/g)) {
            noter(`${m[1]}.csv`, [m[2], m[3]]);
          }
        }
      }
      if (q.enfants) parcourirDef(q.enfants);
    }
  };
  parcourirDef(def.questions);
  return vus;
}

/**
 * L'export d'une version pour Kobo (F1b.7) : le XLSForm, et un CSV par fichier
 * externe que le formulaire nomme, avec ses colonnes et sans ligne — Kobo exige
 * le fichier joint pour déployer ; c'est SIIPI qui sert son contenu à chaque
 * synchronisation, pour la commune de l'agent. Un fichier que seuls des éléments
 * neutralisés nomment (personnel.csv) est joint lui aussi, vide : SIIPI ne le
 * sert jamais.
 */
export function archiveExport(def: Definition): { octets: Buffer; classeur: Buffer; nomClasseur: string } {
  const classeur = ecrireXlsForm(versSaisie(def)).octets;
  const nomClasseur = `${def.formulaire.id}.xlsx`;
  const csv = def.fichiers.map((f) => ({
    nom: f.fichier,
    // Les colonnes du fichier, dans l'ordre de la table des correspondances (§ 4.1).
    contenu: `${Object.keys(CORRESPONDANCES_FICHIERS[f.fichier.replace(/\.csv$/i, '')]?.colonnes ?? f.colonnes).join(',')}\r\n`,
  }));
  const vides = [...fichiersNeutralises(def)].map(([nom, colonnes]) => ({ nom, contenu: `${[...colonnes].join(',')}\r\n` }));
  const lisezmoi =
    `${def.formulaire.titre.fr ?? def.formulaire.id} — export XLSForm de SIIPI\r\n\r\n` +
    `${nomClasseur} : le formulaire, au format XLSForm, à téléverser dans Kobo pour le compléter.\r\n` +
    (csv.length
      ? `${csv.map((c) => c.nom).join(', ')} : les fichiers joints que le formulaire nomme, avec leurs colonnes et sans ligne. ` +
        'Kobo les demande pour déployer le formulaire ; dans SIIPI, leur contenu est servi au téléphone pour la commune de l’agent, à chaque synchronisation.\r\n'
      : '') +
    (vides.length
      ? `${vides.map((c) => c.nom).join(', ')} : joint vide (ses en-têtes, aucune ligne). Les questions qui le nomment désignent des agents par leur nom : ` +
        'SIIPI les garde neutralisées et ne sert jamais ce fichier, tant que la FNCT n’a pas tranché (DECISIONS_2026-11-12 § 3, point ouvert 2). N’y ajoutez aucun nom.\r\n'
      : '') +
    'Le titre arabe du formulaire ne s’écrit pas dans la feuille settings (XLSForm ne le lit pas) : ressaisissez-le au téléversement.\r\n' +
    'Pour une version téléversée dans SIIPI, ce classeur est une réécriture d’après la définition gardée : les langues autres que le français et l’arabe, ' +
    'l’ordre des colonnes et les feuilles de plus n’y sont pas. Le fichier d’origine se télécharge à part, depuis la version (« fichier d’origine »).\r\n' +
    'Le formulaire revient dans SIIPI par un téléversement (nouvelle version) : il y repasse le même contrôle.\r\n\r\n' +
    `${def.formulaire.titre.ar ?? def.formulaire.titre.fr ?? def.formulaire.id} — تصدير XLSForm من SIIPI\r\n` +
    `${nomClasseur} : الاستمارة بصيغة XLSForm، تُرفع إلى Kobo لاستكمالها.\r\n` +
    (csv.length ? 'الملفات المرفقة بأعمدتها ودون أسطر: يوفّر SIIPI محتواها للهاتف حسب بلدية العون عند كل مزامنة.\r\n' : '') +
    (vides.length
      ? `${vides.map((c) => c.nom).join(', ')} : مرفق فارغ (العناوين فقط دون أيّ سطر). الأسئلة التي تذكره تحدّد الأعوان بأسمائهم: يُبقيها SIIPI معطّلة ولا يوفّر هذا الملف أبدًا ` +
        'في انتظار قرار الجامعة (DECISIONS_2026-11-12 § 3، النقطة المفتوحة 2). لا تُضف إليه أيّ اسم.\r\n'
      : '') +
    'لا يُكتب العنوان العربي للاستمارة في ورقة settings: أعد إدخاله عند الرفع.\r\n' +
    'بالنسبة إلى نسخة مرفوعة في SIIPI، هذا الملف إعادة كتابة انطلاقًا من التعريف المحفوظ؛ يُنزَّل الملف الأصلي على حدة من النسخة.\r\n' +
    'تعود الاستمارة إلى SIIPI برفعها كنسخة جديدة، وتخضع لنفس المراقبة.\r\n';
  const octets = zip([{ nom: nomClasseur, contenu: classeur }, ...csv, ...vides, { nom: 'LISEZMOI.txt', contenu: lisezmoi }], DATE_FIXE);
  return { octets, classeur, nomClasseur };
}

/** Un nœud ouvert dans l'éditeur : ce qu'il envoie, plus la marque d'un élément neutralisé (qu'il verrouille). */
export type NoeudOuvert = NoeudSaisi & { neutralise?: Definition['questions'][number]['neutralise']; enfants?: NoeudOuvert[] };

/**
 * Les écarts entre deux définitions, hors numéros de ligne : un numéro de ligne
 * renvoie au classeur d'origine (un fichier Kobo n'a pas les lignes du classeur que
 * SIIPI écrit), ce n'est pas le formulaire. Chaque écart est nommé par son chemin.
 */
export function ecartsDefinitions(a: unknown, b: unknown, chemin = 'definition', sortie: string[] = []): string[] {
  if (sortie.length >= 20) return sortie;
  if (Array.isArray(a) && Array.isArray(b)) {
    if (a.length !== b.length) sortie.push(`${chemin} : ${a.length} éléments avant, ${b.length} après`);
    for (let i = 0; i < Math.min(a.length, b.length); i++) {
      const nom = (a[i] as { nom?: unknown })?.nom;
      ecartsDefinitions(a[i], b[i], `${chemin} › ${typeof nom === 'string' ? nom : i}`, sortie);
    }
    return sortie;
  }
  if (a && b && typeof a === 'object' && typeof b === 'object') {
    const cles = new Set([...Object.keys(a), ...Object.keys(b)]);
    for (const k of cles) {
      if (k === 'ligne') continue;
      ecartsDefinitions((a as Record<string, unknown>)[k], (b as Record<string, unknown>)[k], `${chemin} › ${k}`, sortie);
    }
    return sortie;
  }
  if (JSON.stringify(a ?? null) !== JSON.stringify(b ?? null)) sortie.push(chemin);
  return sortie;
}

/**
 * Une définition acceptée par F1, ouverte dans l'éditeur (F8.2) : ce que l'éditeur
 * en reçoit, et la preuve qu'elle s'y enregistrerait sans perte — elle est réécrite
 * puis relue par le contrôle de F1, et la définition relue est comparée à la
 * gardée. Un écart n'est jamais corrigé en silence : il est nommé, et l'écran le
 * montre avant que l'auteur n'enregistre (CLAUDE.md § 1.5).
 */
export function ouvrirDansEditeur(def: Definition): { definition: DefinitionSaisie & { questions: NoeudOuvert[] }; sansPerte: boolean; ecarts: string[] } {
  const saisie = versSaisie(def);
  const relue = controlerDefinition(saisie);
  // Une définition gardée avant le 30/11/2026 ne porte pas engin_decrit : le
  // champ est calculé, pas saisi ; il est repéré ici par la même règle que le
  // contrôle, pour qu'il ne passe pas pour une perte.
  const gardee: Definition = (def as Partial<Definition>).engin_decrit !== undefined
    ? def
    : { ...def, engin_decrit: enginDecritDe(def.questions ?? [], def.troncon ?? null) };
  const ecarts = relue.definition ? ecartsDefinitions(gardee, relue.definition) : relue.erreurs.map((e) => `${e.element ?? e.feuille} : ${e.message}`);
  const marquer = (s: NoeudSaisi[], d: Definition['questions']): NoeudOuvert[] =>
    s.map((q, i) => ({
      ...q,
      ...(d[i]?.neutralise ? { neutralise: d[i].neutralise } : {}),
      ...(q.enfants ? { enfants: marquer(q.enfants, d[i]?.enfants ?? []) } : {}),
    }));
  return { definition: { ...saisie, questions: marquer(saisie.questions, def.questions) }, sansPerte: ecarts.length === 0, ecarts };
}
