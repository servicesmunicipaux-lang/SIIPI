// « Formulaires de terrain » (jalon F, F1) : le même écran dans le portail
// communal et dans l'observatoire national.
//
// QUI FAIT QUOI. La FNCT, dans l'observatoire, tient la bibliothèque nationale :
// elle téléverse, publie, affecte et marque « type ». Le directeur téléverse et
// publie les formulaires de sa commune, et copie un formulaire type pour
// l'adapter. La FNCT qui ouvre le portail d'une commune lit ses formulaires sans
// les modifier : la commune décide. La base le tient de toute façon (migration
// 108) ; l'écran n'offre que les gestes permis, pour ne pas faire chercher.
//
// CONTRÔLER AVANT D'ENREGISTRER. Un fichier choisi est d'abord contrôlé (rien
// n'est écrit) : ses erreurs s'affichent avec leur feuille et leur ligne, à
// corriger dans le tableur ou dans Kobo ; l'aperçu montre le formulaire tel que
// l'agent le verra. L'enregistrement relit le fichier côté serveur.
//
// L'ÉDITEUR (F1b) s'ouvre ici : un formulaire neuf, une version à reprendre, ou un
// formulaire type dont on part. Ce qu'il enregistre suit le même cycle que le
// téléversement — versions, publication, affectation, aperçu — et chaque version
// s'exporte en XLSForm pour être complétée dans Kobo.

import { useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import {
  api,
  ErreurApi,
  lireFichierLocal,
  telechargerExportFormulaire,
  telechargerFormulaireOrigine,
  type ConstatFormulaireTerrain,
  type ControleFormulaireTerrain,
  type FormulaireTerrain,
  type FormulaireTerrainDetail,
} from '../../lib/api';
import { useFormats } from '../../lib/formats';
import { Chargement, Erreur } from '../Elements';
import { ApercuFormulaire, type DefinitionFormulaire } from './ApercuFormulaire';
import { EditeurFormulaire, type DepartEditeur } from './EditeurFormulaire';

type Fichier = { nomFichier: string; contenu: string };

const COULEUR_ETAT: Record<string, string> = {
  brouillon: 'bg-amber-100 text-amber-900',
  publie: 'bg-emerald-100 text-emerald-900',
  retire: 'bg-ardoise-200 text-ardoise-700',
};

function Constats({ titre, liste, ton }: { titre: string; liste: ConstatFormulaireTerrain[]; ton: 'erreur' | 'avis' }) {
  if (liste.length === 0) return null;
  return (
    <div className={`mt-3 rounded-lg border p-3 text-sm ${ton === 'erreur' ? 'border-red-300 bg-red-50 text-red-900' : 'border-amber-300 bg-amber-50 text-amber-900'}`}>
      <p className="font-semibold">{titre}</p>
      <ul className="mt-1 list-disc space-y-1 ps-5">
        {liste.map((c, i) => (
          <li key={i}>
            {c.feuille !== 'classeur' && <span className="font-mono text-xs">[{c.feuille}] </span>}
            {c.message}
          </li>
        ))}
      </ul>
    </div>
  );
}

export function FormulairesTerrain({ communeId, fnct }: { communeId: string | null; fnct: boolean }) {
  const { t, i18n } = useTranslation();
  const f = useFormats();
  const ar = i18n.language.startsWith('ar');
  const [formulaires, setFormulaires] = useState<FormulaireTerrain[] | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [annonce, setAnnonce] = useState<string | null>(null);
  const [fichier, setFichier] = useState<Fichier | null>(null);
  const [controle, setControle] = useState<ControleFormulaireTerrain | null>(null);
  const [enCours, setEnCours] = useState(false);
  const [ouvert, setOuvert] = useState<FormulaireTerrainDetail | null>(null);
  const [apercu, setApercu] = useState<{ titre: string; definition: DefinitionFormulaire } | null>(null);
  const [communes, setCommunes] = useState<{ id: string; name: string }[]>([]);
  const [affectation, setAffectation] = useState<{ toutes: boolean; communes: Set<string> } | null>(null);
  const [recherche, setRecherche] = useState('');
  // Le numéro change à chaque ouverture : l'éditeur repart de son point de départ,
  // même s'il était déjà ouvert sur un autre formulaire.
  const [editeur, setEditeurBrut] = useState<{ depart: DepartEditeur; numero: number } | null>(null);
  const setEditeur = (depart: DepartEditeur | null) => setEditeurBrut((e) => (depart ? { depart, numero: (e?.numero ?? 0) + 1 } : null));
  const champFichier = useRef<HTMLInputElement>(null);
  const champImport = useRef<HTMLInputElement>(null);

  // La FNCT dans le portail d'une commune lit ; elle écrit dans l'observatoire.
  const televersementOuvert = fnct ? communeId === null : communeId !== null;
  const peutEcrire = (x: { commune_id: string | null }) => (x.commune_id === null ? fnct : !fnct);

  const echec = (err: unknown) => setErreur(err instanceof ErreurApi ? err.message : t('commun.erreur'));

  const charger = async () => {
    try {
      setFormulaires(await api.formulairesTerrain(communeId));
      setErreur(null);
    } catch (err) {
      echec(err);
    }
  };
  const ouvrir = async (id: string) => {
    try {
      const d = await api.formulaireTerrain(id);
      setOuvert(d);
      const enCoursAff = d.affectations.filter((a) => !a.retire_le);
      setAffectation({ toutes: enCoursAff.some((a) => a.commune_id === null), communes: new Set(enCoursAff.flatMap((a) => (a.commune_id ? [a.commune_id] : []))) });
    } catch (err) {
      echec(err);
    }
  };

  useEffect(() => {
    void charger();
    if (fnct && communeId === null) void api.communes().then((l) => setCommunes(l.map((c) => ({ id: c.id, name: c.name })))).catch(() => setCommunes([]));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [communeId]);

  const choisirFichier = async (fi: File | undefined) => {
    if (!fi) return;
    setAnnonce(null);
    setErreur(null);
    setControle(null);
    setEnCours(true);
    try {
      const lu = await lireFichierLocal(fi);
      setFichier(lu);
      setControle(await api.controlerFormulaireTerrain(lu));
    } catch (err) {
      echec(err);
    } finally {
      setEnCours(false);
      // Remis à zéro : rechoisir le même fichier corrigé doit relancer le contrôle.
      if (champFichier.current) champFichier.current.value = '';
    }
  };

  const enregistrer = async (versionDe: FormulaireTerrain | FormulaireTerrainDetail | null) => {
    if (!fichier) return;
    setEnCours(true);
    try {
      const r = versionDe
        ? await api.televerserVersionFormulaireTerrain(versionDe.id, fichier)
        : await api.televerserFormulaireTerrain(fnct ? null : communeId, fichier);
      setAnnonce(t('formulairesTerrain.enregistre', { n: r.version.numero }));
      setFichier(null);
      setControle(null);
      await charger();
      await ouvrir(r.formulaireId);
    } catch (err) {
      echec(err);
    } finally {
      setEnCours(false);
    }
  };

  const geste = async (action: () => Promise<unknown>, message: string) => {
    setErreur(null);
    try {
      await action();
      setAnnonce(message);
      await charger();
      if (ouvert) await ouvrir(ouvert.id);
    } catch (err) {
      echec(err);
    }
  };

  const voir = async (versionId: string) => {
    try {
      const v = await api.versionFormulaireTerrain(versionId);
      setApercu({ titre: `${v.titre_fr} — v${v.numero}`, definition: v.definition as unknown as DefinitionFormulaire });
    } catch (err) {
      echec(err);
    }
  };

  // L'éditeur part d'une version ouverte par l'API (F8.2) : sa définition telle que
  // l'éditeur l'envoie, la logique de ses expressions, et ce qui ne s'enregistrerait
  // pas à l'identique — jamais de l'aperçu.
  const editer = async (versionId: string, mode: 'version' | 'type') => {
    try {
      const o = await api.versionDansEditeur(versionId);
      const v = o.version;
      const ouverture = { sansPerte: o.sansPerte, ecarts: o.ecarts, logiques: o.logiques };
      setEditeur(
        mode === 'type'
          ? { mode: 'type', versionId: v.id, ouverture, definition: { ...o.definition, formulaire: { ...(o.definition as { formulaire: object }).formulaire, id: '' } } }
          : { mode: 'version', formulaireId: v.formulaire_id, code: v.code, versionId: v.id, etat: v.etat, origine: v.origine, ouverture, definition: o.definition }
      );
      setApercu(null);
    } catch (err) {
      echec(err);
    }
  };
  // F8.2 : un XLSForm (Kobo, ou un export de SIIPI) ouvert dans l'éditeur. Rien n'est
  // enregistré avant « Enregistrer » ; la version dira de quel fichier elle est partie.
  const importerDansEditeur = async (fi: File | undefined) => {
    if (!fi) return;
    setAnnonce(null);
    setErreur(null);
    setEnCours(true);
    try {
      const lu = await lireFichierLocal(fi);
      const r = await api.importerDansEditeur(fnct ? null : communeId, lu);
      setEditeur({
        mode: 'import',
        fichier: r.fichier,
        ouverture: { sansPerte: r.sansPerte, ecarts: r.ecarts, logiques: r.logiques },
        definition: r.definition,
      });
      setApercu(null);
    } catch (err) {
      echec(err);
    } finally {
      setEnCours(false);
      // Remis à zéro : rechoisir le même fichier corrigé doit relancer l'import.
      if (champImport.current) champImport.current.value = '';
    }
  };
  const editeurEnregistre = async (formulaireId: string, message: string) => {
    setEditeur(null);
    setAnnonce(message);
    await charger();
    await ouvrir(formulaireId);
  };

  const copier = (x: FormulaireTerrain | FormulaireTerrainDetail) => {
    const code = window.prompt(t('formulairesTerrain.copieCode'), fnct ? `${x.code}_national` : x.code);
    if (code === null) return;
    void geste(
      async () => {
        const r = await api.copierFormulaireTerrain(x.id, fnct ? null : communeId, code.trim() ? { code: code.trim() } : {});
        await ouvrir(r.formulaireId);
      },
      t('formulairesTerrain.copie')
    );
  };

  if (erreur && !formulaires) return <Erreur message={erreur} onReessayer={() => void charger()} />;
  if (!formulaires) return <Chargement />;

  const titre = (x: { titre_fr: string; titre_ar: string | null }) => (ar && x.titre_ar ? x.titre_ar : x.titre_fr);
  const provenance = (x: FormulaireTerrain) =>
    x.commune_id === null ? (x.est_type ? t('formulairesTerrain.provenance.type') : t('formulairesTerrain.provenance.national')) : t('formulairesTerrain.provenance.commune');
  const filtrees = communes.filter((c) => c.name.toLowerCase().includes(recherche.trim().toLowerCase()));

  return (
    <section className="space-y-4">
      <header>
        <h2 className="text-xl font-semibold text-ardoise-900">{t('formulairesTerrain.titre')}</h2>
        <p className="mt-1 text-sm text-ardoise-600">{t(fnct && communeId === null ? 'formulairesTerrain.introNational' : 'formulairesTerrain.introCommune')}</p>
      </header>

      {annonce && <p role="status" className="rounded-lg border border-siipi-300 bg-siipi-50 px-3 py-2 text-sm text-siipi-900">{annonce}</p>}
      {erreur && <p role="alert" className="rounded-lg border border-red-300 bg-red-50 px-3 py-2 text-sm text-red-900">{erreur}</p>}

      {editeur && (
        <EditeurFormulaire
          key={editeur.numero}
          communeId={communeId}
          fnct={fnct}
          depart={editeur.depart}
          onFermer={() => setEditeur(null)}
          onEnregistre={(id, message) => void editeurEnregistre(id, message)}
        />
      )}

      {televersementOuvert && !editeur && (
        <div className="rounded-xl border border-ardoise-200 bg-white p-4">
          <h3 className="text-base font-semibold text-ardoise-900">{t('formulairesTerrain.concevoir')}</h3>
          <p className="mt-1 text-sm text-ardoise-600">{t('formulairesTerrain.concevoirAide')}</p>
          <button type="button" onClick={() => setEditeur({ mode: 'nouveau' })} className="mt-3 min-h-11 rounded-lg bg-siipi-600 px-4 text-sm font-semibold text-white">
            {t('formulairesTerrain.ouvrirEditeur')}
          </button>
          <label className="mt-3 block text-sm">
            <span className="block text-ardoise-700">{t('formulairesTerrain.importerEditeur')}</span>
            <span className="block text-xs text-ardoise-500">{t('formulairesTerrain.importerEditeurAide')}</span>
            <input
              ref={champImport}
              type="file"
              accept=".xlsx,.xls,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet,application/vnd.ms-excel"
              disabled={enCours}
              onChange={(e) => void importerDansEditeur(e.target.files?.[0])}
              className="mt-1 block min-h-11 text-sm"
            />
          </label>
        </div>
      )}

      {televersementOuvert && (
        <div className="rounded-xl border border-ardoise-200 bg-white p-4">
          <h3 className="text-base font-semibold text-ardoise-900">{t('formulairesTerrain.televerser')}</h3>
          <p className="mt-1 text-sm text-ardoise-600">{t('formulairesTerrain.televerserAide')}</p>
          <input
            ref={champFichier}
            type="file"
            accept=".xlsx,.xls,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet,application/vnd.ms-excel"
            disabled={enCours}
            onChange={(e) => void choisirFichier(e.target.files?.[0])}
            className="mt-3 block min-h-11 text-sm"
          />
          {enCours && <p className="mt-2 text-sm text-ardoise-600">{t('formulairesTerrain.controleEnCours')}</p>}
          {controle && (
            <div className="mt-3">
              <p className={`text-sm font-semibold ${controle.valide ? 'text-emerald-800' : 'text-red-800'}`}>
                {controle.valide ? t('formulairesTerrain.controleValide') : t('formulairesTerrain.controleRefuse', { n: controle.erreurs.length })}
              </p>
              {controle.resume && (
                <p className="text-xs text-ardoise-600">
                  {t('formulairesTerrain.resume', {
                    questions: controle.resume.questions,
                    groupes: controle.resume.groupes,
                    repetitions: controle.resume.repetitions,
                    listes: controle.resume.listes,
                    langues: controle.resume.langues.join(', '),
                  })}
                </p>
              )}
              <Constats titre={t('formulairesTerrain.erreurs')} liste={controle.erreurs} ton="erreur" />
              <Constats titre={t('formulairesTerrain.avis')} liste={controle.avis} ton="avis" />
              {controle.valide && controle.definition && (
                <div className="mt-3 flex flex-wrap gap-2">
                  <button
                    type="button"
                    onClick={() => setApercu({ titre: controle.fichier, definition: controle.definition as unknown as DefinitionFormulaire })}
                    className="min-h-11 rounded-lg border border-ardoise-300 px-4 text-sm"
                  >
                    {t('formulairesTerrain.voirApercu')}
                  </button>
                  <button type="button" disabled={enCours} onClick={() => void enregistrer(null)} className="min-h-11 rounded-lg bg-siipi-600 px-4 text-sm font-semibold text-white">
                    {t('formulairesTerrain.enregistrerNouveau')}
                  </button>
                  {ouvert && peutEcrire(ouvert) && (
                    <button type="button" disabled={enCours} onClick={() => void enregistrer(ouvert)} className="min-h-11 rounded-lg bg-siipi-600 px-4 text-sm font-semibold text-white">
                      {t('formulairesTerrain.enregistrerVersion', { titre: titre(ouvert) })}
                    </button>
                  )}
                </div>
              )}
            </div>
          )}
        </div>
      )}

      <div className="overflow-x-auto rounded-xl border border-ardoise-200 bg-white">
        {formulaires.length === 0 ? (
          <p className="p-4 text-sm text-ardoise-600">{t('formulairesTerrain.aucun')}</p>
        ) : (
          <table className="w-full text-sm">
            <thead className="bg-ardoise-50 text-start text-xs text-ardoise-600">
              <tr>
                <th className="px-3 py-2 text-start">{t('formulairesTerrain.colonnes.formulaire')}</th>
                <th className="px-3 py-2 text-start">{t('formulairesTerrain.colonnes.provenance')}</th>
                <th className="px-3 py-2 text-start">{t('formulairesTerrain.colonnes.enService')}</th>
                <th className="px-3 py-2 text-start">{t('formulairesTerrain.colonnes.derniere')}</th>
                {fnct && communeId === null && <th className="px-3 py-2 text-start">{t('formulairesTerrain.colonnes.affectation')}</th>}
                <th className="px-3 py-2" />
              </tr>
            </thead>
            <tbody>
              {formulaires.map((x) => (
                <tr key={x.id} className={`border-t border-ardoise-100 ${ouvert?.id === x.id ? 'bg-siipi-50' : ''}`}>
                  <td className="px-3 py-2">
                    <span className="font-medium text-ardoise-900">{titre(x)}</span>
                    <span className="ms-2 font-mono text-xs text-ardoise-500">{x.code}</span>
                    {x.importe_application && (
                      <span className="ms-2 rounded bg-amber-50 px-1.5 py-0.5 text-xs text-amber-900">{t('formulairesTerrain.importeApplication')}</span>
                    )}
                  </td>
                  <td className="px-3 py-2">{provenance(x)}</td>
                  <td className="px-3 py-2">{x.version_publiee ? `v${x.version_publiee.numero}` : <span className="text-ardoise-500">{t('formulairesTerrain.aucuneEnService')}</span>}</td>
                  <td className="px-3 py-2">
                    {x.derniere_version && (
                      <span className={`rounded px-1.5 py-0.5 text-xs ${COULEUR_ETAT[x.derniere_version.etat]}`}>
                        v{x.derniere_version.numero} · {t(`formulairesTerrain.etats.${x.derniere_version.etat}`)}
                      </span>
                    )}
                  </td>
                  {fnct && communeId === null && (
                    <td className="px-3 py-2 text-xs">
                      {x.affecte_sans_version ? <span className="text-amber-800">{t('formulairesTerrain.affecteSansVersion')}</span> : x.affecte_a_toutes ? t('formulairesTerrain.toutes') : x.communes_affectees > 0 ? t('formulairesTerrain.nCommunes', { n: x.communes_affectees }) : t('formulairesTerrain.nonAffecte')}
                    </td>
                  )}
                  <td className="px-3 py-2 text-end">
                    <button type="button" onClick={() => void ouvrir(x.id)} className="min-h-9 rounded-lg border border-ardoise-300 px-3 text-xs">
                      {t('formulairesTerrain.ouvrir')}
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      {ouvert && (
        <div className="rounded-xl border border-ardoise-200 bg-white p-4">
          <div className="flex flex-wrap items-center gap-2">
            <h3 className="me-auto text-base font-semibold text-ardoise-900">
              {titre(ouvert)} <span className="font-mono text-xs text-ardoise-500">{ouvert.code}</span>
            </h3>
            {ouvert.copie_de_code && <span className="text-xs text-ardoise-600">{t('formulairesTerrain.copieDe', { code: ouvert.copie_de_code, n: ouvert.copie_de_numero })}</span>}
            {ouvert.importe_application && <span className="text-xs text-amber-900">{t('formulairesTerrain.importeApplicationAide')}</span>}
            {((!fnct && ouvert.commune_id === null && ouvert.est_type && communeId) || fnct) && ouvert.version_publiee && (
              <button type="button" onClick={() => copier(ouvert)} className="min-h-9 rounded-lg border border-ardoise-300 px-3 text-xs">
                {t(fnct ? 'formulairesTerrain.copierNational' : 'formulairesTerrain.copierCommune')}
              </button>
            )}
            {/* F1b.8 : on part d'un formulaire type, pour la commune comme pour la FNCT (l'API refuse tout autre départ ; la FNCT copie les autres). */}
            {ouvert.version_publiee && ouvert.commune_id === null && ouvert.est_type && ((!fnct && communeId) || (fnct && communeId === null)) && (
              <button type="button" onClick={() => void editer(ouvert.version_publiee!.id, 'type')} className="min-h-9 rounded-lg border border-siipi-300 px-3 text-xs text-siipi-900">
                {t('formulairesTerrain.partirDansEditeur')}
              </button>
            )}
            {fnct && ouvert.commune_id === null && (
              <label className="flex items-center gap-2 text-xs">
                <input
                  type="checkbox"
                  checked={ouvert.est_type}
                  onChange={(e) => void geste(() => api.modifierFormulaireTerrain(ouvert.id, { estType: e.target.checked }), t('formulairesTerrain.typeModifie'))}
                />
                {t('formulairesTerrain.estType')}
              </label>
            )}
            <button type="button" onClick={() => setOuvert(null)} className="min-h-9 rounded-lg px-3 text-xs text-ardoise-600">
              {t('commun.fermer')}
            </button>
          </div>

          <table className="mt-3 w-full text-sm">
            <thead className="text-xs text-ardoise-600">
              <tr>
                <th className="py-1 text-start">{t('formulairesTerrain.colonnes.version')}</th>
                <th className="py-1 text-start">{t('formulairesTerrain.colonnes.etat')}</th>
                <th className="py-1 text-start">{t('formulairesTerrain.colonnes.fichier')}</th>
                <th className="py-1 text-start">{t('formulairesTerrain.colonnes.dates')}</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {ouvert.versions_liste.map((v) => (
                <tr key={v.id} className="border-t border-ardoise-100 align-top">
                  <td className="py-2">
                    v{v.numero}
                    {v.version_xlsform && <span className="ms-1 text-xs text-ardoise-500">({v.version_xlsform})</span>}
                  </td>
                  <td className="py-2">
                    <span className={`rounded px-1.5 py-0.5 text-xs ${COULEUR_ETAT[v.etat]}`}>{t(`formulairesTerrain.etats.${v.etat}`)}</span>
                    {v.motif_retrait && <p className="mt-1 text-xs text-ardoise-600">{v.motif_retrait}</p>}
                    {v.avis.length > 0 && <p className="mt-1 text-xs text-amber-800">{t('formulairesTerrain.nAvis', { n: v.avis.length })}</p>}
                  </td>
                  <td className="py-2 text-xs">
                    {v.fichier_nom}
                    {v.origine === 'copie' && <span className="ms-1 text-ardoise-500">· {t('formulairesTerrain.origineCopie')}</span>}
                    {v.origine === 'editeur' && <span className="ms-1 text-ardoise-500">· {t('formulairesTerrain.origineEditeur')}</span>}
                    {v.origine === 'import_application' && <span className="ms-1 text-amber-900">· {t('formulairesTerrain.origineImportApplication')}</span>}
                  </td>
                  <td className="py-2 text-xs text-ardoise-600">
                    {f.date(v.created_at)}
                    {v.publie_le && <span className="block">{t('formulairesTerrain.publieLe', { date: f.date(v.publie_le) })}</span>}
                    {v.retire_le && <span className="block">{t('formulairesTerrain.retireLe', { date: f.date(v.retire_le) })}</span>}
                  </td>
                  <td className="py-2 text-end">
                    <div className="flex flex-wrap justify-end gap-1">
                      <button type="button" onClick={() => void voir(v.id)} className="min-h-9 rounded-lg border border-ardoise-300 px-2 text-xs">{t('formulairesTerrain.apercuCourt')}</button>
                      <button type="button" onClick={() => void telechargerFormulaireOrigine(v.id).catch(echec)} className="min-h-9 rounded-lg border border-ardoise-300 px-2 text-xs">{t('formulairesTerrain.telecharger')}</button>
                      <button type="button" onClick={() => void telechargerExportFormulaire(v.id).catch(echec)} className="min-h-9 rounded-lg border border-ardoise-300 px-2 text-xs">{t('formulairesTerrain.exporterXlsform')}</button>
                      {peutEcrire(ouvert) && (
                        <button type="button" onClick={() => void editer(v.id, 'version')} className="min-h-9 rounded-lg border border-siipi-300 px-2 text-xs text-siipi-900">
                          {t(v.etat === 'brouillon' && v.origine === 'editeur' ? 'formulairesTerrain.modifierEditeur' : 'formulairesTerrain.repartirEditeur')}
                        </button>
                      )}
                      {peutEcrire(ouvert) && v.etat === 'brouillon' && (
                        <button
                          type="button"
                          onClick={() => window.confirm(t('formulairesTerrain.confirmerPublication', { n: v.numero })) && void geste(() => api.publierVersionFormulaireTerrain(v.id), t('formulairesTerrain.publiee', { n: v.numero }))}
                          className="min-h-9 rounded-lg bg-siipi-600 px-2 text-xs font-semibold text-white"
                        >
                          {t('formulairesTerrain.publier')}
                        </button>
                      )}
                      {peutEcrire(ouvert) && v.etat !== 'retire' && (
                        <button
                          type="button"
                          onClick={() => {
                            const motif = window.prompt(t('formulairesTerrain.motifRetrait'));
                            if (motif) void geste(() => api.retirerVersionFormulaireTerrain(v.id, motif), t('formulairesTerrain.retiree', { n: v.numero }));
                          }}
                          className="min-h-9 rounded-lg border border-red-300 px-2 text-xs text-red-800"
                        >
                          {t('formulairesTerrain.retirer')}
                        </button>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>

          {fnct && communeId === null && ouvert.commune_id === null && affectation && (
            <div className="mt-4 rounded-lg border border-ardoise-200 p-3">
              <h4 className="text-sm font-semibold text-ardoise-900">{t('formulairesTerrain.affectationTitre')}</h4>
              {!ouvert.version_publiee ? (
                <p className="mt-1 text-sm text-ardoise-600">{t('formulairesTerrain.affectationSansPublication')}</p>
              ) : (
                <>
                  <div className="mt-2 flex flex-wrap gap-4 text-sm">
                    <label className="flex items-center gap-2">
                      <input type="radio" checked={affectation.toutes} onChange={() => setAffectation({ ...affectation, toutes: true })} />
                      {t('formulairesTerrain.toutes')}
                    </label>
                    <label className="flex items-center gap-2">
                      <input type="radio" checked={!affectation.toutes} onChange={() => setAffectation({ ...affectation, toutes: false })} />
                      {t('formulairesTerrain.liste')}
                    </label>
                  </div>
                  {!affectation.toutes && (
                    <div className="mt-2">
                      <input
                        value={recherche}
                        onChange={(e) => setRecherche(e.target.value)}
                        placeholder={t('formulairesTerrain.rechercherCommune')}
                        className="min-h-11 w-full rounded-lg border border-ardoise-300 px-3 text-sm"
                      />
                      <div className="mt-2 max-h-56 overflow-y-auto rounded border border-ardoise-100 p-2">
                        {filtrees.map((c) => (
                          <label key={c.id} className="flex items-center gap-2 py-0.5 text-sm">
                            <input
                              type="checkbox"
                              checked={affectation.communes.has(c.id)}
                              onChange={(e) => {
                                const s = new Set(affectation.communes);
                                if (e.target.checked) s.add(c.id);
                                else s.delete(c.id);
                                setAffectation({ ...affectation, communes: s });
                              }}
                            />
                            {c.name}
                          </label>
                        ))}
                      </div>
                      <p className="mt-1 text-xs text-ardoise-600">{t('formulairesTerrain.nCommunes', { n: affectation.communes.size })}</p>
                    </div>
                  )}
                  <button
                    type="button"
                    onClick={() =>
                      void geste(
                        () => api.affecterFormulaireTerrain(ouvert.id, { toutes: affectation.toutes, communes: affectation.toutes ? [] : [...affectation.communes] }),
                        t('formulairesTerrain.affectationEnregistree')
                      )
                    }
                    className="mt-3 min-h-11 rounded-lg bg-siipi-600 px-4 text-sm font-semibold text-white"
                  >
                    {t('formulairesTerrain.affecter')}
                  </button>
                </>
              )}
              {ouvert.affectations.some((a) => a.retire_le) && (
                <p className="mt-2 text-xs text-ardoise-500">{t('formulairesTerrain.affectationsCloses', { n: ouvert.affectations.filter((a) => a.retire_le).length })}</p>
              )}
            </div>
          )}
        </div>
      )}

      {apercu && (
        <div className="space-y-2">
          <div className="flex items-center gap-2">
            <h3 className="me-auto text-base font-semibold text-ardoise-900">{t('formulairesTerrain.apercuTitre', { titre: apercu.titre })}</h3>
            <button type="button" onClick={() => setApercu(null)} className="min-h-9 rounded-lg px-3 text-xs text-ardoise-600">
              {t('commun.fermer')}
            </button>
          </div>
          <ApercuFormulaire definition={apercu.definition} />
        </div>
      )}
    </section>
  );
}
