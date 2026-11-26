// La logique avancée d'une question dans l'éditeur de formulaires (jalon F, F8.1) :
// une contrainte (avec son message en français et en arabe), un calcul, ou un
// filtre de choix en cascade, choisis par des menus, sans écrire de formule.
//
// L'ÉCRAN NE FABRIQUE AUCUNE EXPRESSION. Il envoie le menu choisi à l'API
// (POST /formulaires-terrain/editeur/expression), qui l'écrit en XLSForm — le
// texte qu'un auteur aurait tapé dans Kobo, celui que garde la définition —, le
// pose dans le formulaire entier et le fait relire par le contrôle de F1. Une
// règle de plus ici serait une seconde règle, que le serveur n'appliquerait pas.
//
// L'ÉDITEUR D'EXPRESSION EN TEXTE reste ouvert aux utilisateurs avancés : le
// texte est contrôlé par le même serveur, et une expression que les menus ne
// savent pas dire (écrite dans Kobo) reste du texte, gardée telle quelle.

import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { api, ErreurApi, type ColonneLogique, type DefinitionEditee, type ExpressionEditeur, type LogiqueEditeur } from '../../lib/api';

type Libelle = { fr: string | null; ar: string | null };
type Valeur = { question: string } | { texte: string } | { nombre: string };
/** Ce que l'écran sait d'une question du formulaire : pour proposer les bonnes dans chaque menu. */
export type QuestionConnue = { nom: string; type: string; repetition: string | null; liste: string | null };

const NUMERIQUES = new Set(['integer', 'decimal', 'calculate']);
/** Le nom d'un opérateur dans les fichiers de langue (un symbole ne fait pas une bonne clé). */
const NOM_OPERATEUR: Record<string, string> = { '=': 'egal', '!=': 'different', '>': 'superieur', '<': 'inferieur', '>=': 'superieurEgal', '<=': 'inferieurEgal', coche: 'coche' };
const LISTES_SERVIES = ['siipi_engins', 'siipi_circuits', 'siipi_points'] as const;
const GENRES: Record<ColonneLogique, LogiqueEditeur['genre'][]> = {
  contrainte: ['bornes', 'comparaison', 'chiffres'],
  calcul: ['somme', 'concatenation', 'condition', 'nombre_repetitions', 'somme_repetition', 'valeur_liste', 'libelle_choix', 'copie'],
  filtre_choix: ['cascade'],
};

/** Un menu vierge du genre choisi, prérempli de ce qui a le plus de chances de servir. */
function vierge(genre: LogiqueEditeur['genre'], questions: QuestionConnue[], ici: QuestionConnue): LogiqueEditeur {
  const lisibles = questions.filter((x) => x.nom !== ici.nom && (!x.repetition || x.repetition === ici.repetition));
  const premiere = (f: (x: QuestionConnue) => boolean) => lisibles.find(f)?.nom ?? '';
  switch (genre) {
    case 'bornes': return { genre, min: '0', max: null };
    case 'comparaison': return { genre, operateur: '<=', question: premiere((x) => NUMERIQUES.has(x.type)) };
    case 'chiffres': return { genre, min: 6, max: 6 };
    case 'copie': return { genre, question: premiere(() => true) };
    case 'libelle_choix': return { genre, question: premiere((x) => x.type === 'select_one' || x.type === 'select_multiple') };
    case 'somme': return { genre, questions: lisibles.filter((x) => NUMERIQUES.has(x.type)).slice(0, 2).map((x) => x.nom) };
    case 'somme_repetition': return { genre, question: questions.find((x) => x.repetition && x.repetition !== ici.repetition && NUMERIQUES.has(x.type))?.nom ?? '' };
    case 'nombre_repetitions': {
      const r = questions.find((x) => x.type === 'repetition' && x.nom !== ici.repetition)?.nom ?? '';
      return { genre, repetition: r, compteur: r ? `compte_${r}` : '' };
    }
    case 'concatenation': return { genre, parties: [{ question: premiere(() => true) }, { texte: ' ' }] };
    case 'condition': return { genre, question: premiere(() => true), operateur: '=', valeur: { texte: '' }, alors: { texte: '' }, sinon: { texte: '' } };
    case 'valeur_liste': return { genre, fichier: 'siipi_engins', colonne: 'immatriculation', cle: 'name', question: premiere((x) => x.type === 'select_one_from_file') };
    case 'cascade': return { genre, conditions: [{ colonne: '', valeur: { question: premiere((x) => x.type === 'select_one') } }] };
  }
}

