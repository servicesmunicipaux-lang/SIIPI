package tn.org.fnct.siipi_terrain

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream

/**
 * Le service de trace de SIIPI Terrain (F4.1) : un service de premier plan
 * déclaré (type « location »), avec sa notification permanente. Il continue
 * écran éteint et application en arrière-plan.
 *
 * Chaque mesure du récepteur GPS est écrite **tout de suite** dans le journal
 * de la collecte (`files/trace/<collecte>.jsonl`, une ligne JSON par mesure,
 * numérotée), puis passée à l'application si elle écoute. Si Android tue
 * l'application, le service continue d'écrire ; si Android tue le service, il
 * est relancé (START_STICKY) avec le réglage gardé. À sa réouverture,
 * l'application relit le journal et garde ce qu'elle n'avait pas (F4.9).
 *
 * Le journal porte aussi des lignes d'événement, sans numéro ni position :
 * la localisation coupée puis rétablie, l'écoute refusée par Android, le
 * téléphone mis en charge. Une panne du GPS n'est jamais tue : elle va au
 * journal, à l'application, et dans la notification.
 *
 * Le service ne connaît que la collecte : aucun compte, aucun nom
 * (DECISIONS_2026-11-12.md § 3, point ouvert 1). Il ne garde rien d'autre
 * que le journal, que l'application efface une fois la collecte terminée.
 *
 * Écrit pour SIIPI, sans paquet tiers ; le LocationManager d'Android évite
 * les services Google Play (REGISTRE_LICENCES.md § 7.2). Le comportement
 * d'OsmAnd a été étudié, son code n'a pas été repris (licence GPL).
 */
class ServiceTrace : Service(), LocationListener {

    companion object {
        const val DEMARRER = "tn.org.fnct.siipi_terrain.trace.DEMARRER"
        const val PAUSE = "tn.org.fnct.siipi_terrain.trace.PAUSE"
        const val REPRENDRE = "tn.org.fnct.siipi_terrain.trace.REPRENDRE"
        const val ARRETER = "tn.org.fnct.siipi_terrain.trace.ARRETER"

        private const val CANAL = "siipi_trace"
        private const val NOTIFICATION = 4202
        private const val PREFERENCES = "siipi_trace"

        /** L'écoute de l'application ; nulle quand elle n'écoute pas. */
        @Volatile
        var sortie: EventChannel.EventSink? = null

        /** La collecte tracée, et la pause : lues par le canal (« etatTrace »). */
        @Volatile
        var collecteActive: String? = null

        @Volatile
        var enPause: Boolean = false

        /** Faux : Android a refusé l'écoute du récepteur (lu par « etatTrace »). */
        @Volatile
        var ecouteActive: Boolean = true

        /** Faux : la localisation est désactivée (lu par « etatTrace »). */
        @Volatile
        var gpsActif: Boolean = true

        fun dossierJournal(contexte: Context): File = File(contexte.filesDir, "trace")
    }

    private var collecte: String? = null
    private var cadenceMs = 5000L
    private var distanceM = 0f
    private var titre = "SIIPI Terrain"
    private var texteEnCours = ""
    private var textePause = ""
    private var texteGpsCoupe = ""
    private var ecoute = false
    private val principal = Handler(Looper.getMainLooper())

    /** Le prochain numéro de mesure ; repris au démarrage (voir [numeroSuivant]). */
    private var prochainSeq = -1L
    private var seqDeCollecte: String? = null

