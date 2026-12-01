import { LightningElement, api } from 'lwc';
import LOGO_BRIVE from '@salesforce/resourceUrl/brive_logo';
import {
    TIPO,
    MAX_COMENTARIO,
    respuestaInicial,
    aplicarCambio,
    claveDeFrases,
    frasesDe,
    validarPantalla,
    armarEnvio,
    pantallasVisibles,
    podarMejora,
    seccionesAMejorar
} from 'c/encuestaPasosUtil';

/** Textos del panel lateral si la definición no trae los suyos. */
const LATERAL_POR_DEFECTO = {
    kicker: 'Hablemos de lo que sigue',
    titulo: 'Tu voz nos ayuda a avanzar.',
    descripcion: 'Queremos acompañarte mejor, y todo empieza por escucharte.',
    pie: 'Una encuesta breve, una conversación valiosa.'
};

/**
 * Encuesta de calidad por pantallas: una pregunta a la vez, pensada para contestarse en un par de minutos
 * desde el celular. Flujo: bienvenida con los datos del cliente -> una pantalla por pregunta -> gracias.
 * Cada pantalla es una calificación con estrellas, una opción (Sí / Parcialmente / No) o una lista de temas, y
 * según lo que el cliente elija se le ofrecen frases para tocar (ver `c/encuestaPasosUtil`).
 *
 * Este componente solo presenta y recoge respuestas; no llama a Apex. Quien lo use le entrega:
 *  - `definicion`: { titulo, lateral?, pantallas[] } (forma documentada en encuestaPasosUtil.js)
 *  - `cliente`: { nombre, empresa, correo, consultor, solucion?, vence?, objetivos? } ya conocidos por el servidor
 *    (`objetivos` es el arreglo de objetivos de compra del programa; se recuerdan en las pantallas con `mostrarObjetivos`)
 *  - `enviando`, `errorEnvio`, `enviada`: estado del envío, que maneja quien lo usa
 * y escucha el evento `enviar` con `detail: { nombre, respuestas }`.
 */
const TITULOS_SIN_CONTEXTO = new Set(['Tu capacitación', 'Tu implementación', 'Tu proyecto']);

export default class EncuestaPasos extends LightningElement {
    @api enviando = false;
    @api errorEnvio = '';
    @api enviada = false;
    /** Cargando la encuesta: se muestra un esqueleto dentro de la misma tarjeta. */
    @api cargando = false;
    /** { titulo, detalle, ok? }: en vez de la encuesta se muestra este aviso (ya contestada, vencida, error...). */
    @api aviso = null;

    /**
     * Errores que devolvió el servidor, por clave de pregunta. Al recibirlos se lleva al cliente a la primera pantalla
     * con error y se le muestra ahí qué falta (el servidor es quien manda; esto es solo presentación).
     */
    @api
    get erroresServidor() {
        return this._erroresServidor;
    }
    set erroresServidor(valor) {
        this._erroresServidor = valor || {};
        const claves = Object.keys(this._erroresServidor);
        if (!claves.length) {
            return;
        }
        const indice = this.pantallas.findIndex((p) => claves.includes(p.codigo));
        if (indice >= 0) {
            this.paso = indice;
            this.iniciada = true;
            this.comentarioAbierto = false;
            this.errorPantalla = '';
            this.irAlError = true;
        }
    }

    @api
    get definicion() {
        return this._definicion;
    }
    set definicion(valor) {
        this._definicion = valor || { titulo: '', pantallas: [] };
        this.respuestas = {};
        this._definicion.pantallas.forEach((p) => {
            this.respuestas[p.codigo] = respuestaInicial(p);
        });
        this.paso = 0;
        this.iniciada = false;
    }

    @api
    get cliente() {
        return this._cliente;
    }
    set cliente(valor) {
        this._cliente = valor || {};
        this.nombre = this._cliente.nombre || '';
    }

    _definicion = { titulo: '', pantallas: [] };
    _erroresServidor = {};
    /** Mensaje de la pantalla actual tras tocar "Continuar" sin contestar lo obligatorio. */
    errorPantalla = '';
    irAlError = false;
    _cliente = {};

    /** false = pantalla de bienvenida. */
    iniciada = false;
    paso = 0;
    respuestas = {};
    nombre = '';
    editandoNombre = false;
    /** Tarjeta de comentario abierta (se cierra al cambiar de pantalla). */
    comentarioAbierto = false;
    enfocarComentario = false;
    /** Tras cambiar de pantalla, en el próximo render se lleva el foco al título. */
    irAlInicio = false;