export function LogiqueAvancee({
  colonne,
  ici,
  expression,
  message,
  logiqueLue,
  questions,
  listes,
  verrouille,
  definition,
  onAppliquer,
  onEffacer,
}: {
  colonne: ColonneLogique;
  ici: QuestionConnue;
  expression: string | null | undefined;
  message: Libelle | null | undefined;
  /** La logique que les menus relisent dans l'expression (null : elle ne se dit qu'en texte). */
  logiqueLue: LogiqueEditeur | null | undefined;
  questions: QuestionConnue[];
  listes: Record<string, Array<{ nom: string; colonnes?: Record<string, string> }>>;
  verrouille: boolean;
  definition: () => DefinitionEditee;
  onAppliquer: (r: ExpressionEditeur, message: Libelle | null) => void;
  onEffacer: () => void;
}) {
  const { t } = useTranslation();
  const [mode, setMode] = useState<'menu' | 'texte'>(expression && !logiqueLue ? 'texte' : 'menu');
  const [logique, setLogique] = useState<LogiqueEditeur | null>(logiqueLue ?? null);
  const [texte, setTexte] = useState(expression ?? '');
  const [msg, setMsg] = useState<Libelle>({ fr: message?.fr ?? null, ar: message?.ar ?? null });
  const [refus, setRefus] = useState<string[]>([]);
  const [enCours, setEnCours] = useState(false);

  const autres = questions.filter((x) => x.nom !== ici.nom && x.type !== 'repetition' && x.type !== 'groupe');
  const lisibles = autres.filter((x) => !x.repetition || x.repetition === ici.repetition);
  const choisirGenre = (g: string) => setLogique(g ? vierge(g as LogiqueEditeur['genre'], questions, ici) : null);
  const changer = (champs: Record<string, unknown>) => setLogique((l) => (l ? ({ ...l, ...champs } as LogiqueEditeur) : l));

  // Le message ne part qu'en deux langues : à moitié rempli, il part vide et le serveur
  // dit ce qui manque — un agent arabophone ne lirait pas le message de repli.
  const messageComplet = msg.fr?.trim() && msg.ar?.trim() ? msg : null;
  const appliquer = async () => {
    setRefus([]);
    setEnCours(true);
    try {
      const r = await api.expressionEditeur({
        definition: definition(),
        question: ici.nom,
        colonne,
        ...(mode === 'menu' && logique ? { logique } : { expression: texte }),
        ...(colonne === 'contrainte' ? { message_contrainte: messageComplet } : {}),
      });
      if (!r.valide) {
        setRefus(r.erreurs.map((e) => e.message));
        return;
      }
      setTexte(r.expression ?? '');
      onAppliquer(r, colonne === 'contrainte' ? messageComplet : null);
    } catch (err) {
      setRefus([err instanceof ErreurApi ? err.message : t('commun.erreur')]);
    } finally {
      setEnCours(false);
    }
  };

  const selectQuestion = (valeur: string, onChange: (v: string) => void, filtre: (x: QuestionConnue) => boolean = () => true, parmi = lisibles) => (
    <select value={valeur} disabled={verrouille} onChange={(e) => onChange(e.target.value)} aria-label={t('editeurFormulaire.logique.question')} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm">
      <option value="" />
      {parmi.filter(filtre).map((x) => <option key={x.nom} value={x.nom}>{x.nom}</option>)}
    </select>
  );
  const champ = (valeur: string, onChange: (v: string) => void, etiquette: string, ltr = true) => (
    <input value={valeur} disabled={verrouille} dir={ltr ? 'ltr' : undefined} aria-label={etiquette} placeholder={etiquette} onChange={(e) => onChange(e.target.value)} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm" />
  );
  /** Une valeur : une autre réponse, un texte, ou un nombre. */
  const editeurValeur = (v: Valeur, onChange: (v: Valeur) => void, etiquette: string, nombres = true) => {
    const genre = 'question' in v ? 'question' : 'texte' in v ? 'texte' : 'nombre';
    return (
      <div className="flex flex-wrap items-center gap-1">
        <span className="text-xs text-ardoise-600">{etiquette}</span>
        <select value={genre} disabled={verrouille} aria-label={etiquette} onChange={(e) => onChange(e.target.value === 'question' ? { question: '' } : e.target.value === 'texte' ? { texte: '' } : { nombre: '0' })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm">
          <option value="question">{t('editeurFormulaire.logique.valeurQuestion')}</option>
          <option value="texte">{t('editeurFormulaire.logique.valeurTexte')}</option>
          {nombres && <option value="nombre">{t('editeurFormulaire.logique.valeurNombre')}</option>}
        </select>
        {'question' in v
          ? selectQuestion(v.question, (x) => onChange({ question: x }))
          : 'texte' in v
            ? champ(v.texte, (x) => onChange({ texte: x }), t('editeurFormulaire.logique.valeurTexte'), false)
            : champ(v.nombre, (x) => onChange({ nombre: x }), t('editeurFormulaire.logique.valeurNombre'))}
      </div>
    );
  };

  const menu = (l: LogiqueEditeur) => {
    switch (l.genre) {
      case 'bornes':
        return (
          <div className="flex flex-wrap gap-1">
            {champ(l.min ?? '', (x) => changer({ min: x === '' ? null : x }), t('editeurFormulaire.logique.minimum'))}
            {champ(l.max ?? '', (x) => changer({ max: x === '' ? null : x }), t('editeurFormulaire.logique.maximum'))}
          </div>
        );
      case 'comparaison':
        return (
          <div className="flex flex-wrap gap-1">
            <select value={l.operateur} disabled={verrouille} aria-label={t('editeurFormulaire.conditionOperateur')} onChange={(e) => changer({ operateur: e.target.value })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm">
              {(['<=', '<', '>=', '>', '=', '!='] as const).map((o) => <option key={o} value={o}>{t(`editeurFormulaire.logique.operateurs.${NOM_OPERATEUR[o]}`)}</option>)}
            </select>
            {selectQuestion(l.question, (x) => changer({ question: x }))}
          </div>
        );
      case 'chiffres':
        return (
          <div className="flex flex-wrap gap-1">
            {champ(String(l.min), (x) => changer({ min: Number(x) || 0 }), t('editeurFormulaire.logique.minimum'))}
            {champ(String(l.max), (x) => changer({ max: Number(x) || 0 }), t('editeurFormulaire.logique.maximum'))}
          </div>
        );
      case 'copie':
      case 'libelle_choix':
        return selectQuestion(l.question, (x) => changer({ question: x }), l.genre === 'libelle_choix' ? (x) => x.type === 'select_one' || x.type === 'select_multiple' : undefined);
      case 'somme_repetition':
        return selectQuestion(l.question, (x) => changer({ question: x }), (x) => !!x.repetition && x.repetition !== ici.repetition && NUMERIQUES.has(x.type), autres);
      case 'somme':
        return (
          <div className="flex flex-wrap gap-2">
            {lisibles.filter((x) => NUMERIQUES.has(x.type)).map((x) => (
              <label key={x.nom} className="flex items-center gap-1 text-sm">
                <input
                  type="checkbox"
                  disabled={verrouille}
                  checked={l.questions.includes(x.nom)}
                  onChange={(e) => changer({ questions: e.target.checked ? [...l.questions, x.nom] : l.questions.filter((n) => n !== x.nom) })}
                />
                <span className="font-mono text-xs">{x.nom}</span>
              </label>
            ))}
          </div>
        );
      case 'nombre_repetitions':
        return (
          <div className="flex flex-wrap gap-1">
            <select value={l.repetition} disabled={verrouille} aria-label={t('editeurFormulaire.logique.repetition')} onChange={(e) => changer({ repetition: e.target.value, compteur: `compte_${e.target.value}` })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm">
              <option value="" />
              {questions.filter((x) => x.type === 'repetition').map((x) => <option key={x.nom} value={x.nom}>{x.nom}</option>)}
            </select>
            {champ(l.compteur, (x) => changer({ compteur: x.replace(/\s+/g, '_') }), t('editeurFormulaire.logique.compteur'))}
            <p className="w-full text-xs text-ardoise-500">{t('editeurFormulaire.logique.aideCompteur')}</p>
          </div>
        );
      case 'concatenation':
        return (
          <div className="space-y-1">
            {l.parties.map((p, i) => (
              <div key={i} className="flex flex-wrap items-center gap-1">
                {editeurValeur(p, (v) => changer({ parties: l.parties.map((x, k) => (k === i ? v : x)) }), `${i + 1}.`, false)}
                <button type="button" disabled={verrouille} onClick={() => changer({ parties: l.parties.filter((_, k) => k !== i) })} className="min-h-9 rounded border border-red-200 px-2 text-xs text-red-800">×</button>
              </div>
            ))}
            <button type="button" disabled={verrouille} onClick={() => changer({ parties: [...l.parties, { texte: '' }] })} className="min-h-9 rounded-lg border border-ardoise-300 px-3 text-xs">+ {t('editeurFormulaire.logique.ajouterMorceau')}</button>
          </div>
        );
      case 'condition':
        return (
          <div className="space-y-1">
            <div className="flex flex-wrap items-center gap-1">
              <span className="text-xs text-ardoise-600">{t('editeurFormulaire.logique.si')}</span>
              {selectQuestion(l.question, (x) => changer({ question: x }))}
              <select value={l.operateur} disabled={verrouille} aria-label={t('editeurFormulaire.conditionOperateur')} onChange={(e) => changer({ operateur: e.target.value, ...(e.target.value === 'coche' ? { valeur: { texte: '' } } : {}) })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm">
                {(['=', '!=', '>', '<', '>=', '<=', 'coche'] as const).map((o) => <option key={o} value={o}>{t(`editeurFormulaire.logique.operateurs.${NOM_OPERATEUR[o]}`)}</option>)}
              </select>
            </div>
            {editeurValeur(l.valeur, (v) => changer({ valeur: v }), t('editeurFormulaire.logique.valeur'), l.operateur !== 'coche')}
            {editeurValeur(l.alors, (v) => changer({ alors: v }), t('editeurFormulaire.logique.alors'))}
            {editeurValeur(l.sinon, (v) => changer({ sinon: v }), t('editeurFormulaire.logique.sinon'))}
          </div>
        );
      case 'valeur_liste':
        return (
          <div className="flex flex-wrap gap-1">
            <select value={l.fichier} disabled={verrouille} aria-label={t('editeurFormulaire.logique.liste')} onChange={(e) => changer({ fichier: e.target.value })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm">
              {LISTES_SERVIES.map((x) => <option key={x} value={x}>{t(`editeurFormulaire.blocs.${x}`)}</option>)}
            </select>
            {champ(l.colonne, (x) => changer({ colonne: x.trim() }), t('editeurFormulaire.logique.colonneRendue'))}
            {champ(l.cle, (x) => changer({ cle: x.trim() }), t('editeurFormulaire.logique.colonneCle'))}
            {selectQuestion(l.question, (x) => changer({ question: x }), (x) => x.type === 'select_one_from_file')}
            <p className="w-full text-xs text-ardoise-500">{t('editeurFormulaire.logique.aideValeurListe')}</p>
          </div>
        );
      case 'cascade': {
        // Les colonnes de la liste de cette question : name, et celles que portent ses choix.
        const colonnes = ici.liste ? ['name', ...new Set((listes[ici.liste] ?? []).flatMap((c) => Object.keys(c.colonnes ?? {})))] : [];
        return (
          <div className="space-y-1">
            {l.conditions.map((c, i) => (
              <div key={i} className="flex flex-wrap items-center gap-1">
                {colonnes.length > 1 ? (
                  <select value={c.colonne} disabled={verrouille} aria-label={t('editeurFormulaire.logique.colonne')} onChange={(e) => changer({ conditions: l.conditions.map((x, k) => (k === i ? { ...x, colonne: e.target.value } : x)) })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm">
                    <option value="" />
                    {colonnes.map((x) => <option key={x} value={x}>{x}</option>)}
                  </select>
                ) : (
                  champ(c.colonne, (x) => changer({ conditions: l.conditions.map((y, k) => (k === i ? { ...y, colonne: x.trim() } : y)) }), t('editeurFormulaire.logique.colonne'))
                )}
                <span className="text-xs text-ardoise-600">=</span>
                {editeurValeur(c.valeur, (v) => changer({ conditions: l.conditions.map((x, k) => (k === i ? { ...x, valeur: v as { question: string } | { texte: string } } : x)) }), '', false)}
                <button type="button" disabled={verrouille} onClick={() => changer({ conditions: l.conditions.filter((_, k) => k !== i) })} className="min-h-9 rounded border border-red-200 px-2 text-xs text-red-800">×</button>
              </div>
            ))}
            <button type="button" disabled={verrouille} onClick={() => changer({ conditions: [...l.conditions, { colonne: '', valeur: { question: '' } }] })} className="min-h-9 rounded-lg border border-ardoise-300 px-3 text-xs">+ {t('editeurFormulaire.logique.ajouterCondition')}</button>
            <p className="text-xs text-ardoise-500">{t('editeurFormulaire.logique.aideCascade')}</p>
          </div>
        );
      }
    }
  };

  return (
    <div className="space-y-2 rounded border border-ardoise-100 p-2">
      <div className="flex flex-wrap items-center gap-2">
        <p className="me-auto text-sm text-ardoise-700">{t(`editeurFormulaire.logique.titres.${colonne}`)}</p>
        <button type="button" disabled={verrouille} onClick={() => setMode(mode === 'menu' ? 'texte' : 'menu')} className="min-h-9 rounded border border-ardoise-300 px-2 text-xs disabled:opacity-50">
          {t(mode === 'menu' ? 'editeurFormulaire.logique.ecrireTexte' : 'editeurFormulaire.logique.parMenus')}
        </button>
      </div>
      {expression && (
        <p className="text-xs text-ardoise-600">
          {t('editeurFormulaire.logique.actuelle')} <code dir="ltr" className="break-all rounded bg-ardoise-50 px-1">{expression}</code>
          {!logiqueLue && <span className="ms-1">{t('editeurFormulaire.logique.texteSeulement')}</span>}
        </p>
      )}
      {mode === 'menu' ? (
        <div className="space-y-2">
          <select value={logique?.genre ?? ''} disabled={verrouille} aria-label={t('editeurFormulaire.logique.genre')} onChange={(e) => choisirGenre(e.target.value)} className="min-h-11 w-full rounded-lg border border-ardoise-300 px-2 text-sm">
            <option value="">{t('editeurFormulaire.logique.choisir')}</option>
            {GENRES[colonne].map((g) => <option key={g} value={g}>{t(`editeurFormulaire.logique.genres.${g}`)}</option>)}
          </select>
          {logique && menu(logique)}
        </div>
      ) : (
        <div className="space-y-1">
          <textarea value={texte} disabled={verrouille} dir="ltr" rows={3} aria-label={t('editeurFormulaire.logique.expression')} onChange={(e) => setTexte(e.target.value)} className="w-full rounded-lg border border-ardoise-300 px-2 py-1 font-mono text-xs" />
          <p className="text-xs text-ardoise-500">{t('editeurFormulaire.logique.aideTexte')}</p>
        </div>
      )}
      {colonne === 'contrainte' && (
        <div className="grid gap-1 sm:grid-cols-2">
          <input value={msg.fr ?? ''} disabled={verrouille} dir="ltr" placeholder={t('editeurFormulaire.logique.messageFr')} aria-label={t('editeurFormulaire.logique.messageFr')} onChange={(e) => setMsg({ ...msg, fr: e.target.value || null })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm" />
          <input value={msg.ar ?? ''} disabled={verrouille} dir="rtl" placeholder={t('editeurFormulaire.logique.messageAr')} aria-label={t('editeurFormulaire.logique.messageAr')} onChange={(e) => setMsg({ ...msg, ar: e.target.value || null })} className="min-h-11 rounded-lg border border-ardoise-300 px-2 text-sm" />
        </div>
      )}
      {refus.length > 0 && (
        <ul role="alert" className="list-disc rounded border border-red-300 bg-red-50 p-2 ps-6 text-xs text-red-900">
          {refus.map((m, i) => <li key={i}>{m}</li>)}
        </ul>
      )}
      {!verrouille && (
        <div className="flex flex-wrap gap-1">
          <button type="button" disabled={enCours || (mode === 'menu' ? !logique : !texte.trim())} onClick={() => void appliquer()} className="min-h-9 rounded-lg bg-siipi-600 px-3 text-xs font-semibold text-white disabled:opacity-50">
            {t('editeurFormulaire.logique.appliquer')}
          </button>
          {expression && (
            <button type="button" onClick={() => { onEffacer(); setLogique(null); setTexte(''); }} className="min-h-9 rounded-lg border border-ardoise-300 px-3 text-xs">
              {t('editeurFormulaire.logique.effacer')}
            </button>
          )}
        </div>
      )}
    </div>
  );
}
