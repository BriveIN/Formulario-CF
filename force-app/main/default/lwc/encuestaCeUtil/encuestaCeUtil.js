/**
 * Lógica pura del formulario de encuesta (sin DOM ni Apex), para que se pueda probar y leer aparte.
 *
 * Una "pregunta" tiene la forma de `EncuestaCEDto.Pregunta` (ver EncuestaCEDto.cls):
 *   { codigo, texto, tipoRespuesta, obligatoria, soloLectura, dependeDe, dependeValor,
 *     opciones, escalaMin, escalaMax, valorInicial }
 * Las "respuestas" son un objeto { [codigo]: valor }, donde valor es texto, número o,
 * en opción múltiple, un arreglo de textos.
 *
 * IMPORTANTE: estas reglas son un espejo de las de `EncuestaCEService.cls`. El servidor es la
 * autoridad; aquí solo se evita un viaje de ida y vuelta para errores evidentes.
 */

export const TIPO = {
    TEXTO: 'Texto',
    TEXTO_LARGO: 'Texto largo',
    CORREO: 'Correo',
    OPCION_UNICA: 'Opcion unica',
    OPCION_MULTIPLE: 'Opcion multiple',
    ESCALA: 'Escala'
};

export const ESTADO = {
    CARGANDO: 'CARGANDO',
    LISTA: 'LISTA',
    CONTESTADA: 'CONTESTADA',
    EXPIRADA: 'EXPIRADA',
    REEMPLAZADA: 'REEMPLAZADA',
    NO_ENCONTRADA: 'NO_ENCONTRADA',
    ERROR: 'ERROR',
    ENVIADA: 'ENVIADA'
};

/** Texto de introducción de las encuestas que lo llevan (Evaluatest IA no tiene). */
const INTRODUCCION_POR_TIPO = {
    'Capacitación Entorno+':
        'Gracias por confiar en nosotros para acompañarte en la mejora de los entornos laborales. Por favor compártenos cómo ha sido hasta este momento tu experiencia con el servicio que te brindamos de parte del Centro Especializado de Consultoría.',
    Proyecto:
        'Gracias por confiar en nosotros para acompañarte en tus procesos de Talento. Por favor compártenos cómo fue tu experiencia con el servicio que te brindamos.'
};

/**
 * Estatus de una encuesta, en el orden del ciclo de vida. El valor es el interno (el que guarda Salesforce) y la etiqueta
 * es como se muestra: "Contestada" se ve "Completada", "Expirada" se ve "Caducada" y "Sin respuesta" lleva la indicación
 * de dar seguimiento.
 */
export const ESTATUS = [
    { valor: 'Pendiente', etiqueta: 'Pendiente' },
    { valor: 'Enviada', etiqueta: 'Enviada' },
    { valor: 'Sin respuesta', etiqueta: 'Sin respuesta - hacer seguimiento' },
    { valor: 'Contestada', etiqueta: 'Completada' },
    { valor: 'Expirada', etiqueta: 'Caducada' },
    { valor: 'Reemplazada', etiqueta: 'Reemplazada' }
];

/** Etiqueta con la que se muestra un estatus ("Contestada" -> "Completada"). */
export function etiquetaEstatus(valor) {
    const estatus = ESTATUS.find((e) => e.valor === valor);
    return estatus ? estatus.etiqueta : valor || '';
}

/** Clases CSS de la insignia de un estatus: "Sin respuesta" -> "estatus estatus-sin-respuesta". */
export function claseEstatus(valor) {
    return `estatus estatus-${(valor || '').toLowerCase().replace(/\s+/g, '-')}`;
}

/** Área que envía la encuesta: va de subtítulo en el encabezado. */
const AREA = 'Centro de Especialidad';

const CORREO_VALIDO = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * Arma el encabezado: { etiqueta: 'Capacitación', subtitulo: 'Centro de Especialidad' }.
 * Sin mayúsculas sostenidas: la guía de marca de Brivé pide altas y bajas normales.
 */
export function tituloDe(tipo) {
    return { etiqueta: tipo || '', subtitulo: tipo ? AREA : '' };
}

/** Texto de introducción del tipo de encuesta, o '' si no lleva. */
export function introduccionDe(tipo) {
    return INTRODUCCION_POR_TIPO[tipo] || '';
}

/** Respuestas iniciales: lo precargado por el servidor (empresa, correo, consultor...). */
export function respuestasIniciales(preguntas) {
    const respuestas = {};
    preguntas.forEach((p) => {
        if (p.valorInicial === null || p.valorInicial === undefined || p.valorInicial === '') {
            respuestas[p.codigo] = p.tipoRespuesta === TIPO.OPCION_MULTIPLE ? [] : '';
        } else {
            respuestas[p.codigo] =
                p.tipoRespuesta === TIPO.OPCION_MULTIPLE ? p.valorInicial.split(';') : p.valorInicial;
        }
    });
    return respuestas;
}

