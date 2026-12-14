import { LightningElement, api } from 'lwc';
import enviarExpress from '@salesforce/apex/EncuestaCEController.enviarExpress';

const MAX_TEMAS = 2;

const etiquetaDe = (v) => (v <= 2 ? 'Muy malo' : v <= 4 ? 'Malo' : v <= 6 ? 'Regular' : v <= 8 ? 'Bueno' : 'Excelente');
const llenado = (puntaje, pos) => Math.min(1, Math.max(0, (puntaje - (pos - 1) * 2) / 2));
const textoEstrellas = (p) => (p ? String(p / 2).replace('.', ',') + ' de 5' : '');
const puntajeDeFraccion = (f) => Math.min(10, Math.max(1, Math.ceil(f * 10)));

/** Frases visibles: `inicial` al principio y `paso` más por cada una elegida; una elegida nunca se esconde. */
function visibles(frases, elegidas, inicial, paso) {
    const ultima = Math.max(-1, ...elegidas.map((f) => frases.indexOf(f)));
    return frases.slice(0, Math.min(frases.length, Math.max(inicial + paso * elegidas.length, ultima + 1)));
}

/**
 * Encuesta express (capacitación, implementación o proyecto) con el diseño de la propuesta 2: tarjeta con panel lateral,
 * una pregunta por pantalla, estrellas de media en media (1 a 10), aspectos y temas en burbujas, comentario plegable,
 * avance por pasos y pantalla de gracias. La contiene `encuestaCeFormulario`, que le pasa la vista y el token.
 */
export default class EncuestaCeExpress extends LightningElement {
    @api token;
    @api vista;
    @api logo;

    paso = -1;
    cal = 0;
    vistaPrevia = 0;
    aspectosElegidos = [];
    temasElegidos = {};
    comentario = '';
    comentarioAbierto = false;
    editandoNombre = false;
    nombre;
    cargo;
    error = '';
    enviando = false;
    enviado = false;

    arrastrando = false;
    inicioX = 0;
    enfocarTitulo = false;

    // ---- Datos de la vista -------------------------------------------------------

    get express() {
        return this.vista?.express || {};
    }
    get esCapacitacion() {
        return this.express.servicio === 'Capacitación';
    }
    get esProyecto() {
        return this.express.ejecucion === 'Proyecto';
    }
    get nombreCompleto() {
        return this.nombre !== undefined ? this.nombre : this.express.nombre || '';
    }
    /** Asistente adicional: no es el contacto del registro, así que pone su nombre y su cargo. */
    get esAdicional() {
        return this.express.adicional === true;
    }
    get cargoCompleto() {
        return this.cargo !== undefined ? this.cargo : this.express.cargo || '';
    }
    get datosAdicionalCompletos() {
        return !this.esAdicional || (this.nombreCompleto.trim() !== '' && this.cargoCompleto.trim() !== '');
    }
    get comenzarDeshabilitado() {
        return !this.datosAdicionalCompletos;
    }
    get textoAdicional() {
        return `Participas en esta ${this.articulo} sin ser el contacto principal: solo se prellenó lo que el registro permite compartir. Completa tus datos.`;
    }
    get primerNombre() {
        return this.nombreCompleto.trim().split(/\s+/)[0];
    }
    get servicioTexto() {
        return this.esCapacitacion ? 'Capacitación' : this.express.ejecucion || 'Implementación';
    }
    get contexto() {
        return `${this.servicioTexto} · ${this.express.solucion || ''}`;
    }
    get articulo() {
        return this.esCapacitacion ? 'capacitación' : this.esProyecto ? 'proyecto' : 'implementación';
    }
    get esta() {
        return (this.esProyecto ? 'este ' : 'esta ') + this.articulo;
    }
    get lugar() {
        return this.esCapacitacion ? 'la capacitación' : this.esProyecto ? 'el proyecto' : 'la implementación';
    }
    get especialista() {
        return this.express.responsable || 'tu especialista';
    }
    get saludo() {
        return this.primerNombre ? `Hola, ${this.primerNombre}.` : 'Hola.';
    }
    get gracias() {
        return this.primerNombre ? `¡Gracias, ${this.primerNombre}!` : '¡Gracias!';
    }
    get textoInvitacion() {
        return `Queremos conocer tu experiencia con ${this.especialista} en ${this.lugar}${this.express.solucion ? ' de ' + this.express.solucion : ''}. Tu calificación y lo que nos cuentes nos ayudan a mejorar. ¿Nos compartes tu opinión?`;
    }
    get datos() {
        const e = this.express;
        return [
            { clave: 'empresa', etiqueta: 'Empresa', valor: e.empresa },
            { clave: 'solucion', etiqueta: 'Solución', valor: e.solucion },
            { clave: 'serv', etiqueta: 'Tipo de servicio', valor: this.esCapacitacion ? e.tipoServicio : null },
            { clave: 'esp', etiqueta: 'Especialista', valor: e.responsable },
            { clave: 'correo', etiqueta: 'Correo', valor: e.correo }
        ].filter((d) => d.valor);
    }
    get vence() {
        const v = this.express.vence;
        return v ? new Intl.DateTimeFormat('es-MX', { day: 'numeric', month: 'long', year: 'numeric' }).format(new Date(v)) : '';
    }

