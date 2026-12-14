/**
 * Cálculo de métricas del dashboard sobre la lista plana que devuelve
 * EncuestaDashboardController.getRegistros. Funciones puras, sin acceso a Salesforce.
 * Definiciones: docs/CAMPOS_Y_DATOS.md
 */

export const AREA_CLIENTES = 'Clientes Felices';
export const AREA_ESPECIALIDAD = 'Centro de Especialidad';
/** Etapa con la que EncuestaDashboardController marca las encuestas de satisfacción (capacitación, implementación y proyecto). */
export const ETAPA_ESPECIALIDAD = 'Satisfacción';
export const ETAPAS_ACOMPANAMIENTO = ['Mes 3', 'Mes 6', 'Mes 9'];
export const MUESTRA_MINIMA = 5;

const MESES = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];

/* ---------- zonas de estado (el color de los gráficos representa el estado del valor) ---------- */

export const COLOR_ALTO = '#2f8f4e';
export const COLOR_MEDIO = '#d9902b';
export const COLOR_BAJO = '#c8452f';

/** Calificación 1 a 10; mismos cortes que Nivel_Satisfaccion__c (8 Alta, 6 Media). */
export const ZONAS_CALIFICACION = [
    { desde: 0, hasta: 6, color: COLOR_BAJO, etiqueta: 'Baja · menos de 6' },
    { desde: 6, hasta: 8, color: COLOR_MEDIO, etiqueta: 'Media · 6 a 7.9' },
    { desde: 8, hasta: 10, color: COLOR_ALTO, etiqueta: 'Alta · 8 o más' }
];

/** Zona a la que pertenece un valor; null si no hay valor. */
export function zonaDe(valor, zonas) {
    if (valor === null || valor === undefined) return null;
    const ultima = zonas[zonas.length - 1];
    return (
        zonas.find((z) => valor >= z.desde && (valor < z.hasta || (z === ultima && valor <= z.hasta))) || null
    );
}

/* ---------- utilidades ---------- */

function promedio(valores) {
    return valores.length ? valores.reduce((suma, v) => suma + v, 0) / valores.length : null;
}

function redondear(valor, decimales = 1) {
    if (valor === null || valor === undefined) return null;
    const f = 10 ** decimales;
    return Math.round(valor * f) / f;
}

const tieneValor = (v) => v !== null && v !== undefined;

export const esContestada = (r) => r.estatus === 'Contestada';

/* ---------- fechas (todas como texto AAAA-MM-DD, sin zona horaria) ---------- */

export function aIso(fecha) {
    const mes = String(fecha.getMonth() + 1).padStart(2, '0');
    const dia = String(fecha.getDate()).padStart(2, '0');
    return `${fecha.getFullYear()}-${mes}-${dia}`;
}

function primerDiaDeMes(hoy, mesesAtras) {
    return new Date(hoy.getFullYear(), hoy.getMonth() - mesesAtras, 1);
}

/**
 * Rango del periodo elegido y del periodo anterior de la misma duración.
 * periodo: '3m' | '6m' | 'year'. Los meses son calendario completo (incluye el actual).
 */
export function rangoPeriodo(periodo, hoy = new Date()) {
    let desde;
    let desdeAnterior;
    if (periodo === 'year') {
        desde = new Date(hoy.getFullYear(), 0, 1);
        desdeAnterior = new Date(hoy.getFullYear() - 1, 0, 1);
    } else {
        const meses = periodo === '3m' ? 3 : 6;
        desde = primerDiaDeMes(hoy, meses - 1);
        desdeAnterior = primerDiaDeMes(hoy, 2 * meses - 1);
    }
    return { desde: aIso(desde), desdeAnterior: aIso(desdeAnterior), hasta: aIso(hoy) };
}

/** Meses (clave AAAA-MM y etiqueta) desde `desde` hasta el mes de `hoy`. */
export function mesesDelRango(desdeIso, hoy = new Date()) {
    const [anio, mes] = desdeIso.split('-').map(Number);
    const salida = [];
    let cursor = new Date(anio, mes - 1, 1);
    const fin = new Date(hoy.getFullYear(), hoy.getMonth(), 1);
    while (cursor <= fin) {
        salida.push({
            key: aIso(cursor).slice(0, 7),
            label: MESES[cursor.getMonth()]
        });
        cursor = new Date(cursor.getFullYear(), cursor.getMonth() + 1, 1);
    }
    return salida;
}

export function formatearFecha(iso) {
    if (!iso) return '';
    const [, mes, dia] = iso.split('-').map(Number);
    return `${dia} ${MESES[mes - 1].toLowerCase()}`;
}

/* ---------- filtros ---------- */

/** Orden en que se listan los tipos de encuesta (Definicion__c). Los desconocidos van al final. */
export const ORDEN_TIPOS = [
    'Mes 3',
    'Mes 6',
    'Mes 9',
    'Satisfacción Capacitación',
    'Satisfacción Implementación',
    'Satisfacción Proyecto'
];

export function ordenarTipos(tipos) {
    const posicion = (t) => (ORDEN_TIPOS.includes(t) ? ORDEN_TIPOS.indexOf(t) : ORDEN_TIPOS.length);
    return [...tipos].sort((a, b) => posicion(a) - posicion(b) || a.localeCompare(b, 'es'));
}

