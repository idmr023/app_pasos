package com.apppasos.app_pasos

import android.annotation.SuppressLint
import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Canal "app_pasos/raw_gps": fixes del chip GPS directo de LocationManager,
 * sin pasar por Google Fused Location.
 *
 * Probado en un Oppo (ColorOS 16) con WiFi apagado y datos móviles: el GPS
 * entregaba un fix cada 3 s, pero Fused decidía que el equipo estaba quieto
 * y no se los pasaba a la app durante minutos ("Sin señal GPS"). Este stream
 * se fusiona con el de geolocator en Dart, que sigue manteniendo el servicio
 * en primer plano.
 */
class RawGpsStreamHandler(private val context: Context) : EventChannel.StreamHandler {
    private var listener: LocationListener? = null

    @SuppressLint("MissingPermission")
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null || !lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
            events.error("GPS_UNAVAILABLE", "GPS provider no disponible", null)
            return
        }
        val l = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                events.success(toMap(location))
            }

            // Requeridos en API < 30 (sin implementación por defecto).
            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
        }
        try {
            lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, l, Looper.getMainLooper())
            listener = l
        } catch (e: SecurityException) {
            events.error("PERMISSION_DENIED", e.message, null)
        } catch (e: IllegalArgumentException) {
            events.error("GPS_UNAVAILABLE", e.message, null)
        }
    }

    override fun onCancel(arguments: Any?) = stop()

    private fun stop() {
        val l = listener ?: return
        listener = null
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        lm?.removeUpdates(l)
    }

    private fun toMap(loc: Location): Map<String, Any> {
        val m = hashMapOf<String, Any>(
            "latitude" to loc.latitude,
            "longitude" to loc.longitude,
            "timestamp" to loc.time,
            "accuracy" to (if (loc.hasAccuracy()) loc.accuracy.toDouble() else 0.0),
            "altitude" to (if (loc.hasAltitude()) loc.altitude else 0.0),
            "speed" to (if (loc.hasSpeed()) loc.speed.toDouble() else 0.0),
            "heading" to (if (loc.hasBearing()) loc.bearing.toDouble() else 0.0),
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            m["speedAccuracy"] = if (loc.hasSpeedAccuracy()) loc.speedAccuracyMetersPerSecond.toDouble() else 0.0
            m["headingAccuracy"] = if (loc.hasBearingAccuracy()) loc.bearingAccuracyDegrees.toDouble() else 0.0
            m["altitudeAccuracy"] = if (loc.hasVerticalAccuracy()) loc.verticalAccuracyMeters.toDouble() else 0.0
        }
        return m
    }
}