    urlLogo = LOGO_BRIVE;
    maxComentario = MAX_COMENTARIO;

    // ---- Datos para la plantilla -------------------------------------------------

    /** Las pantallas que se muestran ahora (el paso de mejora solo si alguna sección lo pide). */
    get pantallas() {
        return pantallasVisibles(this._definicion.pantallas, this.respuestas);
    }
    get pantalla() {
        return this.pantallas[this.paso];
    }
    get esUltima() {
        return this.paso === this.pantallas.length - 1;
    }
    /** En las encuestas de capacitación, implementación y proyecto el título ya se repite en el panel y el pie: no se pone también arriba a la derecha. */
    get mostrarContexto() {
        return !TITULOS_SIN_CONTEXTO.has(this._definicion.titulo);
    }
    get tituloGeneral() {
        return this._definicion.titulo || 'Encuesta de experiencia';
    }
    /** Panel gris de la izquierda: el mensaje de la encuesta; en cada sección con aspectos, ahí mismo va la ayuda de qué se está calificando. */
    get lateral() {
        const base = { ...LATERAL_POR_DEFECTO, ...(this._definicion.lateral || {}) };
        const explica = this.mostrarPreguntas ? this.pantalla?.explica : '';
        return explica ? { ...base, descripcion: explica } : base;
    }
    get bienvenida() {
        return (
            this._definicion.bienvenida ||
            'Queremos conocer tu experiencia con Brivé y cómo fue el acompañamiento de tu ejecutivo. ¿Nos compartes tu opinión?'
        );
    }
    get hayAviso() {
        return Boolean(this.aviso);
    }
    get avisoOk() {
        return Boolean(this.aviso && this.aviso.ok);
    }
    get avisoEtiqueta() {
        return this.avisoOk ? 'Encuesta completada' : 'Sobre tu enlace';
    }
    get enEncuesta() {
        return !this.cargando && !this.hayAviso && !this.enviada;
    }
    get mostrarBienvenida() {
        return this.enEncuesta && !this.iniciada;
    }
    get mostrarPreguntas() {
        return this.enEncuesta && this.iniciada;
    }

    // Bienvenida
    get primerNombre() {
        return (this.nombre || this._cliente.nombre || '').trim().split(/\s+/)[0];
    }
    /** Si se conoce el nombre se ofrece corregirlo; si no (asistente adicional), agregarlo. */
    get textoBotonNombre() {
        return this._cliente.nombre ? 'Corregir mi nombre' : 'Agregar mi nombre';
    }
    get saludo() {
        return this.primerNombre ? `Hola, ${this.primerNombre}.` : 'Hola.';
    }
    get gracias() {
        return this.primerNombre ? `¡Gracias, ${this.primerNombre}!` : '¡Gracias!';
    }
    get solucion() {
        return this._cliente.solucion || '';
    }
    get hayVence() {
        return Boolean(this._cliente.vence);
    }
    get vence() {
        return this._cliente.vence;
    }
    /** Datos que el servidor ya conoce, en el orden en que se muestran (los vacíos no aparecen). */
    get datosCliente() {
        const c = this._cliente;
        return [
            { etiqueta: 'Empresa', valor: c.empresa },
            { etiqueta: 'Solución', valor: c.solucion },
            { etiqueta: c.etiquetaReferencia || 'Servicio', valor: c.referencia },
            { etiqueta: 'Tipo de sesión', valor: c.tipoServicio },
            { etiqueta: c.rolConsultor || 'Ejecutivo de cuenta', valor: c.consultor },
            { etiqueta: 'Correo', valor: c.correo }
        ].filter((d) => d.valor);
    }
    get textoDuracion() {
        if (this._definicion.pantallas.some((p) => p.tipo === TIPO.DIMENSION)) {
            return `${this.pantallas.length} pasos · unos 2 minutos`;
        }
        return `${this.pantallas.length} preguntas · menos de 2 minutos`;
    }

    // Avance
    get textoPaso() {
        return `Paso ${this.paso + 1} de ${this.pantallas.length}`;
    }
    get porcentaje() {
        return Math.round(((this.paso + 1) / this.pantallas.length) * 100);
    }
    get textoPorcentaje() {
        return `${this.porcentaje}%`;
    }
    get estiloRelleno() {
        return `width: ${this.porcentaje}%`;
    }
    get etiquetasPaso() {
        return this.pantallas.map((p, i) => ({
            codigo: p.codigo,
            texto: p.etiqueta || `Paso ${i + 1}`,
            clase: i === this.paso ? 'etapa etapa-actual' : 'etapa'
        }));
    }