export const FILTROS_INICIALES = {
    area: 'all',
    tipo: 'all',
    periodo: '6m',
    solucion: 'all',
    especialista: 'all',
    cuenta: '',
    incluirPrueba: false // interruptor: las cuentas de prueba (Patito) no cuentan en los promedios salvo que se active
};

/** Cuentas de prueba: las de nombre "Patito" (Patito Sa de CV, PATITO PRUEBA, ...). */
export function esCuentaDePrueba(r) {
    return /patito/i.test(r.cuenta || '');
}

/**
 * Agrupaciones del filtro de solución: una opción que junta todas las soluciones cuyo nombre contiene la palabra
 * (p. ej. "Familia Entorno" = Entorno+, Entorno+ Clima y NOM035, ...). El valor del filtro lleva el prefijo "familia:".
 */
export const FAMILIAS_SOLUCION = [{ valor: 'familia:Entorno', etiqueta: 'Familia Entorno', palabra: 'entorno' }];

/** ¿La solución del registro entra en lo elegido en el filtro? (una solución concreta o una familia) */
export function coincideSolucion(r, valor) {
    if (!valor || valor === 'all') return true;
    const familia = FAMILIAS_SOLUCION.find((f) => f.valor === valor);
    return familia ? sinAcentos(r.solucion).includes(familia.palabra) : r.solucion === valor;
}

export function filtrarRegistros(registros, filtros) {
    const texto = (filtros.cuenta || '').trim().toLowerCase();
    return registros.filter((r) => {
        if (!filtros.incluirPrueba && esCuentaDePrueba(r)) return false;
        if (filtros.area !== 'all' && r.area !== filtros.area) return false;
        if (filtros.tipo && filtros.tipo !== 'all' && r.definicion !== filtros.tipo) return false;
        if (!coincideSolucion(r, filtros.solucion)) return false;
        if (filtros.especialista !== 'all' && !especialistasDe(r).includes(filtros.especialista)) return false;
        if (texto) {
            const blanco = `${r.cuenta || ''} ${r.contacto || ''}`.toLowerCase();
            if (!blanco.includes(texto)) return false;
        }
        return true;
    });
}

/** Separa los registros en el periodo actual (fecha >= desde) y el anterior. */
export function partirPorPeriodo(registros, desdeIso) {
    const actual = [];
    const anterior = [];
    registros.forEach((r) => (r.fecha >= desdeIso ? actual : anterior).push(r));
    return { actual, anterior };
}

/* ---------- métricas de resumen ---------- */

/**
 * Recomendación de Clientes Felices en la misma escala que el resto (1 a 10): promedio del puntaje de las
 * encuestas contestadas de Mes 3, 6 y 9. Así se puede comparar con la calificación del especialista.
 */
export function resumenRecomendacion(registros) {
    const filas = registros.filter(
        (r) => r.area === AREA_CLIENTES && esContestada(r) && tieneValor(r.puntaje) && ETAPAS_ACOMPANAMIENTO.includes(r.etapa)
    );
    return { valor: redondear(promedio(filas.map((r) => r.puntaje))), n: filas.length };
}

export function resumenEspecialista(registros) {
    const filas = registros.filter((r) => r.etapa === ETAPA_ESPECIALIDAD && esContestada(r) && tieneValor(r.puntaje));
    return { valor: redondear(promedio(filas.map((r) => r.puntaje))), n: filas.length };
}

/** Contestadas / enviadas. Las reemplazadas no cuentan (igual que Contestada__c). */
export function resumenRespuesta(registros) {
    const elegibles = registros.filter((r) => r.estatus !== 'Reemplazada');
    const contestadas = elegibles.filter(esContestada).length;
    return {
        valor: elegibles.length ? Math.round((contestadas / elegibles.length) * 100) : null,
        contestadas,
        enviadas: elegibles.length
    };
}

export function tiempoRespuesta(registros) {
    const dias = registros.filter((r) => esContestada(r) && tieneValor(r.diasParaContestar)).map((r) => r.diasParaContestar);
    return redondear(promedio(dias));
}

export function pendientesDeSeguimiento(registros) {
    return registros.filter((r) => r.requiereSeguimiento);
}

export function casosParaAtender(registros, limite = 4) {
    return pendientesDeSeguimiento(registros)
        .slice()
        .sort((a, b) => (a.fecha < b.fecha ? 1 : a.fecha > b.fecha ? -1 : 0))
        .slice(0, limite);
}

/** Cambio entre dos valores; null si falta alguno. */
export function diferencia(actual, anterior, decimales = 0) {
    if (!tieneValor(actual) || !tieneValor(anterior)) return null;
    return redondear(actual - anterior, decimales);
}

/** Un renglón por tipo de encuesta: enviadas, tasa de respuesta y resultado (recomendación en Mes 3/6/9, calificación en satisfacción). */
export function resumenPorTipo(registros) {
    const tipos = ordenarTipos(Array.from(new Set(registros.map((r) => r.definicion).filter(Boolean))));
    return tipos.map((tipo) => {
        const filas = registros.filter((r) => r.definicion === tipo);
        const respuesta = resumenRespuesta(filas);
        const esNps = ETAPAS_ACOMPANAMIENTO.includes(tipo);
        const resultado = esNps ? resumenRecomendacion(filas) : resumenEspecialista(filas);
        const zona = zonaDe(resultado.valor, ZONAS_CALIFICACION);
        return {
            tipo,
            area: filas[0].area,
            enviadas: respuesta.enviadas,
            contestadas: respuesta.contestadas,
            tasa: respuesta.valor,
            medida: esNps ? 'Recomendación' : 'Calificación',
            valor: resultado.valor,
            n: resultado.n,
            color: zona ? zona.color : '#c5cacf',
            estado: zona ? zona.etiqueta.split(' · ')[0] : ''
        };
    });
}

