// « Relevés de terrain » (jalon F, F6) : les collectes reçues de l'application de
// terrain, que la commune contrôle, corrige, valide ou rejette, puis intègre dans
// ses circuits.
//
// LA COMMUNE DÉCIDE, LA PLATEFORME PROPOSE (règle d'or 1.5). Le type d'un point
// ou d'un tronçon est lu dans les réponses quand le formulaire le dit ; l'élément
// le plus proche d'un objet libre est une proposition, que le directeur confirme
// ou remplace. La FNCT qui ouvre le portail d'une commune lit sans décider : la
// base le tient (migration 113), l'écran n'offre pas les gestes.
//
// JAMAIS PAR AGENT (DECISIONS_2026-11-12.md § 3, non tranché). La liste n'a ni
// colonne, ni filtre, ni tri par auteur. Le directeur peut lire l'auteur d'UNE
// collecte, dans sa fiche, par un geste exprès : la lecture est journalisée, et
// l'écran le dit avant.
//
// LA DONNÉE REÇUE NE CHANGE JAMAIS. Une correction s'écrit à côté : la fiche
// montre la valeur en vigueur et, quand elle diffère, la valeur reçue.

import { useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { CircleMarker, MapContainer, Polyline, Tooltip, useMapEvents } from 'react-leaflet';
import L from 'leaflet';
import 'leaflet/dist/leaflet.css';
import { CartesianGrid, Line, LineChart, ResponsiveContainer, Tooltip as InfoBulle, XAxis, YAxis } from 'recharts';
import {
  api,
  ErreurApi,
  lireOctetsFichier,
  telechargerReleveTerrain,
  type AvisReleveTerrain,
  type Circuit,
  type FicheReleveTerrain,
  type IntegrationReleveTerrain,
  type PageRelevesTerrain,
  type Vehicule,
} from '../../lib/api';
import { useFormats } from '../../lib/formats';
import { Chargement, Erreur, PhotoDeposee } from '../Elements';
import { FondsDeCarte } from '../carte/FondsDeCarte';
import { Pastille, type TonPastille } from '../ui/Pastille';
import { useAjoutEnLigne } from '../ajout/useAjoutEnLigne';
import type { Prerempli } from '../ajout/registre';

type Fiche = FicheReleveTerrain;
type Media = Fiche['medias'][number];

const TON_ETAT: Record<string, TonPastille> = { recue: 'attention', validee: 'declare', rejetee: 'action', integree: 'mesure' };
// La couleur d'un tronçon suit son type ; la légende dit le type en mots.
const COULEUR_MODE: Record<string, string> = { porte_a_porte: '#15803d', conteneurs: '#1d4ed8', mixte: '#7e22ce', aucun: '#64748b' };
const TYPES_POINT = ['porte_a_porte', 'point_de_collecte', 'debut_collecte', 'fin_collecte', 'point_noir', 'centre_transfert', 'hors_conteneur', 'parc_municipal', 'autre'] as const;
const MODES = ['porte_a_porte', 'conteneurs', 'mixte'] as const;

const PAGE = 100;

// Un avis de l'API est un code et ses valeurs : il se dit dans la langue de
// l'écran. Les valeurs qui sont elles-mêmes des codes (un type de collecte, une
// provenance de tracé) sont traduites aussi ; le code « texte » porte un avis
// que l'API n'a pas su coder, montré tel quel.
function useTexteAvis() {
  const { t, i18n } = useTranslation();
  return (a: AvisReleveTerrain): string => {
    if (a.code === 'texte') return String(a.valeurs.texte ?? '');
    const v: Record<string, string | number> = { ...a.valeurs };
    // Le type d'un engin décrit : le libellé de son choix dans la langue de
    // l'écran (type_fr, type_ar), jamais son nom brut (« OTHER »).
    if (a.code === 'engin_decrit') {
      v.type = (i18n.language.startsWith('ar') ? (v.type_ar ?? v.type_fr) : (v.type_fr ?? v.type_ar)) ?? v.type;
    }
    for (const cle of ['declare', 'releve', 'retenu'] as const) {
      if (typeof v[cle] === 'string') {
        const code = String(v[cle]);
        v[cle] = cle === 'retenu' ? t(`relevesTerrain.typesPoint.${code}`, { defaultValue: code }) : t(`relevesTerrain.modes.${code}`, { defaultValue: code });
      }
    }
    if (typeof v.types === 'string') {
      v.types = String(v.types).split(', ').map((x) => t(`relevesTerrain.typesPoint.${x}`, { defaultValue: x })).join(', ');
    }
    if (typeof v.source === 'string') v.source = t(`relevesTerrain.sourcesTrace.${v.source}`, { defaultValue: String(v.source) });
    return t(`relevesTerrain.avisCodes.${a.code}`, v);
  };
}

const champ = 'min-h-11 rounded-lg border border-ardoise-300 bg-white px-3 text-sm';
const bouton = 'min-h-11 rounded-lg border border-ardoise-300 bg-white px-3 text-sm font-medium text-ardoise-800 hover:bg-ardoise-50 disabled:opacity-50';
const boutonPrincipal = 'min-h-11 rounded-lg bg-siipi-600 px-4 text-sm font-medium text-white disabled:opacity-50';

export function RelevesTerrain({ communeId, fnct }: { communeId: string; fnct: boolean }) {
  const { t } = useTranslation();
  const f = useFormats();
  const [page, setPage] = useState<PageRelevesTerrain | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [filtre, setFiltre] = useState<{ etat: string; du: string; au: string }>({ etat: '', du: '', au: '' });
  const [decalage, setDecalage] = useState(0);
  const [ouverte, setOuverte] = useState<string | null>(null);
  const lignes = page?.collectes ?? null;

  const charger = async () => {
    try {
      setPage(await api.relevesTerrain(communeId, { ...filtre, limite: PAGE, decalage }));
      setErreur(null);
    } catch (err) {
      setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
    }
  };
  useEffect(() => {
    void charger();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [communeId, filtre.etat, filtre.du, filtre.au, decalage]);
  // Un filtre changé repart de la première page.
  const filtrer = (f: typeof filtre) => {
    setDecalage(0);
    setFiltre(f);
  };

  if (ouverte) {
    return <FicheReleve id={ouverte} communeId={communeId} fnct={fnct} onRetour={() => { setOuverte(null); void charger(); }} />;
  }

  return (
    <section className="space-y-4">
      <header>
        <h2 className="text-xl font-semibold text-ardoise-900">{t('relevesTerrain.titre')}</h2>
        <p className="mt-1 max-w-3xl text-sm text-ardoise-600">{t(fnct ? 'relevesTerrain.introFnct' : 'relevesTerrain.intro')}</p>
      </header>

      <div className="flex flex-wrap items-end gap-3">
        <label className="text-sm">
          <span className="block text-ardoise-600">{t('relevesTerrain.filtreEtat')}</span>
          <select className={champ} value={filtre.etat} onChange={(e) => filtrer({ ...filtre, etat: e.target.value })}>
            <option value="">{t('relevesTerrain.tousEtats')}</option>
            {(['recue', 'validee', 'rejetee', 'integree'] as const).map((e) => (
              <option key={e} value={e}>{t(`relevesTerrain.etats.${e}`)}</option>
            ))}
          </select>
        </label>
        <label className="text-sm">
          <span className="block text-ardoise-600">{t('relevesTerrain.du')}</span>
          <input type="date" className={champ} value={filtre.du} onChange={(e) => filtrer({ ...filtre, du: e.target.value })} />
        </label>
        <label className="text-sm">
          <span className="block text-ardoise-600">{t('relevesTerrain.au')}</span>
          <input type="date" className={champ} value={filtre.au} onChange={(e) => filtrer({ ...filtre, au: e.target.value })} />
        </label>
      </div>

      {erreur && <Erreur message={erreur} onReessayer={() => void charger()} />}
      {!lignes && !erreur && <Chargement />}
      {lignes && lignes.length === 0 && (
        <p className="rounded-lg border border-dashed border-ardoise-300 p-4 text-sm text-ardoise-600">{t('relevesTerrain.aucune')}</p>
      )}
      {lignes && lignes.length > 0 && (
        <div className="overflow-x-auto rounded-lg border border-ardoise-200 bg-white">
          <table className="min-w-full text-sm">
            <thead className="bg-ardoise-50 text-start text-xs uppercase text-ardoise-600">
              <tr>
                <th className="px-3 py-2 text-start">{t('relevesTerrain.colonnes.date')}</th>
                <th className="px-3 py-2 text-start">{t('relevesTerrain.colonnes.formulaire')}</th>
                <th className="px-3 py-2 text-start">{t('relevesTerrain.colonnes.engin')}</th>
                <th className="px-3 py-2 text-start">{t('relevesTerrain.colonnes.circuit')}</th>
                <th className="px-3 py-2 text-start">{t('relevesTerrain.colonnes.contenu')}</th>
                <th className="px-3 py-2 text-start">{t('relevesTerrain.colonnes.etat')}</th>
              </tr>
            </thead>
            <tbody>
              {lignes.map((l) => (
                <tr key={l.id} className="border-t border-ardoise-100 hover:bg-ardoise-50">
                  <td className="px-3 py-2">
                    <button type="button" className="font-medium text-siipi-700 underline-offset-2 hover:underline" onClick={() => setOuverte(l.id)}>
                      {f.date(l.commence_le, { heure: true })}
                    </button>
                  </td>
                  <td className="px-3 py-2">{l.formulaire_titre_fr} <span className="text-ardoise-500">v{l.formulaire_numero}</span></td>
                  <td className="px-3 py-2">{l.engin_immatriculation ?? (l.engin_propose ? t('relevesTerrain.propose') : t('relevesTerrain.nonRenseigne'))}</td>
                  <td className="px-3 py-2">{l.circuit_nom ?? (l.circuit_propose ? t('relevesTerrain.propose') : t('relevesTerrain.nonRenseigne'))}</td>
                  <td className="px-3 py-2 text-ardoise-600">
                    {t('relevesTerrain.resume', { troncons: l.troncons, points: l.points_releves, objets: l.objets_libres })}
                    {l.elements_en_attente > 0 && (
                      <span className="ms-2"><Pastille ton="attention">{t('relevesTerrain.elementsEnAttente', { n: l.elements_en_attente })}</Pastille></span>
                    )}
                    {l.renvois_differents > 0 && (
                      <span className="ms-2"><Pastille ton="attention">{t('relevesTerrain.renvoisDifferents', { n: l.renvois_differents })}</Pastille></span>
                    )}
                  </td>
                  <td className="px-3 py-2"><Pastille ton={TON_ETAT[l.etat]}>{t(`relevesTerrain.etats.${l.etat}`)}</Pastille></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {page && page.total > 0 && (
        <div className="flex flex-wrap items-center gap-3 text-sm text-ardoise-700">
          <span role="status">
            {t('relevesTerrain.pagination', { du: page.decalage + 1, au: page.decalage + page.collectes.length, total: page.total })}
          </span>
          {page.decalage > 0 && (
            <button type="button" className={bouton} onClick={() => setDecalage(Math.max(0, page.decalage - PAGE))}>
              {t('relevesTerrain.pagePrecedente')}
            </button>
          )}
          {page.tronque && (
            <button type="button" className={bouton} onClick={() => setDecalage(page.decalage + PAGE)}>
              {t('relevesTerrain.pageSuivante')}
            </button>
          )}
        </div>
      )}
    </section>
  );
}

// ---------------------------------------------------------------------------
// La fiche d'une collecte (F6.2 à F6.8)
// ---------------------------------------------------------------------------

function FicheReleve({ id, communeId, fnct, onRetour }: { id: string; communeId: string; fnct: boolean; onRetour: () => void }) {
  const { t } = useTranslation();
  const f = useFormats();
  const [fiche, setFiche] = useState<Fiche | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [annonce, setAnnonce] = useState<string | null>(null);
  const [enCours, setEnCours] = useState(false);
  const [auteur, setAuteur] = useState<string | null | undefined>(undefined);
  const [motifRejet, setMotifRejet] = useState('');
  const [deplace, setDeplace] = useState<string | null>(null);
  const decide = !fnct;
  const texteAvis = useTexteAvis();

  const charger = async () => {
    try {
      setFiche(await api.releveTerrain(id));
      setErreur(null);
    } catch (err) {
      setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
    }
  };
  useEffect(() => {
    void charger();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [id]);

  // Un geste, puis la fiche relue : la base a le dernier mot sur ce qui vaut.
  const geste = async (fn: () => Promise<unknown>, message: string) => {
    setEnCours(true);
    setAnnonce(null);
    try {
      await fn();
      setAnnonce(message);
      setErreur(null);
      await charger();
    } catch (err) {
      setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
    } finally {
      setEnCours(false);
    }
  };
  const corriger = (saisie: Parameters<typeof api.corrigerReleveTerrain>[1]) =>
    geste(() => api.corrigerReleveTerrain(id, saisie), t('relevesTerrain.correctionInscrite'));

  if (!fiche) {
    return (
      <section className="space-y-3">
        <button type="button" className={bouton} onClick={onRetour}>{t('relevesTerrain.retour')}</button>
        {erreur ? <Erreur message={erreur} onReessayer={() => void charger()} /> : <Chargement />}
      </section>
    );
  }

  const s = fiche.session;
  const modifiable = decide && (s.etat === 'recue' || s.etat === 'validee');

  return (
    <section className="space-y-5">
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" className={bouton} onClick={onRetour}>{t('relevesTerrain.retour')}</button>
        <h2 className="text-xl font-semibold text-ardoise-900">
          {s.formulaire_titre_fr} — {f.date(s.commence_le, { heure: true })}
        </h2>
        <Pastille ton={TON_ETAT[s.etat]}>{t(`relevesTerrain.etats.${s.etat}`)}</Pastille>
      </div>

      {annonce && <p role="status" className="rounded-lg bg-siipi-50 p-3 text-sm text-siipi-800">{annonce}</p>}
      {erreur && <Erreur message={erreur} />}

      <dl className="grid gap-3 rounded-lg border border-ardoise-200 bg-white p-4 text-sm sm:grid-cols-2 lg:grid-cols-4">
        <div><dt className="text-ardoise-500">{t('relevesTerrain.jour')}</dt><dd>{f.date(s.jour_tunis)}</dd></div>
        <div><dt className="text-ardoise-500">{t('relevesTerrain.duree')}</dt><dd>{f.date(s.commence_le, { heure: true })} → {f.date(s.termine_le, { heure: true })}</dd></div>
        <div><dt className="text-ardoise-500">{t('relevesTerrain.colonnes.engin')}</dt><dd>{s.engin_immatriculation ?? (s.engin_propose ? t('relevesTerrain.propose') : t('relevesTerrain.nonRenseigne'))}</dd></div>
        <div><dt className="text-ardoise-500">{t('relevesTerrain.colonnes.circuit')}</dt><dd>{s.circuit_nom ?? (s.circuit_propose ? t('relevesTerrain.propose') : t('relevesTerrain.nonRenseigne'))}</dd></div>
        <div><dt className="text-ardoise-500">{t('relevesTerrain.voyage')}</dt><dd>{s.voyage ?? t('relevesTerrain.nonRenseigne')}</dd></div>
        <div><dt className="text-ardoise-500">{t('relevesTerrain.recue')}</dt><dd>{f.date(s.recu_le, { heure: true })}</dd></div>
        <div className="sm:col-span-2">
          <dt className="text-ardoise-500">{t('relevesTerrain.auteur')}</dt>
          <dd>
            {auteur !== undefined ? (
              auteur ?? t('relevesTerrain.nonRenseigne')
            ) : decide ? (
              <button
                type="button"
                className="text-siipi-700 underline"
                title={t('relevesTerrain.auteurJournalise')}
                onClick={async () => {
                  try {
                    setAuteur((await api.auteurReleveTerrain(id)).auteur);
                  } catch (err) {
                    setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
                  }
                }}
              >
                {t('relevesTerrain.voirAuteur')}
              </button>
            ) : (
              <span className="text-ardoise-500">{t('relevesTerrain.auteurDirecteurSeul')}</span>
            )}
            <span className="block text-xs text-ardoise-500">{t('relevesTerrain.auteurJournalise')}</span>
          </dd>
        </div>
      </dl>

      {(s.avis.length > 0 || fiche.renvois_differents.length > 0 || s.version_retiree) && (
        <div className="rounded-lg border border-amber-300 bg-amber-50 p-3 text-sm text-amber-900">
          <p className="font-semibold">{t('relevesTerrain.avis')}</p>
          <ul className="mt-1 list-disc space-y-1 ps-5">
            {s.version_retiree && <li>{t('relevesTerrain.versionRetiree')}</li>}
            {s.avis.map((a, i) => <li key={i}>{texteAvis(a)}</li>)}
            {fiche.renvois_differents.map((r) => (
              <li key={r.empreinte_envoi}>{t('relevesTerrain.renvoiDifferent', { quand: f.date(r.recu_le, { heure: true }) })}</li>
            ))}
          </ul>
        </div>
      )}

      {/* Les décisions */}
      <div className="flex flex-wrap items-end gap-3">
        {decide && s.etat === 'recue' && (
          <button type="button" disabled={enCours} className={boutonPrincipal}
            onClick={() => geste(() => api.validerReleveTerrain(id), t('relevesTerrain.valideeAnnonce'))}>
            {t('relevesTerrain.valider')}
          </button>
        )}
        {decide && (s.etat === 'recue' || s.etat === 'validee') && (
          <span className="flex flex-wrap items-end gap-2">
            <label className="text-sm">
              <span className="block text-ardoise-600">{t('relevesTerrain.motifRejet')}</span>
              <input className={champ} value={motifRejet} onChange={(e) => setMotifRejet(e.target.value)} maxLength={2000} />
            </label>
            <button type="button" className={bouton} disabled={enCours || motifRejet.trim().length < 3}
              onClick={() => geste(() => api.rejeterReleveTerrain(id, motifRejet.trim()), t('relevesTerrain.rejeteeAnnonce'))}>
              {t('relevesTerrain.rejeter')}
            </button>
          </span>
        )}
        <span className="flex flex-wrap gap-2">
          {(['gpx', 'kml', 'geojson'] as const).map((format) => (
            <button key={format} type="button" className={bouton}
              onClick={() => telechargerReleveTerrain(id, format).catch((err) => setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur')))}>
              {t('relevesTerrain.exporter', { format: format.toUpperCase() })}
            </button>
          ))}
        </span>
      </div>

      <CarteReleve fiche={fiche} deplace={deplace}
        onPosition={(lat, lng) => {
          const p = deplace;
          setDeplace(null);
          if (p) void corriger({ nature: 'position_point', objetId: p, latitude: lat, longitude: lng });
        }} />
      {deplace && <p role="status" className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">{t('relevesTerrain.cliquezPourDeplacer')}</p>}

      <Vitesse fiche={fiche} />

      <Troncons fiche={fiche} modifiable={modifiable} enCours={enCours} corriger={corriger} />
      <Points fiche={fiche} modifiable={modifiable} enCours={enCours} corriger={corriger} deplace={deplace} setDeplace={setDeplace} />
      <ObjetsLibres fiche={fiche} decide={decide && s.etat !== 'rejetee'} enCours={enCours}
        rattacher={(mediaId, saisie) => geste(() => api.rattacherObjetLibre(mediaId, saisie), t('relevesTerrain.rattache'))} />
      <Elements fiche={fiche} communeId={communeId} decide={decide} enCours={enCours}
        decider={(elementId, saisie) => geste(() => api.deciderElementPropose(elementId, saisie), t('relevesTerrain.elementDecide'))} />
      <Reponses titre={t('relevesTerrain.reponses')} reponses={fiche.reponses} />

      {decide && s.etat === 'validee' && <Integration fiche={fiche} communeId={communeId} onFait={async (m) => { setAnnonce(m); await charger(); }} />}

      {fiche.decisions.length > 0 && (
        <div className="rounded-lg border border-ardoise-200 bg-white p-4 text-sm">
          <h3 className="font-semibold">{t('relevesTerrain.historique')}</h3>
          <ul className="mt-2 space-y-1">
            {fiche.decisions.map((d, i) => (
              <li key={i}>
                {f.date(d.decide_le, { heure: true })} — {t(`relevesTerrain.etats.${d.etat}`)}
                {d.motif && <> : {d.motif}</>}
                {d.circuit_nom && <> — {t('relevesTerrain.dansCircuit', { nom: d.circuit_nom })}</>}
              </li>
            ))}
          </ul>
          <p className="mt-2 text-xs text-ardoise-500">{t('relevesTerrain.journal')}</p>
        </div>
      )}
    </section>
  );
}

// --- La carte : le trajet, ses tronçons colorés par type, les points, les objets libres ---

function Clic({ onClic }: { onClic: (lat: number, lng: number) => void }) {
  useMapEvents({ click: (e) => onClic(e.latlng.lat, e.latlng.lng) });
  return null;
}

function CarteReleve({ fiche, deplace, onPosition }: { fiche: Fiche; deplace: string | null; onPosition: (lat: number, lng: number) => void }) {
  const { t } = useTranslation();
  const positions = useMemo(() => {
    const l: [number, number][] = fiche.trace.map((p) => [p.lat, p.lng]);
    for (const p of fiche.points) if (p.lat !== null && p.lng !== null) l.push([p.lat, p.lng]);
    for (const m of fiche.medias) if (m.lat !== null && m.lng !== null) l.push([m.lat, m.lng]);
    return l;
  }, [fiche]);
  if (positions.length === 0) {
    return <p className="rounded-lg border border-dashed border-ardoise-300 p-4 text-sm text-ardoise-600">{t('relevesTerrain.sansPosition')}</p>;
  }
  const limites = L.latLngBounds(positions).pad(0.1);
  // Chaque tronçon, dans ses bornes en vigueur ; sans tronçon, la trace entière.
  const segments = fiche.troncons.length
    ? fiche.troncons.map((tr) => ({
        cle: tr.id,
        mode: tr.mode_collecte ?? 'aucun',
        ecarte: tr.ecarte,
        rang: tr.numero,
        sommets: fiche.trace.filter((p) => !p.ecarte && p.numero >= tr.rang_debut && p.numero <= (tr.rang_fin ?? Infinity)).map((p) => [p.lat, p.lng] as [number, number]),
      }))
    : [{ cle: 'trace', mode: 'aucun', ecarte: false, rang: 0, sommets: fiche.trace.filter((p) => !p.ecarte).map((p) => [p.lat, p.lng] as [number, number]) }];
  return (
    <div className="space-y-2">
      <div className="h-96 overflow-hidden rounded-lg border border-ardoise-200">
        <MapContainer bounds={limites} className={`h-full w-full ${deplace ? 'cursor-crosshair' : ''}`} scrollWheelZoom={false}>
          <FondsDeCarte />
          {deplace && <Clic onClic={onPosition} />}
          {segments.map((sg) => (
            <Polyline key={sg.cle} positions={sg.sommets}
              pathOptions={{ color: COULEUR_MODE[sg.mode], weight: 5, opacity: sg.ecarte ? 0.4 : 0.9, dashArray: sg.ecarte ? '6 8' : undefined }}>
              <Tooltip sticky>
                {sg.rang ? t('relevesTerrain.tronconN', { n: sg.rang }) + ' — ' : ''}
                {t(`relevesTerrain.modes.${sg.mode}`)}{sg.ecarte ? ` (${t('relevesTerrain.ecarte')})` : ''}
              </Tooltip>
            </Polyline>
          ))}
          {fiche.trace.filter((p) => p.ecarte).map((p) => (
            <CircleMarker key={`e${p.numero}`} center={[p.lat, p.lng]} radius={3} pathOptions={{ color: '#b91c1c' }}>
              <Tooltip>{t('relevesTerrain.pointEcarte', { rang: p.numero, motif: p.motif_ecart ?? '' })}</Tooltip>
            </CircleMarker>
          ))}
          {fiche.points.filter((p) => p.lat !== null && p.lng !== null).map((p) => (
            <CircleMarker key={p.id} center={[p.lat!, p.lng!]} radius={8}
              pathOptions={{ color: '#0f172a', fillColor: p.ecarte ? '#cbd5e1' : '#facc15', fillOpacity: 0.95, weight: 2 }}>
              <Tooltip>{t('relevesTerrain.pointN', { n: p.numero })} — {p.type ? t(`relevesTerrain.typesPoint.${p.type}`) : t('relevesTerrain.typeNonLu')}</Tooltip>
            </CircleMarker>
          ))}
          {fiche.medias.filter((m) => m.libre && m.lat !== null && m.lng !== null).map((m) => (
            <CircleMarker key={m.id} center={[m.lat!, m.lng!]} radius={6} pathOptions={{ color: '#c2410c', fillColor: '#fb923c', fillOpacity: 0.9 }}>
              <Tooltip>{t(`relevesTerrain.natures.${m.nature}`)} — {m.texte ?? ''}</Tooltip>
            </CircleMarker>
          ))}
        </MapContainer>
      </div>
      <ul className="flex flex-wrap gap-4 text-xs text-ardoise-700" aria-label={t('relevesTerrain.legende')}>
        {(['porte_a_porte', 'conteneurs', 'mixte', 'aucun'] as const).map((m) => (
          <li key={m} className="flex items-center gap-1">
            <span className="inline-block h-1.5 w-6 rounded" style={{ backgroundColor: COULEUR_MODE[m] }} aria-hidden="true" />
            {t(`relevesTerrain.modes.${m}`)}
          </li>
        ))}
        <li className="flex items-center gap-1"><span className="inline-block h-3 w-3 rounded-full border-2 border-ardoise-900 bg-yellow-400" aria-hidden="true" />{t('relevesTerrain.legendePoint')}</li>
        <li className="flex items-center gap-1"><span className="inline-block h-3 w-3 rounded-full bg-orange-400" aria-hidden="true" />{t('relevesTerrain.legendeObjet')}</li>
        <li className="flex items-center gap-1"><span className="inline-block h-2 w-2 rounded-full bg-red-700" aria-hidden="true" />{t('relevesTerrain.legendeEcarte')}</li>
      </ul>
    </div>
  );
}

// --- La vitesse le long du tracé : une vitesse absente reste absente (un trou, jamais 0) ---

function Vitesse({ fiche }: { fiche: Fiche }) {
  const { t } = useTranslation();
  if (fiche.trace.length === 0) return null;
  const donnees = fiche.trace.map((p) => ({ rang: p.numero, vitesse: p.ecarte ? null : p.vitesse_kmh }));
  return (
    <div className="rounded-lg border border-ardoise-200 bg-white p-4">
      <h3 className="text-sm font-semibold">{t('relevesTerrain.vitesse')}</h3>
      <div className="mt-2 h-48" dir="ltr">
        <ResponsiveContainer width="100%" height="100%">
          <LineChart data={donnees} margin={{ top: 5, right: 10, bottom: 5, left: 0 }}>
            <CartesianGrid strokeDasharray="3 3" />
            <XAxis dataKey="rang" label={{ value: t('relevesTerrain.rangTrace'), position: 'insideBottomRight', offset: -2 }} />
            <YAxis unit=" km/h" width={70} />
            <InfoBulle formatter={(v) => [`${v} km/h`, t('relevesTerrain.vitesse')]} labelFormatter={(r) => t('relevesTerrain.rangN', { n: r })} />
            <Line type="monotone" dataKey="vitesse" stroke="#0f766e" dot={false} connectNulls={false} isAnimationActive={false} />
          </LineChart>
        </ResponsiveContainer>
      </div>
    </div>
  );
}

// --- Les tronçons : type, bornes, écart (F6.3) ---

type Corriger = (saisie: Parameters<typeof api.corrigerReleveTerrain>[1]) => Promise<void>;

function Troncons({ fiche, modifiable, enCours, corriger }: { fiche: Fiche; modifiable: boolean; enCours: boolean; corriger: Corriger }) {
  const { t } = useTranslation();
  const [bornes, setBornes] = useState<Record<string, { debut: string; fin: string }>>({});
  if (fiche.troncons.length === 0) {
    return <p className="text-sm text-ardoise-600">{t('relevesTerrain.sansTroncon')}</p>;
  }
  return (
    <div className="rounded-lg border border-ardoise-200 bg-white p-4">
      <h3 className="text-sm font-semibold">{t('relevesTerrain.troncons')}</h3>
      <div className="mt-2 overflow-x-auto">
        <table className="min-w-full text-sm">
          <thead className="text-xs text-ardoise-500">
            <tr>
              <th className="px-2 py-1 text-start">{t('relevesTerrain.rang')}</th>
              <th className="px-2 py-1 text-start">{t('relevesTerrain.type')}</th>
              <th className="px-2 py-1 text-start">{t('relevesTerrain.bornes')}</th>
              <th className="px-2 py-1 text-start">{t('relevesTerrain.ecart')}</th>
            </tr>
          </thead>
          <tbody>
            {fiche.troncons.map((tr) => {
              const b = bornes[tr.id] ?? { debut: String(tr.rang_debut), fin: tr.rang_fin === null ? '' : String(tr.rang_fin) };
              const bornesRecues = tr.rang_debut !== tr.rang_debut_recu || tr.rang_fin !== tr.rang_fin_recu;
              return (
                <tr key={tr.id} className="border-t border-ardoise-100 align-top">
                  <td className="px-2 py-2">{tr.numero}</td>
                  <td className="px-2 py-2">
                    {modifiable ? (
                      <select className={champ} disabled={enCours} value={tr.mode_collecte ?? ''}
                        onChange={(e) => e.target.value && void corriger({ nature: 'type_troncon', objetId: tr.id, modeCollecte: e.target.value as (typeof MODES)[number] })}>
                        <option value="">{t('relevesTerrain.modes.aucun')}</option>
                        {MODES.map((m) => <option key={m} value={m}>{t(`relevesTerrain.modes.${m}`)}</option>)}
                      </select>
                    ) : (
                      t(`relevesTerrain.modes.${tr.mode_collecte ?? 'aucun'}`)
                    )}
                    <span className="block text-xs text-ardoise-500">{t(`relevesTerrain.origines.${tr.mode_origine ?? 'aucune'}`)}</span>
                  </td>
                  <td className="px-2 py-2">
                    {modifiable ? (
                      <span className="flex flex-wrap items-center gap-1">
                        <input className={`${champ} w-20`} inputMode="numeric" value={b.debut} aria-label={t('relevesTerrain.debut')}
                          onChange={(e) => setBornes({ ...bornes, [tr.id]: { ...b, debut: e.target.value } })} />
                        <span>→</span>
                        <input className={`${champ} w-20`} inputMode="numeric" value={b.fin} aria-label={t('relevesTerrain.fin')}
                          onChange={(e) => setBornes({ ...bornes, [tr.id]: { ...b, fin: e.target.value } })} />
                        <button type="button" className={bouton} disabled={enCours || !/^\d+$/.test(b.debut) || !/^\d+$/.test(b.fin)}
                          onClick={() => void corriger({ nature: 'bornes_troncon', objetId: tr.id, rangDebut: Number(b.debut), rangFin: Number(b.fin) })}>
                          {t('relevesTerrain.corrigerBornes')}
                        </button>
                      </span>
                    ) : (
                      `${tr.rang_debut} → ${tr.rang_fin ?? '…'}`
                    )}
                    {bornesRecues && (
                      <span className="block text-xs text-ardoise-500">
                        {t('relevesTerrain.recu', { valeur: `${tr.rang_debut_recu} → ${tr.rang_fin_recu ?? '…'}` })}
                        {modifiable && (
                          <button type="button" className="ms-2 underline" disabled={enCours}
                            onClick={() => void corriger({ nature: 'bornes_troncon', objetId: tr.id, retourBrut: true })}>
                            {t('relevesTerrain.revenirRecu')}
                          </button>
                        )}
                      </span>
                    )}
                  </td>
                  <td className="px-2 py-2">
                    {tr.ecarte ? <Pastille ton="action">{t('relevesTerrain.ecarte')}</Pastille> : <Pastille ton="neutre">{t('relevesTerrain.garde')}</Pastille>}
                    {modifiable && (
                      <button type="button" className="ms-2 underline" disabled={enCours}
                        onClick={() => void corriger({ nature: 'ecarter_troncon', objetId: tr.id, ecarte: !tr.ecarte })}>
                        {t(tr.ecarte ? 'relevesTerrain.retablir' : 'relevesTerrain.ecarter')}
                      </button>
                    )}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </div>
  );
}

// --- Les points relevés : type, position, écart (F6.3), leurs réponses ---

function Points({ fiche, modifiable, enCours, corriger, deplace, setDeplace }: {
  fiche: Fiche; modifiable: boolean; enCours: boolean; corriger: Corriger; deplace: string | null; setDeplace: (id: string | null) => void;
}) {
  const { t } = useTranslation();
  const f = useFormats();
  if (fiche.points.length === 0) return <p className="text-sm text-ardoise-600">{t('relevesTerrain.sansPoint')}</p>;
  return (
    <div className="rounded-lg border border-ardoise-200 bg-white p-4">
      <h3 className="text-sm font-semibold">{t('relevesTerrain.points')}</h3>
      <ul className="mt-2 divide-y divide-ardoise-100">
        {fiche.points.map((p) => (
          <li key={p.id} className="flex flex-wrap items-start gap-3 py-2 text-sm">
            <span className="w-16 font-medium">{t('relevesTerrain.pointN', { n: p.numero })}</span>
            <span className="min-w-48">
              {modifiable ? (
                <select className={champ} disabled={enCours} value={p.type ?? ''}
                  onChange={(e) => e.target.value && void corriger({ nature: 'type_point', objetId: p.id, typePoint: e.target.value as (typeof TYPES_POINT)[number] })}>
                  <option value="">{t('relevesTerrain.typeNonLu')}</option>
                  {TYPES_POINT.map((x) => <option key={x} value={x}>{t(`relevesTerrain.typesPoint.${x}`)}</option>)}
                </select>
              ) : (
                p.type ? t(`relevesTerrain.typesPoint.${p.type}`) : t('relevesTerrain.typeNonLu')
              )}
              <span className="block text-xs text-ardoise-500">{t(`relevesTerrain.origines.${p.type_origine ?? 'aucune'}`)}</span>
            </span>
            <span className="min-w-48 text-ardoise-700">
              {p.lat !== null && p.lng !== null ? `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}` : t('relevesTerrain.sansPositionPoint')}
              {p.horodatage && <span className="block text-xs text-ardoise-500">{f.date(p.horodatage, { heure: true })}</span>}
              {p.corrections.includes('position_point') && (
                <span className="block text-xs text-ardoise-500">
                  {t('relevesTerrain.recu', { valeur: p.lat_recue !== null ? `${p.lat_recue.toFixed(5)}, ${p.lng_recue?.toFixed(5)}` : '—' })}
                </span>
              )}
            </span>
            <span className="flex flex-wrap gap-2">
              {p.ecarte && <Pastille ton="action">{t('relevesTerrain.ecarte')}</Pastille>}
              {modifiable && (
                <>
                  <button type="button" className={bouton} disabled={enCours} aria-pressed={deplace === p.id}
                    onClick={() => setDeplace(deplace === p.id ? null : p.id)}>
                    {t(deplace === p.id ? 'commun.annuler' : 'relevesTerrain.deplacer')}
                  </button>
                  {p.corrections.includes('position_point') && (
                    <button type="button" className={bouton} disabled={enCours}
                      onClick={() => void corriger({ nature: 'position_point', objetId: p.id, retourBrut: true })}>
                      {t('relevesTerrain.revenirRecu')}
                    </button>
                  )}
                  <button type="button" className={bouton} disabled={enCours}
                    onClick={() => void corriger({ nature: 'ecarter_point', objetId: p.id, ecarte: !p.ecarte })}>
                    {t(p.ecarte ? 'relevesTerrain.retablir' : 'relevesTerrain.ecarter')}
                  </button>
                </>
              )}
            </span>
            {p.reponses.length > 0 && (
              <span className="w-full text-xs text-ardoise-600">
                {p.reponses.map((r) => `${r.question}${r.saisie_autre ? ` (${t('relevesTerrain.saisieAutre')})` : ''} : ${r.valeur}`).join(' · ')}
              </span>
            )}
          </li>
        ))}
      </ul>
    </div>
  );
}

// --- Les objets libres (F6.6) : SIIPI propose, la commune rattache ---

function ContenuMedia({ m }: { m: Media }) {
  const { t } = useTranslation();
  const [url, setUrl] = useState<string | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  useEffect(() => () => { if (url) URL.revokeObjectURL(url); }, [url]);
  if (m.nature === 'note') return <p className="whitespace-pre-wrap">{m.texte}</p>;
  if (!m.fichier_id) {
    return <p className="text-ardoise-500">{m.etat === 'refuse' ? t('relevesTerrain.mediaRefuse', { motif: m.motif_refus ?? '' }) : t('relevesTerrain.mediaAttendu')}</p>;
  }
  if (m.nature === 'photo') return <PhotoDeposee chemin={`/fichiers/${m.fichier_id}`} alt={t('relevesTerrain.natures.photo')} className="max-h-48 rounded" />;
  if (url) {
    return m.nature === 'son' ? <audio controls src={url} /> : <video controls src={url} className="max-h-64 rounded" />;
  }
  return (
    <span>
      <button type="button" className={bouton}
        onClick={() => lireOctetsFichier(`/fichiers/${m.fichier_id}`).then(setUrl).catch((err) => setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur')))}>
        {t(m.nature === 'son' ? 'relevesTerrain.ecouter' : 'relevesTerrain.regarder')}
      </button>
      {erreur && <span className="ms-2 text-red-700">{erreur}</span>}
    </span>
  );
}

function ObjetsLibres({ fiche, decide, enCours, rattacher }: {
  fiche: Fiche; decide: boolean; enCours: boolean;
  rattacher: (mediaId: string, saisie: Parameters<typeof api.rattacherObjetLibre>[1]) => Promise<void>;
}) {
  const { t } = useTranslation();
  const f = useFormats();
  const [choix, setChoix] = useState<Record<string, string>>({});
  const libres = fiche.medias.filter((m) => m.libre);
  if (libres.length === 0) return null;

  const options = [
    ...fiche.troncons.map((tr) => ({ v: `troncon:${tr.id}`, l: t('relevesTerrain.tronconN', { n: tr.numero }) })),
    ...fiche.points.map((p) => ({ v: `point_releve:${p.id}`, l: t('relevesTerrain.pointN', { n: p.numero }) })),
    ...fiche.arrets.map((a) => ({ v: `arret:${a.id}`, l: t('relevesTerrain.arretN', { voyage: a.voyage, ordre: a.ordre }) })),
  ];
  const libelle = (cible: string, idCible: string | null) => options.find((o) => o.v === `${cible}:${idCible}`)?.l ?? t('relevesTerrain.aucunRattachement');

  return (
    <div className="rounded-lg border border-ardoise-200 bg-white p-4">
      <h3 className="text-sm font-semibold">{t('relevesTerrain.objetsLibres')}</h3>
      <ul className="mt-2 divide-y divide-ardoise-100">
        {libres.map((m) => {
          const valeur = choix[m.id] ?? (m.rattachement && m.rattachement.cible !== 'aucun' ? `${m.rattachement.cible}:${m.rattachement.id}` : '');
          return (
            <li key={m.id} className="space-y-2 py-3 text-sm">
              <p className="font-medium">
                {t(`relevesTerrain.natures.${m.nature}`)} — {f.date(m.horodatage, { heure: true })}
                {m.lat === null && <span className="ms-2 text-xs text-ardoise-500">{t('relevesTerrain.sansPositionObjet')}</span>}
              </p>
              <ContenuMedia m={m} />
              <p className="text-ardoise-700">
                {t('relevesTerrain.rattacheA')} {m.rattachement ? libelle(m.rattachement.cible, m.rattachement.id) : t('relevesTerrain.aucunRattachement')}
              </p>
              {m.proposition && (
                <p className="text-ardoise-600">
                  <Pastille ton="neutre">{t('relevesTerrain.proposition')}</Pastille>{' '}
                  {libelle(m.proposition.cible, m.proposition.id)}
                  {m.proposition.distance_m !== null && ` — ${t('relevesTerrain.aDistance', { m: m.proposition.distance_m })}`}
                  {m.proposition.ecart_s !== null && ` — ${t('relevesTerrain.aEcart', { s: m.proposition.ecart_s })}`}
                  {decide && (
                    <button type="button" className="ms-2 underline" disabled={enCours}
                      onClick={() => void rattacher(m.id, { cible: m.proposition!.cible, id: m.proposition!.id, propositionSuivie: true })}>
                      {t('relevesTerrain.confirmer')}
                    </button>
                  )}
                </p>
              )}
              {decide && (
                <span className="flex flex-wrap items-center gap-2">
                  <select className={champ} value={valeur} onChange={(e) => setChoix({ ...choix, [m.id]: e.target.value })} aria-label={t('relevesTerrain.choisirElement')}>
                    <option value="">{t('relevesTerrain.aucunRattachement')}</option>
                    {options.map((o) => <option key={o.v} value={o.v}>{o.l}</option>)}
                  </select>
                  <button type="button" className={bouton} disabled={enCours}
                    onClick={() => {
                      const [cible, idCible] = valeur ? valeur.split(':') : ['aucun', ''];
                      const suivie = !!m.proposition && m.proposition.cible === cible && m.proposition.id === idCible;
                      void rattacher(m.id, cible === 'aucun'
                        ? { cible: 'aucun', propositionSuivie: false }
                        : { cible: cible as 'troncon' | 'point_releve' | 'arret', id: idCible, propositionSuivie: suivie });
                    }}>
                    {t('relevesTerrain.rattacher')}
                  </button>
                </span>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}

// --- Les éléments proposés (F6.5) ---

function Elements({ fiche, communeId, decide, enCours, decider }: {
  fiche: Fiche; communeId: string; decide: boolean; enCours: boolean;
  decider: (elementId: string, saisie: Parameters<typeof api.deciderElementPropose>[1]) => Promise<void>;
}) {
  const { t } = useTranslation();
  const [engins, setEngins] = useState<Vehicule[]>([]);
  const [circuits, setCircuits] = useState<Circuit[]>([]);
  const [saisie, setSaisie] = useState<Record<string, { reference: string; motif: string }>>({});
  const attente = fiche.elements.some((e) => e.issue === 'en_attente');
  useEffect(() => {
    if (!decide || !attente) return;
    void api.engins(communeId).then(setEngins).catch(() => setEngins([]));
    void api.circuits(communeId).then(setCircuits).catch(() => setCircuits([]));
  }, [communeId, decide, attente]);
  if (fiche.elements.length === 0) return null;
  return (
    <div className="rounded-lg border border-ardoise-200 bg-white p-4">
      <h3 className="text-sm font-semibold">{t('relevesTerrain.elements')}</h3>
      <p className="mt-1 text-xs text-ardoise-600">{t('relevesTerrain.elementsAide')}</p>
      <ul className="mt-2 divide-y divide-ardoise-100">
        {fiche.elements.map((e) => {
          const s = saisie[e.id] ?? { reference: '', motif: '' };
          const pointReleve = e.instance_id ? fiche.points.find((p) => p.id === e.instance_id) : undefined;
          const prerempli: Prerempli =
            // Un engin décrit n'a que la fin de son matricule : c'est elle qui préremplit.
            e.nature === 'engin' ? { immatriculation: e.engin_decrit?.matricule ?? e.valeur }
              : e.nature === 'circuit' ? { nom: e.valeur }
                : {
                    nom: e.valeur,
                    circuitId: fiche.session.circuit_id ?? undefined,
                    position: pointReleve && pointReleve.lat !== null && pointReleve.lng !== null ? { lat: pointReleve.lat, lng: pointReleve.lng } : undefined,
                  };
          const candidats = e.nature === 'engin'
            ? engins.map((v) => ({ id: v.id, l: v.registration }))
            : e.nature === 'circuit'
              ? circuits.map((c) => ({ id: c.id, l: c.nom }))
              : fiche.arrets.map((a) => ({ id: a.id, l: t('relevesTerrain.arretN', { voyage: a.voyage, ordre: a.ordre }) }));
          return (
            <li key={e.id} className="space-y-2 py-3 text-sm">
              <p>
                <span className="font-medium">{t(`relevesTerrain.naturesElement.${e.nature}`)}</span> « {e.valeur} »{' '}
                <Pastille ton={e.issue === 'en_attente' ? 'attention' : e.issue === 'rejete' ? 'action' : 'mesure'}>{t(`relevesTerrain.issues.${e.issue}`)}</Pastille>
                {e.motif && <span className="ms-2 text-ardoise-600">{e.motif}</span>}
                {(e.registre_id ?? e.rapproche_de) && <span className="ms-2 text-ardoise-600">→ {e.registre_id ?? e.rapproche_de}</span>}
              </p>
              {e.engin_decrit && (
                <EnginDecrit element={e} actif={decide && e.issue === 'en_attente'} enCours={enCours}
                  rapprocher={(id) => decider(e.id, { issue: 'rapproche', reference: id })} />
              )}
              {decide && e.issue === 'en_attente' && (
                <span className="flex flex-wrap items-end gap-2">
                  <select className={champ} value={s.reference} aria-label={t('relevesTerrain.elementRegistre')}
                    onChange={(x) => setSaisie({ ...saisie, [e.id]: { ...s, reference: x.target.value } })}>
                    <option value="">{t('relevesTerrain.elementRegistre')}</option>
                    {candidats.map((c) => <option key={c.id} value={c.id}>{c.l}</option>)}
                  </select>
                  <button type="button" className={bouton} disabled={enCours || !s.reference}
                    onClick={() => void decider(e.id, { issue: 'rapproche', reference: s.reference })}>{t('relevesTerrain.rapprocher')}</button>
                  <input className={champ} placeholder={t('relevesTerrain.motifRejet')} value={s.motif} maxLength={2000}
                    onChange={(x) => setSaisie({ ...saisie, [e.id]: { ...s, motif: x.target.value } })} />
                  <button type="button" className={bouton} disabled={enCours || s.motif.trim().length < 3}
                    onClick={() => void decider(e.id, { issue: 'rejete', motif: s.motif.trim() })}>{t('relevesTerrain.rejeter')}</button>
                </span>
              )}
              {decide && e.issue === 'en_attente' && (
                <AccepterElement nature={e.nature} communeId={communeId} prerempli={prerempli}
                  onCree={(id) => decider(e.id, { issue: 'accepte', reference: id })} />
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}

// L'engin DÉCRIT par l'agent (type et chiffres du matricule, décision du
// 30/11/2026) : SIIPI montre les engins de la commune dont l'immatriculation se
// termine par ces chiffres, tous, et n'en choisit aucun. Un candidat se
// confirme d'un geste du directeur ; la liste complète reste au-dessous, pour
// en choisir un autre. Le type ne retire aucun candidat : il est dit à côté.
function EnginDecrit({ element, actif, enCours, rapprocher }: {
  element: Fiche['elements'][number]; actif: boolean; enCours: boolean; rapprocher: (id: string) => Promise<void>;
}) {
  const { t, i18n } = useTranslation();
  const d = element.engin_decrit!;
  // Le libellé du choix dans la langue de l'écran (« Autre », pas « OTHER ») ;
  // le nom brut seulement si la version du formulaire ne le connaît pas.
  const type = (i18n.language.startsWith('ar') ? (d.type_libelle?.ar ?? d.type_libelle?.fr) : (d.type_libelle?.fr ?? d.type_libelle?.ar)) ?? d.type;
  const concorde = (c: Fiche['elements'][number]['candidats'][number]) =>
    c.type_concorde === null ? 'inconnu' : c.type_concorde ? 'vrai' : 'faux';
  return (
    <div className="space-y-1 rounded-md bg-ardoise-50 p-2">
      <p>{t('relevesTerrain.enginDecrit', { type, matricule: d.matricule })}</p>
      {element.candidats.length === 0 ? (
        <p className="text-xs text-ardoise-600">{t('relevesTerrain.aucunCandidat')}</p>
      ) : (
        <>
          <p className="text-xs text-ardoise-600">{t('relevesTerrain.candidatsEngin')}</p>
          <ul className="space-y-1">
            {element.candidats.map((c) => (
              <li key={c.id} className="flex flex-wrap items-center gap-2">
                <span className="font-medium" dir="ltr">{c.immatriculation}</span>
                <Pastille ton={c.type_concorde === null ? 'neutre' : c.type_concorde ? 'mesure' : 'attention'}>{t(`relevesTerrain.typeConcorde.${concorde(c)}`)}</Pastille>
                {actif && (
                  <button type="button" className={bouton} disabled={enCours}
                    onClick={() => void rapprocher(c.id)}>{t('relevesTerrain.rapprocherDe', { immatriculation: c.immatriculation })}</button>
                )}
              </li>
            ))}
          </ul>
        </>
      )}
    </div>
  );
}

// Accepter, c'est ENTRER la proposition au registre (F6.5) : le formulaire du
// registre s'ouvre, rempli avec la saisie de l'agent, et la décision prend
// l'élément que la commune vient de créer. La base refuse d'« accepter » un
// élément plus ancien que la collecte : celui-là se rapproche.
function AccepterElement({ nature, communeId, prerempli, onCree }: {
  nature: 'engin' | 'circuit' | 'point'; communeId: string; prerempli: Prerempli; onCree: (id: string) => Promise<void>;
}) {
  const { t } = useTranslation();
  const ajout = useAjoutEnLigne(nature, communeId, t('relevesTerrain.accepter'), async (cree) => {
    if (cree) await onCree(cree.id);
  }, prerempli);
  return (
    <div className="space-y-2">
      <span className="flex flex-wrap items-center gap-2">
        {ajout.bouton}
        <span className="text-xs text-ardoise-600">{t('relevesTerrain.accepterAide')}</span>
      </span>
      {ajout.formulaire}
    </div>
  );
}

function Reponses({ titre, reponses }: { titre: string; reponses: Fiche['reponses'] }) {
  const { t } = useTranslation();
  if (reponses.length === 0) return null;
  return (
    <div className="rounded-lg border border-ardoise-200 bg-white p-4 text-sm">
      <h3 className="font-semibold">{titre}</h3>
      <dl className="mt-2 grid gap-x-4 gap-y-1 sm:grid-cols-2">
        {reponses.map((r, i) => (
          <div key={i} className="flex gap-2">
            <dt className="font-mono text-xs text-ardoise-500">{r.question}{r.saisie_autre ? ` (${t('relevesTerrain.saisieAutre')})` : ''}</dt>
            <dd className="break-all">{r.valeur}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
}

// --- L'intégration (F6.4) : un aperçu, puis le geste ---

function Integration({ fiche, communeId, onFait }: { fiche: Fiche; communeId: string; onFait: (message: string) => Promise<void> }) {
  const { t } = useTranslation();
  const [circuits, setCircuits] = useState<Circuit[]>([]);
  const [cible, setCible] = useState<string>(fiche.session.circuit_id ?? '');
  const [nom, setNom] = useState('');
  const [mode, setMode] = useState<string>('');
  // Aucun défaut : remplacer ou compléter est le choix de la commune.
  const [choix, setChoix] = useState<'' | 'remplacer' | 'completer'>('');
  const texteAvis = useTexteAvis();
  const [apercu, setApercu] = useState<IntegrationReleveTerrain | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [enCours, setEnCours] = useState(false);
  useEffect(() => {
    void api.circuits(communeId).then(setCircuits).catch(() => setCircuits([]));
  }, [communeId]);

  const saisie = (valider: boolean): Parameters<typeof api.integrerReleveTerrain>[1] => ({
    valider,
    ...(choix ? { remplacerArrets: choix === 'remplacer' } : {}),
    ...(cible === 'nouveau'
      ? { nouveauCircuit: { nom: nom.trim(), ...(mode ? { modeCollecte: mode as (typeof MODES)[number] } : {}) } }
      : cible ? { circuitId: cible } : {}),
  });
  const lancer = async (valider: boolean) => {
    setEnCours(true);
    setErreur(null);
    try {
      const r = await api.integrerReleveTerrain(fiche.session.id, saisie(valider));
      if (valider) await onFait(t('relevesTerrain.integreeAnnonce', { nom: r.circuit?.nom ?? '' }));
      else setApercu(r);
    } catch (err) {
      setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
    } finally {
      setEnCours(false);
    }
  };

  return (
    <div className="space-y-3 rounded-lg border border-siipi-200 bg-siipi-50/40 p-4">
      <h3 className="text-sm font-semibold">{t('relevesTerrain.integration')}</h3>
      <p className="text-xs text-ardoise-600">{t('relevesTerrain.integrationAide')}</p>
      <div className="flex flex-wrap items-end gap-3">
        <label className="text-sm">
          <span className="block text-ardoise-600">{t('relevesTerrain.circuitCible')}</span>
          <select className={champ} value={cible} onChange={(e) => { setCible(e.target.value); setApercu(null); }}>
            <option value="">{t('relevesTerrain.circuitDeLaCollecte')}</option>
            {circuits.map((c) => <option key={c.id} value={c.id}>{c.nom}</option>)}
            <option value="nouveau">{t('relevesTerrain.nouveauCircuit')}</option>
          </select>
        </label>
        {cible === 'nouveau' && (
          <>
            <label className="text-sm">
              <span className="block text-ardoise-600">{t('relevesTerrain.nomCircuit')}</span>
              <input className={champ} value={nom} maxLength={200} onChange={(e) => { setNom(e.target.value); setApercu(null); }} />
            </label>
            <label className="text-sm">
              <span className="block text-ardoise-600">{t('relevesTerrain.modeCircuit')}</span>
              <select className={champ} value={mode} onChange={(e) => { setMode(e.target.value); setApercu(null); }}>
                <option value="">{t('relevesTerrain.modeDesTroncons')}</option>
                {MODES.map((m) => <option key={m} value={m}>{t(`relevesTerrain.modes.${m}`)}</option>)}
              </select>
            </label>
          </>
        )}
        <fieldset className="text-sm">
          <legend className="text-ardoise-600">{t('relevesTerrain.choixArrets')}</legend>
          <span className="flex flex-wrap gap-3">
            {(['completer', 'remplacer'] as const).map((c) => (
              <label key={c} className="flex min-h-11 items-center gap-2">
                <input type="radio" name="choix-arrets" checked={choix === c} onChange={() => setChoix(c)} />
                {t(`relevesTerrain.choix.${c}`)}
              </label>
            ))}
          </span>
        </fieldset>
        <button type="button" className={bouton} disabled={enCours || (cible === 'nouveau' && nom.trim().length < 2)} onClick={() => void lancer(false)}>
          {t('relevesTerrain.apercu')}
        </button>
      </div>
      {erreur && <Erreur message={erreur} />}
      {apercu && (
        <div className="space-y-2 text-sm">
          <p>
            {t('relevesTerrain.apercuResume', {
              arrets: apercu.arrets.length,
              troncons: apercu.troncons.length,
              circuit: apercu.circuit?.nom ?? t('relevesTerrain.nonRenseigne'),
            })}
          </p>
          <ul className="list-disc ps-5">
            {apercu.troncons.map((tr) => (
              <li key={tr.numero}>{t('relevesTerrain.tronconN', { n: tr.numero })} — {t(`relevesTerrain.modes.${tr.mode_collecte ?? 'aucun'}`)}</li>
            ))}
          </ul>
          {apercu.circuit && !apercu.circuit.cree && (
            <div className="rounded-lg border border-ardoise-200 bg-white p-3">
              <p>
                {t('relevesTerrain.circuitActuel', {
                  arrets: apercu.circuit_actuel.arrets,
                  troncons: apercu.circuit_actuel.troncons,
                  trace: apercu.circuit_actuel.trace_source
                    ? t(`relevesTerrain.sourcesTrace.${apercu.circuit_actuel.trace_source}`, { defaultValue: apercu.circuit_actuel.trace_source })
                    : t('relevesTerrain.sansTrace'),
                })}
              </p>
              <ul className="mt-1 list-disc ps-5">
                {(['completer', 'remplacer'] as const).map((c) => (
                  <li key={c} className={choix === c ? 'font-medium' : ''}>
                    {t(`relevesTerrain.choix.${c}`)} : {t('relevesTerrain.selonChoix', {
                      arrets: apercu.selon_choix[c].arrets_retires,
                      troncons: apercu.selon_choix[c].troncons_retires,
                      itineraire: t(`relevesTerrain.itineraires.${apercu.selon_choix[c].itineraire}`),
                    })}
                  </li>
                ))}
              </ul>
              {apercu.doublons_probables.length > 0 && (
                <div className="mt-2">
                  <p className="text-amber-900">{t('relevesTerrain.doublonsProbables', { n: apercu.doublons_probables.length })}</p>
                  <ul className="list-disc ps-5 text-xs text-ardoise-700">
                    {apercu.doublons_probables.map((x) => (
                      <li key={`${x.ordre}-${x.arret_id}`}>
                        {t('relevesTerrain.doublon', {
                          ordre: x.ordre, voyage: x.arret_voyage, arret: x.arret_ordre,
                          type: t(`relevesTerrain.typesPoint.${x.type}`, { defaultValue: x.type }), m: x.distance_m,
                        })}
                      </li>
                    ))}
                  </ul>
                </div>
              )}
            </div>
          )}
          {apercu.avis.length > 0 && (
            <ul className="list-disc rounded-lg bg-amber-50 p-3 ps-8 text-amber-900">
              {apercu.avis.map((a, i) => <li key={i}>{texteAvis(a)}</li>)}
            </ul>
          )}
          {apercu.points_sans_type.length > 0 && (
            <p className="rounded-lg bg-red-50 p-3 text-red-900">{t('relevesTerrain.pointsSansType', { points: apercu.points_sans_type.join(', ') })}</p>
          )}
          {!choix && <p className="text-xs text-ardoise-600">{t('relevesTerrain.choisirAvantIntegrer')}</p>}
          <button type="button" className={boutonPrincipal} disabled={enCours || !choix || apercu.points_sans_type.length > 0} onClick={() => void lancer(true)}>
            {t('relevesTerrain.integrer')}
          </button>
        </div>
      )}
    </div>
  );
}
