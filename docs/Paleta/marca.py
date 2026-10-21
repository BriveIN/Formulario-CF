#!/usr/bin/env python3
"""
marca.py
========
Identidad visual de Brivé para reportes y graficas (una sola fuente de
verdad). Sale de la guia de marca Pantone/PANTONE 1.pdf ("One pager Brand
Guide"):

    PANTONE 431 C   #5b6670   gris Brivé: logo, titulos, texto secundario
    PANTONE 2290 C  #B2C433   lima: acento (linea del encabezado, barra)
    Negro           #000000
    PANTONE 279 C   #3a8dde   azul de éva (familia Atraccion y Seleccion)
    PANTONE 286 C   #0033a1   azul corporativo (evaluatest / Atraccion)

Tipografia: Circular Std (Black / Medium / Book). Si no esta instalada se
usa Avenir Next, geometrica y de sistema en macOS.

Reglas de la guia que aplican a los reportes:
  - Nada de MAYUSCULAS sostenidas: altas, bajas y puntuacion correctas.
  - Buscar contraste: sobre lima va texto oscuro, sobre gris va blanco.

Los tonos *_OSCURO / *_CLARO / *_FONDO NO son de la guia: son variaciones
de los colores oficiales para jerarquia (p. ej. texto lima legible sobre
blanco, que con el lima puro no tiene contraste).

Uso:
    import marca
    marca.estilo_graficas()            # rcParams de matplotlib
    marca.LIMA, marca.tono_texto(c)
    marca.logo_b64("brive")            # PNG en base64, para el HTML

Logos en src/marca/ (recortados del PDF).
"""

import base64
import os

# ---- colores oficiales -----------------------------------------------------
GRIS = "#5b6670"        # PANTONE 431 C
LIMA = "#B2C433"        # PANTONE 2290 C
NEGRO = "#000000"
AZUL_EVA = "#3a8dde"    # PANTONE 279 C (éva)
AZUL_BRIVE = "#0033a1"  # PANTONE 286 C

# ---- variaciones (no oficiales) para jerarquia y contraste -----------------
LIMA_OSCURO = "#7E8C1F"   # lima legible como texto sobre blanco
LIMA_FONDO = "#F4F7E1"    # fondo suave para notas
GRIS_CLARO = "#C3C8CD"    # series secundarias, reglas
GRIS_FONDO = "#F7F7F7"    # banda del encabezado (medido en la guia)
GRIS_TEXTO = "#2B2F33"    # cuerpo de texto
AZUL_EVA_CLARO = "#9CC6EF"

# ---- colores de ESTADO para las graficas (no son de la guia) ---------------
# Las graficas comunican estados, no marca: verde = bien, ambar = medio,
# rojo = mal, gris = neutro. El formato del reporte (encabezado, titulos,
# tablas) sigue con la paleta de la marca.
BIEN = "#2E9D5B"          # Eva resolvio, un asesor atendio
BIEN_TEXTO = "#1E7A44"    # verde legible como texto/linea sobre blanco
MEDIO = "#F0A202"         # pasa a soporte (transferencia en vivo)
MEDIO_CLARO = "#F8D27A"   # pasa a soporte (caso registrado)
MEDIO_TEXTO = "#A86B00"
MAL = "#D9463E"           # abandona, sin atender, caso abierto
MAL_CLARO = "#F2A49E"     # pide reformulación / otros
MAL_TEXTO = "#B3332C"
NEUTRO = "#8A939B"        # volumen, administrativo, referencias
NEUTRO_CLARO = "#C9CED3"

FUENTES = ["Circular Std", "CircularStd", "Avenir Next", "Avenir",
           "Helvetica Neue", "DejaVu Sans"]
FUENTES_CSS = ('"Circular Std", "CircularStd", "Avenir Next", Avenir, '
               '"Segoe UI", "Helvetica Neue", Arial, sans-serif')

CARPETA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "marca")


def tono_texto(c):
    """Color para TEXTO de una serie: los tonos claros no se leen sobre
    blanco, se cambian por su version oscura."""
    oscuro = {LIMA: LIMA_OSCURO, BIEN: BIEN_TEXTO, MEDIO: MEDIO_TEXTO,
              MEDIO_CLARO: MEDIO_TEXTO, MAL: MAL_TEXTO, MAL_CLARO: MAL_TEXTO}
    return {k.lower(): v for k, v in oscuro.items()}.get(str(c).lower(), c)


def texto_sobre(c):
    """Color de texto legible encima de un relleno c (regla de contraste)."""
    claros = {x.lower() for x in (LIMA, GRIS_CLARO, AZUL_EVA_CLARO,
              GRIS_FONDO, LIMA_FONDO, MEDIO, MEDIO_CLARO, MAL_CLARO,
              NEUTRO_CLARO)}
    return GRIS_TEXTO if str(c).lower()[:7] in claros else "white"


def estilo_graficas():
    """Aplica la marca a matplotlib: tipografia, grises de ejes y titulos."""
    import matplotlib
    from matplotlib import font_manager as fm
    disp = {f.name for f in fm.fontManager.ttflist}
    familia = [f for f in FUENTES if f in disp] or ["DejaVu Sans"]
    matplotlib.rcParams.update({
        "font.family": "sans-serif",
        "font.sans-serif": familia,
        "text.color": GRIS_TEXTO,
        "axes.titlecolor": GRIS,
        "axes.titleweight": "bold",
        "axes.labelcolor": GRIS,
        "axes.edgecolor": GRIS_CLARO,
        "xtick.color": GRIS,
        "ytick.color": GRIS,
        "grid.color": GRIS_CLARO,
        "legend.labelcolor": GRIS_TEXTO,
        "figure.facecolor": "white",
        "savefig.facecolor": "white",
    })
    return familia[0]


def logo_b64(nombre):
    """'brive' o 'eva' -> data URI del PNG, o '' si no esta."""
    ruta = os.path.join(CARPETA, f"logo_{nombre}.png")
    if not os.path.exists(ruta):
        return ""
    with open(ruta, "rb") as fh:
        return "data:image/png;base64," + base64.b64encode(fh.read()).decode()


if __name__ == "__main__":
    print("Fuente para gráficas:", estilo_graficas())
    for n in ("brive", "eva"):
        print(f"logo_{n}.png:", "ok" if logo_b64(n) else "FALTA")