/* ---------- tendencia por mes ---------- */

export function tendenciaMensual(registros, meses) {
    return meses.map((mes) => {
        const delMes = registros.filter((r) => r.fecha && r.fecha.slice(0, 7) === mes.key);
        const recomendacion = resumenRecomendacion(delMes);
        const calificacion = resumenEspecialista(delMes);
        return {
            key: mes.key,
            label: mes.label,
            recomendacion: recomendacion.valor,
            recomendacionN: recomendacion.n,
            calificacion: calificacion.valor,
            calificacionN: calificacion.n
        };
    });
}

/* ---------- acompañamiento (Clientes Felices) ---------- */

export const OPCIONES_OBJETIVO = ['Sí', 'Parcialmente', 'No'];

const deClientes = (registros) => registros.filter((r) => r.area === AREA_CLIENTES);
const contestadasDeEtapa = (registros, etapa) => deClientes(registros).filter((r) => esContestada(r) && r.etapa === etapa);

/** Recomendación por hito (Mes 3, 6, 9): promedio del puntaje, escala 1 a 10. */
export function tendenciaHitos(registros) {
    return ETAPAS_ACOMPANAMIENTO.map((etapa) => {
        const filas = contestadasDeEtapa(registros, etapa).filter((r) => tieneValor(r.puntaje));
        return { etapa, valor: redondear(promedio(filas.map((r) => r.puntaje))), n: filas.length };
    });
}

/** Promedio de sesión y ejecutivo por hito (escala 1 a 10), cada uno con su propio n. */
export function tendenciaPreguntas(registros) {
    return ETAPAS_ACOMPANAMIENTO.map((etapa) => {
        const filas = contestadasDeEtapa(registros, etapa);
        const sesion = filas.filter((r) => tieneValor(r.sesion));
        const ejecutivo = filas.filter((r) => tieneValor(r.ejecutivo));
        return {
            etapa,
            sesion: redondear(promedio(sesion.map((r) => r.sesion))),
            sesionN: sesion.length,
            ejecutivo: redondear(promedio(ejecutivo.map((r) => r.ejecutivo))),
            ejecutivoN: ejecutivo.length
        };
    });
}

/** % de Sí / Parcialmente / No por hito (solo hitos que tienen la pregunta). */
export function distribucionObjetivos(registros) {
    return ETAPAS_ACOMPANAMIENTO.map((etapa) => {
        const filas = contestadasDeEtapa(registros, etapa).filter((r) => OPCIONES_OBJETIVO.includes(r.objetivo));
        const porcentaje = (opcion) => {
            if (!filas.length) return 0;
            return Math.round((filas.filter((r) => r.objetivo === opcion).length / filas.length) * 100);
        };
        return { etapa, n: filas.length, si: porcentaje('Sí'), parcial: porcentaje('Parcialmente'), no: porcentaje('No') };
    });
}

/** Cuenta cuántas veces aparece cada texto, de mayor a menor. */
export function ranking(listas) {
    const cuentas = new Map();
    listas.flat().forEach((texto) => cuentas.set(texto, (cuentas.get(texto) || 0) + 1));
    return Array.from(cuentas, ([etiqueta, cantidad]) => ({ etiqueta, cantidad })).sort(
        (a, b) => b.cantidad - a.cantidad || a.etiqueta.localeCompare(b.etiqueta, 'es')
    );
}

export function rankingNecesidades(registros) {
    return ranking(registros.filter(esContestada).map((r) => r.necesidades || []));
}

export function rankingProximosPasos(registros) {
    return ranking(registros.filter(esContestada).map((r) => r.proximosPasos || []));
}

export function estadoDeCuenta(valor) {
    if (valor === null || valor === undefined) return { clave: 'vacio', texto: 'Sin respuesta', color: '#8a939b' };
    const zona = zonaDe(valor, ZONAS_CALIFICACION);
    if (zona.color === COLOR_BAJO) return { clave: 'riesgo', texto: 'Requiere atención', color: COLOR_BAJO };
    if (zona.color === COLOR_MEDIO) return { clave: 'observacion', texto: 'En observación', color: COLOR_MEDIO };
    return { clave: 'estable', texto: 'Estable', color: COLOR_ALTO };
}

/** Recomendación (1 a 10) de cada cuenta en cada hito, y su estado actual (último hito con respuestas). */
export function cuentasPorHito(registros) {
    const cuentas = Array.from(new Set(deClientes(registros).map((r) => r.cuenta || 'Sin cuenta'))).sort((a, b) =>
        a.localeCompare(b, 'es')
    );
    return cuentas.map((cuenta) => {
        const hitos = ETAPAS_ACOMPANAMIENTO.map((etapa) => {
            const filas = contestadasDeEtapa(registros, etapa).filter(
                (r) => (r.cuenta || 'Sin cuenta') === cuenta && tieneValor(r.puntaje)
            );
            return { etapa, valor: redondear(promedio(filas.map((r) => r.puntaje))), n: filas.length };
        });
        const actual = [...hitos].reverse().find((h) => h.n > 0);
        return { cuenta, hitos, actual: estadoDeCuenta(actual ? actual.valor : null) };
    });
}

