package tn.org.fnct.siipi_terrain

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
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
 * éteint, viendra en F4 par un service déclaré.
 */
class MainActivity : FlutterActivity() {
    private val canalMethodes = "tn.org.fnct.siipi_terrain/appareil"
    private val canalReseau = "tn.org.fnct.siipi_terrain/reseau"
    private val canalPositions = "tn.org.fnct.siipi_terrain/positions"
    private val demandePosition = 4201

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
