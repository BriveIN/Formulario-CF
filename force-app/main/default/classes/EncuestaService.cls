/**
 * @description Lógica de todas las encuestas (Mes 3, Mes 6, Mes 9...). Un solo servicio para todas.
 *
 * Modelo:
 *  - `Encuesta__c`: una encuesta enviada a un cliente (token, datos precargados, estatus, puntaje).
 *  - `Respuesta_Encuesta__c`: una fila por pregunta contestada. No hay campos vacíos por encuestas que no aplican.
 *  - `Encuesta_Definicion__mdt` / `Encuesta_Pregunta__mdt`: el catálogo. Agregar o cambiar una encuesta es metadata, no código.
 *
 * Escala: 5 estrellas con medias = 1 a 10. NPS: 9-10 Promotor, 7-8 Pasivo, 1-6 Detractor.
 * Todo el acceso va en SYSTEM_MODE: el cliente es un guest user y el único control de acceso es el token.
 */
public inherited sharing class EncuestaService {
    public static final String ESTATUS_PENDIENTE = 'Pendiente';
    public static final String ESTATUS_ENVIADA = 'Enviada';
    public static final String ESTATUS_CONTESTADA = 'Contestada';
    public static final String ESTATUS_EXPIRADA = 'Expirada';
    public static final String ESTATUS_REEMPLAZADA = 'Reemplazada';
    public static final Integer DIAS_VIGENCIA_DEFAULT = 30;
    /** Tipo de pantalla: aspectos y, de cada uno elegido, sus temas (hasta `maxTemas`). Ver `validarTemas`. */
    public static final String TIPO_TEMAS = 'TEMAS';
    /** Sección con varias preguntas de 0 a 10 (o Sí/No) en una pantalla; su promedio puede entrar al puntaje. */
    public static final String TIPO_DIMENSION = 'DIMENSION';
    /** Paso condicional: aspectos a mejorar de las secciones cuyo promedio quedó en el umbral o por debajo (9.5 o menos). */
    public static final String TIPO_MEJORA = 'MEJORA';
    private static final Integer ESCALA_DIM_MIN = 0;
    private static final Integer ESCALA_DIM_MAX = 10;
    private static final Decimal UMBRAL_MEJORA_DEFECTO = 9.5;
    private static final Integer MAX_TEMAS_DEFAULT = 2;
    public static final String RUTA_SITIO = '/encuestas';
    /** Todas las calificaciones son de 1 a 10 (5 estrellas con medias). No existe el 0: sin calificar es "sin contestar". */
    public static final Integer PUNTAJE_MIN = 1;
    public static final Integer PUNTAJE_MAX = 10;
    /** Desde este puntaje (4 estrellas) se ofrecen frases positivas; por debajo, de mejora. */
    @TestVisible private static final Integer CORTE_POSITIVO = 8;
    private static final Integer MAX_COMENTARIO = 3000;
    private static final Integer MAX_NOMBRE = 120;
    private static final String SEPARADOR = ';';
    private static final List<String> MESES = new List<String>{
        'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
    };

    public class EncuestaException extends Exception {}

    // ------------------------------------------------------------------ Creación

    public static String generarToken() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(256));
    }

    public static String urlEncuesta(String token) {
        String host = URL.getOrgDomainUrl().getHost().replace('.my.salesforce.com', '.my.site.com');
        return 'https://' + host + RUTA_SITIO + '/?t=' + token;
    }

    public class ResultadoCreacion {
        /** Id del registro de origen (programa, capacitación o implementación) -> encuesta vigente (nueva o reutilizada). */
        public Map<Id, Encuesta__c> encuestas = new Map<Id, Encuesta__c>();
        public Map<Id, String> errores = new Map<Id, String>();
    }

    /** De dónde sale la encuesta (`Encuesta_Definicion__mdt.Origen__c`). */
    public static final String ORIGEN_PROGRAMA = 'Programa';
    public static final String ORIGEN_CAPACITACION = 'Capacitacion';
    public static final String ORIGEN_IMPLEMENTACION = 'Implementacion';

    /** Origen -> campo de `Encuesta__c` que guarda el Id del registro de origen. */
    private static final Map<String, String> CAMPO_ORIGEN = new Map<String, String>{
        ORIGEN_PROGRAMA => 'Programa__c', ORIGEN_CAPACITACION => 'Capacitacion__c', ORIGEN_IMPLEMENTACION => 'Implementacion__c'
    };
    /** Origen -> objeto del que se leen los datos. */
    private static final Map<String, String> OBJETO_ORIGEN = new Map<String, String>{
        ORIGEN_PROGRAMA => 'Programa_de_Acompa_amiento__c', ORIGEN_CAPACITACION => 'Capacitaci_n__c', ORIGEN_IMPLEMENTACION => 'Delivery_y_Desarrollo__c'
    };
    /** Origen -> campos que se leen del registro (SOQL dinámico: el objeto y sus campos no se validan al compilar). */
    private static final Map<String, String> CAMPOS_ORIGEN = new Map<String, String>{
        ORIGEN_PROGRAMA => 'Id, CuentaAsociada__c, Contacto__c, Contacto__r.Email, Propietario__r.Name, SolucionAdquirida__c, ObjetivosCompra__c',
        ORIGEN_CAPACITACION => 'Id, Name, Cuenta_Comercial__c, Contacto__c, Contacto__r.Email, Responsable_de_la_Capacitaci_n__c, Soluci_n_Adquirida__c, Tipo_de_sesion__c',
        ORIGEN_IMPLEMENTACION => 'Id, Name, Cuenta_Comercial__c, Contacto__c, Contacto__r.Email, Responsable_de_la_Implementaci_n__c, Soluci_n_adquirida__c'
    };
    /** Origen -> campo (sin "__c") del contacto al que se le manda la encuesta: en capacitación e implementación es el contacto RESPONSABLE, no el comercial. */
    private static final Map<String, String> CONTACTO_ORIGEN = new Map<String, String>{
        ORIGEN_PROGRAMA => 'Contacto', ORIGEN_CAPACITACION => 'Contacto', ORIGEN_IMPLEMENTACION => 'Contacto'
    };
    private static final Map<String, String> NOMBRE_ORIGEN = new Map<String, String>{
        ORIGEN_PROGRAMA => 'El programa', ORIGEN_CAPACITACION => 'La capacitación', ORIGEN_IMPLEMENTACION => 'La implementación'
    };

    /**
     * @description Devuelve la encuesta vigente de cada programa para la definición dada (por su nombre, p. ej. "Mes 3"),
     * reutilizando una Pendiente/Enviada sin vencer, salvo `forzarNueva`. Un programa con problemas no detiene a los demás.
     */
    public static ResultadoCreacion obtenerOCrearParaProgramas(Set<Id> programaIds, String definicion, Integer diasVigencia, Boolean forzarNueva) {
        return obtenerOCrear(programaIds, definicion, new Set<String>{ ORIGEN_PROGRAMA }, diasVigencia, forzarNueva);
    }

    /**
     * @description Igual que `obtenerOCrearParaProgramas` pero para las encuestas de satisfacción: parte de capacitaciones o
     * implementaciones/proyectos (la definición dice cuál: `Origen__c`). Contacto, cuenta, especialista (responsable), solución
     * y nombre del registro salen del propio registro. Un Id que no es del tipo de la definición queda en `errores`.
     */
    public static ResultadoCreacion obtenerOCrearParaRegistros(Set<Id> registroIds, String definicion, Integer diasVigencia, Boolean forzarNueva) {
        return obtenerOCrear(registroIds, definicion, new Set<String>{ ORIGEN_CAPACITACION, ORIGEN_IMPLEMENTACION }, diasVigencia, forzarNueva);
    }

    private static ResultadoCreacion obtenerOCrear(Set<Id> ids, String definicion, Set<String> origenesPermitidos, Integer diasVigencia, Boolean forzarNueva) {
        ResultadoCreacion resultado = new ResultadoCreacion();
        Encuesta_Definicion__mdt def = definicionPorNombre(definicion);
        if (def == null || def.Activa__c != true || !origenesPermitidos.contains(def.Origen__c)) {
            for (Id id : ids) {
                resultado.errores.put(id, 'La encuesta "' + definicion + '" no existe o no está activa.');
            }
            return resultado;
        }
        String origen = def.Origen__c;
        String campoOrigen = CAMPO_ORIGEN.get(origen);
        String objeto = OBJETO_ORIGEN.get(origen);
        Set<Id> deOtroTipo = new Set<Id>();
        Set<Id> propios = new Set<Id>();
        for (Id id : ids) {
            if (id.getSObjectType().getDescribe().getName() == objeto) {
                propios.add(id);
            } else {
                deOtroTipo.add(id);
            }
        }
        for (Id id : deOtroTipo) {
            resultado.errores.put(id, 'La encuesta "' + definicion + '" no corresponde a este tipo de registro.');
        }
        if (forzarNueva != true && !propios.isEmpty()) {
            for (Encuesta__c e : (List<Encuesta__c>) Database.queryWithBinds(
                'SELECT Id, Token__c, Estatus__c, ' + campoOrigen + ' FROM Encuesta__c WHERE ' + campoOrigen + ' IN :ids AND Definicion__c = :def ' +
                'AND Estatus__c IN (:pendiente, :enviada) AND (Fecha_Expiracion__c = NULL OR Fecha_Expiracion__c > :ahora) ORDER BY CreatedDate DESC',
                new Map<String, Object>{
                    'ids' => propios, 'def' => def.MasterLabel, 'pendiente' => ESTATUS_PENDIENTE,
                    'enviada' => ESTATUS_ENVIADA, 'ahora' => Datetime.now()
                }, AccessLevel.SYSTEM_MODE
            )) {
                Id registroId = (Id) e.get(campoOrigen);
                if (!resultado.encuestas.containsKey(registroId)) {
                    resultado.encuestas.put(registroId, e);
                }
            }
        }
        Set<Id> faltantes = new Set<Id>(propios);
        faltantes.removeAll(resultado.encuestas.keySet());
        if (faltantes.isEmpty()) {
            return resultado;
        }
        Map<Id, SObject> registros = new Map<Id, SObject>(Database.queryWithBinds(
            'SELECT ' + CAMPOS_ORIGEN.get(origen) + ' FROM ' + objeto + ' WHERE Id IN :ids',
            new Map<String, Object>{ 'ids' => faltantes }, AccessLevel.SYSTEM_MODE
        ));
        Integer dias = diasVigencia != null ? diasVigencia : (def.Dias_Vigencia__c != null ? def.Dias_Vigencia__c.intValue() : DIAS_VIGENCIA_DEFAULT);
        List<Encuesta__c> nuevas = new List<Encuesta__c>();
        for (Id registroId : faltantes) {
            SObject r = registros.get(registroId);
            SObject contacto = r?.getSObject(CONTACTO_ORIGEN.get(origen) + '__r');
            if (r == null) {
                resultado.errores.put(registroId, 'No se encontró el registro.');
            } else if (r.get(CONTACTO_ORIGEN.get(origen) + '__c') == null || String.isBlank((String) contacto?.get('Email'))) {
                resultado.errores.put(registroId, NOMBRE_ORIGEN.get(origen) + (origen == ORIGEN_PROGRAMA ? ' no tiene un contacto con correo electrónico.' : ' no tiene un contacto responsable con correo electrónico.'));
            } else {
                nuevas.add(armarEncuesta(origen, r, def, dias));
            }
        }
        if (!nuevas.isEmpty()) {
            Database.insert(nuevas, AccessLevel.SYSTEM_MODE);
            for (Encuesta__c e : nuevas) {
                resultado.encuestas.put((Id) e.get(campoOrigen), e);
            }
            reemplazarAnteriores(nuevas, def.MasterLabel, campoOrigen);
        }
        return resultado;
    }

    /**
     * @description Crea una encuesta NUEVA de una capacitación o implementación para una persona concreta: el contacto del
     * registro o un asistente adicional (que se identifica por su correo, sin contacto). Es la pieza de los "toques": cada
     * envío es una encuesta nueva con su propio plazo, y solo deja "Reemplazada" a la anterior sin contestar DE LA MISMA
     * PERSONA (no toca a los demás asistentes del mismo registro).
     * @param registroId Capacitación o implementación (la definición dice cuál).
     * @param definicion Nombre de la encuesta: "Satisfacción Capacitación", "Satisfacción Implementación" o "Satisfacción Proyecto".
     * @param correo Correo al que se manda el enlace.
     * @param adicional true = asistente adicional (sin contacto); false = contacto del registro.
     * @param toque Número de toque (1 a 3).
     * @throws IllegalArgumentException si la definición no aplica al registro o el registro no se encuentra.
     */
    public static Encuesta__c crearParaPersona(Id registroId, String definicion, String correo, Boolean adicional, Integer toque) {
        Encuesta_Definicion__mdt def = definicionPorNombre(definicion);
        if (def == null || def.Activa__c != true || (def.Origen__c != ORIGEN_CAPACITACION && def.Origen__c != ORIGEN_IMPLEMENTACION)) {
            throw new IllegalArgumentException('La encuesta "' + definicion + '" no existe o no está activa.');
        }
        String origen = def.Origen__c;
        String objeto = OBJETO_ORIGEN.get(origen);
        if (registroId == null || registroId.getSObjectType().getDescribe().getName() != objeto) {
            throw new IllegalArgumentException('La encuesta "' + definicion + '" no corresponde a este tipo de registro.');
        }
        List<SObject> registros = Database.queryWithBinds(
            'SELECT ' + CAMPOS_ORIGEN.get(origen) + ' FROM ' + objeto + ' WHERE Id = :id',
            new Map<String, Object>{ 'id' => registroId }, AccessLevel.SYSTEM_MODE
        );
        if (registros.isEmpty()) {
            throw new IllegalArgumentException('No se encontró el registro.');
        }
        Integer dias = def.Dias_Vigencia__c != null ? def.Dias_Vigencia__c.intValue() : DIAS_VIGENCIA_DEFAULT;
        Encuesta__c e = armarEncuesta(origen, registros[0], def, dias);
        e.Correo_Destinatario__c = correo;
        e.Numero_Toque__c = toque;
        if (adicional == true) {
            e.Es_Adicional__c = true;
            e.Contacto__c = null; // se identifica por su correo
        }
        if (toque != null && toque > 1) {
            // Los toques 2 y 3 caducan junto con el primero: la vigencia corre desde el primer envío, no desde cada toque.
            String campoPrimera = CAMPO_ORIGEN.get(origen);
            String filtroPrimera = adicional == true ? 'Es_Adicional__c = true AND Correo_Destinatario__c = :correo' : 'Es_Adicional__c = false';
            List<Encuesta__c> primeras = (List<Encuesta__c>) Database.queryWithBinds(
                'SELECT Fecha_Expiracion__c FROM Encuesta__c WHERE ' + campoPrimera + ' = :origenId AND Definicion__c = :definicion AND ' + filtroPrimera + ' ORDER BY CreatedDate ASC LIMIT 1',
                new Map<String, Object>{ 'origenId' => registroId, 'definicion' => def.MasterLabel, 'correo' => correo }, AccessLevel.SYSTEM_MODE
            );
            if (!primeras.isEmpty() && primeras[0].Fecha_Expiracion__c != null) {
                e.Fecha_Expiracion__c = primeras[0].Fecha_Expiracion__c;
            }
        }
        Database.insert(e, AccessLevel.SYSTEM_MODE);

        String campoOrigen = CAMPO_ORIGEN.get(origen);
        String filtroPersona = adicional == true ? 'Es_Adicional__c = true AND Correo_Destinatario__c = :correo' : 'Es_Adicional__c = false';
        List<Encuesta__c> anteriores = (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id FROM Encuesta__c WHERE ' + campoOrigen + ' = :origenId AND Definicion__c = :definicion AND ' + filtroPersona +
            ' AND Estatus__c IN (:pendiente, :enviada) AND Id != :nueva',
            new Map<String, Object>{ 'origenId' => registroId, 'definicion' => def.MasterLabel, 'correo' => correo,
                'pendiente' => ESTATUS_PENDIENTE, 'enviada' => ESTATUS_ENVIADA, 'nueva' => e.Id }, AccessLevel.SYSTEM_MODE
        );
        for (Encuesta__c a : anteriores) {
            a.Estatus__c = ESTATUS_REEMPLAZADA;
        }
        if (!anteriores.isEmpty()) {
            Database.update(anteriores, AccessLevel.SYSTEM_MODE);
        }
        return e;
    }

    /** Arma (sin insertar) la encuesta de un registro de origen con los datos que se precargan. */
    private static Encuesta__c armarEncuesta(String origen, SObject r, Encuesta_Definicion__mdt def, Integer dias) {
        Encuesta__c e = new Encuesta__c(
            Token__c = generarToken(), Definicion__c = def.MasterLabel, Area_Proceso__c = def.Area__c, Estatus__c = ESTATUS_PENDIENTE,
            Origen_Objeto__c = OBJETO_ORIGEN.get(origen), Contacto__c = (Id) r.get(CONTACTO_ORIGEN.get(origen) + '__c'),
            // Capacitación e Implementación/Proyecto caducan en días HÁBILES; los programas de acompañamiento, en días naturales.
            Fecha_Expiracion__c = origen == ORIGEN_PROGRAMA ? Datetime.now().addDays(dias) : EncuestaToques.sumarDiasHabiles(Datetime.now(), dias)
        );
        e.put(CAMPO_ORIGEN.get(origen), r.Id);
        if (origen == ORIGEN_PROGRAMA) {
            e.Cuenta__c = (Id) r.get('CuentaAsociada__c');
            e.Especialista__c = (String) r.getSObject('Propietario__r')?.get('Name');
            e.Solucion__c = (String) r.get('SolucionAdquirida__c');
            e.Objetivos_Compra__c = (String) r.get('ObjetivosCompra__c');
        } else if (origen == ORIGEN_CAPACITACION) {
            e.Cuenta__c = (Id) r.get('Cuenta_Comercial__c');
            e.Especialista__c = (String) r.get('Responsable_de_la_Capacitaci_n__c');
            e.Solucion__c = (String) r.get('Soluci_n_Adquirida__c');
            e.Referencia__c = abreviar((String) r.get('Name'), 255);
            e.Tipo_Servicio__c = (String) r.get('Tipo_de_sesion__c');
        } else {
            e.Cuenta__c = (Id) r.get('Cuenta_Comercial__c');
            e.Especialista__c = (String) r.get('Responsable_de_la_Implementaci_n__c');
            e.Solucion__c = (String) r.get('Soluci_n_adquirida__c');
            e.Referencia__c = abreviar((String) r.get('Name'), 255);
        }
        return e;
    }

    /** El enlace anterior del mismo registro y encuesta, sin contestar, deja de servir ("Reemplazada", no "Expirada"). */
    private static void reemplazarAnteriores(List<Encuesta__c> nuevas, String definicion, String campoOrigen) {
        Set<Id> origenes = new Set<Id>();
        Set<Id> idsNuevas = new Set<Id>();
        for (Encuesta__c e : nuevas) {
            origenes.add((Id) e.get(campoOrigen));
            idsNuevas.add(e.Id);
        }
        List<Encuesta__c> anteriores = (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id FROM Encuesta__c WHERE ' + campoOrigen + ' IN :origenes AND Definicion__c = :definicion ' +
            'AND Estatus__c IN (:pendiente, :enviada) AND Id NOT IN :idsNuevas',
            new Map<String, Object>{ 'origenes' => origenes, 'definicion' => definicion, 'pendiente' => ESTATUS_PENDIENTE,
                'enviada' => ESTATUS_ENVIADA, 'idsNuevas' => idsNuevas }, AccessLevel.SYSTEM_MODE
        );
        for (Encuesta__c e : anteriores) {
            e.Estatus__c = ESTATUS_REEMPLAZADA;
        }
        if (!anteriores.isEmpty()) {
            Database.update(anteriores, AccessLevel.SYSTEM_MODE);
        }
    }

    // ------------------------------------------------------------------ Lectura

    public static EncuestaDto.Vista obtenerVista(String token) {
        EncuestaDto.Vista vista = new EncuestaDto.Vista();
        Encuesta__c e = buscarPorToken(token, false);
        vista.estado = estadoDe(e);
        if (vista.estado != EncuestaDto.LISTA) {
            return vista;
        }
        Encuesta_Definicion__mdt def = definicionPorNombre(e.Definicion__c);
        if (def == null || def.Activa__c != true) {
            vista.estado = EncuestaDto.NO_ENCONTRADA;
            return vista;
        }
        List<Object> pantallas = new List<Object>();
        for (Encuesta_Pregunta__mdt p : preguntasActivas(def.DeveloperName)) {
            Map<String, Object> pantalla = configDe(p);
            pantalla.put('codigo', p.Clave__c);
            pantalla.put('tipo', p.Tipo__c);
            pantalla.put('obligatoria', p.Obligatoria__c == true);
            if (p.Tipo__c == TIPO_TEMAS) {
                pantalla.put('aspectos', aspectosDe(pantalla, e.Solucion__c)); // solo los temas que aplican a su solución
            }
            pantallas.add(pantalla);
        }
        Map<String, Object> lateral = new Map<String, Object>();
        putSiHay(lateral, 'kicker', def.Lateral_Kicker__c);
        putSiHay(lateral, 'titulo', def.Lateral_Titulo__c);
        putSiHay(lateral, 'descripcion', def.Lateral_Descripcion__c);
        putSiHay(lateral, 'pie', def.Lateral_Pie__c);
        vista.definicion = new Map<String, Object>{
            'titulo' => def.Titulo__c, 'bienvenida' => def.Bienvenida__c, 'lateral' => lateral, 'pantallas' => pantallas
        };

        EncuestaDto.Cliente c = new EncuestaDto.Cliente();
        c.nombre = e.Contacto_Nombre__c;
        c.empresa = e.Nombre_Comercial_de_la_Cuenta__c;
        c.correo = String.isNotBlank(e.Contacto_Correo__c) ? e.Contacto_Correo__c : e.Correo_Destinatario__c; // un asistente adicional no tiene contacto: va el correo al que se le mandó
        c.consultor = e.Especialista__c;
        c.solucion = e.Solucion__c;
        c.rolConsultor = def.Origen__c == ORIGEN_PROGRAMA ? 'Ejecutivo de cuenta' : 'Especialista';
        c.referencia = e.Referencia__c;
        Id origenId = e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c;
        if (origenId != null) {
            c.referencia = null; // el cliente no ve el nombre interno de su capacitación o implementación (sigue guardado en la encuesta para el dashboard)
        }
        c.etiquetaReferencia = String.isBlank(def.Etiqueta_Servicio__c) ? 'Servicio' : def.Etiqueta_Servicio__c;
        c.tipoServicio = e.Tipo_Servicio__c;
        if (e.Fecha_Expiracion__c != null) {
            Date d = e.Fecha_Expiracion__c.date();
            c.vence = d.day() + ' de ' + MESES[d.month() - 1] + ' de ' + d.year();
        }
        if (String.isNotBlank(e.Objetivos_Compra__c)) {
            for (String o : e.Objetivos_Compra__c.split(SEPARADOR)) {
                c.objetivos.add(o.trim());
            }
        }
        vista.cliente = c;
        return vista;
    }

    // ------------------------------------------------------------------ Escritura

    /**
     * @description Valida (todo del lado servidor) y guarda: una `Respuesta_Encuesta__c` por pregunta contestada, el puntaje
     * y la categoría NPS. Un enlace se contesta una sola vez. Si hay cualquier error no se guarda nada.
     */
    public static EncuestaDto.Resultado guardarRespuestas(String token, Map<String, Object> respuestas, String nombre) {
        EncuestaDto.Resultado resultado = new EncuestaDto.Resultado();
        Encuesta__c e = buscarPorToken(token, true); // FOR UPDATE: dos envíos simultáneos no pueden contestar ambos
        String estado = estadoDe(e);
        if (estado != EncuestaDto.LISTA) {
            resultado.mensaje = mensajePorEstado(estado);
            return resultado;
        }
        Encuesta_Definicion__mdt def = definicionPorNombre(e.Definicion__c);
        if (def == null || def.Activa__c != true) {
            resultado.mensaje = mensajePorEstado(EncuestaDto.NO_ENCONTRADA);
            return resultado;
        }
        Map<String, Object> enviadas = respuestas == null ? new Map<String, Object>() : respuestas;
        List<Respuesta_Encuesta__c> filas = new List<Respuesta_Encuesta__c>();
        List<Respuesta_Encuesta__c> detalle = new List<Respuesta_Encuesta__c>(); // una fila por aspecto y por tema elegido
        Decimal suma = 0;
        Integer n = 0;
        Decimal nps;
        Map<String, Decimal> promedios = new Map<String, Decimal>(); // promedio de cada DIMENSION ya validada (lo usa MEJORA)

        for (Encuesta_Pregunta__mdt p : preguntasActivas(def.DeveloperName)) {
            Map<String, Object> cfg = configDe(p);
            Map<String, Object> r = enviadas.get(p.Clave__c) instanceof Map<String, Object> ? (Map<String, Object>) enviadas.get(p.Clave__c) : new Map<String, Object>();
            Respuesta_Encuesta__c fila = new Respuesta_Encuesta__c(
                Clave_Pregunta__c = p.Clave__c, Pregunta__c = abreviar(String.valueOf(cfg.get('pregunta') ?? cfg.get('titulo') ?? p.Clave__c), 255)
            );
            String error = validar(p, cfg, r, fila, detalle, e.Solucion__c, promedios);
            if (error != null) {
                resultado.errores.put(p.Clave__c, error);
                continue;
            }
            if (fila.Valor_Numerico__c == null && fila.Valor_Texto__c == null && fila.Comentario__c == null) {
                if (p.Obligatoria__c == true) {
                    resultado.errores.put(p.Clave__c, 'Esta pregunta es obligatoria.');
                }
                continue;
            }
            if (fila.Valor_Numerico__c != null && p.Entra_En_Puntaje__c == true) {
                suma += fila.Valor_Numerico__c;
                n++;
            }
            if (fila.Valor_Numerico__c != null && p.Es_Nps__c == true) {
                nps = fila.Valor_Numerico__c;
            }
            filas.add(fila);
            filas.addAll(detalle);
            detalle.clear();
        }
        if (!resultado.errores.isEmpty()) {
            resultado.mensaje = 'Revisa las preguntas marcadas.';
            return resultado;
        }

        e.Estatus__c = ESTATUS_CONTESTADA;
        e.Fecha_Respuesta__c = Datetime.now();
        e.Puntaje__c = n == 0 ? null : (suma / n).setScale(1, RoundingMode.HALF_UP);
        e.Categoria__c = nps == null ? null : (nps >= 9 ? 'Promotor' : (nps >= 7 ? 'Pasivo' : 'Detractor'));
        if (String.isNotBlank(nombre) && nombre.trim() != e.Contacto_Nombre__c) {
            e.Nombre_Respondiente__c = abreviar(nombre.trim(), MAX_NOMBRE);
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Database.update(e, AccessLevel.SYSTEM_MODE);
            for (Respuesta_Encuesta__c f : filas) {
                f.Encuesta__c = e.Id;
            }
            Database.insert(filas, AccessLevel.SYSTEM_MODE);
        } catch (Exception ex) {
            Database.rollback(sp);
            throw ex;
        }
        resultado.exito = true;
        return resultado;
    }

    /** Valida la respuesta a una pantalla contra su configuración y llena la fila. @return mensaje de error o null. */
    private static String validar(Encuesta_Pregunta__mdt p, Map<String, Object> cfg, Map<String, Object> r, Respuesta_Encuesta__c fila, List<Respuesta_Encuesta__c> detalle, String solucion, Map<String, Decimal> promedios) {
        List<String> frasesElegidas = textos(r.get('frases'));
        String frasesPermitidas;
        if (p.Tipo__c == 'ESTRELLAS') {
            Object bruto = r.get('puntaje');
            if (bruto == null || String.valueOf(bruto) == '0') {
                return null;
            }
            String rango = 'Elige un puntaje de ' + PUNTAJE_MIN + ' a ' + PUNTAJE_MAX + '.';
            Integer puntaje;
            try {
                puntaje = Integer.valueOf(String.valueOf(bruto));
            } catch (Exception ex) {
                return rango;
            }
            if (puntaje < PUNTAJE_MIN || puntaje > PUNTAJE_MAX) {
                return rango;
            }
            fila.Valor_Numerico__c = puntaje;
            frasesPermitidas = puntaje >= CORTE_POSITIVO ? 'POSITIVO' : 'MEJORA';
        } else if (p.Tipo__c == 'OPCIONES') {
            String valor = r.get('valor') == null ? '' : String.valueOf(r.get('valor')).trim();
            if (valor == '') {
                return null;
            }
            if (!textos(cfg.get('opciones')).contains(valor)) {
                return 'Selecciona una opción de la lista.';
            }
            fila.Valor_Texto__c = valor;
            fila.Opcion__c = abreviar(valor, 255); // texto corto: el largo no se puede agrupar en reportes
            frasesPermitidas = valor;
        } else if (p.Tipo__c == 'MULTIPLE') {
            List<String> valores = textos(r.get('valores'));
            if (valores.isEmpty()) {
                return null;
            }
            Set<String> permitidas = new Set<String>(textos(cfg.get('opciones')));
            for (String v : valores) {
                if (!permitidas.contains(v)) {
                    return 'Selecciona una opción de la lista.';
                }
            }
            String excluyente = (String) cfg.get('excluyente');
            if (excluyente != null && valores.contains(excluyente) && valores.size() > 1) {
                return '"' + excluyente + '" no se combina con otras opciones.';
            }
            fila.Valor_Texto__c = String.join(valores, SEPARADOR);
            // Una fila por opción elegida (`<clave>_opcion`) para poder contarlas en reportes estándar.
            for (String v : new Set<String>(valores)) {
                detalle.add(new Respuesta_Encuesta__c(
                    Clave_Pregunta__c = p.Clave__c + '_opcion', Pregunta__c = fila.Pregunta__c, Opcion__c = abreviar(v, 255), Valor_Texto__c = v
                ));
            }
        } else if (p.Tipo__c == TIPO_TEMAS) {
            String errorTemas = validarTemas(p, cfg, r, fila, detalle, solucion);
            if (errorTemas != null) {
                return errorTemas;
            }
        } else if (p.Tipo__c == TIPO_DIMENSION) {
            String errorDim = validarDimension(p, cfg, r, fila, detalle, promedios);
            if (errorDim != null) {
                return errorDim;
            }
        } else if (p.Tipo__c == TIPO_MEJORA) {
            String errorMejora = validarMejora(p, cfg, r, fila, detalle, promedios);
            if (errorMejora != null) {
                return errorMejora;
            }
        } else {
            return 'Tipo de pregunta desconocido: ' + p.Tipo__c;
        }
        if (!frasesElegidas.isEmpty()) {
            Object grupos = cfg.get('frases');
            Set<String> ok = new Set<String>();
            if (frasesPermitidas != null && grupos instanceof Map<String, Object>) {
                ok.addAll(textos(((Map<String, Object>) grupos).get(frasesPermitidas)));
            }
            for (String f : frasesElegidas) {
                if (!ok.contains(f)) {
                    return 'Elige frases de la lista.';
                }
            }
            fila.Frases__c = String.join(frasesElegidas, SEPARADOR);
        }
        String comentario = r.get('comentario') == null ? '' : String.valueOf(r.get('comentario')).trim();
        if (comentario.length() > MAX_COMENTARIO) {
            return 'Máximo ' + MAX_COMENTARIO + ' caracteres.';
        }
        if (comentario != '') {
            fila.Comentario__c = comentario;
        }
        return null;
    }

    /**
     * Aspectos de una pantalla TEMAS con los temas que le tocan al cliente. Un aspecto puede traer `porSolucion`
     * ({ "Evaluatest": [...], "Evou": [...] }): si la solución del cliente contiene esa llave (sin importar mayúsculas) se usan
     * esos temas; si no, los de `temas`. Así el cliente nunca ve temas de otra solución.
     * @return Lista de { nombre, temas }, en el orden de la configuración.
     */
    @TestVisible
    private static List<Map<String, Object>> aspectosDe(Map<String, Object> cfg, String solucion) {
        List<Map<String, Object>> salida = new List<Map<String, Object>>();
        String sol = String.isBlank(solucion) ? '' : solucion.toLowerCase();
        Object crudos = cfg.get('aspectos');
        if (!(crudos instanceof List<Object>)) {
            return salida;
        }
        for (Object o : (List<Object>) crudos) {
            if (!(o instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> a = (Map<String, Object>) o;
            List<String> temas = textos(a.get('temas'));
            Object porSolucion = a.get('porSolucion');
            if (sol != '' && porSolucion instanceof Map<String, Object>) {
                Map<String, Object> mapa = (Map<String, Object>) porSolucion;
                for (String llave : mapa.keySet()) {
                    if (sol.contains(llave.toLowerCase())) {
                        temas = textos(mapa.get(llave));
                        break;
                    }
                }
            }
            salida.add(new Map<String, Object>{ 'nombre' => String.valueOf(a.get('nombre')), 'temas' => temas });
        }
        return salida;
    }

    /**
     * Pantalla TEMAS: `valores` = aspectos elegidos, `temas` = { aspecto: [temas] }. Todo debe existir en la configuración (para la
     * solución del cliente), los temas solo cuelgan de aspectos elegidos y hay un tope por aspecto (`maxTemas`, 2 por omisión).
     * Se guarda así, para poder contar en reportes estándar (los textos largos no se pueden agrupar):
     *  - `fila` (la pregunta): aspectos en `Valor_Texto__c`, un resumen legible en `Frases__c` y el comentario.
     *  - una fila `<clave>_aspecto` por aspecto elegido (`Grupo__c` y `Opcion__c` = el aspecto).
     *  - una fila `<clave>_tema` por tema elegido (`Grupo__c` = el aspecto, `Opcion__c` = el tema).
     * @return mensaje de error o null.
     */
    private static String validarTemas(Encuesta_Pregunta__mdt p, Map<String, Object> cfg, Map<String, Object> r, Respuesta_Encuesta__c fila,
                                       List<Respuesta_Encuesta__c> detalle, String solucion) {
        Map<String, Set<String>> permitidos = new Map<String, Set<String>>();
        for (Map<String, Object> a : aspectosDe(cfg, solucion)) {
            permitidos.put((String) a.get('nombre'), new Set<String>((List<String>) a.get('temas')));
        }
        List<String> aspectos = new List<String>();
        for (String a : textos(r.get('valores'))) {
            if (!permitidos.containsKey(a)) {
                return 'Elige aspectos de la lista.';
            }
            if (!aspectos.contains(a)) {
                aspectos.add(a);
            }
        }
        Object brutos = r.get('temas');
        Map<String, Object> porAspecto = brutos instanceof Map<String, Object> ? (Map<String, Object>) brutos : new Map<String, Object>();
        Integer maximo = cfg.get('maxTemas') == null ? MAX_TEMAS_DEFAULT : Integer.valueOf(cfg.get('maxTemas'));
        List<Respuesta_Encuesta__c> filas = new List<Respuesta_Encuesta__c>();
        List<String> resumen = new List<String>();
        for (String a : porAspecto.keySet()) {
            if (!aspectos.contains(a)) {
                return 'Hay temas de un aspecto que no elegiste.';
            }
        }
        for (String a : aspectos) {
            filas.add(new Respuesta_Encuesta__c(
                Clave_Pregunta__c = p.Clave__c + '_aspecto', Pregunta__c = fila.Pregunta__c, Grupo__c = a, Opcion__c = a, Valor_Texto__c = a
            ));
            List<String> elegidos = new List<String>();
            for (String t : textos(porAspecto.get(a))) {
                if (!permitidos.get(a).contains(t)) {
                    return 'Elige temas de la lista.';
                }
                if (!elegidos.contains(t)) {
                    elegidos.add(t);
                }
            }
            if (elegidos.size() > maximo) {
                return 'Elige hasta ' + maximo + ' temas por aspecto.';
            }
            for (String t : elegidos) {
                filas.add(new Respuesta_Encuesta__c(
                    Clave_Pregunta__c = p.Clave__c + '_tema', Pregunta__c = fila.Pregunta__c, Grupo__c = a, Opcion__c = abreviar(t, 255), Valor_Texto__c = t
                ));
            }
            resumen.add(elegidos.isEmpty() ? a : a + ': ' + String.join(elegidos, ', '));
        }
        if (!aspectos.isEmpty()) {
            fila.Valor_Texto__c = String.join(aspectos, SEPARADOR);
            fila.Frases__c = abreviar(String.join(resumen, ' · '), 3000);
        }
        detalle.addAll(filas);
        return null;
    }

    /**
     * Pantalla DIMENSION: una sección con varias preguntas. `respuestas` = { claveDePregunta: 0..10 } (o "Sí"/"No" si la pregunta
     * es de formato SINO). Todas las preguntas se contestan o ninguna. Se guarda así:
     *  - `fila` (la sección): si la pregunta del metadata tiene `Entra_En_Puntaje__c`, `Valor_Numerico__c` = promedio de sus
     *    preguntas de 0 a 10 y entra al puntaje con el mismo peso que las demás secciones; si no (el cierre), sus valores van
     *    como texto ("9 · 10") porque no tiene un promedio con sentido.
     *  - una fila `<clave>_pregunta` por pregunta (`Grupo__c` = la sección, `Pregunta__c` = su texto).
     * @return mensaje de error o null.
     */
    private static String validarDimension(Encuesta_Pregunta__mdt p, Map<String, Object> cfg, Map<String, Object> r, Respuesta_Encuesta__c fila,
                                           List<Respuesta_Encuesta__c> detalle, Map<String, Decimal> promedios) {
        Object bruto = r.get('respuestas');
        Map<String, Object> dadas = bruto instanceof Map<String, Object> ? (Map<String, Object>) bruto : new Map<String, Object>();
        List<Object> preguntas = cfg.get('preguntas') instanceof List<Object> ? (List<Object>) cfg.get('preguntas') : new List<Object>();
        Set<String> conocidas = new Set<String>();
        for (Object o : preguntas) {
            if (o instanceof Map<String, Object>) {
                conocidas.add(String.valueOf(((Map<String, Object>) o).get('clave')));
            }
        }
        for (String k : dadas.keySet()) {
            if (!conocidas.contains(k)) {
                return 'Hay una respuesta que no corresponde a esta sección.';
            }
        }
        String grupo = abreviar(String.valueOf(cfg.get('etiqueta') ?? p.Clave__c), 80);
        String rango = 'Elige un puntaje de ' + ESCALA_DIM_MIN + ' a ' + ESCALA_DIM_MAX + '.';
        List<Respuesta_Encuesta__c> filas = new List<Respuesta_Encuesta__c>();
        List<String> textosSiNo = new List<String>();
        List<String> valoresDeEscala = new List<String>();
        Decimal suma = 0;
        Integer numericas = 0;
        for (Object o : preguntas) {
            if (!(o instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> q = (Map<String, Object>) o;
            Object v = dadas.get(String.valueOf(q.get('clave')));
            if (v == null || String.isBlank(String.valueOf(v))) {
                continue;
            }
            Respuesta_Encuesta__c f = new Respuesta_Encuesta__c(
                Clave_Pregunta__c = abreviar(p.Clave__c + '_pregunta', 80), Grupo__c = grupo,
                Pregunta__c = abreviar(String.valueOf(q.get('texto') ?? q.get('clave')), 255)
            );
            if ('SINO'.equals(q.get('formato'))) {
                String s = String.valueOf(v).trim();
                if (s != 'Sí' && s != 'No') {
                    return 'Elige Sí o No.';
                }
                f.Opcion__c = s;
                f.Valor_Texto__c = s;
                textosSiNo.add(s);
            } else {
                Integer n;
                try {
                    n = Integer.valueOf(String.valueOf(v));
                } catch (Exception ex) {
                    return rango;
                }
                if (n < ESCALA_DIM_MIN || n > ESCALA_DIM_MAX) {
                    return rango;
                }
                f.Valor_Numerico__c = n;
                suma += n;
                numericas++;
                valoresDeEscala.add(String.valueOf(n));
            }
            filas.add(f);
        }
        if (filas.isEmpty()) {
            return null; // sin respuesta: lo obligatorio lo decide guardarRespuestas
        }
        if (filas.size() < conocidas.size()) {
            return 'Contesta todas las preguntas de esta sección.';
        }
        if (numericas > 0) {
            Decimal promedio = (suma / numericas).setScale(4, RoundingMode.HALF_UP);
            promedios.put(p.Clave__c, promedio);
            if (p.Entra_En_Puntaje__c == true) {
                fila.Valor_Numerico__c = promedio; // solo las secciones del índice llevan promedio
            } else {
                fila.Valor_Texto__c = String.join(valoresDeEscala, ' · '); // p. ej. el cierre: "9 · 10"
            }
        }
        if (!textosSiNo.isEmpty()) {
            fila.Valor_Texto__c = String.join(textosSiNo, ' · ');
        }
        detalle.addAll(filas);
        return null;
    }

    /**
     * Pantalla MEJORA: `aspectos` = { claveDeLaSeccion: [aspectos] }. Solo se aceptan aspectos de secciones cuyo promedio (ya
     * calculado, ver `validarDimension`) quedó en `umbral` o por debajo (9.5 por omisión; 9.5 o menos abre la sección): el servidor lo vuelve a decidir, no se
     * fía de lo que mande el navegador. Se guarda una fila `<clave>_mejora` por aspecto (`Grupo__c` = la sección, `Opcion__c` = el
     * aspecto) y un resumen legible en la fila de la pregunta.
     * @return mensaje de error o null.
     */
    private static String validarMejora(Encuesta_Pregunta__mdt p, Map<String, Object> cfg, Map<String, Object> r, Respuesta_Encuesta__c fila,
                                        List<Respuesta_Encuesta__c> detalle, Map<String, Decimal> promedios) {
        Decimal umbral = cfg.get('umbral') == null ? UMBRAL_MEJORA_DEFECTO : Decimal.valueOf(String.valueOf(cfg.get('umbral')));
        List<Object> secciones = cfg.get('secciones') instanceof List<Object> ? (List<Object>) cfg.get('secciones') : new List<Object>();
        Set<String> claves = new Set<String>();
        for (Object o : secciones) {
            if (o instanceof Map<String, Object>) {
                claves.add(String.valueOf(((Map<String, Object>) o).get('dimension')));
            }
        }
        Object bruto = r.get('aspectos');
        Map<String, Object> elegidos = bruto instanceof Map<String, Object> ? (Map<String, Object>) bruto : new Map<String, Object>();
        for (String k : elegidos.keySet()) {
            if (!textos(elegidos.get(k)).isEmpty() && !claves.contains(k)) {
                return 'Elige aspectos de la lista.';
            }
        }
        List<Respuesta_Encuesta__c> filas = new List<Respuesta_Encuesta__c>();
        List<String> resumen = new List<String>();
        List<String> nombres = new List<String>();
        for (Object o : secciones) {
            if (!(o instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> s = (Map<String, Object>) o;
            String dim = String.valueOf(s.get('dimension'));
            List<String> dados = textos(elegidos.get(dim));
            if (dados.isEmpty()) {
                continue;
            }
            Decimal promedio = promedios.get(dim);
            if (promedio == null || promedio > umbral) {
                return 'Solo puedes elegir aspectos de las secciones que calificaste más bajo.';
            }
            Set<String> permitidos = new Set<String>(textos(s.get('aspectos')));
            String nombre = abreviar(String.valueOf(s.get('nombre') ?? dim), 80);
            List<String> unicos = new List<String>();
            for (String a : dados) {
                if (!permitidos.contains(a)) {
                    return 'Elige aspectos de la lista.';
                }
                if (!unicos.contains(a)) {
                    unicos.add(a);
                }
            }
            for (String a : unicos) {
                filas.add(new Respuesta_Encuesta__c(
                    Clave_Pregunta__c = abreviar(p.Clave__c + '_mejora', 80), Pregunta__c = fila.Pregunta__c, Grupo__c = nombre,
                    Opcion__c = abreviar(a, 255), Valor_Texto__c = a
                ));
            }
            nombres.add(nombre);
            resumen.add(nombre + ': ' + String.join(unicos, ', '));
        }
        if (!resumen.isEmpty()) {
            fila.Valor_Texto__c = String.join(nombres, SEPARADOR);
            fila.Frases__c = abreviar(String.join(resumen, ' · '), 3000);
        }
        detalle.addAll(filas);
        return null;
    }

    // ------------------------------------------------------------------ Internos

    /**
     * Nombre que se muestra de un registro (capacitación o implementación): su nombre; si viene vacío o es solo su Id (registros recién
     * creados, antes de que se arme el nombre), "cuenta · solución".
     */
    @TestVisible
    public static String nombreVisible(Id id, String nombre, String cuenta, String solucion) {
        String idTexto = String.valueOf(id);
        Boolean esSoloElId = String.isBlank(nombre) || idTexto.startsWith(nombre.trim()) || nombre.trim().startsWith(idTexto);
        if (!esSoloElId) {
            return nombre;
        }
        List<String> partes = new List<String>();
        if (String.isNotBlank(cuenta)) {
            partes.add(cuenta);
        }
        if (String.isNotBlank(solucion)) {
            partes.add(solucion);
        }
        return partes.isEmpty() ? nombre : String.join(partes, ' · ');
    }

    /** Nombre vigente (visible) de cada capacitación o implementación pedida, por Id. */
    public static Map<Id, String> nombresDe(Set<Id> origenes) {
        Map<Id, String> salida = new Map<Id, String>();
        Set<Id> caps = new Set<Id>();
        Set<Id> imps = new Set<Id>();
        for (Id o : origenes) {
            if (o == null) {
                continue;
            }
            String objeto = o.getSObjectType().getDescribe().getName();
            if (objeto == OBJETO_ORIGEN.get(ORIGEN_CAPACITACION)) {
                caps.add(o);
            } else if (objeto == OBJETO_ORIGEN.get(ORIGEN_IMPLEMENTACION)) {
                imps.add(o);
            }
        }
        if (!caps.isEmpty()) {
            for (SObject r : Database.queryWithBinds('SELECT Id, Name, Cuenta_Comercial__r.Name, Soluci_n_Adquirida__c FROM Capacitaci_n__c WHERE Id IN :ids', new Map<String, Object>{ 'ids' => caps }, AccessLevel.SYSTEM_MODE)) {
                salida.put(r.Id, nombreVisible(r.Id, (String) r.get('Name'), (String) r.getSObject('Cuenta_Comercial__r')?.get('Name'), (String) r.get('Soluci_n_Adquirida__c')));
            }
        }
        if (!imps.isEmpty()) {
            for (SObject r : Database.queryWithBinds('SELECT Id, Name, Cuenta_Comercial__r.Name, Soluci_n_adquirida__c FROM Delivery_y_Desarrollo__c WHERE Id IN :ids', new Map<String, Object>{ 'ids' => imps }, AccessLevel.SYSTEM_MODE)) {
                salida.put(r.Id, nombreVisible(r.Id, (String) r.get('Name'), (String) r.getSObject('Cuenta_Comercial__r')?.get('Name'), (String) r.get('Soluci_n_adquirida__c')));
            }
        }
        return salida;
    }

    private static Encuesta__c buscarPorToken(String token, Boolean bloquear) {
        if (String.isBlank(token) || token.length() != 64) {
            return null;
        }
        List<Encuesta__c> filas = (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id, Definicion__c, Estatus__c, Fecha_Expiracion__c, Contacto_Nombre__c, Contacto_Correo__c, ' +
            'Nombre_Comercial_de_la_Cuenta__c, Especialista__c, Solucion__c, Objetivos_Compra__c, Referencia__c, Tipo_Servicio__c, Correo_Destinatario__c, Capacitacion__c, Implementacion__c FROM Encuesta__c ' +
            'WHERE Token__c = :token LIMIT 1' + (bloquear ? ' FOR UPDATE' : ''),
            new Map<String, Object>{ 'token' => token }, AccessLevel.SYSTEM_MODE
        );
        return filas.isEmpty() ? null : filas[0];
    }

    private static String estadoDe(Encuesta__c e) {
        if (e == null) {
            return EncuestaDto.NO_ENCONTRADA;
        }
        if (e.Estatus__c == ESTATUS_CONTESTADA) {
            return EncuestaDto.CONTESTADA;
        }
        if (e.Estatus__c == ESTATUS_REEMPLAZADA) {
            return EncuestaDto.REEMPLAZADA;
        }
        Boolean vencida = e.Fecha_Expiracion__c != null && e.Fecha_Expiracion__c < Datetime.now();
        return (e.Estatus__c == ESTATUS_EXPIRADA || vencida) ? EncuestaDto.EXPIRADA : EncuestaDto.LISTA;
    }

    private static String mensajePorEstado(String estado) {
        if (estado == EncuestaDto.CONTESTADA) {
            return 'Esta encuesta ya fue contestada. ¡Gracias!';
        }
        if (estado == EncuestaDto.EXPIRADA) {
            return 'Este enlace ya no está vigente.';
        }
        if (estado == EncuestaDto.REEMPLAZADA) {
            return 'Este enlace fue reemplazado por uno más reciente. Revisa tu correo.';
        }
        return 'No encontramos esta encuesta.';
    }

    private static Encuesta_Definicion__mdt definicionPorNombre(String nombre) {
        List<Encuesta_Definicion__mdt> r = (List<Encuesta_Definicion__mdt>) Database.queryWithBinds(
            'SELECT DeveloperName, MasterLabel, Activa__c, Area__c, Origen__c, Etiqueta_Servicio__c, Titulo__c, Bienvenida__c, Dias_Vigencia__c, Lateral_Kicker__c, ' +
            'Lateral_Titulo__c, Lateral_Descripcion__c, Lateral_Pie__c FROM Encuesta_Definicion__mdt WHERE MasterLabel = :nombre LIMIT 1',
            new Map<String, Object>{ 'nombre' => nombre }, AccessLevel.SYSTEM_MODE
        );
        return r.isEmpty() ? null : r[0];
    }

    private static List<Encuesta_Pregunta__mdt> preguntasActivas(String definicion) {
        return (List<Encuesta_Pregunta__mdt>) Database.queryWithBinds(
            'SELECT DeveloperName, Clave__c, Tipo__c, Orden__c, Obligatoria__c, Entra_En_Puntaje__c, Es_Nps__c, Config__c ' +
            'FROM Encuesta_Pregunta__mdt WHERE Activa__c = true AND Definicion__c = :definicion ORDER BY Orden__c ASC',
            new Map<String, Object>{ 'definicion' => definicion }, AccessLevel.SYSTEM_MODE
        );
    }

    private static Map<String, Object> configDe(Encuesta_Pregunta__mdt p) {
        if (String.isBlank(p.Config__c)) {
            throw new EncuestaException('La pregunta ' + p.DeveloperName + ' no tiene configuración.');
        }
        return (Map<String, Object>) JSON.deserializeUntyped(p.Config__c);
    }

    private static List<String> textos(Object valor) {
        List<String> salida = new List<String>();
        if (valor instanceof List<Object>) {
            for (Object o : (List<Object>) valor) {
                if (o != null && String.isNotBlank(String.valueOf(o))) {
                    salida.add(String.valueOf(o).trim());
                }
            }
        }
        return salida;
    }

    private static void putSiHay(Map<String, Object> m, String clave, String valor) {
        if (String.isNotBlank(valor)) {
            m.put(clave, valor);
        }
    }

    private static String abreviar(String texto, Integer max) {
        return texto.length() > max ? texto.substring(0, max) : texto;
    }
}