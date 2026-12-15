import { LightningElement, api } from 'lwc';
import {
    MUESTRA_MINIMA,
    ZONAS_CALIFICACION,
    detalleAsesor,
    diferencia,
    encuestasDeAsesor,
    formatearFecha,
    resumenAsesores,
    resumenEjecutivos,
    resumenEspecialista,
    ROL_EJECUTIVO,
    ROL_ESPECIALISTA,
    zonaDe
} from 'c/dashboardAnalytics';

/** Cuántas encuestas enseña la lista antes de pedir que se abra el recuadro con todas. */
const RECIENTES = 3;

function conSigno(valor) {
    if (valor === null || valor === undefined) return '';
    if (valor > 0) return `+${valor.toFixed(1)}`;
    if (valor < 0) return `−${Math.abs(valor).toFixed(1)}`;
    return '0.0';
}

export default class DashboardAsesores extends LightningElement {
    /** Registros del periodo actual, ya filtrados. */
    @api registros = [];
    /** Registros del periodo anterior, ya filtrados (para la tendencia). */
    @api anteriores = [];
    /** Persona y rol con los que se abre (al volver desde el Explorador). */
    @api nombreInicial;
    @api rolInicial;

    elegido; // nombre del especialista seleccionado
    rol = ROL_ESPECIALISTA;
    verTodas = false; // recuadro con todas las encuestas de la persona
    enfocarCerrar = false;

    connectedCallback() {
        if (this.rolInicial) this.rol = this.rolInicial;
        if (this.nombreInicial) this.elegido = this.nombreInicial;
    }

    renderedCallback() {
        if (this.enfocarCerrar) {
            this.enfocarCerrar = false;
            this.template.querySelector('.modal .boton-cerrar')?.focus();
        }
    }

    get esEjecutivo() {
        return this.rol === ROL_EJECUTIVO;
    }

    get opcionesRol() {
        return [
            { valor: ROL_ESPECIALISTA, etiqueta: 'Especialistas', clase: this.esEjecutivo ? 'rol' : 'rol activo', presionado: String(!this.esEjecutivo) },
            { valor: ROL_EJECUTIVO, etiqueta: 'Ejecutivos de cuenta', clase: this.esEjecutivo ? 'rol activo' : 'rol', presionado: String(this.esEjecutivo) }
        ];
    }

    get textosRol() {
        return this.esEjecutivo
            ? {
                  eyebrow: 'Clientes Felices · programa de acompañamiento (Mes 3, 6 y 9)',
                  titulo: 'Ejecutivos de cuenta',
                  descripcion: 'Compara la calificación que da el cliente a su ejecutivo, con su número de respuestas y el contexto de cada uno.',
                  escala: 'Calificación del ejecutivo · escala de 1 a 10',
                  columna: 'Ejecutivo',
                  columnaSolucion: 'Etapa frecuente',
                  singular: 'ejecutivo',
                  plural: 'ejecutivos',
                  perfil: 'Perfil del ejecutivo',
                  atendidas: 'Etapas atendidas',
                  temas: 'Motivos más mencionados',
                  origenRespuestas: 'respuestas de acompañamiento',
                  nota: 'Tendencia: cambio del promedio frente al periodo anterior. Es la calificación al ejecutivo, no la recomendación (NPS).',
                  vacioTitulo: 'No hay encuestas de acompañamiento con calificación al ejecutivo con estos filtros',
                  vacioTexto: 'Amplía el periodo o quita la cuenta o el ejecutivo para comparar ejecutivos.'
              }
            : {
                  eyebrow: 'Centro de Especialidad · encuestas de satisfacción',
                  titulo: 'Asesores y especialistas',
                  descripcion: 'Compara calificaciones con su número de respuestas y explora el contexto de cada especialista. Los registros con consultor asociado comparten la misma calificación: el promedio de cada persona incluye las encuestas de los registros donde es responsable y donde es consultor asociado.',
                  escala: 'Calificación del especialista · escala de 1 a 10',
                  columna: 'Especialista',
                  columnaSolucion: 'Solución frecuente',
                  singular: 'especialista',
                  plural: 'especialistas',
                  perfil: 'Perfil del especialista',
                  atendidas: 'Soluciones atendidas',
                  temas: 'Temas más mencionados',
                  origenRespuestas: 'respuestas de satisfacción',
                  nota: 'Tendencia: cambio del promedio frente al periodo anterior. El índice de satisfacción no se combina con el NPS. Una misma encuesta cuenta para el responsable y para los consultores asociados de su registro, por eso las respuestas de varias personas se pueden repetir.',
                  vacioTitulo: 'No hay encuestas de satisfacción contestadas con estos filtros',
                  vacioTexto: 'Amplía el periodo o quita la solución, el especialista o la cuenta para comparar especialistas.'
              };
    }

    get asesores() {
        return resumenAsesores(this.registros, this.anteriores, this.rol);
    }

    get hayAsesores() {
        return this.asesores.length > 0;
    }

    get equipo() {
        return this.esEjecutivo ? resumenEjecutivos(this.registros) : resumenEspecialista(this.registros);
    }

    get promedioEquipo() {
        return this.equipo.valor === null ? '—' : `${this.equipo.valor.toFixed(1)}/10`;
    }

    get textoEquipo() {
        const t = this.textosRol;
        return `${this.asesores.length} ${this.asesores.length === 1 ? t.singular : t.plural} · n=${this.equipo.n} respuestas`;
    }

