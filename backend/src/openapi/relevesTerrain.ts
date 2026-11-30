// ---------------------------------------------------------------------------
// Contrat d'API — les relevés de terrain dans le portail (jalon F, F6,
// migration 113 ; routes : src/routes/relevesTerrain.routes.ts).
//
// Inscrit à part de document.ts, qu'il ne fait qu'appeler : les schémas des
// corps sont ceux que les routes contrôlent à l'exécution.
// ---------------------------------------------------------------------------

import { extendZodWithOpenApi, type OpenAPIRegistry, type ResponseConfig } from '@asteasolutions/zod-to-openapi';
import { z } from 'zod';
import {
  correctionSchema,
  decisionElementSchema,
  integrationSchema,
  qRelevesSchema,
  rattachementSchema,
  rejetSchema,
} from '../routes/relevesTerrain.routes.js';

// Ce module est importé par document.ts avant que celui-ci n'étende zod : il
// l'étend lui-même (sans effet la seconde fois) pour décrire ses schémas.
extendZodWithOpenApi(z);

export const TAG_RELEVES = 'Relevés de terrain';
export const DESCRIPTION_TAG_RELEVES =
  "Jalon F, F6 : les collectes reçues de l'application de terrain, contrôlées par la commune — fiche, corrections à côté de la donnée brute, " +
  'éléments proposés, rattachement des objets libres, validation, rejet, intégration dans un circuit par le service de l’import GPX/KML, export. ' +
  'Jamais par agent : l’auteur d’une collecte se lit dans sa fiche, par le seul directeur, lecture journalisée.';

interface Outils {
  SECURISE: { [k: string]: string[] }[];
  json: (schema: any, description: string) => ResponseConfig;
  REPONSES_COMMUNES: Record<number, ResponseConfig>;
  Erreur: any;
}

const ETAT = z.enum(['recue', 'validee', 'rejetee', 'integree']);
const instant = z.string().openapi({ description: 'Instant ISO 8601 (UTC).' });
const Reponse = z.object({ question: z.string(), valeur: z.string(), saisie_autre: z.boolean() });
const Avis = z
  .object({ code: z.string(), valeurs: z.record(z.union([z.string(), z.number()])) })
  .openapi({
    description:
      'Un avis codé, que l’écran dit en français ou en arabe (relevesTerrain.avisCodes.<code>). Le code « texte » porte un avis de la zone de dépôt que la lecture ne reconnaît pas, tel quel (valeurs.texte).',
  });
const ITINERAIRE = z.enum(['pose', 'remplace', 'prevu_garde', 'existant_garde', 'aucun']);

const LigneReleve = z.object({
  id: z.string().uuid(),
  jour_tunis: z.string().openapi({ description: 'Jour métier, à Tunis.' }),
  commence_le: instant,
  termine_le: instant,
  recu_le: instant,
  etat: ETAT,
  formulaire_id: z.string().uuid(),
  formulaire_titre_fr: z.string(),
  formulaire_titre_ar: z.string().nullable(),
  formulaire_numero: z.number().int(),
  engin_id: z.string().nullable(),
  engin_immatriculation: z.string().nullable(),
  engin_propose: z.boolean(),
  circuit_id: z.string().uuid().nullable(),
  circuit_nom: z.string().nullable(),
  circuit_propose: z.boolean(),
  voyage: z.number().int().nullable(),
  avis: z.number().int(),
  points_trace: z.number().int(),
  troncons: z.number().int(),
  points_releves: z.number().int(),
  objets_libres: z.number().int(),
  elements_en_attente: z.number().int(),
  renvois_differents: z.number().int(),
});