    // ---- Pantallas ---------------------------------------------------------------

    get pantallas() {
        const p = [
            { k: 'cal', etiqueta: 'Calificación' },
            { k: 'asp', etiqueta: 'Aspectos' }
        ];
        if (this.aspectosElegidos.length) {
            p.push({ k: 'temas', etiqueta: 'Temas' });
        }
        p.push({ k: 'com', etiqueta: 'Comentario' });
        return p;
    }
    get indice() {
        return Math.min(this.paso, this.pantallas.length - 1);
    }
    get actual() {
        return this.pantallas[this.indice];
    }
    get esBienvenida() {
        return !this.enviado && this.paso === -1;
    }
    get esPregunta() {
        return !this.enviado && this.paso >= 0;
    }
    get esGracias() {
        return this.enviado;
    }
    get esCal() {
        return this.actual.k === 'cal';
    }
    get esAsp() {
        return this.actual.k === 'asp';
    }
    get esTemas() {
        return this.actual.k === 'temas';
    }
    get esCom() {
        return this.actual.k === 'com';
    }
    get esUltima() {
        return this.indice === this.pantallas.length - 1;
    }
    get titulo() {
        const k = this.actual.k;
        if (k === 'cal') return `¿Qué tan satisfecho estás con ${this.especialista} en ${this.esta}?`;
        if (k === 'asp') return this.preguntaAspectos;
        if (k === 'temas') return 'Temas específicos';
        return 'Cuéntanos más';
    }
    get descripcion() {
        const k = this.actual.k;
        if (k === 'cal') return this.express.solucion || '';
        if (k === 'asp') return `Calificaste ${this.cal} de 10 (${etiquetaDe(this.cal)}). Elige los que quieras, o ninguno.`;
        if (k === 'temas') return 'Elige hasta 2 temas por aspecto.';
        return '';
    }
    get preguntaAspectos() {
        return this.cal <= 6 ? '¿Qué podríamos mejorar?' : this.cal <= 8 ? '¿Qué faltó para el 10?' : '¿Qué fue lo mejor?';
    }
    get textoAtras() {
        return this.indice === 0 ? 'Invitación' : 'Anterior';
    }
    get textoSiguiente() {
        return this.enviando ? 'Enviando…' : this.esUltima ? 'Enviar respuestas' : 'Continuar';
    }
    get siguienteDeshabilitado() {
        return this.enviando || (this.esCal && !this.cal);
    }
    get porcentaje() {
        return Math.round(((this.indice + 1) / this.pantallas.length) * 100);
    }
    get estiloAvance() {
        return `width:${this.porcentaje}%`;
    }
    get textoPaso() {
        return `Paso ${this.indice + 1} de ${this.pantallas.length}`;
    }
    get etapas() {
        return this.pantallas.map((p, i) => ({
            etiqueta: p.etiqueta,
            clase: 'cf-etapa' + (i === this.indice ? ' cf-actual' : '')
        }));
    }
    get textoDuracion() {
        return '1 obligatoria + 3 opcionales · menos de 1 minuto';
    }

