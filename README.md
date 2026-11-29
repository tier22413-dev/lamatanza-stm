# LA MATANZA // dev h4h4hh4h4hh4 — Sweep The Moon (Universal · Fast Edition)

Script dedicado para **Sweep The Moon** (`PlaceId 109576450376407`, Roblox) con compatibilidad universal (Potassium, Wave, Solara, Xeno, Delta, móvil/táctil y ejecutores básicos) manteniendo el diseño GameSense/Skeet (`#141414` / `#0F0F0F`, acento lima `#7BC215`, barra arcoíris superior) de **LA MATANZA // dev h4h4hh4h4hh4**.

## Compatibilidad universal automática

- **Contenedor UI (`mountGui`)**: `gethui()` -> `CoreGui` -> `PlayerGui` (si falta permiso en `CoreGui`, cae limpio a `PlayerGui`).
- **Renderizado ESP (3 niveles)**: `DrawingImmediate.GetPaint` (Potassium) -> `Drawing.new` -> `BillboardGui` universal.
- **PC y Móvil**: ventana adaptable al tamaño de pantalla, arrastre con mouse o toque táctil y píldora flotante **`[LM] MENU`** para abrir/cerrar sin teclado (además de `RightShift`).
- **Interacciones**: usa `firetouchinterest` / `fireproximityprompt` / `firesignal` / `getconnections` cuando están disponibles y cae automáticamente a colisión física, `InputHoldBegin`/`InputHoldEnd` y `VirtualInputManager` en ejecutores limitados.

## Uso rápido en Potassium (Editor)

Pegá directo este comando en el editor de Potassium y ejecutá (**Execute**):

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/tier22413-dev/lamatanza-stm/main/LaMatanza_SweepTheMoon.lua"))()
```

### Para inspección en vivo (`probe.lua`)
Si querés capturar la estructura exacta en vivo dentro de *Sweep The Moon*:
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/tier22413-dev/lamatanza-stm/main/deploy/probe.lua"))()
```

Abrí/ocultá el menú con **`RightShift`** o tocando la píldora **`[LM] MENU`**.

## Tabs principales

- **FARM**:
  - `Auto Sweep (Version Fast)`: modos `Fast Teleport`, `Smooth Tween` y `Radius Aura`.
  - `Quadrant First`: limpia cuadrantes completos en secuencia para maximizar **Tile Bonus**.
  - `Auto Deposit When Full`: vuelve a tu última posición automáticamente después de descargar.
  - `Auto Empty Docks & Drones`: recolecta estaciones de robots/drones/colmenas.
- **UPGRADES**:
  - `Free Upgrades First` + prioridad (`Balanced`, `Income First`, `Sweep Speed`, `Capacity First`) + `Cash Reserve ($)`.
  - Lobby: `Auto Roll Class` (`Moon Marshal` / `Chief Engineer`) respetando `Shard Reserve`.
- **VISUALS**:
  - `DrawingImmediate` ESP para tiles objetivo, depósito, docks y objetos especiales + Watermark con FPS, tasa/min y ETA.
- **PLAYER**:
  - `WalkSpeed` / `JumpPower`, `Vehicle / Rover Boost`, `Fly`, `Noclip`, `Anti-AFK`, teleports instantáneos y botones para abrir menús detectados del juego.
- **SCANNER**:
  - Escaneo de mundo y remotos + **Safe Remote Spy & Learner**: si querés capturar un remoto exacto del juego (limpiar/depositar/mejorar), activá `Enable Remote Spy Hook`, hacé la acción 1 vez manualmente y hacé clic en la llamada capturada para enseñársela al script.
- **CONFIG**:
  - Guardar/cargar perfil JSON en workspace de Potassium (`lamatanza_stm/cfg_default.json`), hotkey y `UNLOAD SCRIPT COMPLETELY`.

## Compilación y test local

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```