    /** El elegido; si ya no existe con los filtros actuales, el primero del ranking. */
    get activo() {
        return this.asesores.find((a) => a.nombre === this.elegido) || this.asesores[0];
    }

    get filas() {
        return this.asesores.map((a, indice) => {
            const zona = zonaDe(a.promedio, ZONAS_CALIFICACION);
            const seleccionado = a.nombre === this.activo?.nombre;
            const direccion = a.tendencia === null || a.tendencia === 0 ? 'neutral' : a.tendencia > 0 ? 'up' : 'down';
            return {
                nombre: a.nombre,
                posicion: String(indice + 1).padStart(2, '0'),
                promedio: `${a.promedio.toFixed(1)}/10`,
                estiloEstado: `background:${zona.color}`,
                estado: zona.etiqueta.split(' · ')[0],
                n: `n=${a.n}`,
                pequena: a.n < MUESTRA_MINIMA,
                tendencia: a.tendencia === null ? 'Sin periodo anterior' : conSigno(a.tendencia),
                claseTendencia: `tendencia ${direccion}`,
                solucion: a.solucionFrecuente,
                clase: seleccionado ? 'fila seleccionada' : 'fila',
                presionado: seleccionado ? 'true' : 'false'
            };
        });
    }

    get perfil() {
        const a = this.activo;
        if (!a) return null;
        const zona = zonaDe(a.promedio, ZONAS_CALIFICACION);
        const dif = diferencia(a.promedio, this.equipo.valor, 1);
        const detalle = detalleAsesor(this.registros, a.nombre, 5, 3, this.rol);
        return {
            nombre: a.nombre,
            iniciales: a.iniciales,
            promedio: `${a.promedio.toFixed(1)}/10`,
            estiloEstado: `background:${zona.color}`,
            estado: zona.etiqueta,
            n: a.n,
            pequena: a.n < MUESTRA_MINIMA,
            comparacion: dif === null ? 'Sin respuestas para comparar' : `${conSigno(dif)} pts frente al promedio del equipo`,
            soluciones: a.soluciones.map((s) => ({ key: s, nombre: s })),
            temas: detalle.temas.map((t) => ({ key: t.etiqueta, etiqueta: t.etiqueta, cantidad: t.cantidad })),
            comentarios: detalle.comentarios.map((c) => ({
                id: c.id,
                texto: c.texto,
                origen: [c.cuenta, c.tipo, c.solucion, formatearFecha(c.fecha)].filter(Boolean).join(' · ')
            }))
        };
    }

    /** Las encuestas que dan el promedio de la persona elegida (las mismas que cuenta el ranking). */
    get encuestasPersona() {
        const a = this.activo;
        if (!a) return [];
        return encuestasDeAsesor(this.registros, a.nombre, this.rol).map((e) => {
            const zona = zonaDe(Number(e.valor), ZONAS_CALIFICACION);
            return {
                ...e,
                fechaTexto: formatearFecha(e.fecha),
                calificacion: `${Number(e.valor).toFixed(1)}/10`,
                estiloEstado: `background:${zona.color}`,
                estado: zona.etiqueta.split(' · ')[0],
                contexto: [e.tipo, e.solucion].filter(Boolean).join(' · '),
                etiquetaAbrir: `Ver la encuesta de ${e.cuenta}`
            };
        });
    }

    get recientes() {
        return this.encuestasPersona.slice(0, RECIENTES);
    }

    get hayMasEncuestas() {
        return this.encuestasPersona.length > RECIENTES;
    }

    get textoVerMas() {
        return `Ver las ${this.encuestasPersona.length - RECIENTES} restantes`;
    }

    get tituloEncuestas() {
        return `Encuestas que dan el promedio de ${this.activo?.nombre || ''}`;
    }

    get subtituloEncuestas() {
        const n = this.encuestasPersona.length;
        return `${n} ${n === 1 ? 'encuesta contestada' : 'encuestas contestadas'} con los filtros actuales · de la más reciente a la más antigua`;
    }

    get hayTemas() {
        return this.perfil.temas.length > 0;
    }

    get hayComentarios() {
        return this.perfil.comentarios.length > 0;
    }

    manejarRol(evento) {
        this.rol = evento.currentTarget.dataset.rol;
        this.elegido = undefined;
        this.verTodas = false;
        // el contenedor cambia el filtro de área: especialistas = Centro de Especialidad, ejecutivos = Clientes Felices
        this.dispatchEvent(new CustomEvent('cambiorol', { detail: { rol: this.rol } }));
    }

    manejarSeleccion(evento) {
        this.elegido = evento.currentTarget.dataset.nombre;
        this.verTodas = false;
    }

    manejarVerTodas() {
        this.verTodas = true;
        this.enfocarCerrar = true;
    }

    cerrarTodas() {
        this.verTodas = false;
        Promise.resolve().then(() => this.template.querySelector('.ver-mas')?.focus());
    }

    manejarTeclaModal(evento) {
        if (evento.key === 'Escape' && this.verTodas) {
            evento.stopPropagation();
            this.cerrarTodas();
        }
    }

    /** Abre la encuesta en el Explorador (el contenedor cambia de sección). */
    manejarAbrirEncuesta(evento) {
        const id = evento.currentTarget.dataset.id;
        this.verTodas = false;
        this.dispatchEvent(new CustomEvent('abrirencuesta', { detail: { id, nombre: this.activo?.nombre, rol: this.rol } }));
    }
}