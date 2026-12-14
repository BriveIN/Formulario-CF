/**
 * Lógica pura del formulario de encuesta (sin DOM ni Apex), para que se pueda probar y leer aparte.
 *
 * Una "pregunta" tiene la forma de `EncuestaDto.Pregunta` (ver EncuestaDto.cls):
 *   { codigo, texto, tipoRespuesta, obligatoria, soloLectura, dependeDe, dependeValor,
 *     opciones, escalaMin, escalaMax, valorInicial }
 * Las "respuestas" son un objeto { [codigo]: valor }, donde valor es texto, número o,
 * en opción múltiple, un arreglo de textos.
 *
 * IMPORTANTE: estas reglas son un espejo de las de `EncuestaService.cls`. El servidor es la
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

/** Título que acompaña a "Mes N" en el encabezado (como en los dashboards actuales). */
const SUBTITULO_POR_TIPO = {
    'Mes 3': 'Cumplimiento de objetivos',
    'Mes 6': 'Otras necesidades'
};

const CORREO_VALIDO = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * Separa "Mes 3" en { mes: 'Mes 3', subtitulo: 'Cumplimiento de objetivos' } para el encabezado.
 * Sin mayúsculas sostenidas: la guía de marca de Brivé pide altas y bajas normales.
 */
export function tituloDe(tipo) {
    return { mes: tipo || '', subtitulo: SUBTITULO_POR_TIPO[tipo] || '' };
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