    // Navegación
    get textoVolver() {
        return this.paso === 0 ? 'Invitación' : 'Anterior';
    }
    get textoBoton() {
        if (this.enviando) {
            return 'Enviando…';
        }
        return this.esUltima ? 'Enviar respuestas' : 'Continuar';
    }
    /** Solo se bloquea mientras envía: si falta algo obligatorio, "Continuar" lo explica en la pantalla (ver `continuar`). */
    get botonDeshabilitado() {
        return this.enviando || !this.pantalla;
    }
    get tieneErrorEnvio() {
        return Boolean(this.errorEnvio);
    }

    /**
     * La pantalla actual con todo resuelto para pintarla (la plantilla no evalúa expresiones).
     * Va en una lista de un elemento para que, al cambiar de pantalla, el DOM se vuelva a crear y
     * arranque su animación de entrada sin restos de la pantalla anterior.
     */
    get vista() {
        const p = this.pantalla;
        if (!p) {
            return [];
        }
        const r = this.respuestas[p.codigo];
        const clave = claveDeFrases(p, r);
        const esEstrellas = p.tipo === TIPO.ESTRELLAS;
        const esOpciones = p.tipo === TIPO.OPCIONES;
        const esMultiple = p.tipo === TIPO.MULTIPLE;
        const esTemas = p.tipo === TIPO.TEMAS;
        const esDimension = p.tipo === TIPO.DIMENSION;
        const esMejora = p.tipo === TIPO.MEJORA;
        const extremos = p.extremos || ['', ''];
        const pregunta = p.pregunta || p.titulo;
        const objetivos = this._cliente.objetivos || [];
        // Descripción: la propia, o la pregunta cuando el título es un nombre corto del tema.
        const descripcion = p.descripcion || (esMejora ? p.ayuda : '') || (pregunta !== p.titulo ? pregunta : '');
        return [
            {
                codigo: p.codigo,
                eyebrow: `Paso ${this.paso + 1} · ${p.etiqueta || ''}`,
                esObligatoria: Boolean(p.obligatoria),
                textoObligatoria: p.obligatoria ? 'Obligatoria' : 'Opcional',
                claseObligatoria: p.obligatoria ? 'requisito requisito-obligatoria' : 'requisito',
                mensajeError: this.errorPantalla || this._erroresServidor[p.codigo] || '',
                hayError: Boolean(this.errorPantalla || this._erroresServidor[p.codigo]),
                titulo: p.titulo,
                pregunta,
                descripcion,
                esEstrellas,
                esOpciones,
                esMultiple,
                esTemas,
                esDimension,
                esMejora,
                // Aspectos y, de cada aspecto elegido, sus temas
                ...(esTemas ? this.vistaDeTemas(p, r) : {}),
                // Sección con preguntas de 0 a 10 y paso de mejora
                ...(esDimension ? this.vistaDeDimension(p, r) : {}),
                ...(esMejora ? this.vistaDeMejora(p, r) : {}),
                // Opción única
                opciones: (p.opciones || []).map((texto) => ({
                    texto,
                    detalle: (p.detalles && p.detalles[texto]) || '',
                    clase: r.valor === texto ? 'opcion opcion-marcada' : 'opcion',
                    marcada: r.valor === texto
                })),
                // Estrellas
                puntaje: r.puntaje,
                extremoMin: extremos[0],
                extremoMax: extremos[1],
                nota: p.nota || '',
                // Frases (según la respuesta) o lista de temas
                frases: esMultiple ? p.opciones : frasesDe(p, r),
                elegidas: esMultiple ? r.valores : r.frases || [],
                tituloFrases: esMultiple ? p.tituloFrasesFijo || '' : (p.tituloFrases && p.tituloFrases[clave]) || '',
                etiquetaFrases: esMultiple ? pregunta : 'Frases para elegir',
                ayudaFrases: p.ayudaFrases || 'Elige todas las que apliquen.',
                columnas: p.columnas || 1,
                inicial: esMultiple ? undefined : p.inicial,
                pasoFrases: esMultiple ? 0 : p.paso || 0,
                excluyente: p.excluyente,
                // El comentario aparece cuando ya hay una respuesta que comentar (en opción múltiple, siempre)
                hayComentario:
                    Boolean(p.comentario) &&
                    (esTemas || esDimension || (esMultiple ? !p.comentarioSiElige || r.valores.length > 0 : Boolean(clave))),
                tituloComentario: p.comentarioEtiqueta || 'Cuéntanos algo más',
                comentarioAbierto: this.comentarioAbierto,
                comentarioCerrado: !this.comentarioAbierto,
                ariaExpandido: this.comentarioAbierto ? 'true' : 'false',
                textoBotonComentario: this.comentarioAbierto ? 'Cerrar' : r.comentario.trim() ? 'Editar' : 'Escribir',
                subComentario: this.comentarioAbierto
                    ? 'Agrega un detalle breve para complementar tus respuestas.'
                    : r.comentario.trim()
                      ? `“${r.comentario.trim()}”`
                      : 'Opcional · abre este espacio para escribir.',
                etiquetaComentario: 'Cuéntanos más',
                placeholderComentario: p.comentarioPlaceholder || 'Comparte cualquier detalle que quieras agregar…',
                hayNota: Boolean(p.nota),
                // Recordatorio del objetivo de compra (solo si la pantalla lo pide y el programa tiene alguno)
                hayObjetivos: Boolean(p.mostrarObjetivos) && objetivos.length > 0,
                tituloObjetivos: objetivos.length > 1 ? 'Recordemos tus objetivos de compra' : 'Recordemos tu objetivo de compra',
                objetivos: objetivos.map((texto) => ({ texto }))
            }
        ];
    }