const FicheReleve = z.object({
  session: z
    .object({
      id: z.string().uuid(),
      commune_id: z.string(),
      formulaire_titre_fr: z.string(),
      formulaire_titre_ar: z.string().nullable(),
      formulaire_numero: z.number().int(),
      version_retiree: z.boolean(),
      engin_id: z.string().nullable(),
      engin_immatriculation: z.string().nullable(),
      engin_propose: z.boolean(),
      circuit_id: z.string().uuid().nullable(),
      circuit_nom: z.string().nullable(),
      circuit_propose: z.boolean(),
      voyage: z.number().int().nullable(),
      commence_le: instant,
      termine_le: instant,
      jour_tunis: z.string(),
      recu_le: instant,
      etat: ETAT,
      avis: z.array(Avis),
    })
    .passthrough()
    .openapi({ description: 'La session reçue — jamais son déposant.' }),
  reponses: z.array(Reponse),
  trace: z.array(
    z.object({
      numero: z.number().int(), horodatage: instant, lat: z.number(), lng: z.number(), altitude: z.number().nullable(),
      precision_m: z.number().nullable(), vitesse_kmh: z.number().nullable(), cap: z.number().nullable(), ecarte: z.boolean(),
      motif_ecart: z.string().nullable(),
    })
  ),
  troncons: z.array(
    z.object({
      id: z.string().uuid(), numero: z.number().int(), rang_debut: z.number().int(), rang_fin: z.number().int().nullable(),
      rang_debut_recu: z.number().int(), rang_fin_recu: z.number().int().nullable(), ouvert_le: instant, ferme_le: instant.nullable(),
      mode_collecte: z.enum(['porte_a_porte', 'conteneurs', 'mixte']).nullable(),
      mode_origine: z.enum(['correction', 'reponse']).nullable(), ecarte: z.boolean(), corrections: z.array(z.string()), reponses: z.array(Reponse),
    })
  ),
  points: z.array(
    z.object({
      id: z.string().uuid(), numero: z.number().int(), troncon_id: z.string().uuid().nullable(), rang_trace: z.number().int().nullable(),
      horodatage: instant.nullable(), lat: z.number().nullable(), lng: z.number().nullable(), lat_recue: z.number().nullable(),
      lng_recue: z.number().nullable(), precision_m: z.number().nullable(), source_position: z.string().nullable(),
      type: z.string().nullable(), type_origine: z.enum(['correction', 'reponse']).nullable(), types_lus: z.array(z.string()),
      ecarte: z.boolean(), corrections: z.array(z.string()), reponses: z.array(Reponse),
    })
  ),
  medias: z.array(
    z.object({
      id: z.string().uuid(), nature: z.enum(['photo', 'son', 'video', 'note']), libre: z.boolean(), question: z.string().nullable(),
      instance_id: z.string().uuid().nullable(), troncon_id: z.string().uuid().nullable(), rang_trace: z.number().int().nullable(),
      horodatage: instant, lat: z.number().nullable(), lng: z.number().nullable(), precision_m: z.number().nullable(),
      duree_s: z.number().nullable(), texte: z.string().nullable(), type_mime: z.string().nullable(), etat: z.string(),
      motif_refus: z.string().nullable(), fichier_id: z.string().uuid().nullable(),
      rattachement: z
        .object({ cible: z.enum(['troncon', 'point_releve', 'arret', 'aucun']), id: z.string().uuid().nullable(), proposition_suivie: z.boolean(), rattache_le: instant })
        .nullable(),
      proposition: z
        .object({ cible: z.enum(['troncon', 'point_releve', 'arret']), id: z.string().uuid(), distance_m: z.number().nullable(), ecart_s: z.number().nullable() })
        .nullable()
        .openapi({ description: 'Ce que SIIPI propose (le plus proche par la position, sinon par l’heure) ; seule la commune rattache.' }),
    })
  ),
  elements: z.array(
    z.object({
      id: z.string().uuid(), nature: z.enum(['engin', 'circuit', 'point']), liste_siipi: z.string(), question: z.string(),
      instance_id: z.string().uuid().nullable(), valeur: z.string(), issue: z.enum(['en_attente', 'accepte', 'rapproche', 'rejete']),
      registre_id: z.string().nullable(), rapproche_de: z.string().nullable(), motif: z.string().nullable(), decide_le: instant.nullable(),
      engin_decrit: z
        .object({
          type: z.string().openapi({ description: 'Le nom du choix, tel que reçu (OTHER, benne…).' }),
          type_libelle: z
            .object({ fr: z.string().nullable(), ar: z.string().nullable() })
            .nullable()
            .openapi({ description: 'Le libellé de ce choix dans la version du formulaire (« Autre » pour OTHER), à montrer à sa place ; null si la version ne le connaît pas.' }),
          matricule: z.string(),
        })
        .nullable()
        .openapi({ description: 'L’engin décrit par l’agent (type choisi et chiffres du matricule, décision du 30/11/2026) ; null pour un « autre » ou un identifiant inconnu.' }),
      candidats: z
        .array(
          z.object({
            id: z.string(), immatriculation: z.string(), type: z.string(), type_formulaire: z.string().nullable(), etat: z.string(),
            type_concorde: z.boolean().nullable(),
          })
        )
        .openapi({ description: 'Ce que SIIPI propose pour un engin décrit : les engins de la commune dont l’immatriculation se termine par les chiffres saisis — tous, aucun choisi. La commune rapproche ou rejette (decision) ; rien n’est rattaché d’office.' }),
    })
  ),
  renvois_differents: z.array(z.object({ recu_le: instant, empreinte_envoi: z.string() })),
  decisions: z.array(
    z.object({
      etat_avant: z.string(), etat: z.string(), motif: z.string().nullable(), circuit_id: z.string().uuid().nullable(),
      circuit_nom: z.string().nullable(), bilan: z.unknown(), decide_le: instant,
    })
  ),
  arrets: z.array(
    z.object({ id: z.string().uuid(), voyage: z.number().int(), ordre: z.number().int(), type: z.string(), lat: z.number(), lng: z.number(), heure_observee: z.string().nullable() })
  ),
});