    /** Le téléphone mis en charge pendant la tournée : la consommation de
     * batterie n'est alors plus mesurable (F4.10). */
    private val recepteurCharge = object : BroadcastReceiver() {
        override fun onReceive(contexte: Context, intention: Intent) {
            val c = collecte ?: return
            evenement(c, "charge")
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val filtre = IntentFilter(Intent.ACTION_POWER_CONNECTED)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(recepteurCharge, filtre, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(recepteurCharge, filtre)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
        when (intent?.action) {
            DEMARRER -> {
                val c = intent.getStringExtra("collecte") ?: return arreterTout()
                collecte = c
                cadenceMs = intent.getLongExtra("cadence_ms", 5000L)
                distanceM = intent.getFloatExtra("distance_m", 0f)
                titre = intent.getStringExtra("titre") ?: titre
                texteEnCours = intent.getStringExtra("texte_en_cours") ?: texteEnCours
                textePause = intent.getStringExtra("texte_pause") ?: textePause
                texteGpsCoupe = intent.getStringExtra("texte_gps_coupe") ?: texteGpsCoupe
                enPause = false
                prefs.edit()
                    .putString("collecte", c)
                    .putLong("cadence_ms", cadenceMs)
                    .putFloat("distance_m", distanceM)
                    .putString("titre", titre)
                    .putString("texte_en_cours", texteEnCours)
                    .putString("texte_pause", textePause)
                    .putString("texte_gps_coupe", texteGpsCoupe)
                    .putBoolean("en_pause", false)
                    .apply()
            }
            PAUSE -> {
                if (collecte == null) lireReglage(prefs)
                enPause = true
                prefs.edit().putBoolean("en_pause", true).apply()
            }
            REPRENDRE -> {
                if (collecte == null) lireReglage(prefs)
                enPause = false
                prefs.edit().putBoolean("en_pause", false).apply()
            }
            ARRETER -> return arreterTout()
            else -> {
                // Relancé par Android après l'avoir arrêté (START_STICKY) : le
                // réglage gardé dit quoi tracer. Sans réglage, rien à faire.
                if (!lireReglage(prefs)) return arreterTout()
            }
        }
        if (collecte == null) return arreterTout()
        collecteActive = collecte
        if (!passerAuPremierPlan()) {
            // Le journal dit pourquoi rien ne s'est mesuré.
            collecte?.let { evenement(it, "ecoute_impossible") }
            return arreterTout()
        }
        if (enPause) arreterEcoute() else demarrerEcoute()
        return START_STICKY
    }

    private fun lireReglage(prefs: android.content.SharedPreferences): Boolean {
        val c = prefs.getString("collecte", null) ?: return false
        collecte = c
        cadenceMs = prefs.getLong("cadence_ms", 5000L)
        distanceM = prefs.getFloat("distance_m", 0f)
        titre = prefs.getString("titre", titre) ?: titre
        texteEnCours = prefs.getString("texte_en_cours", texteEnCours) ?: texteEnCours
        textePause = prefs.getString("texte_pause", textePause) ?: textePause
        texteGpsCoupe = prefs.getString("texte_gps_coupe", texteGpsCoupe) ?: texteGpsCoupe
        enPause = prefs.getBoolean("en_pause", false)
        return true
    }

    /**
     * Android 14 refuse un service de localisation lancé depuis l'arrière-plan
     * (relance après un arrêt, écran éteint) : le service s'arrête alors, le
     * journal reste, et l'application le relance à sa réouverture.
     */
    private fun passerAuPremierPlan(): Boolean = try {
        val n = notification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIFICATION, n)
        }
        true
    } catch (e: Exception) {
        false
    }

    private fun texteNotification(): String = when {
        enPause -> textePause
        (!ecouteActive || !gpsActif) && texteGpsCoupe.isNotEmpty() -> texteGpsCoupe
        else -> texteEnCours
    }

