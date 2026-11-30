package tn.org.fnct.siipi_terrain

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.MediaMetadataRetriever
import android.media.MediaRecorder
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.OpenableColumns
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Le canal de plateforme de SIIPI Terrain : l'état du réseau (ConnectivityManager)
 * et la position (LocationManager), sans paquet tiers.
 *
 * connectivity_plus et geolocator ont été écartés : leurs implantations Linux
 * tirent des paquets sous MPL-2.0 (REGISTRE_LICENCES.md § 7.2). Le
 * LocationManager d'Android évite en outre les services Google Play.
 *
 * Aucune position n'est gardée ici : elles passent à l'application, qui ne les
 * garde que si l'agent les pose comme réponse. La trace continue, écran
 * éteint, vit dans ServiceTrace (F4) : ce canal le lance, le met en pause,
 * l'arrête, et branche son flux de mesures ; il lit aussi la batterie (F4.10).
 *
 * Il ouvre enfin le sélecteur de documents du système pour importer un
 * formulaire (décision du 30/11/2026, partie 2) : ACTION_OPEN_DOCUMENT ne donne
 * que le fichier choisi, sans autorisation de lire le stockage.
 */
class MainActivity : FlutterActivity() {
    private val canalMethodes = "tn.org.fnct.siipi_terrain/appareil"
    private val canalReseau = "tn.org.fnct.siipi_terrain/reseau"
    private val canalPositions = "tn.org.fnct.siipi_terrain/positions"
    private val canalTrace = "tn.org.fnct.siipi_terrain/trace"
    private val demandePosition = 4201
    private val demandeNotifications = 4203
    private val demandeMicro = 4205
    private var resultatMicro: MethodChannel.Result? = null
    private val demandeClasseur = 4207
    private var resultatClasseur: MethodChannel.Result? = null
    private var octetsMaxClasseur: Long = 8L * 1024 * 1024

    // Le son d'un objet libre (F5) : un seul enregistrement à la fois.
    private var enregistreur: MediaRecorder? = null
    private var cheminSon: String? = null
    private var debutSon: Long = 0
    private var finSon: String = "agent"
    private var dureeSon: Long? = null
    private var resultatNotifications: MethodChannel.Result? = null

