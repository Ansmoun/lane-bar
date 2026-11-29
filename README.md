# lane-bar

Barra superior para [LaneTK](https://github.com/Ansmoun/LaneTK). Forma
parte del ecosistema del entorno [Lane](https://github.com/Ansmoun/Lane)
pero es autónoma.

Es un daemon permanente: arranca con la sesión y permanece vivo.
Recibe comandos por un socket UNIX (`$XDG_RUNTIME_DIR/lane-bar.sock`).
Se configura mediante un `layout.lua` externo que declara qué widgets
aparecen, en qué orden, con qué estilo de separador y qué geometría.

Incluye el **launcher de aplicaciones** embebido (heredado del
proyecto [lane-launcher](https://github.com/Ansmoun/lane-launcher),
hoy archivado): se abre con `lane-bar toggle-launcher`, sin spawn por
cada toggle.

## Requisitos

- LuaJIT
- LaneTK en `/opt/lanetk` o clonado en `~/proyectos/lanetk`
- Servidor X
- `xrandr` para detección de monitores
- `nc` (con soporte UNIX, ej. openbsd-netcat) para el CLI `bin/lane-bar`
- `bspc` (opcional, para el modo smart con bspwm)

## Instalación

```sh
git clone https://github.com/Ansmoun/lane-bar.git
cd lane-bar
sudo tools/install.sh
```

## Configuración

La barra lee `layout.lua` desde el directorio del proyecto. El archivo
declara los widgets en tres zonas (izquierda, centro, derecha), el
estilo de separador y la geometría base:

```lua
return {
    style  = "dock",
    gap    = 12,
    left   = { "prompt" },
    center = {},
    right  = {
        { toggle_group = "telemetry", default = "visible",
          widgets = { "net", "mem", "gpu", "cpu", "temp" } },
        "bright", "vol", "bat", "clock",
    },
}
```

Los estilos de separador disponibles son `arrow`, `dock`, `gap`,
`glyph`, `glyph_thick`, `island`, `minimal`, `none` y `underline`
(`src/bar/styles/`). Además hay temas completos de barra en `themes/`
(`dock`, `kde`, `win10`).

## Uso

Arrancar el daemon:

```sh
/opt/lane-bar/run /opt/lane-bar/lane-bar.lua
```

Control mediante el CLI `bin/lane-bar`:

```sh
/opt/lane-bar/bin/lane-bar toggle-launcher   # abrir/cerrar el launcher
/opt/lane-bar/bin/lane-bar show-launcher
/opt/lane-bar/bin/lane-bar hide-launcher
/opt/lane-bar/bin/lane-bar style dock        # cambiar estilo en caliente
/opt/lane-bar/bin/lane-bar reload            # releer layout.lua
/opt/lane-bar/bin/lane-bar dock-geo          # geometría actual
/opt/lane-bar/bin/lane-bar ping
/opt/lane-bar/bin/lane-bar quit
```

En una sesión de Lane, el launcher se lanza con el atajo
`super + d`, mapeado a `toggle-launcher`.

## Licencia

GPL-3.0. Ver [LICENSE](LICENSE).