/** Texto comparable de una respuesta (las listas se unen con ';', igual que en Salesforce). */
export function comoTexto(valor) {
    if (Array.isArray(valor)) {
        return valor.join(';');
    }
    return valor === null || valor === undefined ? '' : String(valor);
}

/**
 * Códigos de las preguntas visibles. Una pregunta con dependencia solo se ve si la pregunta
 * de la que depende es visible y su respuesta es exactamente `dependeValor`.
 * Recorre en el orden recibido (el servidor ya las ordena y la dependencia siempre apunta atrás).
 */
export function codigosVisibles(preguntas, respuestas) {
    const visibles = new Set();
    preguntas.forEach((p) => {
        if (!p.dependeDe) {
            visibles.add(p.codigo);
        } else if (visibles.has(p.dependeDe) && comoTexto(respuestas[p.dependeDe]) === p.dependeValor) {
            visibles.add(p.codigo);
        }
    });
    return visibles;
}

/**
 * Valida las preguntas visibles y editables.
 * @returns {Object} { [codigo]: mensaje } (vacío si todo está bien)
 */
export function validar(preguntas, respuestas) {
    const errores = {};
    const visibles = codigosVisibles(preguntas, respuestas);
    preguntas.forEach((p) => {
        if (!visibles.has(p.codigo) || p.soloLectura) {
            return;
        }
        const texto = comoTexto(respuestas[p.codigo]).trim();
        if (!texto) {
            if (p.obligatoria) {
                errores[p.codigo] = 'Esta pregunta es obligatoria.';
            }
            return;
        }
        if (p.tipoRespuesta === TIPO.CORREO && !CORREO_VALIDO.test(texto)) {
            errores[p.codigo] = 'Escribe un correo electrónico válido.';
        }
    });
    return errores;
}

/**
 * Arma lo que se manda a Apex: solo preguntas visibles y editables, con las listas intactas
 * y la escala como número. El servidor vuelve a filtrar y validar.
 */
export function armarEnvio(preguntas, respuestas) {
    const visibles = codigosVisibles(preguntas, respuestas);
    const envio = {};
    preguntas.forEach((p) => {
        if (!visibles.has(p.codigo) || p.soloLectura) {
            return;
        }
        const valor = respuestas[p.codigo];
        envio[p.codigo] = p.tipoRespuesta === TIPO.ESCALA && valor !== '' ? Number(valor) : valor;
    });
    return envio;
}

/** Satisfacción con un decimal ("9.0") o raya si no hay (el 0 sí es un valor). */
export function textoSatisfaccion(valor) {
    return valor === null || valor === undefined ? '—' : Number(valor).toFixed(1);
}

/**
 * Nivel para colorear: bueno desde 8, regular desde 6, bajo debajo de 6; sin dato no lleva color.
 * Siempre va acompañado del número, nunca solo color.
 */
export function nivelSatisfaccion(valor) {
    if (valor === null || valor === undefined) {
        return 'sin-dato';
    }
    if (valor >= 8) {
        return 'bueno';
    }
    return valor >= 6 ? 'regular' : 'bajo';
}

/**
 * Resumen de un conjunto de encuestas (filas de `EncuestaCEPanelController`). Es la ÚNICA regla de las cifras: la usan los
 * grupos del panel de detalles y el bloque de la cuenta, para que nunca se descuadren.
 *  - total: todas las filas recibidas.
 *  - contestadas: las de estatus "Contestada".
 *  - promedio: media de la satisfacción de las contestadas que tienen calificación (null si ninguna).
 */
export function resumenDe(filas) {
    const contestadas = filas.filter((f) => f.estatus === 'Contestada');
    const valores = contestadas.filter((f) => f.satisfaccion !== null && f.satisfaccion !== undefined).map((f) => f.satisfaccion);
    const promedio = valores.length ? valores.reduce((a, b) => a + b, 0) / valores.length : null;
    return {
        total: filas.length,
        contestadas: contestadas.length,
        sinContestar: filas.length - contestadas.length,
        promedio,
        promedioTexto: textoSatisfaccion(promedio),
        nivel: nivelSatisfaccion(promedio)
    };
}

/**
 * Resumen por tipo de encuesta (Capacitación Entorno+, Evaluatest IA, Evou, Proyecto...), con la misma regla de `resumenDe`.
 * Los tipos con más encuestas van primero; a igualdad, por nombre.
 */
export function resumenPorTipo(filas) {
    const porTipo = new Map();
    filas.forEach((f) => {
        const tipo = f.tipo || 'Sin tipo';
        if (!porTipo.has(tipo)) {
            porTipo.set(tipo, []);
        }
        porTipo.get(tipo).push(f);
    });
    return [...porTipo.entries()]
        .map(([tipo, items]) => ({ tipo, ...resumenDe(items) }))
        .sort((a, b) => b.total - a.total || a.tipo.localeCompare(b.tipo, 'es'));
}