/* ---------- asesores (Centro de Especialidad, encuestas de satisfacción) ---------- */

/**
 * Las personas a las que cuenta una encuesta de satisfacción: el responsable del registro y los CONSULTORES ASOCIADOS (campo
 * "Consultor Asociado"). Todos comparten la misma calificación: su promedio incluye las encuestas donde son responsables y donde son asociados.
 */
export function especialistasDe(r) {
    return Array.from(new Set([r.especialista, ...(r.asociados || [])].filter(Boolean)));
}

const expressContestadas = (registros) =>
    registros.filter((r) => r.etapa === ETAPA_ESPECIALIDAD && esContestada(r) && tieneValor(r.puntaje) && (r.especialista || (r.asociados || []).length > 0));

/** Mes 3/6/9 contestadas donde el cliente calificó a su ejecutivo de cuenta (escala 1 a 10). */
const ejecutivoContestadas = (registros) =>
    registros.filter(
        (r) => ETAPAS_ACOMPANAMIENTO.includes(r.etapa) && esContestada(r) && tieneValor(r.ejecutivo) && r.especialista
    );

export const ROL_ESPECIALISTA = 'especialista';
export const ROL_EJECUTIVO = 'ejecutivo';

/** Filas y valor a promediar según el rol: especialistas (satisfacción, puntaje) o ejecutivos (Mes 3/6/9, calificación del ejecutivo). */
function filasDeRol(registros, rol) {
    return rol === ROL_EJECUTIVO ? ejecutivoContestadas(registros) : expressContestadas(registros);
}

const valorDeRol = (r, rol) => (rol === ROL_EJECUTIVO ? r.ejecutivo : r.puntaje);

/** Promedio del equipo de ejecutivos (calificación del ejecutivo en Mes 3/6/9). */
export function resumenEjecutivos(registros) {
    const filas = ejecutivoContestadas(registros);
    return { valor: redondear(promedio(filas.map((r) => r.ejecutivo))), n: filas.length };
}

function agruparPor(filas, clave) {
    const grupos = new Map();
    filas.forEach((r) => {
        const k = clave(r);
        if (!grupos.has(k)) grupos.set(k, []);
        grupos.get(k).push(r);
    });
    return grupos;
}

/** Como agruparPor, pero una fila puede caer en varios grupos (clave devuelve una lista). */
function agruparPorVarios(filas, claves) {
    const grupos = new Map();
    filas.forEach((r) => {
        claves(r).forEach((k) => {
            if (!grupos.has(k)) grupos.set(k, []);
            grupos.get(k).push(r);
        });
    });
    return grupos;
}

function iniciales(nombre) {
    return nombre
        .split(/\s+/)
        .filter(Boolean)
        .slice(0, 2)
        .map((parte) => parte[0].toUpperCase())
        .join('');
}

/** Soluciones atendidas, de la más frecuente a la menos. */
function solucionesDe(filas, rol = ROL_ESPECIALISTA) {
    const campo = rol === ROL_EJECUTIVO ? (r) => r.etapa : (r) => r.solucion;
    return ranking([filas.map(campo).filter(Boolean)]).map((x) => x.etiqueta);
}

/**
 * Un renglón por especialista: promedio, n, cambio frente al periodo anterior y soluciones.
 * Ordenado por promedio (y por n en empates).
 */
export function resumenAsesores(registros, anteriores = [], rol = ROL_ESPECIALISTA) {
    // En las de satisfacción cuenta para el responsable Y para el asociado; el ejecutivo de Mes 3/6/9 es uno solo.
    const nombresDe = (r) => (rol === ROL_ESPECIALISTA ? especialistasDe(r) : [r.especialista]);
    const previos = agruparPorVarios(filasDeRol(anteriores, rol), nombresDe);
    return Array.from(agruparPorVarios(filasDeRol(registros, rol), nombresDe), ([nombre, filas]) => {
        const promedioActual = redondear(promedio(filas.map((r) => valorDeRol(r, rol))));
        const previo = previos.get(nombre);
        const promedioPrevio = previo ? redondear(promedio(previo.map((r) => valorDeRol(r, rol)))) : null;
        const soluciones = solucionesDe(filas, rol);
        return {
            nombre,
            iniciales: iniciales(nombre),
            promedio: promedioActual,
            n: filas.length,
            tendencia: diferencia(promedioActual, promedioPrevio, 1),
            soluciones,
            solucionFrecuente: soluciones[0] || '—'
        };
    }).sort((a, b) => b.promedio - a.promedio || b.n - a.n || a.nombre.localeCompare(b.nombre, 'es'));
}