const Integration = z.object({
  collecte: z.string().uuid(),
  etat: ETAT,
  circuit: z.object({ id: z.string().uuid().nullable(), nom: z.string(), cree: z.boolean() }).nullable(),
  mode_collecte_releve: z.enum(['porte_a_porte', 'conteneurs', 'mixte']).nullable(),
  voyage: z.number().int(),
  remplacer_arrets: z.boolean().nullable().openapi({ description: 'Le choix de la commune ; null dans un aperçu demandé sans lui.' }),
  arrets: z.array(
    z.object({
      voyage: z.number().int(), ordre: z.number().int(), nom: z.string().nullable(),
      type: z.string().nullable().openapi({ description: 'null : le type n’a pas été relevé ; l’intégration est refusée tant que la commune ne l’a pas choisi.' }),
      lat: z.number(), lng: z.number(),
      precisionM: z.number().nullable(), heureObservee: z.string().nullable(), observation: z.string().nullable(),
      attributs: z
        .object({ contenant: z.string().optional(), reponses_releve: z.record(z.string()).optional() })
        .openapi({ description: 'Gardé dans points_collecte.attributs : le contenant choisi (cadrage F0 § 2.2) et les réponses du point.' }),
      point_releve_id: z.string().uuid(),
    })
  ),
  points_sans_type: z.array(z.number().int()).openapi({ description: 'Les numéros des points sans type : l’intégration les refuse (422).' }),
  troncons: z.array(
    z.object({ numero: z.number().int(), mode_collecte: z.string().nullable(), sommets: z.number().int(), debut: instant.nullable(), fin: instant.nullable() })
  ),
  sommets_itineraire: z.number().int(),
  circuit_actuel: z
    .object({ arrets: z.number().int(), troncons: z.number().int(), trace_source: z.string().nullable() })
    .openapi({ description: 'Ce que le circuit porte déjà.' }),
  doublons_probables: z
    .array(
      z.object({
        ordre: z.number().int(), arret_id: z.string().uuid(), arret_voyage: z.number().int(), arret_ordre: z.number().int(),
        type: z.string(), distance_m: z.number(),
      })
    )
    .openapi({ description: 'Arrêts du circuit de même type à moins de 10 m d’un arrêt à poser : constatés, jamais fusionnés.' }),
  selon_choix: z
    .object({
      remplacer: z.object({ arrets_retires: z.number().int(), troncons_retires: z.number().int(), itineraire: ITINERAIRE }),
      completer: z.object({ arrets_retires: z.number().int(), troncons_retires: z.number().int(), itineraire: ITINERAIRE }),
    })
    .openapi({ description: 'Ce que deviendrait le circuit selon le choix de la commune : remplacer ses arrêts, ou les compléter à la suite.' }),
  elements_en_attente: z.array(z.object({ id: z.string().uuid(), nature: z.string(), valeur: z.string() })),
  avis: z.array(Avis),
  ecrit: z.boolean(),
  bilan: z
    .object({
      circuit_cree: z.boolean(), arrets_crees: z.number().int(), arrets_remplaces: z.number().int(), troncons_crees: z.number().int(),
      troncons_retires: z.number().int(), itineraire: ITINERAIRE, voyage: z.number().int(), avis: z.array(Avis),
    })
    .optional(),
});

