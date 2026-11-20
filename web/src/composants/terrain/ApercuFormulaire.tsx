// L'aperçu d'un formulaire de terrain (jalon F, F1.6) : la définition JSON telle
// que l'agent la verra sur son téléphone, pour la vérifier avant publication.
//
// UN APERÇU, PAS UN MOTEUR. Les expressions (relevant, constraint, calculation)
// ne sont pas évaluées ici : elles sont montrées en clair sous la question
// qu'elles conditionnent. Évaluer du XPath dans le portail ferait un second
// moteur, qui divergerait un jour de celui de l'application (F3) — et un aperçu
// qui ment est pire qu'un aperçu qui montre la règle.
//
// Le format lu est celui de docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md.

import { useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';

type Libelle = { fr: string | null; ar: string | null } | null;
type Noeud = {
  type: string;
  nom: string;
  ligne: number;
  role: string | null;
  libelle: Libelle;
  indice: Libelle;
  requis: boolean;
  message_requis: Libelle;
  relevant: string | null;
  contrainte: string | null;
  message_contrainte: Libelle;
  calcul: string | null;
  filtre_choix: string | null;
  defaut: string | null;
  parametres: Record<string, string>;
  liste: string | null;
  liste_siipi: string | null;
  neutralise?: { motif_fr: string; motif_ar: string; point_ouvert: string } | null;
  enfants?: Noeud[];
};
type Choix = { nom: string; libelle: { fr: string | null; ar: string | null } };
export type DefinitionFormulaire = {
  format: string;
  formulaire: { id: string; titre: { fr: string | null; ar: string | null }; version: string | null; langues: string[] };
  questions: Noeud[];
  listes: Record<string, Choix[]>;
  listes_siipi: { nom: string; colonnes: string[]; questions: string[] }[];
  trace: { question: string; intervalle_s: number; distance_m: number | null } | null;
  troncon: string | null;
  point: string | null;
  neutralises?: { nom: string; ligne: number; type: string }[];
};

const METADONNEES = new Set(['start', 'end', 'today']);

export function ApercuFormulaire({ definition }: { definition: DefinitionFormulaire }) {
  const { t, i18n } = useTranslation();
  const [langue, setLangue] = useState<'fr' | 'ar'>(i18n.language.startsWith('ar') && definition.formulaire.langues.includes('ar') ? 'ar' : 'fr');
  const [calculs, setCalculs] = useState(false);
  // La langue choisie si le formulaire la porte, sinon le français : c'est ce que fera l'application.
  const texte = (l: Libelle | undefined) => (l ? (langue === 'ar' ? l.ar ?? l.fr : l.fr ?? l.ar) ?? '' : '');
  const lisible = (s: string) => s.replace(/\$\{([^}]+)\}/g, '«$1»');
  const metadonnees = definition.questions.filter((q) => METADONNEES.has(q.type)).map((q) => q.type);

  const regle = (cle: string, valeur: string | null, message?: string) =>
    valeur ? (
      <p className="mt-1 text-xs text-ardoise-600" dir="ltr">
        <span className="font-semibold">{t(`formulairesTerrain.apercu.${cle}`)}</span> <code>{valeur}</code>
        {message ? <span dir={langue === 'ar' ? 'rtl' : 'ltr'}> — {message}</span> : null}
      </p>
    ) : null;

  const champ = (q: Noeud) => {
    const commun = 'mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 bg-ardoise-50 px-3 text-sm';
    switch (q.type) {
      case 'text':
        return <input disabled className={commun} />;
      case 'integer':
      case 'decimal':
        return <input disabled type="number" className={commun} />;
      case 'date':
        return <input disabled type="date" className={commun} />;
      case 'datetime':
        return <input disabled type="datetime-local" className={commun} />;
      case 'select_one':
      case 'select_multiple': {
        const choix = (q.liste && definition.listes[q.liste]) || [];
        return (
          <ul className="mt-1 space-y-1">
            {choix.map((c) => (
              <li key={c.nom} className="flex items-center gap-2 text-sm">
                <input disabled type={q.type === 'select_one' ? 'radio' : 'checkbox'} />
                {texte(c.libelle)}
              </li>
            ))}
          </ul>
        );
      }
      case 'select_one_from_file':
        return (
          <p className="mt-1 rounded-lg border border-dashed border-siipi-300 bg-siipi-50 px-3 py-2 text-sm text-siipi-900">
            {t('formulairesTerrain.apercu.listeSiipi', { liste: q.liste_siipi ?? '' })}
          </p>
        );
      case 'image':
        return <p className="mt-1 text-sm text-ardoise-700">📷 {t('formulairesTerrain.apercu.photo')}{q.parametres['max-pixels'] ? ` (${q.parametres['max-pixels']} px)` : ''}</p>;
      case 'audio':
        return <p className="mt-1 text-sm text-ardoise-700">🎙 {t('formulairesTerrain.apercu.son')}</p>;
      case 'geopoint':
        return <p className="mt-1 text-sm text-ardoise-700">📍 {t('formulairesTerrain.apercu.position')}</p>;
      case 'geotrace':
        return (
          <p className="mt-1 text-sm text-ardoise-700">
            🛣 {q.role === 'trajet' && definition.trace
              ? t('formulairesTerrain.apercu.trajet', { s: definition.trace.intervalle_s })
              : t('formulairesTerrain.apercu.ligne')}
          </p>
        );
      default:
        return null;
    }
  };

  // Un élément neutralisé (ce qui désigne une personne, DECISIONS_2026-11-12 § 3) n'est
  // jamais montré à l'agent : l'aperçu ne le montre pas non plus, il le nomme au-dessus.
  const neutralises = definition.neutralises ?? [];

  const rendre = (liste: Noeud[]): ReactNode =>
    liste.map((q) => {
      if (q.neutralise || METADONNEES.has(q.type)) return null;
      if (q.type === 'calculate') {
        return calculs ? (
          <div key={q.nom} className="rounded border border-dashed border-ardoise-200 px-2 py-1 text-xs text-ardoise-500" dir="ltr">
            {t('formulairesTerrain.apercu.calcul')} <code>{q.nom}</code> = <code>{q.calcul}</code>
          </div>
        ) : null;
      }
      if (q.type === 'groupe' || q.type === 'repetition') {
        return (
          <fieldset key={q.nom} className={`rounded-xl border p-3 ${q.type === 'repetition' ? 'border-siipi-300 bg-siipi-50/40' : 'border-ardoise-200'}`}>
            <legend className="px-1 text-sm font-semibold text-ardoise-900">
              {texte(q.libelle) || q.nom}
              {q.type === 'repetition' && <span className="ms-2 rounded bg-siipi-100 px-1.5 py-0.5 text-xs font-normal text-siipi-800">{t('formulairesTerrain.apercu.repete')}</span>}
            </legend>
            {q.role === 'troncon' && <p className="mb-2 text-xs text-siipi-800">{t('formulairesTerrain.apercu.troncon')}</p>}
            {q.role === 'point' && <p className="mb-2 text-xs text-siipi-800">{t('formulairesTerrain.apercu.point')}</p>}
            {regle('affichee', q.relevant)}
            <div className="space-y-3">{rendre(q.enfants ?? [])}</div>
          </fieldset>
        );
      }
      return (
        <div key={q.nom}>
          <label className={q.type === 'note' ? 'block text-sm text-ardoise-800' : 'block text-sm font-medium text-ardoise-900'}>
            {lisible(texte(q.libelle))}
            {q.requis && <span className="ms-1 text-red-700" aria-label={t('formulairesTerrain.apercu.requis')}>*</span>}
          </label>
          {q.indice && <p className="text-xs text-ardoise-600">{lisible(texte(q.indice))}</p>}
          {champ(q)}
          {regle('affichee', q.relevant)}
          {regle('controle', q.contrainte, q.message_contrainte ? texte(q.message_contrainte) : undefined)}
          {regle('filtre', q.filtre_choix)}
          {regle('defaut', q.defaut)}
        </div>
      );
    });

  return (
    <div className="rounded-xl border border-ardoise-200 bg-white p-4">
      <div className="mb-3 flex flex-wrap items-center gap-3">
        <h3 className="me-auto text-base font-semibold text-ardoise-900" dir={langue === 'ar' ? 'rtl' : 'ltr'}>
          {texte(definition.formulaire.titre)}
          {definition.formulaire.version && <span className="ms-2 text-xs font-normal text-ardoise-500">v{definition.formulaire.version}</span>}
        </h3>
        <div className="flex gap-1" role="group" aria-label={t('formulairesTerrain.apercu.langue')}>
          {(['fr', 'ar'] as const).map((l) => (
            <button
              key={l}
              type="button"
              onClick={() => setLangue(l)}
              disabled={!definition.formulaire.langues.includes(l)}
              className={`min-h-9 rounded-lg px-3 text-sm ${langue === l ? 'bg-siipi-600 text-white' : 'border border-ardoise-300 text-ardoise-700'} disabled:opacity-40`}
            >
              {l === 'fr' ? 'Français' : 'العربية'}
            </button>
          ))}
        </div>
        <label className="flex items-center gap-2 text-xs text-ardoise-700">
          <input type="checkbox" checked={calculs} onChange={(e) => setCalculs(e.target.checked)} />
          {t('formulairesTerrain.apercu.montrerCalculs')}
        </label>
      </div>
      {neutralises.length > 0 && (
        <p className="mb-3 rounded-lg border border-amber-300 bg-amber-50 px-3 py-2 text-xs text-amber-900">
          {t('formulairesTerrain.apercu.neutralises', { n: neutralises.length, liste: neutralises.map((x) => x.nom).join(', ') })}
        </p>
      )}
      {metadonnees.length > 0 && (
        <p className="mb-3 text-xs text-ardoise-600">{t('formulairesTerrain.apercu.metadonnees', { liste: metadonnees.join(', ') })}</p>
      )}
      <div className="mx-auto max-w-md space-y-3 rounded-2xl border-4 border-ardoise-800 p-3" dir={langue === 'ar' ? 'rtl' : 'ltr'}>
        {rendre(definition.questions)}
      </div>
    </div>
  );
}