/** Temas más mencionados y comentarios recientes de un especialista. */
export function detalleAsesor(registros, nombre, limiteTemas = 5, limiteComentarios = 3, rol = ROL_ESPECIALISTA) {
    const filas = filasDeRol(registros, rol).filter((r) => (rol === ROL_ESPECIALISTA ? especialistasDe(r) : [r.especialista]).includes(nombre));
    const esEjecutivo = rol === ROL_EJECUTIVO;
    const temas = ranking(
        filas.map((r) => (esEjecutivo ? r.ejecutivoFrases || [] : (r.temas || []).map((t) => `${t.aspecto} · ${t.tema}`)))
    ).slice(0, limiteTemas);
    const textoDe = (r) => (esEjecutivo ? r.ejecutivoComentario : r.comentario);
    const comentarios = filas
        .filter((r) => textoDe(r))
        .sort((a, b) => (a.fecha < b.fecha ? 1 : a.fecha > b.fecha ? -1 : 0))
        .slice(0, limiteComentarios)
        .map((r) => ({
            id: r.id,
            texto: textoDe(r),
            cuenta: r.cuenta || 'Sin cuenta',
            tipo: r.definicion || '',
            solucion: r.solucion || '',
            fecha: r.fecha
        }));
    return { temas, comentarios };
}

/**
 * Las encuestas que dan el promedio de una persona: exactamente las que cuenta `resumenAsesores` (mismas filas, misma regla),
 * de la más reciente a la más antigua. `valor` es la calificación que entra al promedio.
 */
export function encuestasDeAsesor(registros, nombre, rol = ROL_ESPECIALISTA) {
    const esEjecutivo = rol === ROL_EJECUTIVO;
    return filasDeRol(registros, rol)
        .filter((r) => (esEjecutivo ? [r.especialista] : especialistasDe(r)).includes(nombre))
        .sort((a, b) => (a.fecha < b.fecha ? 1 : a.fecha > b.fecha ? -1 : 0))
        .map((r) => ({
            id: r.id,
            cuenta: r.cuenta || 'Sin cuenta',
            contacto: r.contacto || '',
            tipo: r.definicion || '',
            solucion: (esEjecutivo ? r.etapa : r.solucion) || '',
            fecha: r.fecha,
            valor: valorDeRol(r, rol),
            comentario: (esEjecutivo ? r.ejecutivoComentario : r.comentario) || ''
        }));
}

/* ---------- reglas de los filtros globales ---------- */

/** Al elegir "todos" en un filtro se sueltan los que dependen de él: "todas las encuestas" no deja nada más elegido. */
const SE_SUELTAN_AL_ELEGIR_TODO = {
    area: ['tipo', 'solucion', 'especialista', 'cuenta'],
    tipo: ['solucion', 'especialista', 'cuenta']
};

/** Cambia un filtro; si el valor es "todos", deja también en "todos" lo que dependía de él (el periodo y las cuentas de prueba se conservan). */
export function cambiarFiltro(filtros, campo, valor) {
    const siguiente = { ...filtros, [campo]: valor };
    if (valor === 'all') {
        (SE_SUELTAN_AL_ELEGIR_TODO[campo] || []).forEach((k) => {
            siguiente[k] = FILTROS_INICIALES[k];
        });
    }
    return siguiente;
}

/** "Todas las encuestas": suelta tipo, solución, especialista y cuenta; se queda el área, el periodo y las cuentas de prueba. */
export function quitarFiltros(filtros) {
    return { ...filtros, tipo: 'all', solucion: 'all', especialista: 'all', cuenta: '' };
}

export function hayFiltrosPuestos(filtros) {
    return filtros.tipo !== 'all' || filtros.solucion !== 'all' || filtros.especialista !== 'all' || Boolean((filtros.cuenta || '').trim());
}

/**
 * Los filtros se encadenan (área → tipo → solución → especialista): lo elegido que ya no existe dentro de lo de arriba vuelve a "todos",
 * para que no queden filtros escondidos que dejan la pantalla vacía.
 */
export function depurarFiltros(filtros, registros, area = filtros.area) {
    const f = { ...filtros };
    let base = area === 'all' ? registros : registros.filter((r) => r.area === area);
    if (f.tipo !== 'all' && !base.some((r) => r.definicion === f.tipo)) f.tipo = 'all';
    if (f.tipo !== 'all') base = base.filter((r) => r.definicion === f.tipo);
    if (f.solucion !== 'all' && !base.some((r) => coincideSolucion(r, f.solucion))) f.solucion = 'all';
    if (f.solucion !== 'all') base = base.filter((r) => coincideSolucion(r, f.solucion));
    if (f.especialista !== 'all' && !base.some((r) => especialistasDe(r).includes(f.especialista))) f.especialista = 'all';
    return f;
}

/** Los registros de los que salen las opciones de cada filtro: cada uno ve solo lo que dejan los de arriba. */
export function registrosParaOpciones(registros, filtros, area, nivel) {
    let base = area === 'all' ? registros : registros.filter((r) => r.area === area);
    if (nivel === 'tipo') return base;
    if (filtros.tipo !== 'all') base = base.filter((r) => r.definicion === filtros.tipo);
    if (nivel === 'solucion') return base;
    if (filtros.solucion !== 'all') base = base.filter((r) => coincideSolucion(r, filtros.solucion));
    return base;
}

/* ---------- temas y soluciones (satisfacción) ---------- */

export const SIN_SOLUCION = 'Sin solución';

/**
 * Mapa aspectos × soluciones. Una mención = un aspecto elegido en una encuesta.
 * Cada aspecto trae además la calificación promedio de las encuestas que lo mencionaron.
 */
