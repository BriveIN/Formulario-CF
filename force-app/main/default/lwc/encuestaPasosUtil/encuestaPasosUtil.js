/**
 * Lógica pura del rediseño de la encuesta por pantallas (sin DOM ni Apex), para poder probarla aparte.
 *
 * Una "pantalla" (ver preview/mocks/rediseno.js para un ejemplo completo) tiene la forma:
 *   { codigo, tipo, titulo, ayuda?, obligatoria?, comentario?,
 *     opciones?,            // OPCIONES (Sí / Parcialmente / No) y MULTIPLE (lista de temas)
 *     excluyente?,          // MULTIPLE: opción que se elige sola ("Aún no lo hemos definido")
 *     frases?, tituloFrases?, // frases que se ofrecen según la respuesta (ver `claveDeFrases`)
 *     inicial?, paso?,      // cuántas frases se ven al inicio y cuántas aparecen por cada una elegida
 *     extremos? }           // ESTRELLAS: textos bajo el primer y el último extremo
 *
 * La respuesta de cada pantalla es un objeto { valor, puntaje, frases, comentario } con solo lo que aplica a su tipo.
 *
 * ESCALA (la misma que el resto del proyecto, ver EncuestaService.cls):
 *   5 estrellas con medias estrellas = puntaje de 1 a 10 (cada media estrella vale 1 punto, cada estrella 2).
 *   Promotor 9-10 (4,5 a 5 estrellas) · pasivo 7-8 (3,5 a 4) · detractor 1-6 (hasta 3).
 *   Para las frases se usa un solo corte: de 8 en adelante (4 estrellas o más) se ofrecen frases positivas; de 7
 *   hacia abajo, frases de mejora (el mismo corte del glosario en analisis_encuestas).
 */

export const TIPO = {
    OPCIONES: 'OPCIONES',
    ESTRELLAS: 'ESTRELLAS',
    MULTIPLE: 'MULTIPLE',
    /** Aspectos (opción múltiple) y, de cada aspecto elegido, sus temas (hasta `maxTemas`). */
    TEMAS: 'TEMAS',
    /** Sección con varias preguntas de 0 a 10 (o Sí/No) en una misma pantalla. */
    DIMENSION: 'DIMENSION',
    /** Paso condicional: aspectos a mejorar de las secciones que quedaron por debajo del umbral. */
    MEJORA: 'MEJORA'
};

/** Una sección con promedio igual o menor a este valor (9.5 o menos) entra al paso de mejora (el servidor lo vuelve a decidir). */
export const UMBRAL_MEJORA = 9.5;

export const RANGO = {
    POSITIVO: 'POSITIVO',
    MEJORA: 'MEJORA'
};

export const PUNTAJE_MIN = 1;
export const PUNTAJE_MAX = 10;
export const NUM_ESTRELLAS = 5;
/** Desde este puntaje (4 estrellas) se muestran frases positivas; por debajo, de mejora. */
export const CORTE_POSITIVO = 8;
/** Largo máximo del comentario abierto (igual al de los campos de texto largo del proyecto). */
export const MAX_COMENTARIO = 3000;

// ---- Estrellas ----------------------------------------------------------------------

/** Rango de frases que corresponde a un puntaje (null si todavía no se ha calificado). */
export function rangoDe(puntaje) {
    if (!puntaje) {
        return null;
    }
    return puntaje >= CORTE_POSITIVO ? RANGO.POSITIVO : RANGO.MEJORA;
}

/** Cuánto está llena la estrella `posicion` (1 a 5) para un puntaje: 0, 0.5 o 1. */
export function llenadoDeEstrella(puntaje, posicion) {
    const llena = (puntaje - (posicion - 1) * 2) / 2;
    return Math.min(1, Math.max(0, llena));
}

/**
 * Puntaje que corresponde a una posición horizontal sobre la fila de estrellas.
 * @param {number} fraccion 0 (borde izquierdo) a 1 (borde derecho)
 */
export function puntajeDesdeFraccion(fraccion) {
    const puntaje = Math.ceil(fraccion * PUNTAJE_MAX);
    return Math.min(PUNTAJE_MAX, Math.max(PUNTAJE_MIN, puntaje));
}

/** "4,5 de 5" (coma decimal, como se escribe en español). */
export function textoEstrellas(puntaje) {
    if (!puntaje) {
        return '';
    }
    return `${String(puntaje / 2).replace('.', ',')} de ${NUM_ESTRELLAS}`;
}

// ---- Frases -------------------------------------------------------------------------

