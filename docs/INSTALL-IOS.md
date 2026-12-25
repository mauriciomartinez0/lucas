# Instalar Lucas en el iPhone (desde Linux)

La app se compila en GitHub Actions (macOS + Xcode) y se instala desde Linux con
[xtool](https://github.com/xtool-org/xtool), que la firma con tu cuenta gratuita de Apple (ver ADR-0002).

## Requisitos

- `gh` autenticado y `xtool` con sesión iniciada (`xtool auth`).
- **xtool 2.0.0-beta.2 o superior.** La 1.24.0 quita el App Group en cuentas gratuitas
  (lo marca como capacidad de pago) y el widget no ve los datos. La beta está en
  `~/.local/share/xtool-beta/xtool`.
- iPhone conectado por USB, desbloqueado y con "Confiar en este computador" aceptado.
- Modo de desarrollador activado en el iPhone (Ajustes → Privacidad y seguridad → Modo de desarrollador).

## 1. Descargar el IPA del último build verde

```bash
cd ~/projects/Pulso
gh run list --workflow ios.yml --branch main --event push --status success -L 1   # anota el ID
rm -f Pulso.ipa
gh run download <ID> -n Pulso-ipa      # deja Pulso.ipa en la carpeta actual
```

El archivo y los identificadores conservan el nombre interno "Pulso". No quites `--event push`: el repositorio es público
y un pull request de otra persona también genera un IPA. Para probar otra rama tuya, lanza el build con
`gh workflow run ios.yml --ref <rama>` y búscalo con `--branch <rama> --event workflow_dispatch`.

## 2. Instalar

```bash
~/.local/share/xtool-beta/xtool install --usb Pulso.ipa
```

xtool cambia los identificadores a `XTL-<id>.com.mauromm.pulso` (y el App Group a
`group.XTL-<id>.com.mauromm.pulso`); la app lo deriva sola en tiempo de ejecución (ADR-0005).
Con la cuenta gratuita la instalación vence a los **7 días**: repite el `xtool install` para renovarla.

Si la primera instalación falla con *"An Application Group with Identifier ... is not available"*,
vuelve a ejecutarla: la app y el widget crean el grupo a la vez y la segunda petición choca.

## 3. Confiar en el perfil de desarrollador

La primera vez iOS no deja abrir la app:
Ajustes → General → VPN y gestión de dispositivos → (tu Apple ID) → **Confiar**.

## 4. Comprobar la instalación

1. Registra un gasto con **+**.
2. Añade el widget **Lucas → Presupuesto del mes** a la pantalla de inicio. Debe mostrar lo mismo que la app para la
   lista Personal. Si dice "Abre Lucas para ver tus datos" aunque ya la abriste, el App Group no quedó en la firma: revisa la versión de xtool.
3. Toca el micrófono y acepta los permisos de **micrófono** y **reconocimiento de voz**. Se reconoce en el iPhone: si
   falta el idioma, actívalo en Ajustes → General → Teclado → Dictado.

Al actualizar desde una versión con Gmail o Atajos, tus movimientos se conservan. Borra en Atajos las automatizaciones que
usaban Pulso (el nombre anterior) y quita el acceso de Google en <https://myaccount.google.com/permissions>.

## Capturas de cada pantalla

El mismo build de CI deja un artefacto con todas las pantallas en claro, oscuro y texto grande:

```bash
gh run download <ID> -n screenshots -D capturas
```

## Problemas comunes

- **Límite de apps**: la cuenta gratuita permite 3 App IDs activos; Pulso usa 2 (app + widget).
