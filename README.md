<p align="center">
  <img src="Assets/AppIcon.png" width="128" alt="Nubara Teleprompter">
</p>

<h1 align="center">Nubara Teleprompter</h1>

<p align="center">Teleprompter para macOS que sigue tu voz: el texto avanza solo mientras lees en voz alta.<br>
Una de las herramientas de <a href="https://rumbojobs.com">Rumbo</a>.</p>

## Qué hace

- **Sigue tu voz.** Escucha el micrófono, reconoce lo que dices y avanza palabra a palabra. Si una palabra se reconoce mal, la salta y se pone al día con la siguiente.
- **Texto pegado arriba**, cerca de la cámara, para que no se note que estás leyendo.
- **Feedback de pronunciación.** Las palabras que no se entendieron se marcan en rojo y las parecidas en naranja. Al terminar, la pantalla de **Resultados** muestra el porcentaje entendido y lo que se oyó en cada caso.
- **Práctica por palabra.** 🔊 reproduce la pronunciación correcta (velocidad de 0,5× a 1,5×) y 🎙 te escucha decirla y te califica.
- Modo espejo, tamaño de letra, idioma (español / inglés) y control manual con las flechas.

## Requisitos

- macOS 14 o superior
- Xcode o las Command Line Tools (`xcode-select --install`)
- Conexión a internet (el reconocimiento de voz usa los servidores de Apple)

## Compilar y abrir

```bash
./build.sh
open Teleprompter.app
```

La primera vez macOS pide permiso para el micrófono y el reconocimiento de voz.

## Atajos

| Tecla | Acción |
| --- | --- |
| ⌘↩ | Iniciar |
| ↑ / ↓ | Frase anterior / siguiente |
| ← / → | Palabra anterior / siguiente |
| Esc | Volver al editor |

Clic en una frase para saltar a ella.

## Estructura

| Archivo | Contenido |
| --- | --- |
| `Sources/Teleprompter/Script.swift` | Guion, seguimiento de la voz (`Follower`) y comparación de palabras |
| `Sources/Teleprompter/SpeechListener.swift` | Micrófono y reconocimiento de voz continuo |
| `Sources/Teleprompter/ContentView.swift` | Editor y pantalla del teleprompter |
| `Sources/Teleprompter/ResultsView.swift` | Resultados de pronunciación |
| `Sources/Teleprompter/Practice.swift` | Pronunciación con voz y práctica por palabra |
| `Assets/` | Ícono (SVG fuente, PNG e `.icns`) y script para regenerarlo |

Para regenerar el ícono después de editar `Assets/AppIcon.svg`:

```bash
swift Assets/make_icon.swift && iconutil -c icns Assets/AppIcon.iconset -o Assets/AppIcon.icns && rm -rf Assets/AppIcon.iconset
```

## Depuración

Cada sesión escribe lo que se oye y cómo avanza el texto en `~/Library/Logs/Teleprompter.log`. Una sesión grabada se puede reproducir con:

```bash
open Teleprompter.app --args --replay ~/Library/Logs/Teleprompter.log
```