/**
 * Llave del grupo de frases que corresponde a la respuesta actual:
 *  - OPCIONES: la opción elegida ("Sí", "Parcialmente", "No")
 *  - ESTRELLAS: POSITIVO o MEJORA según el puntaje
 * Devuelve null mientras no haya respuesta.
 */
export function claveDeFrases(pantalla, respuesta) {
    if (pantalla.tipo === TIPO.OPCIONES) {
        return respuesta.valor || null;
    }
    if (pantalla.tipo === TIPO.ESTRELLAS) {
        return rangoDe(respuesta.puntaje);
    }
    return null;
}

/** Frases que se ofrecen para la respuesta actual (vacío si la pantalla no tiene o aún no hay respuesta). */
export function frasesDe(pantalla, respuesta) {
    const clave = claveDeFrases(pantalla, respuesta);
    return (clave && pantalla.frases && pantalla.frases[clave]) || [];
}

/**
 * Frases que se ven ahora. Empiezan `inicial` y aparecen `paso` más por cada una que el cliente elige, para que
 * al principio no haya un muro de opciones. Una frase elegida nunca se esconde, aunque se quite otra anterior.
 */
export function frasesVisibles(frases, elegidas, inicial = frases.length, paso = 0) {
    const porElegidas = inicial + paso * elegidas.length;
    const ultimaElegida = Math.max(-1, ...elegidas.map((f) => frases.indexOf(f)));
    return frases.slice(0, Math.min(frases.length, Math.max(porElegidas, ultimaElegida + 1)));
}

/** Agrega o quita `valor` de una lista, respetando la opción excluyente (se elige sola). */
export function alternar(lista, valor, excluyente) {
    if (lista.includes(valor)) {
        return lista.filter((v) => v !== valor);
    }
    if (valor === excluyente) {
        return [valor];
    }
    return [...lista.filter((v) => v !== excluyente), valor];
}

// ---- Respuestas ---------------------------------------------------------------------

/** Respuesta vacía de una pantalla. */
export function respuestaInicial(pantalla) {
    switch (pantalla.tipo) {
        case TIPO.OPCIONES:
            return { valor: '', frases: [], comentario: '' };
        case TIPO.ESTRELLAS:
            return { puntaje: 0, frases: [], comentario: '' };
        case TIPO.TEMAS:
            return { valores: [], temas: {}, comentario: '' };
        case TIPO.DIMENSION:
            return { respuestas: {}, comentario: '' };
        case TIPO.MEJORA:
            return { aspectos: {}, comentario: '' };
        default:
            return { valores: [], comentario: '' };
    }
}

/**
 * Aplica un cambio a la respuesta de una pantalla. Si el cambio mueve al cliente a otro grupo de frases
 * (de "Sí" a "No", o de 5 a 3 estrellas), las frases elegidas se descartan porque ya no se le están ofreciendo.
 */
export function aplicarCambio(pantalla, respuesta, cambio) {
    const nueva = { ...respuesta, ...cambio };
    if (claveDeFrases(pantalla, nueva) !== claveDeFrases(pantalla, respuesta)) {
        nueva.frases = [];
    }
    if (pantalla.tipo === TIPO.TEMAS) {
        nueva.temas = temasDeAspectosElegidos(nueva.temas, nueva.valores);
    }
    return nueva;
}

/** Temas elegidos que siguen colgando de un aspecto elegido (si se quita un aspecto, sus temas se descartan). */
export function temasDeAspectosElegidos(temas = {}, aspectos = []) {
    const vigentes = {};
    aspectos.forEach((aspecto) => {
        if (temas[aspecto] && temas[aspecto].length) {
            vigentes[aspecto] = temas[aspecto];
        }
    });
    return vigentes;
}

/** Mensaje de error de una pantalla ('' si está bien). Las frases y el comentario son siempre opcionales. */
export function validarPantalla(pantalla, respuesta) {
    if (!pantalla.obligatoria) {
        return '';
    }
    if (pantalla.tipo === TIPO.OPCIONES && !respuesta.valor) {
        return 'Elige una opción para continuar.';
    }
    if (pantalla.tipo === TIPO.ESTRELLAS && !respuesta.puntaje) {
        return 'Toca las estrellas para calificar.';
    }
    if ((pantalla.tipo === TIPO.MULTIPLE || pantalla.tipo === TIPO.TEMAS) && !respuesta.valores.length) {
        return 'Elige al menos una opción.';
    }
    if (pantalla.tipo === TIPO.DIMENSION) {
        const dadas = respuesta.respuestas || {};
        if ((pantalla.preguntas || []).some((q) => dadas[q.clave] === undefined || dadas[q.clave] === '')) {
            return 'Contesta todas las preguntas para continuar.';
        }
    }
    return '';
}