export function matrizTemas(registros) {
    const filas = expressContestadas(registros);
    const soluciones = Array.from(new Set(filas.map((r) => r.solucion || SIN_SOLUCION))).sort((a, b) =>
        a.localeCompare(b, 'es')
    );
    const porAspecto = new Map();
    filas.forEach((r) => {
        new Set(r.aspectos || []).forEach((aspecto) => {
            if (!porAspecto.has(aspecto)) porAspecto.set(aspecto, []);
            porAspecto.get(aspecto).push(r);
        });
    });
    const aspectos = Array.from(porAspecto, ([aspecto, encuestas]) => {
        const conteos = {};
        soluciones.forEach((sol) => {
            conteos[sol] = encuestas.filter((r) => (r.solucion || SIN_SOLUCION) === sol).length;
        });
        return {
            aspecto,
            total: encuestas.length,
            promedio: redondear(promedio(encuestas.map((r) => r.puntaje))),
            conteos
        };
    }).sort((a, b) => b.total - a.total || a.aspecto.localeCompare(b.aspecto, 'es'));
    return {
        soluciones,
        aspectos,
        totalMenciones: aspectos.reduce((suma, a) => suma + a.total, 0),
        totalEncuestas: filas.length
    };
}

/** Temas elegidos dentro de un aspecto, de más a menos frecuentes. */
export function temasDeAspecto(registros, aspecto) {
    return ranking(
        expressContestadas(registros).map((r) => (r.temas || []).filter((t) => t.aspecto === aspecto).map((t) => t.tema))
    );
}

/** Calificación promedio por solución y su cambio frente al periodo anterior. */
export function calificacionPorSolucion(registros, anteriores = []) {
    const previos = agruparPor(expressContestadas(anteriores), (r) => r.solucion || SIN_SOLUCION);
    return Array.from(agruparPor(expressContestadas(registros), (r) => r.solucion || SIN_SOLUCION), ([solucion, filas]) => {
        const actual = redondear(promedio(filas.map((r) => r.puntaje)));
        const previo = previos.get(solucion);
        const anterior = previo ? redondear(promedio(previo.map((r) => r.puntaje))) : null;
        return { solucion, promedio: actual, n: filas.length, tendencia: diferencia(actual, anterior, 1) };
    }).sort((a, b) => b.promedio - a.promedio || b.n - a.n || a.solucion.localeCompare(b.solucion, 'es'));
}

/* ---------- explorador ---------- */

const sinAcentos = (texto) =>
    String(texto || '')
        .toLowerCase()
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '');

/** Búsqueda libre (sin acentos ni mayúsculas) y, opcionalmente, solo las que requieren seguimiento. Más recientes primero. */
export function filtrarExplorador(registros, texto = '', soloSeguimiento = false) {
    const buscado = sinAcentos(texto).trim();
    return registros
        .filter((r) => {
            if (soloSeguimiento && !r.requiereSeguimiento) return false;
            if (!buscado) return true;
            const blanco = sinAcentos(
                [r.cuenta, r.contacto, r.definicion, r.solucion, r.especialista, (r.asociados || []).join(' '), r.comentario, r.nombre].join(' ')
            );
            return blanco.includes(buscado);
        })
        .sort((a, b) => (a.fecha < b.fecha ? 1 : a.fecha > b.fecha ? -1 : 0));
}

/**
 * Agrupa las encuestas que comparten registro de origen y tipo (p. ej. varias personas que contestaron la misma capacitación,
 * o los toques de un mismo envío). Se agrupa cuando hay 2 o más, y SIEMPRE en las encuestas del Centro de Especialidad (Capacitación,
 * Implementación y Proyecto), aunque sea de una sola persona: así todas se ven igual (registro, triangulito y detalle al abrir la
 * encuesta). Las demás (Clientes Felices) quedan sueltas. Conserva el orden recibido:
 * el grupo ocupa el lugar de su encuesta más reciente.
 * @returns {Array} elementos { tipo: 'encuesta', registro } o { tipo: 'grupo', key, encuestas, ...resumen }
 */
export function agruparPorRegistro(registros) {
    const porLlave = new Map();
    registros.forEach((r) => {
        if (!r.origenId) return;
        const llave = `${r.origenId}|${r.definicion}`;
        if (!porLlave.has(llave)) porLlave.set(llave, []);
        porLlave.get(llave).push(r);
    });
    const salida = [];
    const yaPuestos = new Set();
    registros.forEach((r) => {
        const llave = r.origenId ? `${r.origenId}|${r.definicion}` : null;
        const miembros = llave ? porLlave.get(llave) : null;
        if (!miembros || (miembros.length < 2 && r.area !== AREA_ESPECIALIDAD)) {
            salida.push({ tipo: 'encuesta', registro: r });
            return;
        }
        if (yaPuestos.has(llave)) return;
        yaPuestos.add(llave);
        salida.push({ tipo: 'grupo', key: llave, encuestas: miembros, ...resumenDeGrupo(miembros) });
    });
    return salida;
}