    private var resultatAutorisation: MethodChannel.Result? = null
    private var rappelReseau: ConnectivityManager.NetworkCallback? = null
    private var ecouteurPosition: LocationListener? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messager = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messager, canalMethodes).setMethodCallHandler { appel, resultat ->
            when (appel.method) {
                "etatReseau" -> resultat.success(etatReseau())
                "autorisationPosition" -> demanderAutorisation(resultat)
                "dernierePosition" -> resultat.success(dernierePosition()?.let { enCarte(it) })
                "autorisationNotifications" -> demanderNotifications(resultat)
                "demarrerTrace" -> {
                    val collecte = appel.argument<String>("collecte")
                    // Refusé avant de lancer le service : une trace « en cours »
                    // qui ne mesure rien ne doit jamais naître.
                    if (collecte == null) {
                        resultat.error("arguments", "collecte manquante", null)
                    } else if (!positionAutorisee()) {
                        resultat.error("position_refusee", "Localisation non autorisée", null)
                    } else if (!localisation().isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                        resultat.error("gps_desactive", "Localisation désactivée", null)
                    } else {
                        val intention = Intent(this, ServiceTrace::class.java).setAction(ServiceTrace.DEMARRER)
                            .putExtra("collecte", collecte)
                            .putExtra("cadence_ms", (appel.argument<Number>("cadence_ms") ?: 5000).toLong())
                            .putExtra("distance_m", (appel.argument<Number>("distance_m") ?: 0).toFloat())
                            .putExtra("titre", appel.argument<String>("titre"))
                            .putExtra("texte_en_cours", appel.argument<String>("texte_en_cours"))
                            .putExtra("texte_pause", appel.argument<String>("texte_pause"))
                            .putExtra("texte_gps_coupe", appel.argument<String>("texte_gps_coupe"))
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intention)
                            } else {
                                startService(intention)
                            }
                            resultat.success(null)
                        } catch (e: IllegalStateException) {
                            // Android refuse un service de premier plan lancé
                            // depuis l'arrière-plan.
                            resultat.error("service_refuse", e.message, null)
                        } catch (e: SecurityException) {
                            resultat.error("service_refuse", e.message, null)
                        }
                    }
                }
                "pauseTrace" -> envoyerAuService(ServiceTrace.PAUSE, resultat)
                "reprendreTrace" -> envoyerAuService(ServiceTrace.REPRENDRE, resultat)
                "arreterTrace" -> envoyerAuService(ServiceTrace.ARRETER, resultat)
                "etatTrace" -> resultat.success(
                    ServiceTrace.collecteActive?.let {
                        mapOf(
                            "collecte" to it,
                            "en_pause" to ServiceTrace.enPause,
                            "ecoute" to ServiceTrace.ecouteActive,
                            "gps_actif" to ServiceTrace.gpsActif
                        )
                    }
                )
                "dossierJournalTrace" -> resultat.success(ServiceTrace.dossierJournal(this).absolutePath)
                "niveauBatterie" -> resultat.success(niveauBatterie())
                "autorisationMicro" -> demanderMicro(resultat)
                "demarrerSon" -> demarrerSon(
                    appel.argument<String>("chemin"),
                    appel.argument<Number>("duree_max_ms")?.toInt(),
                    appel.argument<Number>("octets_max")?.toLong(),
                    resultat
                )
                "arreterSon" -> resultat.success(arreterSon())
                "dureeVideo" -> resultat.success(dureeVideo(appel.argument<String>("chemin")))
                "choisirClasseur" -> choisirClasseur(appel.argument<Number>("octets_max")?.toLong(), resultat)
                "abandonnerSon" -> {
                    val chemin = cheminSon
                    arreterSon()
                    chemin?.let { File(it).delete() }
                    resultat.success(null)
                }
                else -> resultat.notImplemented()
            }
        }

        EventChannel(messager, canalReseau).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sortie: EventChannel.EventSink) {
                val principal = Handler(Looper.getMainLooper())
                val rappel = object : ConnectivityManager.NetworkCallback() {
                    override fun onAvailable(network: Network) {
                        principal.post { sortie.success(etatReseau()) }
                    }

                    override fun onLost(network: Network) {
                        principal.post { sortie.success(etatReseau()) }
                    }

                    override fun onCapabilitiesChanged(network: Network, capacites: NetworkCapabilities) {
                        principal.post { sortie.success(etatReseau()) }
                    }
                }
                connectivite().registerDefaultNetworkCallback(rappel)
                rappelReseau = rappel
                sortie.success(etatReseau())
            }

            override fun onCancel(arguments: Any?) {
                rappelReseau?.let { connectivite().unregisterNetworkCallback(it) }
                rappelReseau = null
            }
        })

        EventChannel(messager, canalTrace).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sortie: EventChannel.EventSink) {
                ServiceTrace.sortie = sortie
            }

            override fun onCancel(arguments: Any?) {
                ServiceTrace.sortie = null
            }
        })

        EventChannel(messager, canalPositions).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sortie: EventChannel.EventSink) {
                if (!positionAutorisee()) {
                    sortie.error("autorisation", "Localisation non autorisée", null)
                    return
                }
                val ecouteur = LocationListener { l -> sortie.success(enCarte(l)) }
                try {
                    localisation().requestLocationUpdates(
                        LocationManager.GPS_PROVIDER, 1000L, 0f, ecouteur, Looper.getMainLooper()
                    )
                    ecouteurPosition = ecouteur
                } catch (e: SecurityException) {
                    sortie.error("autorisation", e.message, null)
                } catch (e: IllegalArgumentException) {
                    sortie.error("indisponible", e.message, null)
                }
            }

            override fun onCancel(arguments: Any?) {
                ecouteurPosition?.let { localisation().removeUpdates(it) }
                ecouteurPosition = null
            }
        })
    }

    override fun onDestroy() {
        // Le moteur de l'application part avec l'activité : le service continue
        // d'écrire son journal, sans personne à qui passer les mesures.
        ServiceTrace.sortie = null
        // Un son en cours ne survit pas à l'activité : il est arrêté et gardé
        // tel quel. L'application a noté la prise avant de démarrer le micro
        // (objet_libre_en_attente) : au démarrage suivant, le fichier rejoint
        // sa collecte si elle est encore un brouillon, sinon il est effacé.
        arreterSon()
        super.onDestroy()
    }

    private fun envoyerAuService(action: String, resultat: MethodChannel.Result) {
        if (ServiceTrace.collecteActive == null && action != ServiceTrace.ARRETER) {
            resultat.success(null)
            return
        }
        try {
            startService(Intent(this, ServiceTrace::class.java).setAction(action))
            resultat.success(null)
        } catch (e: IllegalStateException) {
            resultat.error("service", e.message, null)
        }
    }

    /** Le micro, pour le son d'un objet libre (F5). */
    private fun demanderMicro(resultat: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            resultat.success("accordee")
            return
        }
        resultatMicro?.success("refusee")
        resultatMicro = resultat
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), demandeMicro)
    }

    /**
     * Commence le son d'un objet libre. Le MediaRecorder tient lui-même les
     * plafonds du cadrage F0 § 6 (120 s, 8 Mo) : il s'arrête seul, même si
     * l'application ne le fait pas à temps. AAC dans MPEG-4 ; setLocation
     * n'est jamais appelé : aucune position n'est écrite dans le fichier.
     */
    private fun demarrerSon(chemin: String?, dureeMaxMs: Int?, octetsMax: Long?, resultat: MethodChannel.Result) {
        if (chemin == null || dureeMaxMs == null || octetsMax == null) {
            resultat.error("arguments", "chemin, duree_max_ms et octets_max sont attendus", null)
            return
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            resultat.error("micro_refuse", "Micro non autorisé", null)
            return
        }
        arreterSon()
        @Suppress("DEPRECATION")
        val r = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(this) else MediaRecorder()
        try {
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioEncodingBitRate(64000)
            r.setAudioSamplingRate(44100)
            r.setMaxDuration(dureeMaxMs)
            r.setMaxFileSize(octetsMax)
            r.setOutputFile(chemin)
            r.setOnInfoListener { _, quoi, _ ->
                when (quoi) {
                    MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED -> finAutomatique("duree_max")
                    MediaRecorder.MEDIA_RECORDER_INFO_MAX_FILESIZE_REACHED -> finAutomatique("taille_max")
                }
            }
            r.prepare()
            r.start()
        } catch (e: Exception) {
            r.release()
            File(chemin).delete()
            resultat.error("son_impossible", e.message, null)
            return
        }
        enregistreur = r
        cheminSon = chemin
        debutSon = SystemClock.elapsedRealtime()
        finSon = "agent"
        dureeSon = null
        resultat.success(null)
    }

    /** L'appareil a atteint un plafond : il s'est arrêté, on note pourquoi. */
    private fun finAutomatique(motif: String) {
        val r = enregistreur ?: return
        dureeSon = SystemClock.elapsedRealtime() - debutSon
        finSon = motif
        try {
            r.stop()
        } catch (e: RuntimeException) {
            // Déjà arrêté par l'appareil.
        }
        r.release()
        enregistreur = null
    }

    /**
     * La durée d'une vidéo en millisecondes, lue dans le fichier : des
     * fabricants ignorent la durée maximale passée à l'appareil photo
     * (EXTRA_DURATION_LIMIT). Nulle si elle est illisible, jamais 0.
     */
    private fun dureeVideo(chemin: String?): Long? {
        if (chemin == null || !File(chemin).exists()) return null
        val lecteur = MediaMetadataRetriever()
        return try {
            lecteur.setDataSource(chemin)
            lecteur.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?.takeIf { it > 0 }
        } catch (e: RuntimeException) {
            null
        } finally {
            try {
                lecteur.release()
            } catch (e: Exception) {
                // Déjà libéré.
            }
        }
    }

    /** Arrête le son et rend sa durée et la raison de sa fin ; nul si rien n'était en cours. */
    private fun arreterSon(): Map<String, Any?>? {
        val chemin = cheminSon ?: return null
        val r = enregistreur
        if (r != null) {
            dureeSon = SystemClock.elapsedRealtime() - debutSon
            try {
                r.stop()
            } catch (e: RuntimeException) {
                // Arrêté trop tôt : aucun son lisible n'a été écrit.
                File(chemin).delete()
                dureeSon = null
            }
            r.release()
            enregistreur = null
        }
        cheminSon = null
        val duree = dureeSon ?: return null
        if (!File(chemin).exists()) return null
        return mapOf("duree_ms" to duree, "fin" to finSon)
    }

    /**
     * Le sélecteur de documents du système, limité aux classeurs Excel (.xlsx,
     * .xls). application/octet-stream est admis parce qu'un fichier reçu par
     * une messagerie porte souvent ce type ; l'application vérifie ensuite
     * l'extension, et SIIPI reconnaît le format dans les octets.
     */
    private fun choisirClasseur(octetsMax: Long?, resultat: MethodChannel.Result) {
        if (resultatClasseur != null) {
            resultat.error("occupe", "Un choix de fichier est déjà ouvert", null)
            return
        }
        octetsMaxClasseur = octetsMax ?: octetsMaxClasseur
        val intention = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf(
                    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                    "application/vnd.ms-excel",
                    "application/octet-stream"
                )
            )
        resultatClasseur = resultat
        try {
            startActivityForResult(intention, demandeClasseur)
        } catch (e: android.content.ActivityNotFoundException) {
            resultatClasseur = null
            resultat.error("illisible", "Aucun sélecteur de documents sur ce téléphone", null)
        }
    }

    @Deprecated("Le sélecteur de documents passe par startActivityForResult, comme les greffons Flutter.")
    override fun onActivityResult(code: Int, issue: Int, donnees: Intent?) {
        if (code != demandeClasseur) {
            super.onActivityResult(code, issue, donnees)
            return
        }
        val resultat = resultatClasseur ?: return
        resultatClasseur = null
        val uri = donnees?.data
        if (issue != RESULT_OK || uri == null) {
            resultat.success(null)
            return
        }
        // La lecture hors du fil principal : un fichier dans le nuage peut être
        // téléchargé à ce moment par son fournisseur.
        val principal = Handler(Looper.getMainLooper())
        Thread {
            try {
                var nom = "formulaire"
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) nom = c.getString(0)
                }
                val octets = contentResolver.openInputStream(uri)?.use { flux ->
                    val tampon = java.io.ByteArrayOutputStream()
                    val morceau = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val lus = flux.read(morceau)
                        if (lus < 0) break
                        total += lus
                        // Au-delà du plafond, la lecture s'arrête : rien n'est gardé en mémoire.
                        if (total > octetsMaxClasseur) return@use null
                        tampon.write(morceau, 0, lus)
                    }
                    tampon.toByteArray()
                }
                principal.post {
                    if (octets == null) resultat.error("trop_gros", "Fichier au-delà du plafond", null)
                    else resultat.success(mapOf("nom" to nom, "octets" to octets))
                }
            } catch (e: Exception) {
                principal.post { resultat.error("illisible", e.message, null) }
            }
        }.start()
    }

    /** Android 13 et plus : la notification permanente demande une autorisation. */
    private fun demanderNotifications(resultat: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") == PackageManager.PERMISSION_GRANTED
        ) {
            resultat.success("accordee")
            return
        }
        resultatNotifications?.success("refusee")
        resultatNotifications = resultat
        requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), demandeNotifications)
    }

    /** Le niveau, nul s'il est illisible (jamais 0 à sa place), et la charge. */
    private fun niveauBatterie(): Map<String, Any?> {
        val batterie = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val niveau = batterie.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        return mapOf(
            "niveau" to if (niveau in 0..100) niveau else null,
            "en_charge" to batterie.isCharging
        )
    }

    private fun connectivite() = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    private fun localisation() = getSystemService(Context.LOCATION_SERVICE) as LocationManager

    private fun etatReseau(): Map<String, Boolean> {
        val gestionnaire = connectivite()
        val capacites = gestionnaire.activeNetwork?.let { gestionnaire.getNetworkCapabilities(it) }
        val connecte = capacites?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true &&
            capacites.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        val wifi = capacites?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true ||
            capacites?.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) == true
        return mapOf("connecte" to connecte, "wifi" to (connecte && wifi))
    }

    private fun positionAutorisee() =
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    private fun demanderAutorisation(resultat: MethodChannel.Result) {
        if (positionAutorisee()) {
            resultat.success(if (localisationActive()) "accordee" else "desactivee")
            return
        }
        resultatAutorisation?.success("refusee")
        resultatAutorisation = resultat
        requestPermissions(
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
            demandePosition
        )
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, resultats: IntArray) {
        super.onRequestPermissionsResult(code, permissions, resultats)
        if (code == demandeMicro) {
            val accordee = resultats.isNotEmpty() && resultats[0] == PackageManager.PERMISSION_GRANTED
            resultatMicro?.success(if (accordee) "accordee" else "refusee")
            resultatMicro = null
            return
        }
        if (code == demandeNotifications) {
            val accordee = resultats.isNotEmpty() && resultats[0] == PackageManager.PERMISSION_GRANTED
            resultatNotifications?.success(if (accordee) "accordee" else "refusee")
            resultatNotifications = null
            return
        }
        if (code != demandePosition) return
        val accordee = positionAutorisee()
        resultatAutorisation?.success(
            when {
                !accordee -> "refusee"
                localisationActive() -> "accordee"
                else -> "desactivee"
            }
        )
        resultatAutorisation = null
    }

    private fun localisationActive(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            localisation().isLocationEnabled
        } else {
            localisation().isProviderEnabled(LocationManager.GPS_PROVIDER)
        }

    private fun dernierePosition(): Location? {
        if (!positionAutorisee()) return null
        return try {
            localisation().getLastKnownLocation(LocationManager.GPS_PROVIDER)
        } catch (e: SecurityException) {
            null
        }
    }

    /** Une mesure absente reste absente : jamais 0 à sa place (règle d'or 1.1). */
    private fun enCarte(l: Location): Map<String, Any?> = mapOf(
        "latitude" to l.latitude,
        "longitude" to l.longitude,
        "altitude" to if (l.hasAltitude()) l.altitude else null,
        "precision" to if (l.hasAccuracy()) l.accuracy.toDouble() else null,
        "vitesse" to if (l.hasSpeed()) l.speed.toDouble() else null,
        "cap" to if (l.hasBearing()) l.bearing.toDouble() else null,
        "horodatage" to l.time
    )
}