    // ---- Estrellas ---------------------------------------------------------------

    get estrellas() {
        const v = this.vistaPrevia || this.cal;
        return [1, 2, 3, 4, 5].map((pos) => ({ pos, estilo: `width:${llenado(v, pos) * 100}%` }));
    }
    get lecturaEstrellas() {
        const v = this.vistaPrevia || this.cal;
        return v ? `${textoEstrellas(v)} · ${v} de 10 · ${etiquetaDe(v)}` : '';
    }
    get sinLectura() {
        return !(this.vistaPrevia || this.cal);
    }
    get valorTexto() {
        return this.cal ? `${this.cal} de 10, ${etiquetaDe(this.cal)}` : 'Sin calificar';
    }

    puntajeEn(event) {
        const caja = event.currentTarget.getBoundingClientRect();
        return puntajeDeFraccion((event.clientX - caja.left) / caja.width);
    }
    fijar(n) {
        if (n !== this.cal) {
            this.cal = n;
            this.error = '';
        }
    }
    alPresionar(event) {
        this.inicioX = event.clientX;
        this.arrastrando = false;
        if (event.pointerType !== 'touch') {
            this.arrastrando = true;
            event.currentTarget.setPointerCapture(event.pointerId);
            this.fijar(this.puntajeEn(event));
        }
    }
    alMover(event) {
        if (event.pointerType === 'touch') {
            if (Math.abs(event.clientX - this.inicioX) > 6) this.arrastrando = true;
            if (this.arrastrando) this.fijar(this.puntajeEn(event));
        } else if (this.arrastrando) {
            this.fijar(this.puntajeEn(event));
        } else {
            this.vistaPrevia = this.puntajeEn(event);
        }
    }
    alSoltar(event) {
        if (event.pointerType === 'touch' && !this.arrastrando) this.fijar(this.puntajeEn(event));
        this.arrastrando = false;
    }
    alSalir() {
        this.arrastrando = false;
        this.vistaPrevia = 0;
    }
    alTeclear(event) {
        const pasos = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 };
        let n = null;
        if (event.key in pasos) n = (this.cal || 0) + pasos[event.key];
        else if (event.key === 'Home') n = 1;
        else if (event.key === 'End') n = 10;
        if (n !== null) {
            event.preventDefault();
            this.fijar(Math.min(10, Math.max(1, n)));
        }
    }

    // ---- Aspectos y temas --------------------------------------------------------

    get burbujasAspectos() {
        return (this.express.aspectos || []).map((a) => {
            const on = this.aspectosElegidos.includes(a.nombre);
            return { clave: a.nombre, texto: a.nombre, on, clase: 'cf-burbuja' + (on ? ' cf-marcada' : '') };
        });
    }
    get bloquesTemas() {
        return this.aspectosElegidos.map((nombre) => {
            const lista = (this.express.aspectos || []).find((a) => a.nombre === nombre)?.temas || [];
            const sel = this.temasElegidos[nombre] || [];
            const ver = visibles(lista, sel, lista.length > 5 ? 4 : lista.length, 2);
            return {
                nombre,
                contador: `${sel.length}/${MAX_TEMAS}`,
                burbujas: ver.map((t) => {
                    const on = sel.includes(t);
                    const bloq = !on && sel.length >= MAX_TEMAS;
                    return {
                        clave: nombre + '|' + t,
                        aspecto: nombre,
                        texto: t,
                        on,
                        bloq,
                        clase: 'cf-burbuja' + (on ? ' cf-marcada' : '') + (bloq ? ' cf-desactivada' : '')
                    };
                })
            };
        });
    }
    alternarAspecto(event) {
        const nombre = event.currentTarget.dataset.f;
        if (this.aspectosElegidos.includes(nombre)) {
            this.aspectosElegidos = this.aspectosElegidos.filter((a) => a !== nombre);
            const { [nombre]: _q, ...resto } = this.temasElegidos;
            this.temasElegidos = resto;
        } else {
            this.aspectosElegidos = [...this.aspectosElegidos, nombre];
        }
    }
    alternarTema(event) {
        const { aspecto, tema } = event.currentTarget.dataset;
        const actuales = this.temasElegidos[aspecto] || [];
        let nuevos;
        if (actuales.includes(tema)) {
            nuevos = actuales.filter((t) => t !== tema);
        } else if (actuales.length < MAX_TEMAS) {
            nuevos = [...actuales, tema];
        } else {
            return;
        }
        this.temasElegidos = { ...this.temasElegidos, [aspecto]: nuevos };
    }

    // ---- Comentario --------------------------------------------------------------

    get hayComentario() {
        return this.comentario.trim().length > 0;
    }
    get subComentario() {
        if (this.comentarioAbierto) return 'Agrega un detalle breve para complementar tus respuestas.';
        return this.hayComentario ? '“' + this.comentario.trim() + '”' : 'Opcional · abre este espacio para escribir.';
    }
    get textoBotonComentario() {
        return this.comentarioAbierto ? 'Cerrar' : this.hayComentario ? 'Editar' : 'Escribir';
    }
    get ariaAbierto() {
        return this.comentarioAbierto ? 'true' : 'false';
    }
    get mostrarLapiz() {
        return !this.comentarioAbierto;
    }
    alternarComentario() {
        this.comentarioAbierto = !this.comentarioAbierto;
        if (this.comentarioAbierto) {
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => this.template.querySelector('textarea')?.focus(), 0);
        }
    }
    cerrarComentario() {
        this.comentarioAbierto = false;
    }
    alEscribir(event) {
        this.comentario = event.target.value;
    }

    // ---- Nombre ------------------------------------------------------------------

    editarNombre() {
        this.editandoNombre = true;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => this.template.querySelector('.cf-campo-nombre')?.focus(), 0);
    }
    alCambiarNombre(event) {
        this.nombre = event.target.value;
    }
    alCambiarNombreAdicional(event) {
        this.nombre = event.target.value;
    }
    alCambiarCargo(event) {
        this.cargo = event.target.value;
    }

    // ---- Navegación --------------------------------------------------------------

    ir(n) {
        this.paso = n;
        this.error = '';
        this.enfocarTitulo = true;
    }
    comenzar() {
        if (this.comenzarDeshabilitado) return;
        this.ir(0);
    }
    atras() {
        this.ir(this.indice - 1);
    }
    siguiente() {
        if (this.siguienteDeshabilitado) return;
        if (this.esUltima) {
            this.enviar();
        } else {
            this.ir(this.indice + 1);
        }
    }
    renderedCallback() {
        if (!this.enfocarTitulo) return;
        this.enfocarTitulo = false;
        const h1 = this.template.querySelector('h1');
        if (h1) {
            h1.focus({ preventScroll: true });
            h1.scrollIntoView({ block: 'start' });
        }
    }

    async enviar() {
        this.enviando = true;
        this.error = '';
        const temas = {};
        this.aspectosElegidos.forEach((a) => {
            if ((this.temasElegidos[a] || []).length) temas[a] = this.temasElegidos[a];
        });
        const datos = { calificacion: this.cal, aspectos: this.aspectosElegidos, temas, comentario: this.comentario.trim() };
        if (this.nombre !== undefined && this.nombre.trim()) datos.nombre = this.nombre.trim();
        if (this.esAdicional) {
            datos.nombre = this.nombreCompleto.trim();
            datos.cargo = this.cargoCompleto.trim();
        }
        try {
            const r = await enviarExpress({ token: this.token, datos });
            if (r.exito) {
                this.enviado = true;
                this.enfocarTitulo = true;
            } else {
                this.error = r.mensaje || 'No pudimos guardar tus respuestas.';
            }
        } catch (e) {
            this.error = 'No pudimos guardar tus respuestas. Intenta de nuevo.';
        } finally {
            this.enviando = false;
        }
    }
}