/** Resumen de un grupo: personas, contestadas y promedio. Las reemplazadas (toques anteriores) no cuentan. */
export function resumenDeGrupo(encuestas) {
    const vigentes = encuestas.filter((r) => r.estatus !== 'Reemplazada');
    const personas = new Set(vigentes.map((r) => String(r.correo || r.contacto || r.id).toLowerCase()));
    const contestadas = vigentes.filter(esContestada);
    const conPuntaje = contestadas.filter((r) => tieneValor(r.puntaje));
    const primera = encuestas[0];
    return {
        titulo: primera.referencia || primera.cuenta || primera.definicion,
        origenId: primera.origenId,
        origenObjeto: primera.origenObjeto,
        cuenta: primera.cuenta,
        definicion: primera.definicion,
        area: primera.area,
        personas: personas.size,
        total: vigentes.length,
        contestadas: contestadas.length,
        promedio: redondear(promedio(conPuntaje.map((r) => r.puntaje))),
        n: conPuntaje.length,
        fecha: encuestas.reduce((max, r) => (r.fecha > max ? r.fecha : max), ''),
        requiereSeguimiento: encuestas.some((r) => r.requiereSeguimiento)
    };
}

const SUFIJOS_DERIVADOS = ['_opcion', '_aspecto', '_tema', '_pregunta', '_mejora'];

const textoNota = (valor) => String(Math.round(valor * 10) / 10);

/**
 * Ordena las respuestas de una encuesta para leerlas: una línea por pregunta (sin las filas auxiliares que solo existen para
 * contar), los temas agrupados por aspecto y, en las encuestas por dimensiones, cada sección con sus preguntas y los
 * aspectos a mejorar de las secciones que quedaron por debajo del umbral.
 */
export function armarRespuestas(respuestas) {
    // Secciones: las filas "<clave>_pregunta" se agrupan por sección, en el orden en que llegan.
    const secciones = [];
    const porClave = new Map();
    respuestas.forEach((r) => {
        const clave = r.clave || '';
        if (!clave.endsWith('_pregunta')) return;
        const base = clave.slice(0, -'_pregunta'.length);
        if (!porClave.has(base)) {
            const s = { key: base, nombre: r.grupo || base, preguntas: [], comentario: '', promedioFila: undefined };
            porClave.set(base, s);
            secciones.push(s);
        }
        const s = porClave.get(base);
        s.preguntas.push({
            key: `${base}-${s.preguntas.length}`,
            texto: r.pregunta || '',
            valor: tieneValor(r.valorNumerico) ? String(r.valorNumerico) : r.opcion || r.valorTexto || ''
        });
    });
    // El promedio y el comentario de una sección viven en su propia fila (el cierre y la asistencia no traen promedio).
    respuestas.forEach((r) => {
        const s = porClave.get(r.clave);
        if (!s) return;
        if (r.comentario) s.comentario = r.comentario;
        if (tieneValor(r.valorNumerico)) s.promedioFila = r.valorNumerico;
    });
    const seccionesListas = secciones.map((s) => ({
        key: s.key,
        nombre: s.nombre,
        calificacion: tieneValor(s.promedioFila) ? s.promedioFila : null,
        promedio: tieneValor(s.promedioFila) ? `${textoNota(s.promedioFila)}/10` : '',
        preguntas: s.preguntas,
        comentario: s.comentario
    }));

    const mejoras = new Map();
    respuestas.forEach((r) => {
        if ((r.clave || '').endsWith('_mejora') && r.grupo && r.opcion) {
            if (!mejoras.has(r.grupo)) mejoras.set(r.grupo, []);
            mejoras.get(r.grupo).push(r.opcion);
        }
    });
    const aMejorar = Array.from(mejoras, ([seccion, lista]) => ({ key: seccion, seccion, aspectos: lista.join(', ') }));

    const filasDeSeccion = new Set(secciones.map((s) => s.key));
    const filasDeMejora = new Set(
        respuestas.filter((r) => (r.clave || '').endsWith('_mejora')).map((r) => r.clave.slice(0, -'_mejora'.length))
    );
    const items = respuestas
        .filter((r) => !SUFIJOS_DERIVADOS.some((sufijo) => (r.clave || '').endsWith(sufijo)))
        .filter((r) => !filasDeSeccion.has(r.clave) && !filasDeMejora.has(r.clave))
        .map((r, i) => ({
            key: `r${i}`,
            pregunta: r.pregunta || r.clave,
            valor: tieneValor(r.valorNumerico) ? `${r.valorNumerico}/10` : r.valorTexto || '',
            frases: r.frases || '',
            comentario: r.comentario || ''
        }))
        .filter((i) => i.valor || i.frases || i.comentario);

    const porAspecto = new Map();
    respuestas.forEach((r) => {
        if ((r.clave || '').endsWith('_aspecto') && r.opcion && !porAspecto.has(r.opcion)) porAspecto.set(r.opcion, []);
    });
    respuestas.forEach((r) => {
        if ((r.clave || '').endsWith('_tema') && r.grupo) {
            if (!porAspecto.has(r.grupo)) porAspecto.set(r.grupo, []);
            porAspecto.get(r.grupo).push(r.opcion);
        }
    });
    const temas = Array.from(porAspecto, ([aspecto, lista]) => ({
        key: aspecto,
        aspecto,
        temas: lista.join(', ')
    }));
    return { items, temas, secciones: seccionesListas, mejoras: aMejorar };
}

