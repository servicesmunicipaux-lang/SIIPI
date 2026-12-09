// Créer un circuit (registre des formulaires d'ajout, refonte lot 2b).
//
// Le formulaire reste volontairement court — un nom, des jours, un exécutant,
// une date de début. Tout le reste se règle dans la fiche, une fois le circuit
// créé. Un formulaire de création qui demande quinze champs fait abandonner
// avant le premier enregistrement.
//
// Seule exception : les fichiers géographiques (itinéraire, arrêts),
// facultatifs. Une commune qui crée un circuit a souvent son relevé GPS en
// main ; lui faire chercher ensuite où le déposer, c'est le lui faire perdre.
// Ils sont importés juste après la création ; ce qui a échoué est rendu à
// l'appelant (`avis`), qui le dit en tête de la fiche.

import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { api, ErreurApi, lireFichierLocal, type Circuit } from '../../lib/api';
import { Erreur } from '../Elements';
import { aujourdhuiTunis } from '../kpi/temps';

const JOURS = [1, 2, 3, 4, 5, 6, 7];

export type CircuitCree = { id: string; circuit: Circuit; avecFichiers: boolean; avis: string[] };

export function FormulaireCircuit({
  communeId,
  onAnnuler,
  onFait,
  prerempli,
}: {
  communeId: string;
  onAnnuler: () => void;
  /** Une proposition du terrain acceptée (F6.5) : le nom que l'agent a saisi. */
  prerempli?: { nom?: string };
  /** Le circuit créé : l'écran des circuits ouvre sa fiche ; le catalogue n'en a pas besoin. */
  onFait: (cree?: CircuitCree) => void | Promise<void>;
}) {
  const { t } = useTranslation();
  const [nom, setNom] = useState(prerempli?.nom ?? '');
  const [jours, setJours] = useState<number[]>([]);
  const [typeDechet, setTypeDechet] = useState('menager');
  const [modeCollecte, setModeCollecte] = useState<'porte_a_porte' | 'conteneurs' | 'mixte'>('porte_a_porte');
  const [voyagesParJour, setVoyagesParJour] = useState(1);
  const [prestataireId, setPrestataireId] = useState('');
  const [prestataires, setPrestataires] = useState<{ id: string; full_name: string }[]>([]);
  // Le jour de Tunis : pris en UTC, entre minuit et 1 h, la date proposée — et la plus tardive
  // permise — étaient la veille.
  const [dateDebut, setDateDebut] = useState(aujourdhuiTunis);
  const [fichiers, setFichiers] = useState<{ trace: File | null; points: File | null }>({ trace: null, points: null });
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    void api.prestataires(communeId).then(setPrestataires).catch(() => undefined);
  }, [communeId]);

  const basculerJour = (j: number) =>
    setJours((l) => (l.includes(j) ? l.filter((x) => x !== j) : [...l, j].sort()));

  const creer = async (evt: React.FormEvent) => {
    evt.preventDefault();
    setEnvoi(true);
    setErreur(null);
    try {
      const cree = await api.creerCircuit({
        communeId,
        nom,
        joursPassage: jours,
        typeDechet,
        dateDebut,
        modeCollecte,
        voyagesParJour,
        prestataireId: prestataireId || null,
      });
      // Les fichiers joints, un par un : un échec n'annule ni le circuit ni
      // l'autre fichier, il est dit en tête de la fiche.
      const avis: string[] = [];
      for (const cible of ['trace', 'points'] as const) {
        const fichier = fichiers[cible];
        if (!fichier) continue;
        try {
          const contenu = await lireFichierLocal(fichier);
          await api.importerKml(cree.id, { ...contenu, valider: true, cible });
        } catch (err) {
          avis.push(
            t('communal.circuits.creationFichiers.echec', {
              fichier: fichier.name,
              message: err instanceof ErreurApi ? err.message : t('commun.erreur'),
            })
          );
        }
      }
      // Relu après les imports : le circuit rendu par la création ne sait pas
      // encore qu'il a désormais un tracé et des arrêts, ni d'où ils viennent.
      const avecFichiers = Boolean(fichiers.trace || fichiers.points);
      const frais = avecFichiers
        ? ((await api.circuits(communeId).catch(() => [])).find((x) => x.id === cree.id) ?? cree)
        : cree;
      await onFait({ id: cree.id, circuit: frais, avecFichiers, avis });
    } catch (err) {
      setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));
    } finally {
      setEnvoi(false);
    }
  };

  const champ = 'mt-1 min-h-11 w-full rounded-lg border border-ardoise-300 bg-white px-3 text-base';
  const etiquette = 'text-sm font-medium text-ardoise-700';

  return (
    <form onSubmit={creer} className="space-y-4">
      <div>
        <h2 className="text-lg font-semibold text-ardoise-900">{t('communal.circuits.ajouter')}</h2>
      </div>

      {erreur && <Erreur message={erreur} />}

      <div className="space-y-4 rounded-xl border border-ardoise-200 bg-white p-4">
        <label className="block">
          <span className={etiquette}>{t('communal.circuits.nom')}</span>
          <input
            value={nom}
            onChange={(e) => setNom(e.target.value)}
            placeholder={t('communal.circuits.nomExemple')}
            className={champ}
            required
            minLength={2}
          />
        </label>

        <div>
          <span className={etiquette}>{t('communal.circuits.jours')}</span>
          <div className="mt-1 flex flex-wrap gap-1.5">
            {JOURS.map((j) => (
              <button
                key={j}
                type="button"
                onClick={() => basculerJour(j)}
                className={`min-h-11 min-w-11 rounded-lg px-3 text-sm font-semibold ${
                  jours.includes(j)
                    ? 'bg-siipi-600 text-white'
                    : 'border border-ardoise-300 bg-white text-ardoise-600'
                }`}
              >
                {t(`citoyen.joursCourts.${j}`)}
              </button>
            ))}
          </div>
          {jours.length === 0 && (
            <p className="mt-1 text-xs text-ardoise-500">{t('communal.circuits.joursObligatoires')}</p>
          )}
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          <label className="block">
            <span className={etiquette}>{t('communal.circuits.typeDechet')}</span>
            <select value={typeDechet} onChange={(e) => setTypeDechet(e.target.value)} className={champ}>
              {['menager', 'tri', 'vert', 'encombrant', 'balayage'].map((v) => (
                <option key={v} value={v}>
                  {t(`citoyen.dechets.${v}`, { defaultValue: v })}
                </option>
              ))}
            </select>
          </label>

          <label className="block">
            <span className={etiquette}>{t('communal.circuits.modeCollecte')}</span>
            <select
              value={modeCollecte}
              onChange={(e) => setModeCollecte(e.target.value as typeof modeCollecte)}
              className={champ}
            >
              {(['porte_a_porte', 'conteneurs', 'mixte'] as const).map((m) => (
                <option key={m} value={m}>{t(`communal.circuits.modes.${m}`)}</option>
              ))}
            </select>
          </label>

          <label className="block">
            <span className={etiquette}>{t('communal.circuits.execute')}</span>
            <select value={prestataireId} onChange={(e) => setPrestataireId(e.target.value)} className={champ}>
              <option value="">{t('communal.circuits.regie')}</option>
              {prestataires.map((p) => (
                <option key={p.id} value={p.id}>{p.full_name}</option>
              ))}
            </select>
            {prestataires.length === 0 && (
              <span className="mt-1 block text-xs text-ardoise-500">
                {t('communal.circuits.aucunPrestataire')}
              </span>
            )}
          </label>

          <label className="block">
            <span className={etiquette}>{t('communal.circuits.voyages')}</span>
            <input
              type="number"
              min={1}
              max={6}
              value={voyagesParJour}
              onChange={(e) => setVoyagesParJour(Number(e.target.value))}
              className={champ}
            />
            <span className="mt-1 block text-xs text-ardoise-500">{t('communal.circuits.voyagesAide')}</span>
          </label>
        </div>

        <label className="block">
          <span className={etiquette}>{t('communal.circuits.dateDebut')}</span>
          <input
            type="date"
            value={dateDebut}
            max={aujourdhuiTunis()}
            onChange={(e) => setDateDebut(e.target.value)}
            className={champ}
          />
          <span className="mt-1 block text-xs text-ardoise-500">{t('communal.circuits.dateDebutAide')}</span>
        </label>

        <fieldset className="rounded-lg border border-dashed border-ardoise-300 p-3">
          <legend className="px-1 text-sm font-medium text-ardoise-700">
            {t('communal.circuits.creationFichiers.titre')}
          </legend>
          <p className="text-xs text-ardoise-500">{t('communal.circuits.creationFichiers.aide')}</p>
          <div className="mt-2 grid gap-3 sm:grid-cols-2">
            {(['trace', 'points'] as const).map((cible) => (
              <label key={cible} className="block text-sm">
                <span className={etiquette}>{t(`communal.circuits.creationFichiers.${cible}`)}</span>
                <input
                  type="file"
                  accept=".kml,.kmz,.gpx,.json,.geojson,.csv,text/csv"
                  onChange={(e) => setFichiers((f) => ({ ...f, [cible]: e.target.files?.[0] ?? null }))}
                  className="mt-1 block w-full text-sm text-ardoise-700 file:me-3 file:min-h-10 file:rounded-lg file:border-0 file:bg-siipi-50 file:px-3 file:font-medium file:text-siipi-800"
                />
              </label>
            ))}
          </div>
        </fieldset>

        <div className="flex gap-2">
          <button
            type="button"
            onClick={onAnnuler}
            className="min-h-11 flex-1 rounded-lg border border-ardoise-300 bg-white px-4 font-medium text-ardoise-700"
          >
            {t('citoyen.annuler')}
          </button>
          <button
            type="submit"
            disabled={envoi || nom.length < 2 || jours.length === 0}
            className="min-h-11 flex-1 rounded-lg bg-siipi-600 px-4 font-semibold text-white disabled:opacity-50"
          >
            {t('communal.circuits.enregistrer')}
          </button>
        </div>
      </div>
    </form>
  );
}