/**
 * Lo que se manda al servidor: un objeto plano por pantalla, sin textos vacíos.
 * (El servidor vuelve a validar todo; esto solo da forma al envío.)
 */
// ---- Secciones (DIMENSION) y paso de mejora (MEJORA) ----------------------------------

/** Promedio de las preguntas de 0 a 10 de una sección; null si falta alguna o no tiene preguntas de escala. */
export function promedioDeDimension(pantalla, respuesta) {
    const escala = (pantalla.preguntas || []).filter((q) => q.formato !== 'SINO');
    if (!escala.length) {
        return null;
    }
    const dadas = (respuesta && respuesta.respuestas) || {};
    const valores = escala.map((q) => dadas[q.clave]);
    if (valores.some((v) => typeof v !== 'number')) {
        return null;
    }
    return valores.reduce((suma, v) => suma + v, 0) / valores.length;
}

/**
 * Secciones que quedaron por debajo del umbral y piden mejora, en el orden de la configuración:
 * [{ dimension, nombre, aspectos, promedio }].
 */
export function seccionesAMejorar(pantallaMejora, pantallas, respuestas) {
    const umbral = typeof pantallaMejora.umbral === 'number' ? pantallaMejora.umbral : UMBRAL_MEJORA;
    return (pantallaMejora.secciones || [])
        .map((s) => {
            const dim = pantallas.find((p) => p.tipo === TIPO.DIMENSION && p.codigo === s.dimension);
            const promedio = dim ? promedioDeDimension(dim, respuestas[dim.codigo]) : null;
            return { dimension: s.dimension, nombre: s.nombre, aspectos: s.aspectos || [], promedio };
        })
        .filter((s) => s.promedio !== null && s.promedio <= umbral);
}

/** Pantallas que se muestran ahora: el paso de mejora solo aparece si alguna sección lo pide. */
export function pantallasVisibles(pantallas, respuestas) {
    return pantallas.filter((p) => p.tipo !== TIPO.MEJORA || seccionesAMejorar(p, pantallas, respuestas).length > 0);
}

/** Aspectos elegidos que siguen colgando de una sección que lo pide; si una sección deja de pedirlo, sus aspectos se descartan. */
export function aspectosVigentes(pantallaMejora, pantallas, respuestas) {
    const r = respuestas[pantallaMejora.codigo] || { aspectos: {} };
    const vigentes = {};
    seccionesAMejorar(pantallaMejora, pantallas, respuestas).forEach((s) => {
        const permitidos = new Set(s.aspectos);
        const elegidos = ((r.aspectos || {})[s.dimension] || []).filter((a) => permitidos.has(a));
        if (elegidos.length) {
            vigentes[s.dimension] = elegidos;
        }
    });
    return vigentes;
}

/** Respuestas con los aspectos de mejora ya podados; se llama tras cada cambio para que nada quede "atrapado". */
export function podarMejora(pantallas, respuestas) {
    let nuevas = respuestas;
    pantallas
        .filter((p) => p.tipo === TIPO.MEJORA)
        .forEach((p) => {
            const r = respuestas[p.codigo];
            if (!r) {
                return;
            }
            const vigentes = aspectosVigentes(p, pantallas, respuestas);
            if (JSON.stringify(vigentes) !== JSON.stringify(r.aspectos || {})) {
                nuevas = { ...nuevas, [p.codigo]: { ...r, aspectos: vigentes } };
            }
        });
    return nuevas;
}

export function armarEnvio(pantallas, respuestas) {
    const envio = {};
    pantallas.forEach((p) => {
        if (p.tipo === TIPO.MEJORA && !seccionesAMejorar(p, pantallas, respuestas).length) {
            return; // el paso de mejora no se mostró: no hay nada que mandar
        }
        const r = respuestas[p.codigo];
        const salida = {};
        if (p.tipo === TIPO.OPCIONES) {
            salida.valor = r.valor;
        } else if (p.tipo === TIPO.ESTRELLAS) {
            salida.puntaje = r.puntaje;
        } else if (p.tipo === TIPO.DIMENSION) {
            salida.respuestas = r.respuestas;
        } else if (p.tipo === TIPO.MEJORA) {
            salida.aspectos = aspectosVigentes(p, pantallas, respuestas);
        } else {
            salida.valores = r.valores;
            if (p.tipo === TIPO.TEMAS) {
                salida.temas = temasDeAspectosElegidos(r.temas, r.valores);
            }
        }
        if (r.frases && r.frases.length) {
            salida.frases = r.frases;
        }
        const comentario = (r.comentario || '').trim();
        if (comentario) {
            salida.comentario = comentario;
        }
        envio[p.codigo] = salida;
    });
    return envio;
}