const COLUMNAS_CSV = [
    ['Encuesta', (r) => r.nombre],
    ['Área', (r) => r.area],
    ['Definición', (r) => r.definicion],
    ['Cuenta', (r) => r.cuenta],
    ['Contacto', (r) => r.contacto],
    ['Solución', (r) => r.solucion],
    ['Especialista', (r) => r.especialista],
    ['Consultor asociado', (r) => (r.asociados || []).join('; ')],
    ['Estatus', (r) => r.estatus],
    ['Calificación', (r) => r.puntaje],
    ['Fecha', (r) => r.fecha],
    ['Comentario', (r) => r.comentario]
];

/** CSV con BOM para que Excel respete los acentos. */
export function aCsv(registros) {
    const celda = (valor) => {
        const texto = valor === null || valor === undefined ? '' : String(valor);
        const seguro = /^[=+\-@]/.test(texto) ? `'${texto}` : texto; // evita fórmulas al abrir en Excel
        return `"${seguro.replace(/"/g, '""')}"`;
    };
    const lineas = [COLUMNAS_CSV.map(([titulo]) => celda(titulo)).join(',')];
    registros.forEach((r) => lineas.push(COLUMNAS_CSV.map(([, f]) => celda(f(r))).join(',')));
    return `\uFEFF${lineas.join('\r\n')}`;
}

/* ---------- formato ---------- */

export function formatearCambio(valor, sufijo) {
    if (!tieneValor(valor)) return 'Sin periodo anterior para comparar';
    if (valor === 0) return `Sin cambio ${sufijo}`;
    const signo = valor > 0 ? '+' : '−';
    return `${signo}${Math.abs(valor)} ${sufijo}`;
}

export function direccion(valor) {
    if (!tieneValor(valor) || valor === 0) return 'neutral';
    return valor > 0 ? 'up' : 'down';
}

export function textoPuntaje(r) {
    if (!tieneValor(r.puntaje)) return 'Sin calificación';
    if (r.area === AREA_CLIENTES) return `${r.puntaje}/10 · recomendación`;
    return `${r.puntaje}/10 · especialista`;
}

/* ---------- estatus de seguimiento, toques y caducidad (encuestas de satisfacción del Centro de Especialidad) ---------- */

/** Un envío sin contestar pasa a "Sin respuesta" a los 3 días hábiles. */
export const DIAS_HABILES_SIN_RESPUESTA = 3;
export const ESTATUS_SEGUIMIENTO = 'Sin respuesta - hacer seguimiento';
/** Toques por persona (igual que EncuestaToques.MAX_TOQUES). */
const MAX_TOQUES = 3;

/** Días hábiles (lunes a viernes) transcurridos entre dos fechas. */
export function diasHabilesEntre(desde, hasta) {
    const dia = new Date(desde);
    dia.setHours(0, 0, 0, 0);
    const fin = new Date(hasta);
    fin.setHours(0, 0, 0, 0);
    let n = 0;
    while (dia < fin) {
        dia.setDate(dia.getDate() + 1);
        if (dia.getDay() !== 0 && dia.getDay() !== 6) n++;
    }
    return n;
}

/** El estatus que se muestra: igual que el real, salvo un envío del Centro de Especialidad que lleva 3 días hábiles sin respuesta. */
export function estatusVisible(r, hoy = new Date()) {
    if (r.area === AREA_ESPECIALIDAD && r.estatus === 'Enviada' && r.fechaEnvio && diasHabilesEntre(r.fechaEnvio, hoy) >= DIAS_HABILES_SIN_RESPUESTA) {
        return ESTATUS_SEGUIMIENTO;
    }
    return r.estatus;
}

/** "Contestó en el toque 1 de 3" / "Toque 2 de 3"; vacío si no se sabe. */
export function textoToque(r) {
    if (!r.toque) return '';
    return r.estatus === 'Contestada' ? `Contestó en el toque ${r.toque} de ${MAX_TOQUES}` : `Toque ${r.toque} de ${MAX_TOQUES}`;
}

/** "toque 2: 24 nov" (o "toque 2: ya toca") para lo que aún no se contesta; "sin más toques" cuando ya no habrá más; vacío si no aplica. */
export function textoProximoToque(r, hoy = new Date()) {
    if (r.area !== AREA_ESPECIALIDAD || r.estatus === 'Contestada' || r.estatus === 'Reemplazada') return '';
    if (r.sinMasToques) return 'sin más toques';
    if (!r.proximoToque || !r.proximoToqueDesde) return '';
    const iso = String(r.proximoToqueDesde).slice(0, 10);
    const hoyIso = `${hoy.getFullYear()}-${String(hoy.getMonth() + 1).padStart(2, '0')}-${String(hoy.getDate()).padStart(2, '0')}`;
    return iso <= hoyIso ? `toque ${r.proximoToque}: ya toca` : `toque ${r.proximoToque}: ${formatearFecha(iso)}`;
}

/** "vence 28 nov" / "venció 28 nov" para lo que aún no se contesta; vacío si ya se contestó o no hay fecha. */
export function textoCaducidad(r) {
    if (r.area !== AREA_ESPECIALIDAD || r.estatus === 'Contestada' || r.estatus === 'Reemplazada' || !r.fechaExpiracion) return '';
    const fecha = formatearFecha(String(r.fechaExpiracion).slice(0, 10));
    return r.estatus === 'Vencida' || r.estatus === 'Expirada' ? `venció ${fecha}` : `vence ${fecha}`;
}