    /** Lo que pinta una pantalla TEMAS: los aspectos para elegir y, por cada aspecto elegido, su grupo de temas. */
    vistaDeTemas(p, r) {
        const maximo = p.maxTemas || 2;
        const aspectos = p.aspectos || [];
        return {
            tituloAspectos: p.pregunta,
            ayudaAspectos: p.ayudaAspectos || 'Elige todos los que apliquen.',
            aspectosOpciones: aspectos.map((a) => a.nombre),
            aspectosElegidos: r.valores,
            gruposTemas: r.valores
                .map((nombre) => aspectos.find((a) => a.nombre === nombre))
                .filter(Boolean)
                .map((a) => ({
                    nombre: a.nombre,
                    temas: a.temas,
                    elegidas: r.temas[a.nombre] || [],
                    maximo,
                    titulo: `${a.nombre}: ¿qué destacarías?`,
                    ayuda: `Elige hasta ${maximo}. Es opcional.`
                }))
        };
    }

    /** Lo que pinta una pantalla DIMENSION: cada pregunta con sus botones de 0 a 10 (o Sí / No). */
    vistaDeDimension(p, r) {
        const dadas = r.respuestas || {};
        return {
            preguntasDim: (p.preguntas || []).map((q) => {
                const esSiNo = q.formato === 'SINO';
                const valores = esSiNo ? ['Sí', 'No'] : [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
                return {
                    clave: q.clave,
                    numero: q.numero,
                    texto: q.texto,
                    claseOpciones: esSiNo ? 'dim-sino' : 'dim-escala',
                    opciones: valores.map((valor) => {
                        const marcada = dadas[q.clave] === valor;
                        return {
                            valor,
                            etiqueta: String(valor),
                            tipo: esSiNo ? 't' : 'n',
                            clase: marcada ? 'dim-valor dim-valor-marcado' : 'dim-valor',
                            presionado: marcada ? 'true' : 'false'
                        };
                    })
                };
            })
        };
    }

    /** Lo que pinta el paso MEJORA: los aspectos de cada sección que quedó por debajo del umbral. */
    vistaDeMejora(p, r) {
        const elegidos = r.aspectos || {};
        return {
            seccionesMejora: seccionesAMejorar(p, this._definicion.pantallas, this.respuestas).map((s) => ({
                codigo: s.dimension,
                titulo: `${s.nombre}: ¿qué podemos mejorar?`,
                aspectos: s.aspectos,
                elegidas: elegidos[s.dimension] || []
            }))
        };
    }

    renderedCallback() {
        // El textarea no recibe `value` desde la plantilla (LWC lo prohíbe): se sincroniza aquí al aparecer.
        const caja = this.template.querySelector('textarea');
        const pantalla = this.pantalla;
        if (caja && pantalla) {
            const guardado = this.respuestas[pantalla.codigo].comentario;
            if (caja.value !== guardado) {
                caja.value = guardado;
            }
        }
        if (this.irAlError) {
            this.irAlError = false;
            const aviso = this.template.querySelector('.error-pantalla');
            if (aviso) {
                aviso.scrollIntoView({ block: 'nearest' });
            }
        }
        if (this.enfocarComentario) {
            this.enfocarComentario = false;
            if (caja) {
                caja.focus();
            }
        }
        if (this.irAlInicio) {
            this.irAlInicio = false;
            const titulo = this.template.querySelector('.titulo-pantalla');
            if (titulo) {
                titulo.focus({ preventScroll: true });
                // El contenido de la pantalla anterior pudo quedar desplazado: se vuelve al inicio dentro del panel.
                const zona = this.template.querySelector('.panel-scroll');
                if (zona) {
                    zona.scrollTop = 0;
                }
                // La página solo se desplaza si el panel quedó fuera de la vista (celular, donde la tarjeta es más alta
                // que la pantalla). En escritorio la tarjeta cabe, y desplazar cortaría el logo.
                const panel = this.template.querySelector('.panel');
                if (panel && panel.getBoundingClientRect().top < 0) {
                    panel.scrollIntoView({ block: 'start' });
                }
            }
        }
    }

    // ---- Eventos de cada pantalla ------------------------------------------------

    cambiar(cambio) {
        const p = this.pantalla;
        this.errorPantalla = '';
        if (this._erroresServidor[p.codigo]) {
            const { [p.codigo]: _quitado, ...restantes } = this._erroresServidor;
            this._erroresServidor = restantes;
        }
        const nuevas = {
            ...this.respuestas,
            [p.codigo]: aplicarCambio(p, this.respuestas[p.codigo], cambio)
        };
        // Si una sección deja de pedir mejora, los aspectos que se habían elegido se descartan.
        this.respuestas = podarMejora(this._definicion.pantallas, nuevas);
    }

    manejarEstrellas(event) {
        this.cambiar({ puntaje: event.detail.puntaje });
    }
    manejarOpcion(event) {
        this.cambiar({ valor: event.target.value });
    }
    manejarFrases(event) {
        const campo = this.pantalla.tipo === TIPO.MULTIPLE ? 'valores' : 'frases';
        this.cambiar({ [campo]: event.detail.elegidas });
    }
    manejarAspectos(event) {
        this.cambiar({ valores: event.detail.elegidas });
    }
    manejarTemasDeAspecto(event) {
        const aspecto = event.currentTarget.dataset.aspecto;
        const actuales = this.respuestas[this.pantalla.codigo].temas;
        this.cambiar({ temas: { ...actuales, [aspecto]: event.detail.elegidas } });
    }
    manejarValorDimension(event) {
        const { clave, valor, tipo } = event.currentTarget.dataset;
        const actuales = this.respuestas[this.pantalla.codigo].respuestas || {};
        this.cambiar({ respuestas: { ...actuales, [clave]: tipo === 'n' ? Number(valor) : valor } });
    }
    manejarAspectosMejora(event) {
        const seccion = event.currentTarget.dataset.seccion;
        const actuales = this.respuestas[this.pantalla.codigo].aspectos || {};
        this.cambiar({ aspectos: { ...actuales, [seccion]: event.detail.elegidas } });
    }
    manejarComentario(event) {
        this.cambiar({ comentario: event.target.value });
    }
    alternarComentario() {
        this.comentarioAbierto = !this.comentarioAbierto;
        this.enfocarComentario = this.comentarioAbierto;
    }
    cerrarComentario() {
        this.comentarioAbierto = false;
    }
    manejarNombre(event) {
        this.nombre = event.target.value;
    }
    editarNombre() {
        this.editandoNombre = true;
    }

    // ---- Navegación --------------------------------------------------------------

    comenzar() {
        this.comentarioAbierto = false;
        this.iniciada = true;
        this.irAlInicio = true;
    }

    atras() {
        this.comentarioAbierto = false;
        this.errorPantalla = '';
        if (this.paso === 0) {
            this.iniciada = false;
        } else {
            this.paso -= 1;
        }
        this.irAlInicio = true;
    }

    continuar() {
        if (this.botonDeshabilitado) {
            return;
        }
        const p = this.pantalla;
        const error = validarPantalla(p, this.respuestas[p.codigo]);
        if (error) {
            this.errorPantalla = error;
            this.irAlError = true;
            return;
        }
        if (!this.esUltima) {
            this.errorPantalla = '';
            this.comentarioAbierto = false;
            this.paso += 1;
            this.irAlInicio = true;
            return;
        }
        this.dispatchEvent(
            new CustomEvent('enviar', {
                detail: { nombre: this.nombre.trim(), respuestas: armarEnvio(this._definicion.pantallas, this.respuestas) }
            })
        );
    }
}