    private fun notification(): Notification {
        val gestionnaire = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            gestionnaire.createNotificationChannel(
                NotificationChannel(CANAL, titre, NotificationManager.IMPORTANCE_LOW)
            )
        }
        val ouvrir = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val constructeur = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return constructeur
            .setContentTitle(titre)
            .setContentText(texteNotification())
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setContentIntent(ouvrir)
            .build()
    }

    /** La notification dit l'état présent (en cours, en pause, GPS coupé). */
    private fun rafraichirNotification() {
        if (collecte == null) return
        try {
            val gestionnaire = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            gestionnaire.notify(NOTIFICATION, notification())
        } catch (e: Exception) {
            // La notification peut être refusée (Android 13) : l'état reste
            // au journal et dans l'application.
        }
    }

    private fun localisation() = getSystemService(Context.LOCATION_SERVICE) as LocationManager

    private fun demarrerEcoute() {
        arreterEcoute()
        val c = collecte
        val etaitEnPanne = !ecouteActive || !gpsActif
        try {
            localisation().requestLocationUpdates(
                LocationManager.GPS_PROVIDER, cadenceMs, distanceM, this, Looper.getMainLooper()
            )
            ecoute = true
            ecouteActive = true
            gpsActif = localisation().isProviderEnabled(LocationManager.GPS_PROVIDER)
        } catch (e: SecurityException) {
            ecoute = false
            ecouteActive = false
        } catch (e: IllegalArgumentException) {
            ecoute = false
            ecouteActive = false
        }
        if (c != null) {
            when {
                !ecouteActive -> evenement(c, "ecoute_impossible")
                !gpsActif -> evenement(c, "gps_coupe")
                etaitEnPanne -> evenement(c, "gps_retabli")
            }
        }
        rafraichirNotification()
    }

    private fun arreterEcoute() {
        if (ecoute) localisation().removeUpdates(this)
        ecoute = false
    }

    private fun arreterTout(): Int {
        arreterEcoute()
        getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).edit()
            .remove("collecte").remove("en_pause").apply()
        collecteActive = null
        enPause = false
        collecte = null
        ecouteActive = true
        gpsActif = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
        return START_NOT_STICKY
    }

    /**
     * Le numéro de la mesure suivante. Il continue d'une reprise à l'autre :
     * il repère une mesure déjà gardée par l'application. Repris au premier
     * point après un démarrage comme le plus grand du compteur gardé et de la
     * dernière ligne lisible du journal, puis le compteur est écrit sur le
     * disque (`commit`, pas `apply`) **avant** la ligne du journal : un arrêt
     * brutal entre les deux ne fait jamais réémettre un numéro déjà donné,
     * dont la mesure serait ignorée comme un doublon.
     */
    private fun numeroSuivant(c: String): Long {
        val prefs = getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
        if (seqDeCollecte != c || prochainSeq < 0) {
            prochainSeq = maxOf(prefs.getLong("seq_$c", 0L), dernierSeqDuJournal(c)) + 1
            seqDeCollecte = c
        }
        val seq = prochainSeq
        prochainSeq += 1
        prefs.edit().putLong("seq_$c", seq).commit()
        return seq
    }

    private fun dernierSeqDuJournal(c: String): Long {
        var dernier = 0L
        try {
            val f = File(dossierJournal(this), "$c.jsonl")
            if (!f.exists()) return 0L
            f.forEachLine { ligne ->
                try {
                    val j = JSONObject(ligne)
                    if (j.has("seq")) dernier = maxOf(dernier, j.getLong("seq"))
                } catch (e: Exception) {
                    // Une ligne coupée par un arrêt brutal : ignorée.
                }
            }
        } catch (e: Exception) {
            // Journal illisible : le compteur gardé fait foi.
        }
        return dernier
    }

    override fun onLocationChanged(l: Location) {
        val c = collecte ?: return
        if (enPause) return
        val seq = numeroSuivant(c)
        val mesure = mapOf<String, Any?>(
            "collecte" to c,
            "seq" to seq,
            "latitude" to l.latitude,
            "longitude" to l.longitude,
            // Une mesure absente reste absente : jamais 0 à sa place.
            "altitude" to if (l.hasAltitude()) l.altitude else null,
            "precision" to if (l.hasAccuracy()) l.accuracy.toDouble() else null,
            "vitesse" to if (l.hasSpeed()) l.speed.toDouble() else null,
            "cap" to if (l.hasBearing()) l.bearing.toDouble() else null,
            "horodatage" to l.time
        )
        ecrire(c, mesure)
        principal.post { sortie?.success(mesure) }
    }

    /** Un événement, au journal puis à l'application si elle écoute. */
    private fun evenement(c: String, nature: String) {
        val e = mapOf<String, Any?>(
            "collecte" to c,
            "evenement" to nature,
            "horodatage" to System.currentTimeMillis()
        )
        ecrire(c, e)
        principal.post { sortie?.success(e) }
    }

    /** Une ligne, écrite et synchronisée sur le disque avant la suivante. */
    private fun ecrire(c: String, mesure: Map<String, Any?>) {
        try {
            val dossier = dossierJournal(this)
            dossier.mkdirs()
            val json = JSONObject()
            for ((cle, valeur) in mesure) json.put(cle, valeur ?: JSONObject.NULL)
            FileOutputStream(File(dossier, "$c.jsonl"), true).use { flux ->
                flux.write((json.toString() + "\n").toByteArray(Charsets.UTF_8))
                flux.fd.sync()
            }
        } catch (e: Exception) {
            // Le point passe encore à l'application si elle écoute.
        }
    }

    // Les anciennes versions d'Android appellent ces méthodes sans
    // implantation par défaut : elles sont écrites.
    @Deprecated("API Android")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    override fun onProviderEnabled(provider: String) {
        if (provider != LocationManager.GPS_PROVIDER || gpsActif) return
        gpsActif = true
        collecte?.let { evenement(it, "gps_retabli") }
        rafraichirNotification()
    }

    override fun onProviderDisabled(provider: String) {
        if (provider != LocationManager.GPS_PROVIDER || !gpsActif) return
        gpsActif = false
        collecte?.let { evenement(it, "gps_coupe") }
        rafraichirNotification()
    }

    override fun onDestroy() {
        arreterEcoute()
        try {
            unregisterReceiver(recepteurCharge)
        } catch (e: IllegalArgumentException) {
            // Jamais enregistré.
        }
        // Le réglage reste dans les préférences : relancé, le service reprend.
        collecteActive = null
        super.onDestroy()
    }
}
