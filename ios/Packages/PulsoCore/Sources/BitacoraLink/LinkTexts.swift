import Foundation

public enum LinkTexts {
    /// The connection in one line.
    public static func status(_ status: LinkService.Status, lastSyncAt: Date?, now: Date = .now) -> String {
        switch status {
        case .signedOut: "Comparte tus movimientos con Bitácora"
        case .unconfirmed: "Falta confirmar la conexión"
        case .expired: "Entra de nuevo para seguir sincronizando"
        case .syncing: "Sincronizando…"
        case .offline: "Sin conexión. Se sincroniza al volver"
        case .failed: "Guardado aquí. Se intenta de nuevo en un rato"
        case .wrongDate: "Revisa la fecha y la hora del iPhone para poder sincronizar"
        case .idle: lastSyncAt.map { "Sincronizado \(ago($0, now: now))" } ?? "Conectado"
        }
    }

    public static func ago(_ date: Date, now: Date = .now) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
        if minutes < 1 { return "hace un momento" }
        if minutes < 60 { return "hace \(minutes) min" }
        if minutes < 24 * 60 { return "hace \(minutes / 60) h" }
        let days = minutes / (24 * 60)
        return days == 1 ? "ayer" : "hace \(days) días"
    }

    /// What to tell the user when signing in or reviewing fails.
    public static func error(_ error: any Error) -> String {
        switch (error as? LinkError)?.code {
        case "invalid_credentials": "El correo o la contraseña no coinciden."
        case "too_many_attempts", "rate_limited": "Hubo muchos intentos seguidos. Espera unos minutos y vuelve a probar."
        case "invalid_email", "validation_error": "Ese correo no parece válido. Revísalo."
        case "network": "No hay conexión con el servidor. Lucas sigue funcionando; inténtalo más tarde."
        default: "Algo no salió bien. Inténtalo de nuevo en un rato. Tus datos siguen aquí."
        }
    }
}
