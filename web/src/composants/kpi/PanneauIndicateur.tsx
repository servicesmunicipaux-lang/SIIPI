// Le panneau d'un indicateur (refonte, lot 3b ; SPEC_refonte § 3.3).
//
// UN INDICATEUR RENSEIGNÉ s'ouvre sur son graphique : la valeur exacte au
// survol, la période réglable (3, 6, 12 mois, ou cinq ans), la comparaison
// avec l'année précédente, et le repère du gouvernorat quand au moins cinq
// communes y ont une valeur — sans en nommer aucune. Sous le graphique, les
// mêmes données en tableau (lisibles sans le dessin, exportables), puis la
// formule et les sources, en français et en arabe.
//
// UN INDICATEUR NON RENSEIGNÉ s'ouvre sur « Pour calculer cet indicateur, il
// manque : », avec de quoi compléter sur place — le formulaire du registre
// d'ajout, la déclaration, le paramètre de la commune. On complète une donnée
// SOURCE, jamais le résultat (règle d'or 1.1). Une fois la donnée enregistrée,
// l'écran se relit, et le graphique apparaît ici même, sans rechargement.
//
// LE TEMPS VA DE GAUCHE À DROITE, en arabe aussi (SPEC § 6, à confirmer en
// recette) : le graphique est posé dans un bloc « ltr », ses libellés restent
// dans la langue de l'écran.

import { useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { CartesianGrid, ComposedChart, Legend, Line, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import {
  api,
  ErreurApi,
  parametresSerie,
  type DependanceIndicateur,
  type IndicateurCatalogue,
  type ManqueIndicateur,
  type PointReference,
  type PointSerie,
  type ResultatIndicateur,
} from '../../lib/api';
import { formaterNombre } from '../../i18n';
import { BoutonExport } from '../BoutonExport';
import { useFormats } from '../../lib/formats';
import { useUniteIndicateur } from '../../lib/uniteIndicateur';
import { Chargement } from '../Elements';
import { ChiffreCle } from '../ui/ChiffreCle';
import { AtteinteObjectif, borneHaute, natureDuDetail, PastilleNature, PastilleSource, texteValeur } from './CarteIndicateur';
import { DetailConventions } from './DetailConventions';
import { ProvenanceOdd } from './ProvenanceOdd';
import { boutonCompleter as bouton, LigneACompleter } from './LigneACompleter';
import { bornesFenetre, decalerMois, finDeMois, libelleMois, type Fenetre } from './temps';

// Pour une fourchette (lot K), `valeur` est la borne basse et `valeurMax` la haute.
type Ligne = {
  cle: string;
  libelle: string;
  valeur: number | null;
  valeurMax: number | null;
  source: PointSerie['source'] | null;
  /** « estimé » ou « approximation » : dit à la place de « mesuré » (indicateurs ODD). */
  nature: 'estime' | 'approximation' | null;
  n1: number | null;
  reference: number | null;
};

export function PanneauIndicateur({
  communeId,
  annee,
  r,
  indicateur,
  catalogue,
  dependances,
  fnct,
  onFermer,
  onModifie,
  onOuvrirEcran,
}: {
  communeId: string;
  annee: number;
  r: ResultatIndicateur;
  indicateur: IndicateurCatalogue | undefined;
  catalogue: IndicateurCatalogue[];
  dependances: DependanceIndicateur[];
  fnct: boolean;
  onFermer: () => void;
  /** Une donnée a été enregistrée : l'écran relit les indicateurs. */
  onModifie: () => Promise<void>;
  /** Ouvrir un écran du portail (absent hors du portail communal). */
  onOuvrirEcran?: (ecran: string) => void;
}) {
  const { t, i18n } = useTranslation();
  const uniteIndicateur = useUniteIndicateur();
  const f = useFormats();
  const ar = i18n.language.startsWith('ar');
  const mensuel = indicateur?.granularite === 'mensuelle';
  const [fenetre, setFenetre] = useState<Fenetre>(mensuel ? '12m' : 'annees');
  const [comparer, setComparer] = useState(false);
  const [serie, setSerie] = useState<PointSerie[] | null>(null);
  const [serieN1, setSerieN1] = useState<PointSerie[]>([]);
  const [reference, setReference] = useState<PointReference[]>([]);
  const [manques, setManques] = useState<ManqueIndicateur[] | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);

  // Un indicateur d'une autre granularité ne propose pas les fenêtres en mois.
  useEffect(() => setFenetre(mensuel ? '12m' : 'annees'), [r.code, mensuel]);

  const b = useMemo(() => bornesFenetre(annee, fenetre), [annee, fenetre]);

  useEffect(() => {
    let annule = false;
    setSerie(null);
    setErreur(null);
    const n1 = comparer && b.pas === 'mois'
      ? api.serieIndicateur(communeId, r.code, `${decalerMois(b.debut.slice(0, 7), -12)}-01`, finDeMois(decalerMois(b.fin.slice(0, 7), -12)), 'mois')
      : Promise.resolve([] as PointSerie[]);
    Promise.all([
      api.serieIndicateur(communeId, r.code, b.debut, b.fin, b.pas),
      n1,
      api.referenceGouvernorat(communeId, r.code, b.debut, b.fin, b.pas).catch(() => [] as PointReference[]),
    ])
      .then(([s, s1, ref]) => {
        if (annule) return;
        setSerie(s);
        setSerieN1(s1);
        setReference(ref);
      })
      .catch((err) => !annule && setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur')));
    return () => {
      annule = true;
    };
    // La série se relit aussi quand l'indicateur change de valeur ou de statut :
    // c'est ainsi que le graphique apparaît après qu'on l'a complété.
  }, [communeId, r.code, r.statut, r.valeur, b, comparer, t]);

  useEffect(() => {
    if (r.statut !== 'non_renseigne') {
      setManques([]);
      return;
    }
    let annule = false;
    setManques(null);
    api
      .manquesIndicateur(communeId, r.code, annee)
      .then((m) => !annule && setManques(m))
      .catch((err) => !annule && setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur')));
    return () => {
      annule = true;
    };
  }, [communeId, r.code, r.statut, annee, t]);

  // Les lignes du graphique et du tableau : une par mois de la fenêtre (null
  // pour un mois sans valeur — le trou reste un trou), ou une par année.
  const lignes: Ligne[] = useMemo(() => {
    if (!serie) return [];
    const parCle = (points: { periode_debut: string }[], longueur: number) =>
      new Map(points.map((p) => [p.periode_debut.slice(0, longueur), p]));
    if (b.pas === 'mois') {
      const s = parCle(serie, 7);
      const s1 = parCle(serieN1, 7);
      const ref = parCle(reference, 7);
      return b.mois.map((m) => ({
        cle: m,
        libelle: libelleMois(m, i18n.language),
        valeur: (s.get(m) as PointSerie | undefined)?.valeur ?? null,
        valeurMax: borneHaute((s.get(m) as PointSerie | undefined)?.detail),
        source: (s.get(m) as PointSerie | undefined)?.source ?? null,
        nature: natureDuDetail((s.get(m) as PointSerie | undefined)?.detail),
        n1: (s1.get(decalerMois(m, -12)) as PointSerie | undefined)?.valeur ?? null,
        reference: (ref.get(m) as PointReference | undefined)?.moyenne ?? null,
      }));
    }
    const s = parCle(serie, 4);
    const ref = parCle(reference, 4);
    const premiere = Number(b.debut.slice(0, 4));
    return Array.from({ length: annee - premiere + 1 }, (_, i) => String(premiere + i)).map((a) => ({
      cle: a,
      libelle: a,
      valeur: (s.get(a) as PointSerie | undefined)?.valeur ?? null,
      valeurMax: borneHaute((s.get(a) as PointSerie | undefined)?.detail),
      source: (s.get(a) as PointSerie | undefined)?.source ?? null,
      nature: natureDuDetail((s.get(a) as PointSerie | undefined)?.detail),
      n1: null,
      reference: (ref.get(a) as PointReference | undefined)?.moyenne ?? null,
    }));
  }, [serie, serieN1, reference, b, annee, i18n.language]);

  const avecValeur = lignes.some((l) => l.valeur !== null);
  const avecReference = lignes.some((l) => l.reference !== null);
  const fourchette = lignes.some((l) => l.valeurMax !== null);
  const chiffre = (v: number) => formaterNombre(v, Math.abs(v) < 10 && !Number.isInteger(v) ? 2 : Number.isInteger(v) ? 0 : 1);
  const nombre = (v: number | null) => {
    if (v === null) return '—';
    const unite = uniteIndicateur(r.unite, v);
    return `${chiffre(v)}${unite ? ` ${unite}` : ''}`;
  };
  // « 80 – 100 % » : les deux bornes, jamais un point milieu.
  const nombreFourchette = (v: number, max: number | null) =>
    max === null || max === v ? nombre(v) : `${chiffre(v)} – ${nombre(max)}`;
  const valeurMaxR = borneHaute(r.detail);

  const sources = dependances.filter((d) => d.indicateur_code === r.code);
  const groupes = (liste: { groupe: number }[]) => [...new Set(liste.map((d) => d.groupe))];

  return (
    <div className="space-y-6">
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0 space-y-3">
          <h2 className="text-lg font-semibold leading-snug text-ardoise-900">{ar ? r.libelle_ar : r.libelle_fr}</h2>
          {r.statut === 'renseigne' && r.valeur != null ? (
            <p className="flex flex-wrap items-center gap-x-3 gap-y-2">
              <ChiffreCle
                valeur={valeurMaxR !== null && valeurMaxR !== r.valeur ? `${texteValeur(r.valeur)} – ${texteValeur(valeurMaxR)}` : texteValeur(r.valeur)}
                unite={uniteIndicateur(r.unite, valeurMaxR ?? r.valeur)}
              />
              <PastilleSource r={r} />
              <PastilleNature r={r} />
            </p>
          ) : (
            <p className="text-sm text-ardoise-500" title={t(`kpi.statuts.aide.${r.statut}`)}>{t(`kpi.statuts.${r.statut}`)}</p>
          )}
          <AtteinteObjectif r={r} />
          {r.source === 'declare' && r.declaration?.source && (
            <p className="text-xs text-ardoise-600">
              {t('kpi.declaration.etude', {
                source: r.declaration.source,
                date: r.declaration.date_reference ? f.date(r.declaration.date_reference) : '—',
              })}
            </p>
          )}
        </div>
        <button type="button" onClick={onFermer} className={`${bouton} shrink-0`}>
          {t('kpi.panneau.fermer')}
        </button>
      </div>

      {erreur && (
        <p role="alert" className="rounded-lg border border-red-300 bg-red-50 p-3 text-sm text-red-900">{erreur}</p>
      )}

      {/* --- Ce qui manque ------------------------------------------------------ */}
      {r.statut === 'sans_objet' && <p className="rounded-lg bg-ardoise-50 p-3 text-sm text-ardoise-700">{t('kpi.statuts.aide.sans_objet')}</p>}
      {r.statut === 'non_renseigne' && (
        <section className="space-y-3 rounded-xl border border-amber-300 bg-amber-50 p-3" aria-labelledby={`manques-${r.code}`}>
          <h3 id={`manques-${r.code}`} className="font-semibold text-amber-950">{t('kpi.panneau.ilManque')}</h3>
          {manques === null ? (
            <Chargement />
          ) : (
            <ul className="space-y-2">
              {groupes(manques).map((g) => (
                <li key={g} className="space-y-2 rounded-lg bg-white p-2">
                  {manques
                    .filter((m) => m.groupe === g)
                    .map((m, i) => (
                      <div key={`${m.groupe}-${m.ordre}`} className="space-y-2">
                        {i > 0 && <p className="text-xs font-medium text-ardoise-500">{t('kpi.panneau.ou')}</p>}
                        <LigneACompleter
                          nature={m.nature}
                          cible={m.cible}
                          communeId={communeId}
                          annee={annee}
                          catalogue={catalogue}
                          lectureSeule={fnct}
                          onOuvrirEcran={onOuvrirEcran}
                          onFait={onModifie}
                        >
                          <span className="text-sm text-ardoise-900">
                            {ar ? m.libelle_ar : m.libelle_fr}
                            {(m.nature === 'citoyen' || m.nature === 'fnct') && (
                              <span className="block text-xs text-ardoise-500">{t(`kpi.panneau.nature.${m.nature}`)}</span>
                            )}
                          </span>
                        </LigneACompleter>
                      </div>
                    ))}
                </li>
              ))}
            </ul>
          )}
          {fnct && <p className="text-xs text-amber-900">{t('kpi.panneau.fnctLecture')}</p>}
        </section>
      )}

      {/* --- Le graphique -------------------------------------------------------- */}
      <section className="space-y-3" aria-labelledby={`graphique-${r.code}`}>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h3 id={`graphique-${r.code}`} className="text-base font-semibold text-ardoise-900">{t('kpi.panneau.evolution')}</h3>
          <div className="flex flex-wrap gap-1" role="group" aria-label={t('kpi.panneau.periode')}>
            {(mensuel ? (['3m', '6m', '12m', 'annees'] as const) : (['annees'] as const)).map((f) => (
              <button
                key={f}
                type="button"
                aria-pressed={fenetre === f}
                onClick={() => setFenetre(f)}
                className={`min-h-9 rounded-full px-3 text-xs font-medium ${fenetre === f ? 'bg-siipi-600 text-white' : 'bg-white text-ardoise-700 ring-1 ring-ardoise-300'}`}
              >
                {t(`kpi.panneau.fenetres.${f}`)}
              </button>
            ))}
          </div>
        </div>
        {b.pas === 'mois' && (
          <label className="flex min-h-10 items-center gap-2 text-sm text-ardoise-700">
            <input type="checkbox" checked={comparer} onChange={(e) => setComparer(e.target.checked)} className="size-4" />
            {t('kpi.panneau.comparer')}
          </label>
        )}
        {!mensuel && indicateur && <p className="text-xs text-ardoise-500">{t(`kpi.carte.granularite.${indicateur.granularite}`)}</p>}

        {serie === null ? (
          <Chargement />
        ) : !avecValeur ? (
          <p className="rounded-lg border border-ardoise-200 bg-white p-3 text-sm text-ardoise-600">{t('kpi.panneau.aucunPoint')}</p>
        ) : (
          <div className="h-56 w-full" dir="ltr">
            <ResponsiveContainer width="100%" height="100%">
              <ComposedChart data={lignes} margin={{ top: 8, right: 8, bottom: 0, left: 0 }}>
                <CartesianGrid stroke="#e5e7eb" strokeDasharray="3 3" />
                <XAxis dataKey="libelle" tick={{ fontSize: 11 }} />
                <YAxis tick={{ fontSize: 11 }} width={48} tickFormatter={(v: number) => formaterNombre(v, Number.isInteger(v) ? 0 : 1)} />
                <Tooltip
                  formatter={(v) => (typeof v === 'number' ? nombre(v) : '—')}
                  labelStyle={{ direction: ar ? 'rtl' : 'ltr' }}
                  contentStyle={{ direction: ar ? 'rtl' : 'ltr', fontSize: 12 }}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                <Line type="monotone" dataKey="valeur" name={t(fourchette ? 'kpi.panneau.serie.borneBasse' : 'kpi.panneau.serie.valeur')} stroke="#13784f" strokeWidth={2} connectNulls={false} isAnimationActive={false} />
                {fourchette && (
                  <Line type="monotone" dataKey="valeurMax" name={t('kpi.panneau.serie.borneHaute')} stroke="#13784f" strokeWidth={2} strokeDasharray="6 3" connectNulls={false} isAnimationActive={false} />
                )}
                {comparer && b.pas === 'mois' && (
                  <Line type="monotone" dataKey="n1" name={t('kpi.panneau.serie.n1')} stroke="#6f7c8d" strokeDasharray="5 4" connectNulls={false} isAnimationActive={false} />
                )}
                {avecReference && (
                  <Line type="monotone" dataKey="reference" name={t('kpi.panneau.serie.reference')} stroke="#d97706" strokeDasharray="2 3" dot={false} connectNulls={false} isAnimationActive={false} />
                )}
              </ComposedChart>
            </ResponsiveContainer>
          </div>
        )}
        {serie !== null && avecValeur && !avecReference && <p className="text-xs text-ardoise-500">{t('kpi.panneau.referenceAbsente')}</p>}
      </section>

      {/* --- Les données sous le graphique --------------------------------------- */}
      {serie !== null && avecValeur && (
        <section className="space-y-3" aria-labelledby={`donnees-${r.code}`}>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h3 id={`donnees-${r.code}`} className="text-base font-semibold text-ardoise-900">{t('kpi.panneau.donnees')}</h3>
            <BoutonExport chemin={`/kpi/serie?${parametresSerie(communeId, r.code, b.debut, b.fin, b.pas)}`} desactive={!avecValeur} />
          </div>
          <div className="overflow-x-auto rounded-lg border border-ardoise-200">
            <table className="w-full text-sm">
              <thead className="bg-ardoise-50 text-xs text-ardoise-600">
                <tr>
                  <th className="px-2 py-1.5 text-start">{t('kpi.panneau.colonnes.periode')}</th>
                  <th className="px-2 py-1.5 text-end">{t('kpi.panneau.serie.valeur')}</th>
                  <th className="px-2 py-1.5 text-start">{t('kpi.panneau.colonnes.source')}</th>
                  {comparer && b.pas === 'mois' && <th className="px-2 py-1.5 text-end">{t('kpi.panneau.serie.n1')}</th>}
                  {avecReference && <th className="px-2 py-1.5 text-end">{t('kpi.panneau.serie.reference')}</th>}
                </tr>
              </thead>
              <tbody>
                {lignes.map((l) => (
                  <tr key={l.cle} className="border-t border-ardoise-100">
                    <td className="px-2 py-1.5">{l.libelle}</td>
                    <td className="chiffres px-2 py-1.5 text-end">{l.valeur === null ? <span className="text-ardoise-400">{t('kpi.statuts.non_renseigne')}</span> : nombreFourchette(l.valeur, l.valeurMax)}</td>
                    <td className="px-2 py-1.5 text-xs">{l.source === 'mesure' && l.nature ? t(`kpi.odd.nature.${l.nature}`) : l.source ? t(`kpi.sources.${l.source}`) : ''}</td>
                    {comparer && b.pas === 'mois' && <td className="chiffres px-2 py-1.5 text-end">{nombre(l.n1)}</td>}
                    {avecReference && <td className="chiffres px-2 py-1.5 text-end">{nombre(l.reference)}</td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}

      <ProvenanceOdd r={r} />
      <DetailConventions r={r} />

      {/* --- La formule et les sources ------------------------------------------- */}
      <section className="space-y-3 rounded-xl border border-ardoise-200 bg-white p-4" aria-labelledby={`formule-${r.code}`}>
        <h3 id={`formule-${r.code}`} className="text-base font-semibold text-ardoise-900">{t('kpi.panneau.formule')}</h3>
        <p className="text-sm text-ardoise-700">{(ar ? indicateur?.description_ar : indicateur?.description) ?? '—'}</p>
        {sources.length > 0 && (
          <>
            <h4 className="pt-1 text-sm font-medium text-ardoise-700">{t('kpi.panneau.sources')}</h4>
            <ul className="list-disc space-y-1 ps-5 text-sm text-ardoise-700">
              {groupes(sources).map((g) => (
                <li key={g}>
                  {sources
                    .filter((d) => d.groupe === g)
                    .map((d) => (ar ? d.libelle_ar : d.libelle_fr))
                    .join(` ${t('kpi.panneau.ou')} `)}
                </li>
              ))}
            </ul>
          </>
        )}
      </section>
    </div>
  );
}
