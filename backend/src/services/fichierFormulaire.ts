// Le fichier d'un formulaire de terrain (XLSForm), tel que le portail et
// l'application de terrain le déposent : lu, contrôlé par F1, rangé par son empreinte.
//
// UN SEUL CHEMIN POUR LES DEUX PORTES (décision du 30/11/2026, partie 2) : le
// formulaire importé depuis le téléphone passe par la même lecture et le même
// contrôle (lireXlsForm) que celui téléversé au portail. Le format (.xlsx ou .xls)
// se reconnaît dans les octets, jamais à l'extension du nom ; le fichier est rangé
// sous l'extension du format reconnu.

import { ApiError } from '../middleware/errorHandler.js';
import { ecrire, empreinte } from './fichiers.js';
import { estCfb } from './xls.js';
import { lireXlsForm, type OptionsLecture, type ResultatXlsForm } from './xlsform.js';

export const TAILLE_MAX_FORMULAIRE = 8 * 1024 * 1024;

export type FichierFormulaireLu = { octets: Buffer; sha256: string; chemin: string; format: 'xlsx' | 'xls'; resultat: ResultatXlsForm };

/** Le chemin d'un classeur sur le volume, rangé par son empreinte, avec l'extension de son format. */
export function cheminFormulaire(octets: Buffer, sha256 = empreinte(octets)) {
  return `_formulaires_terrain/${sha256.slice(0, 2)}/${sha256}${estCfb(octets) ? '.xls' : '.xlsx'}`;
}

/** Le type MIME d'un fichier d'origine, d'après le chemin où il est rangé. */
export const typeMimeFormulaire = (chemin: string) =>
  chemin.endsWith('.xls') ? 'application/vnd.ms-excel' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/** Le contenu en base64, décodé, borné, puis contrôlé par F1. */
export function lireFichierFormulaire(contenu: string, options: OptionsLecture = {}): FichierFormulaireLu {
  const octets = Buffer.from(contenu, 'base64');
  if (octets.length === 0) throw new ApiError(400, 'Le fichier est vide.');
  if (octets.length > TAILLE_MAX_FORMULAIRE) throw new ApiError(413, 'Fichier trop volumineux : un formulaire pèse 8 Mo au plus.');
  const sha256 = empreinte(octets);
  return { octets, sha256, chemin: cheminFormulaire(octets, sha256), format: estCfb(octets) ? 'xls' : 'xlsx', resultat: lireXlsForm(octets, options) };
}

/**
 * Le fichier d'origine, écrit une fois sur le volume, rangé par son empreinte :
 * le même fichier déposé deux fois n'occupe qu'une place, et une écriture qui
 * échoue en cours de route se refait à l'identique.
 */
export async function conserverFichierFormulaire(f: { chemin: string; octets: Buffer }) {
  try {
    await ecrire(f.chemin, f.octets);
  } catch {
    throw new ApiError(
      503,
      'Le fichier d’origine n’a pas pu être écrit sur le volume de stockage : rien n’a été enregistré. Vérifier que le volume est monté et accessible en écriture.'
    );
  }
}

/** Le corps d'un refus du contrôle de F1 : chaque erreur (feuille, ligne, colonne, message) et chaque avis. */
export function corpsRefusFormulaire(r: ResultatXlsForm) {
  const premiere = r.erreurs[0];
  return {
    error: `Formulaire refusé (${r.erreurs.length} erreur${r.erreurs.length > 1 ? 's' : ''}) : ${premiere.feuille === 'classeur' ? '' : `feuille ${premiere.feuille}, `}${premiere.message}`,
    erreurs: r.erreurs,
    avis: r.avis,
  };
}
