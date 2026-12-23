# Claude Switch

Mini app para macOS que cambia con un clic la cuenta de Claude en:

- la **app de escritorio de Claude**,
- la extensión **Claude Code en Cursor**,
- la extensión **Claude Code en VSCode** (y el comando `claude` en la terminal).

Tenés un botón por cuenta, con su título y su logo. Al tocarlo elegís dónde activarla: **App**, **Cursor**, **VSCode** o **Todos**. La ventana queda abierta y muestra en qué apps está activa cada cuenta.

## Requisitos

- macOS 14 o posterior
- Herramientas de línea de comandos de Xcode, para compilar: `xcode-select --install`
- `jq` y `sqlite3`, que vienen con macOS

## Instalación

```bash
git clone https://github.com/FranReinaldi/claude-switch.git
```

```bash
cd claude-switch && ./install.sh
```

El instalador:

1. copia la herramienta de línea de comandos a `~/.claude-accounts/bin/claude-switch`,
2. compila la app y la instala en `~/Applications/Claude Switch.app`.

Abrila desde Spotlight («Claude Switch»).

### Cursor y VSCode con cuentas distintas

Por defecto, las dos extensiones usan la misma configuración de Claude Code (`~/.claude`), así que comparten la cuenta. Para que Cursor tenga la suya, agregá esto a los ajustes de Cursor (`Cmd+Shift+P` › *Preferences: Open User Settings (JSON)*):

```json
"claudeCode.environmentVariables": [
  { "name": "CLAUDE_CONFIG_DIR", "value": "/Users/TU_USUARIO/.claude-personal" }
]
```

Si usás otra carpeta, avisale a Claude Switch creando `~/.claude-accounts/config` con:

```bash
CLAUDE_SWITCH_CURSOR_DIR="$HOME/.mi-carpeta-de-cursor"
```

## Uso

### Primera vez: cargar tus cuentas

1. Tocá **Agregar cuenta**, escribí el email de la cuenta de Claude y, si querés, un título y un logo. Si no ponés título, se llama «Perfil 1», «Perfil 2», etc.
2. Si esa cuenta ya tiene la sesión iniciada en alguna app, guardala: clic derecho en el botón › *Guardar sesión actual de App/Cursor/VSCode como esta cuenta*.
3. Para una app donde esa cuenta todavía no está guardada (la marca muestra **+**), tocá el botón y elegí la app. Claude Switch cierra la sesión de esa app **sin invalidarla**, así que la cuenta anterior queda guardada. Iniciá sesión con la cuenta nueva y tocá **«Ya inicié sesión → guardar»**.

> No uses `/logout` para cambiar de cuenta: puede invalidar la sesión guardada. Usá siempre el botón de la cuenta.

### Cambiar de cuenta

Tocá el botón de la cuenta y elegí **App**, **Cursor**, **VSCode** o **Todos**.

- **Cursor / VSCode:** después de cambiar, recargá la ventana del editor (`Cmd+Shift+P` › *Developer: Reload Window*).
- **App de Claude:** se cierra y se vuelve a abrir sola con la otra cuenta. Las conversaciones abiertas en la app se cortan.

Las marcas de cada botón indican el estado de cada app:

| Marca | Significado |
|---|---|
| ✓ verde | la cuenta está activa en esa app |
| ○ | la cuenta está guardada para esa app |
| + | la cuenta todavía no está guardada para esa app |

### Personalizar

- **Lápiz** (o clic derecho › *Editar título y logo…*): cambia el título y el logo. Sin logo, se muestra un ícono genérico de persona.
- **Ícono de la app:** poné una imagen cuadrada en `~/.claude-accounts/app-icon.png` y volvé a correr `./build.sh`.
- Clic derecho › **Quitar cuenta…**: la saca de la lista. Sus sesiones guardadas se conservan, así que si la volvés a agregar con el mismo email, siguen ahí.

### Desde la terminal

```bash
~/.claude-accounts/bin/claude-switch status
```

```text
claude-switch status [--json]
claude-switch list
claude-switch save  cursor|vscode|desktop [email]   # guarda la sesión actual
claude-switch use   cursor|vscode|desktop <email>   # cambia a una cuenta guardada
claude-switch new   cursor|vscode|desktop           # deja la app sin sesión para entrar con otra cuenta
```

## Cómo funciona

Claude Switch no inicia sesión por vos ni toca tus contraseñas. Lo único que hace es **guardar y restaurar la sesión que cada app ya tiene en tu Mac**:

| App | Qué se guarda | Dónde |
|---|---|---|
| Cursor / VSCode | el token de Claude Code del Llavero (Keychain) y la cuenta en `.claude.json` | token en el Llavero (`claude-switch`, `claude-switch-vscode`); datos en `~/.claude-accounts/<email>/` |
| App de Claude | las cookies de sesión y los datos de cuenta de `config.json` (ya vienen cifrados por la app) | `~/.claude-accounts/<email>/desktop/` (permisos `700`) |

Antes de cada cambio guarda la sesión que estabas usando, así se conservan los tokens que la app haya renovado mientras tanto.

Las sesiones guardadas solo sirven en tu Mac: las cookies de la app de Claude están cifradas con una clave de tu Llavero. Aun así, **no compartas la carpeta `~/.claude-accounts`**.

## Archivos

| Archivo | Para qué |
|---|---|
| `claude-switch` | script en bash que hace todos los cambios |
| `main.swift` | app en SwiftUI (la ventana con los botones) |
| `build.sh` | compila e instala la app |
| `install.sh` | instalación completa |
| `accounts.example.json` | ejemplo de `~/.claude-accounts/accounts.json` |

## Desinstalar

```bash
rm -rf ~/Applications/"Claude Switch.app" ~/.claude-accounts
```

Esto borra también las sesiones guardadas, y no se puede deshacer. Las entradas `claude-switch*` del Llavero se pueden borrar desde *Acceso a Llaveros*.

## Aviso

Es un proyecto personal, sin relación con Anthropic. Depende de cómo guardan hoy la sesión la app de Claude y la extensión Claude Code; si cambian eso en una actualización, puede dejar de funcionar.
