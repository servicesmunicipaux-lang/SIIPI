import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Entete } from './composants/Entete';
import { Chargement } from './composants/Elements';
import { Connexion } from './pages/Connexion';
import { ChangerMotDePasse } from './pages/ChangerMotDePasse';
import { TableauDeBordNational } from './pages/TableauDeBordNational';
import { EspaceCitoyen } from './pages/EspaceCitoyen';
import { EspaceCommunal } from './pages/EspaceCommunal';
import { EspacePrestataire } from './pages/EspacePrestataire';
import { Parametres } from './pages/Parametres';
import { useAuth } from './lib/auth';
import { FournisseurPortail, usePortail } from './lib/portail';

export function App() {
  const { utilisateur, chargement } = useAuth();
  // Les paramètres s'ouvrent par-dessus l'espace de travail, qui reste monté
  // dessous : on les referme sur l'onglet et la commune qu'on avait quittés.
  const [parametres, setParametres] = useState(false);

  if (chargement) {
    return (
      <div className="grid min-h-dvh place-items-center">
        <Chargement />
      </div>
    );
  }

  if (!utilisateur) return <Connexion />;

  // Un mot de passe fixé par un tiers barre l'accès au reste tant qu'il n'a
  // pas été remplacé : sans cela, le cadre qui l'a dicté resterait en mesure
  // d'agir au nom de son agent, et une saisie n'engagerait plus personne.
  if (utilisateur.motDePasseProvisoire) {
    return (
      <div className="min-h-dvh">
        <Entete />
        <main>
          <ChangerMotDePasse />
        </main>
      </div>
    );
  }

  return (
    <div className="min-h-dvh">
      <Entete onParametres={() => setParametres(true)} />
      {parametres && <Parametres onFermer={() => setParametres(false)} />}
      <main hidden={parametres}>
        {utilisateur.role === 'super_admin_fnct' && (
          <FournisseurPortail>
            <VueFnct />
          </FournisseurPortail>
        )}
        {utilisateur.role === 'citoyen' && <EspaceCitoyen />}
        {utilisateur.role === 'admin_commune' && <EspaceCommunal />}
        {utilisateur.role === 'gestionnaire_prestataire' && <EspacePrestataire />}
        {utilisateur.role === 'agent_terrain' && <CompteTerrain />}
      </main>
    </div>
  );
}

/**
 * L'agent de terrain (jalon F, F2.1) n'a pas d'espace dans le portail : l'API
 * lui ferme toute route hors de /terrain, et la base toute table de SIIPI. Lui
 * montrer un écran vide le laisserait croire à une panne ; on lui dit à quoi
 * sert son compte.
 */
function CompteTerrain() {
  const { t } = useTranslation();
  return (
    <div className="mx-auto max-w-xl px-4 py-12 sm:px-6">
      <h1 className="text-lg font-semibold text-ardoise-900">{t('terrain.compteTerrain.titre')}</h1>
      <p className="mt-3 text-sm text-ardoise-700">{t('terrain.compteTerrain.texte')}</p>
    </div>
  );
}

/**
 * La FNCT voit deux choses : l'observatoire des 350 communes, et le portail
 * d'une commune qu'elle ouvre depuis l'annuaire.
 *
 * La base lui accordait déjà l'accès à tout ; c'est l'interface qui le lui
 * refusait, en ne connaissant qu'un écran national. Ouvrir un compte par
 * commune pour contourner cela aurait été la mauvaise réponse — ingérable à
 * 350, et faux dès le premier changement d'affectation.
 */
function VueFnct() {
  const { t } = useTranslation();
  const { vue, revenirObservatoire, communeOuverte, ouvrirPortail } = usePortail();

  if (vue === 'observatoire') return <TableauDeBordNational />;

  return (
    <>
      <div className="mx-auto max-w-[1100px] px-4 pt-6 sm:px-6">
        <button
          type="button"
          onClick={revenirObservatoire}
          className="text-sm font-medium text-siipi-700 hover:underline"
        >
          ← {t('national.retourObservatoire')}
        </button>
      </div>
      <EspaceCommunal
        communeImposee={communeOuverte}
        onChangerCommune={(id) => ouvrirPortail(id)}
      />
    </>
  );
}