const Decision = z
  .object({ id: z.string().uuid(), session_id: z.string().uuid(), etat_avant: z.string(), etat: ETAT, motif: z.string().nullable(), decide_le: instant })
  .passthrough();

export function inscrireRelevesTerrain(registry: OpenAPIRegistry, o: Outils): void {
  const { SECURISE, json, REPONSES_COMMUNES, Erreur } = o;
  const pId = z.object({ id: z.string().uuid() });
  const conflit = { 409: json(Erreur, 'L’état de la collecte (ou de l’élément) ne permet pas ce geste : le message dit lequel.') };
  const refus = { 422: json(Erreur, 'Refusé par la base, avec ce qu’il faut corriger.') };
  const DIRECTEUR = 'Le seul directeur de la commune de la collecte (admin_commune, son périmètre réel) : la FNCT lit, elle ne décide pas.';

  registry.registerPath({
    method: 'get', path: '/releves-terrain', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Les collectes reçues d’une commune (F6.1)',
    description:
      'Par date (jour de Tunis), formulaire et état — jamais par agent : la liste ne connaît pas l’auteur, et n’offre ni colonne, ni filtre, ni tri par auteur (DECISIONS_2026-11-12.md § 3). Directeur et FNCT.',
    request: { query: qRelevesSchema },
    responses: {
      200: json(
        z.object({
          collectes: z.array(LigneReleve),
          total: z.number().int(),
          limite: z.number().int(),
          decalage: z.number().int(),
          tronque: z.boolean().openapi({ description: 'Vrai si d’autres collectes suivent cette page : rien ne disparaît en silence.' }),
        }),
        'Une page de collectes, les plus récentes d’abord, avec le total.'
      ),
      ...REPONSES_COMMUNES,
    },
  });
  registry.registerPath({
    method: 'post', path: '/releves-terrain/medias/{id}/rattachement', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Rattacher un objet libre (F6.6)',
    description: `${DIRECTEUR} Un tronçon ou un point relevé de la collecte, ou un arrêt de la commune ; « aucun » le détache. Ajouté, jamais réécrit.`,
    request: { params: pId, body: { content: { 'application/json': { schema: rattachementSchema } } } },
    responses: { 201: json(z.object({ id: z.string().uuid(), cible: z.string() }).passthrough(), 'Rattaché.'), ...REPONSES_COMMUNES, ...conflit, ...refus },
  });
  registry.registerPath({
    method: 'post', path: '/releves-terrain/elements/{id}/decision', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Décider d’un élément proposé (F6.5)',
    description: `${DIRECTEUR} Accepté (l’élément entré au registre depuis la proposition), rapproché d’un existant, ou rejeté avec motif. Une décision ne se reprend pas.`,
    request: { params: pId, body: { content: { 'application/json': { schema: decisionElementSchema } } } },
    responses: { 200: json(z.object({ id: z.string().uuid(), issue: z.string() }).passthrough(), 'Décidé.'), ...REPONSES_COMMUNES, ...conflit, ...refus },
  });
  registry.registerPath({
    method: 'get', path: '/releves-terrain/{id}', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'La fiche d’une collecte (F6.2)',
    description:
      'Trajet (points avec vitesse et précision), tronçons et leur type, points relevés, objets libres et leur proposition de rattachement, réponses, éléments proposés, décisions. La donnée brute et, par-dessus, les corrections de la commune. Jamais le déposant.',
    request: { params: pId },
    responses: { 200: json(FicheReleve, 'La collecte.'), ...REPONSES_COMMUNES },
  });
  registry.registerPath({
    method: 'get', path: '/releves-terrain/{id}/auteur', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'L’auteur de cette collecte (lecture journalisée)',
    description:
      'Le seul directeur de la commune, collecte par collecte ; chaque lecture entre au journal des consultations (access_log.terrain_session_ids). Aucune liste ni aucun agrégat par auteur (point ouvert 1, variante B du cadrage).',
    request: { params: pId },
    responses: { 200: json(z.object({ auteur: z.string().nullable(), journalise: z.literal(true) }), 'L’auteur.'), ...REPONSES_COMMUNES },
  });
  registry.registerPath({
    method: 'get', path: '/releves-terrain/{id}/fichier', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Exporter une collecte en GPX, KML ou GeoJSON (F6.7)',
    description: 'La collecte corrigée, comme un circuit : le tracé gardé, les points relevés en arrêts ; le GeoJSON porte aussi chaque tronçon et son type.',
    request: { params: pId, query: z.object({ format: z.enum(['gpx', 'kml', 'geojson']).default('geojson') }) },
    responses: {
      200: {
        description: 'Le fichier, en pièce jointe.',
        content: {
          'application/gpx+xml': { schema: z.string() },
          'application/vnd.google-earth.kml+xml': { schema: z.string() },
          'application/geo+json': { schema: z.string() },
        },
      },
      ...REPONSES_COMMUNES,
    },
  });
  registry.registerPath({
    method: 'post', path: '/releves-terrain/{id}/validation', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Valider une collecte',
    description: `${DIRECTEUR} reçue → validée. Au journal d’audit (F6.8).`,
    request: { params: pId },
    responses: { 200: json(Decision, 'Validée.'), ...REPONSES_COMMUNES, ...conflit },
  });
  registry.registerPath({
    method: 'post', path: '/releves-terrain/{id}/rejet', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Rejeter une collecte',
    description: `${DIRECTEUR} reçue ou validée → rejetée, avec motif. Rien n’est effacé ; au journal d’audit (F6.8).`,
    request: { params: pId, body: { content: { 'application/json': { schema: rejetSchema } } } },
    responses: { 200: json(Decision, 'Rejetée.'), ...REPONSES_COMMUNES, ...conflit },
  });
  registry.registerPath({
    method: 'post', path: '/releves-terrain/{id}/corrections', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Corriger une collecte (F6.3)',
    description: `${DIRECTEUR} Déplacer un point, changer son type, l’écarter ; corriger les bornes d’un tronçon, son type, l’écarter — à côté de la donnée brute, qui ne change jamais. retourBrut revient à la donnée reçue.`,
    request: { params: pId, body: { content: { 'application/json': { schema: correctionSchema } } } },
    responses: {
      201: json(z.object({ id: z.string().uuid(), nature: z.string(), retour_brut: z.boolean(), corrige_le: z.unknown() }), 'Correction inscrite.'),
      ...REPONSES_COMMUNES, ...conflit, ...refus,
    },
  });
  registry.registerPath({
    method: 'post', path: '/releves-terrain/{id}/integration', tags: [TAG_RELEVES], security: SECURISE,
    summary: 'Intégrer une collecte validée dans un circuit (F6.4)',
    description:
      `${DIRECTEUR} En deux temps, comme l’import d’un fichier : sans « valider », l’aperçu de ce qui serait posé ; avec, les arrêts et l’itinéraire posés par le MÊME service que POST /circuits/{id}/import-kml (provenance releve_terrain), les tronçons et leur type dans troncons_circuits. Un itinéraire prévu n’est jamais remplacé. Refusée tant qu’un élément proposé attend sa décision.`,
    request: { params: pId, body: { content: { 'application/json': { schema: integrationSchema } } } },
    responses: { 200: json(Integration, 'Aperçu : rien n’a été écrit.'), 201: json(Integration, 'Intégrée.'), ...REPONSES_COMMUNES, ...conflit, ...refus },
  });
  registry.registerPath({
    method: 'get', path: '/circuits/{id}/troncons', tags: ['Circuits et contrôle terrain'], security: SECURISE,
    summary: 'Les tronçons d’un circuit et leur type de collecte (F6.4)',
    description:
      'Nés de l’intégration d’un relevé de terrain. Quand l’itinéraire prévu du circuit est gardé, le trajet relevé n’existe que là. Lus comme les arrêts : la commune et la FNCT, le prestataire pour ses seuls circuits.',
    request: { params: pId },
    responses: {
      200: json(
        z.array(
          z.object({
            id: z.string().uuid(), numero: z.number().int(), mode_collecte: z.enum(['porte_a_porte', 'conteneurs', 'mixte']).nullable(),
            longueur_m: z.number(), debut: instant.nullable(), fin: instant.nullable(), terrain_session_id: z.string().uuid().nullable(),
            sommets: z.array(z.tuple([z.number(), z.number()])).openapi({ description: '[lng, lat] dans l’ordre.' }),
          })
        ),
        'Les tronçons, dans l’ordre.'
      ),
      ...REPONSES_COMMUNES,
    },
  });
}
