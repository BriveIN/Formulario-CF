/**
 * @description Lógica de negocio de las encuestas de satisfacción express del Centro de Especialidad
 * (capacitación, implementación y proyecto).
 *
 * Responsabilidades:
 *  1. Crear la encuesta de un cliente con su token y los datos precargados.
 *  2. Resolver un token a la vista que pinta el formulario (datos del servicio + catálogo de aspectos y temas).
 *  3. Validar y guardar la respuesta del cliente (calificación 1 a 10, aspectos, temas y comentario).
 *
 * Diseño:
 *  - Los aspectos y temas NO están escritos aquí: viven en el custom metadata `Aspecto_Encuesta_CE__mdt` y `Tema_Encuesta_CE__mdt`.
 *  - La clase es `inherited sharing`: hereda el modo de quien la llama. `EncuestaCEController`
 *    (sin sharing, porque lo invoca el guest user) la usa con token; los procesos internos la usan con sharing.
 *  - Toda validación se repite aquí aunque el LWC ya valide: el navegador nunca es de fiar.
 *
 * Calificación: de 1 a 10 (estrellas de media en media). No hay NPS: el indicador es el promedio de esa calificación.
 *
 * @see EncuestaCEController punto de entrada público (LWC)
 * @see EncuestaCEDto contrato con el front-end
 */
public inherited sharing class EncuestaCEService {
    public static final String ESTATUS_PENDIENTE = 'Pendiente';
    public static final String ESTATUS_ENVIADA = 'Enviada';
    /** Pasaron 3 días hábiles desde el primer envío sin contestar: hay que darle seguimiento (lo pone EncuestaCEEstatusJob). */
    public static final String ESTATUS_SIN_RESPUESTA = 'Sin respuesta';
    /** Valor interno de lo que en pantalla se llama "Completada". */
    public static final String ESTATUS_CONTESTADA = 'Contestada';
    /** Valor interno de lo que en pantalla se llama "Caducada" (15 días naturales desde el envío sin contestar). */
    public static final String ESTATUS_EXPIRADA = 'Expirada';
    /** Había un enlace sin contestar y se mandó uno más nuevo: el viejo deja de servir. */
    public static final String ESTATUS_REEMPLAZADA = 'Reemplazada';

    /** Valores de `Encuesta_CE__c.Tipo__c`. */
    /** Encuestas express (propuesta 2): una sola calificación del responsable y, si el cliente quiere, aspectos y temas. */
    public static final String TIPO_EXPRESS_CAP = 'Express Capacitación';
    public static final String TIPO_EXPRESS_IMPL = 'Express Implementación';
    public static final String TIPO_EXPRESS_PROY = 'Express Proyecto';
    /** Máximo de temas que el cliente puede elegir por aspecto. */
    public static final Integer MAX_TEMAS_POR_ASPECTO = 2;
    private static final Integer MAX_COMENTARIO = 3000;

    public static Boolean esExpress(String tipo) {
        return tipo == TIPO_EXPRESS_CAP || tipo == TIPO_EXPRESS_IMPL || tipo == TIPO_EXPRESS_PROY;
    }

    public static Boolean tipoValido(String tipo) {
        return esExpress(tipo);
    }

    /**
     * Solución del servicio con el nombre que usa el catálogo de temas: Evaluatest IA, Entorno+, EVOU o Etegrity.
     * Cualquier otra se devuelve tal cual (los temas de Aprendizaje caen en los generales).
     */
    public static String solucionNormalizada(String solucion) {
        if (String.isBlank(solucion)) {
            return null;
        }
        if (esFamiliaEntorno(solucion)) {
            return 'Entorno+';
        }
        if (esFamiliaEvaluatest(solucion)) {
            return 'Evaluatest IA';
        }
        if (esFamiliaEvou(solucion)) {
            return 'EVOU';
        }
        return solucion.startsWith('Etegrity') ? 'Etegrity' : solucion;
    }

    /** Días naturales que un enlace acepta respuestas, contados desde el envío (al crearla, desde la creación). */
    public static final Integer DIAS_VIGENCIA_DEFAULT = 15;
    /** Máximo de veces que se le manda la misma encuesta a la misma persona para el mismo registro ("toques"). */
    public static final Integer MAX_TOQUES = 3;
    /** Días después del primer envío desde los que se puede mandar cada toque: el 1 es el envío inicial, el 2 a los 5 días y el 3 a los 10. */
    public static final List<Integer> DIAS_DE_TOQUE = new List<Integer>{ 0, 5, 10 };
    /** Mínimo de días entre un toque y el siguiente (para que un toque mandado tarde no se empalme con el siguiente). */
    public static final Integer DIAS_MINIMOS_ENTRE_TOQUES = 5;
    /** Días hábiles (lunes a viernes) sin contestar tras el primer envío para pasar a "Sin respuesta". */
    public static final Integer DIAS_SEGUIMIENTO_HABILES = 3;

    private static final Pattern CORREO_VALIDO = Pattern.compile('^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$');
    private static final String SEPARADOR_MULTI = ';';

    public class EncuestaException extends Exception {}

    // ------------------------------------------------------------------ Creación

    /**
     * @description Genera un token aleatorio de 64 caracteres hexadecimales (256 bits).
     * Es el único secreto del enlace, por eso sale de `Crypto` y no de `Math.random()`.
     * @return Token listo para guardar en `Token__c`.
     */
    public static String generarToken() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(256));
    }

    /** Ruta del sitio de Experience Cloud donde vive el formulario (ver docs/arquitectura.md). */
    public static final String RUTA_SITIO = '/encuestasce';

    /**
     * @description Arma el enlace público de una encuesta.
     * El dominio se deriva del propio org (`mi-dominio.my.salesforce.com` -> `mi-dominio.my.site.com`), así el
     * mismo código sirve en sandbox y en producción. Si algún día el sitio usa un dominio propio, cambiar aquí.
     * @param token Valor de `Encuesta_CE__c.Token__c`.
     * @return URL completa, p. ej. https://brive.my.site.com/encuestasce/?t=...
     */
    public static String urlEncuesta(String token) {
        String host = URL.getOrgDomainUrl().getHost().replace('.my.salesforce.com', '.my.site.com');
        return 'https://' + host + RUTA_SITIO + '/?t=' + token;
    }

    /** Qué encuesta crear: a quién, de qué tipo y sobre qué solución, curso o proyecto. */
    public class Solicitud {
        public Id contactoId;
        /** Si es null se toma la cuenta del contacto. */
        public Id cuentaId;
        public String tipo;
        /**
         * Distingue encuestas del mismo contacto y tipo (p. ej. dos sesiones distintas de Entorno+): con la misma
         * llave se reutiliza la vigente. En la encuesta de proyecto es el nombre del proyecto y se precarga.
         */
        public String referencia;
        /** Especialista a cargo, solo para registro interno (opcional): el cliente lo elige en la encuesta. */
        public String consultor;
        /**
         * Capacitación (`Capacitaci_n__c`) de la que se toman los datos. Entorno+ (solución de la familia Entorno+): especialista
         * y tipo de sesión. Evaluatest IA (familia Evaluatest) y Evou (familia Evou): solo contacto y cuenta. El tema, el curso y la
         * sesión los contesta el cliente.
         */
        public Id capacitacionId;
        /**
         * Implementación o proyecto (`Delivery_y_Desarrollo__c`) del que se toman contacto, cuenta, responsable y nombre del
         * proyecto. Solo para la encuesta de Proyecto.
         */
        public Id implementacionId;
        /** Datos copiados de la capacitación (los llena `resolverCapacitaciones`). */
        public String especialista;
        public String tipoSesion;
        /** Motivo por el que la solicitud no se puede atender (lo llena `resolverCapacitaciones`). */
        public String error;
        /** Solución del servicio (de la capacitación o la implementación); define los temas de Aprendizaje en las express. */
        public String solucion;
        /**
         * Asistente adicional sin contacto en Salesforce: su correo identifica su encuesta (no se le copia el contacto de la capacitación).
         * Si la solicitud trae contacto, estos dos no se usan.
         */
        public String correo;
        public String nombre;
        /** false = asistente adicional: su encuesta se marca como tal y no se pone como "última encuesta" del registro. */
        public Boolean esPrincipal = true;

        public Solicitud(Id contactoId, String tipo, String referencia, String consultor) {
            this.contactoId = contactoId;
            this.tipo = tipo;
            this.referencia = referencia;
            this.consultor = consultor;
        }

        /**
         * Dos solicitudes con la misma llave son "la misma encuesta": se reutiliza o reemplaza. Si viene de una capacitación o
         * una implementación manda su Id (el nombre de esos registros puede cambiar solo al actualizarlos); si no, la referencia.
         */
        public String llave() {
            Id origen = capacitacionId != null ? capacitacionId : implementacionId;
            String quien = contactoId != null ? String.valueOf(contactoId) : 'correo:' + (correo == null ? '' : correo.toLowerCase());
            return quien + '|' + tipo + '|' + (origen != null ? String.valueOf(origen) : (referencia == null ? '' : referencia));
        }
    }

    /** Qué hacer con una solicitud según lo que ya se le mandó a esa persona. */
    @TestVisible
    private class Decision {
        /** Por qué no se puede mandar ahora (null = sí se puede). */
        String motivo;
        /** Encuesta creada que nunca se mandó: se reutiliza y no cuenta como toque. */
        Encuesta_CE__c pendiente;
        /** Número de toque de la encuesta nueva (1 a MAX_TOQUES). */
        Integer toque = 1;
        /** Desde cuándo se puede mandar ese toque (null si es el primero). */
        Datetime desde;
        /** true = no habrá más toques: ya contestó o ya se mandaron los 3. */
        Boolean termino = false;
    }

    /**
     * Candado de envíos y calendario de toques. A una misma persona, para un mismo registro y tipo:
     *  - si ya contestó, no se le vuelve a mandar;
     *  - el toque 1 es el envío inicial; el toque 2 se puede mandar a los 5 días del primer envío y el toque 3 a los 10 días,
     *    siempre que no haya contestado (`DIAS_DE_TOQUE`); no hay un cuarto;
     *  - entre un toque y el siguiente deben pasar al menos `DIAS_MINIMOS_ENTRE_TOQUES` días, para que un toque tardío no
     *    se empalme con el siguiente.
     * Cada toque es una encuesta nueva con su propio plazo de caducidad; la anterior sin contestar queda reemplazada.
     * Una encuesta creada que nunca se mandó (Pendiente) no cuenta como toque y se reutiliza cuando toca mandarla.
     * @param previas Encuestas anteriores de la misma persona, registro y tipo (null si no hay).
     */
    @TestVisible
    private static Decision decidir(List<Encuesta_CE__c> previas) {
        Decision d = new Decision();
        if (previas == null) {
            return d;
        }
        Datetime ahora = Datetime.now();
        Integer enviadas = 0;
        Datetime primerEnvio;
        Datetime ultimoEnvio;
        for (Encuesta_CE__c p : previas) {
            if (p.Estatus__c == ESTATUS_CONTESTADA) {
                d.motivo = 'Ya contestó esta encuesta.';
                d.termino = true;
                return d;
            }
            if (p.Fecha_Envio__c != null) {
                enviadas++;
                primerEnvio = primerEnvio == null || p.Fecha_Envio__c < primerEnvio ? p.Fecha_Envio__c : primerEnvio;
                ultimoEnvio = ultimoEnvio == null || p.Fecha_Envio__c > ultimoEnvio ? p.Fecha_Envio__c : ultimoEnvio;
            }
            if (d.pendiente == null && p.Estatus__c == ESTATUS_PENDIENTE && (p.Fecha_Expiracion__c == null || p.Fecha_Expiracion__c > ahora)) {
                d.pendiente = p;
            }
        }
        d.toque = enviadas + 1;
        if (enviadas >= MAX_TOQUES) {
            d.pendiente = null;
            d.termino = true;
            d.motivo = 'Ya se le enviaron los ' + MAX_TOQUES + ' toques sin que contestara.';
            return d;
        }
        if (enviadas > 0) {
            Datetime desde = fechaDelSiguienteToque(primerEnvio, ultimoEnvio, enviadas + 1);
            d.desde = desde;
            if (ahora < desde) {
                d.pendiente = null;
                d.motivo = 'Ya se le envió el ' + ultimoEnvio.format('dd/MM/yyyy') + ' (toque ' + enviadas + ' de ' + MAX_TOQUES +
                    '). El toque ' + (enviadas + 1) + ' se podrá enviar a partir del ' + desde.format('dd/MM/yyyy') + '.';
            }
        }
        return d;
    }

    /** Desde cuándo se puede mandar el toque indicado: el calendario desde el primer envío, y un mínimo desde el último. */
    @TestVisible
    private static Datetime fechaDelSiguienteToque(Datetime primerEnvio, Datetime ultimoEnvio, Integer toque) {
        Datetime porCalendario = primerEnvio.addDays(DIAS_DE_TOQUE[toque - 1]);
        Datetime porSeparacion = ultimoEnvio.addDays(DIAS_MINIMOS_ENTRE_TOQUES);
        return porCalendario > porSeparacion ? porCalendario : porSeparacion;
    }

    /** Todo lo que ya se les mandó a estos contactos y correos, agrupado por persona + tipo + registro (llave), lo más nuevo primero. */
    private static Map<String, List<Encuesta_CE__c>> historialDe(Set<Id> contactoIds, Set<String> correos) {
        Map<String, List<Encuesta_CE__c>> historial = new Map<String, List<Encuesta_CE__c>>();
        if (contactoIds.isEmpty() && correos.isEmpty()) {
            return historial;
        }
        for (Encuesta_CE__c e : (List<Encuesta_CE__c>) Database.queryWithBinds(
            'SELECT Id, Token__c, Contacto__c, Correo__c, Tipo__c, Referencia__c, Capacitacion__c, Implementacion__c, Estatus__c, ' +
            'Fecha_Envio__c, Fecha_Expiracion__c, Numero_Toque__c FROM Encuesta_CE__c ' +
            'WHERE Contacto__c IN :ids OR Correo__c IN :correos ORDER BY CreatedDate DESC',
            new Map<String, Object>{ 'ids' => contactoIds, 'correos' => correos },
            AccessLevel.SYSTEM_MODE
        )) {
            String llave = llaveDe(e);
            if (!historial.containsKey(llave)) {
                historial.put(llave, new List<Encuesta_CE__c>());
            }
            historial.get(llave).add(e);
        }
        return historial;
    }

    /**
     * @description Para cada encuesta enviada que sigue sin contestar (Enviada, Sin respuesta o Caducada), qué pasaría con el
     * siguiente toque: si ya se puede mandar, desde cuándo, o si ya no habrá más. Sirve al panel y al recuadro de envío.
     * @param encuestas Encuestas con Contacto, Correo, Tipo, Referencia, Capacitación, Implementación, Estatus y Asistente adicional.
     * @return Estado del siguiente toque por Id de encuesta; las que no aplican no aparecen.
     */
    public static Map<Id, Estado> proximosToques(List<Encuesta_CE__c> encuestas) {
        List<Solicitud> solicitudes = new List<Solicitud>();
        List<Id> ids = new List<Id>();
        for (Encuesta_CE__c e : encuestas) {
            if (e.Estatus__c != ESTATUS_ENVIADA && e.Estatus__c != ESTATUS_SIN_RESPUESTA && e.Estatus__c != ESTATUS_EXPIRADA) {
                continue;
            }
            Solicitud s = new Solicitud(e.Contacto__c, e.Tipo__c, e.Referencia__c, null);
            s.capacitacionId = e.Capacitacion__c;
            s.implementacionId = e.Implementacion__c;
            if (e.Contacto__c == null) {
                s.correo = e.Correo__c;
            }
            s.esPrincipal = e.Es_Asistente_Adicional__c != true;
            solicitudes.add(s);
            ids.add(e.Id);
        }
        Map<Id, Estado> porEncuesta = new Map<Id, Estado>();
        if (solicitudes.isEmpty()) {
            return porEncuesta;
        }
        List<Estado> estados = evaluarEnvios(solicitudes);
        for (Integer i = 0; i < ids.size(); i++) {
            porEncuesta.put(ids[i], estados[i]);
        }
        return porEncuesta;
    }

    /** Qué pasaría si se mandara ahora la encuesta de una solicitud (sin crear nada). */
    public class Estado {
        /** true = se puede mandar ahora. */
        public Boolean puede = true;
        /** Número de toque que sería (1 a `MAX_TOQUES`). */
        public Integer toque = 1;
        /** Por qué no se puede, si no se puede. */
        public String motivo;
        /** Desde cuándo se puede mandar ese toque (null si es el primero). */
        public Datetime desde;
        /** true = no habrá más toques: ya contestó o ya se mandaron los 3. */
        public Boolean termino = false;
    }

    /**
     * @description Vista previa del candado: para cada solicitud, si se puede mandar ahora y qué toque sería. Igual que
     * `obtenerOCrear` completa contacto y cuenta desde la capacitación o implementación, pero no crea ni modifica nada.
     * @param solicitudes Las mismas solicitudes que se mandarían.
     * @return Un estado por solicitud, en el mismo orden.
     */
    public static List<Estado> evaluarEnvios(List<Solicitud> solicitudes) {
        resolverCapacitaciones(solicitudes);
        resolverImplementaciones(solicitudes);
        Set<Id> contactoIds = new Set<Id>();
        Set<String> correos = new Set<String>();
        for (Solicitud s : solicitudes) {
            if (s.contactoId != null) {
                contactoIds.add(s.contactoId);
            } else if (String.isNotBlank(s.correo)) {
                correos.add(s.correo.toLowerCase());
            }
        }
        Map<String, List<Encuesta_CE__c>> historial = historialDe(contactoIds, correos);
        List<Estado> estados = new List<Estado>();
        for (Solicitud s : solicitudes) {
            Estado e = new Estado();
            if (s.error != null) {
                e.puede = false;
                e.motivo = s.error;
            } else {
                Decision d = decidir(historial.get(s.llave()));
                e.puede = d.motivo == null;
                e.motivo = d.motivo;
                e.toque = d.toque;
                e.desde = d.desde;
                e.termino = d.termino;
            }
            estados.add(e);
        }
        return estados;
    }

    /** Resultado de crear encuestas en bloque: las que salieron bien y el motivo de las que no. */
    public class ResultadoCreacion {
        /** Llave de la solicitud -> encuesta vigente (nueva o reutilizada). */
        public Map<String, Encuesta_CE__c> encuestas = new Map<String, Encuesta_CE__c>();
        /** Llave de la solicitud -> motivo por el que no se pudo crear. */
        public Map<String, String> errores = new Map<String, String>();
    }

    /**
     * @description Crea (sin enviar) la encuesta de un contacto, precargando empresa, nombre y correo.
     * @param solicitud A quién y de qué tipo.
     * @param diasVigencia Días de vida del enlace; null usa `DIAS_VIGENCIA_DEFAULT`.
     * @return La encuesta insertada, con Token__c y Estatus__c = Pendiente.
     * @throws EncuestaException si el contacto no existe o no tiene correo.
     */
    public static Encuesta_CE__c crear(Solicitud solicitud, Integer diasVigencia) {
        Map<Id, Contact> contactos = consultarContactos(new Set<Id>{ solicitud.contactoId });
        Encuesta_CE__c encuesta = construir(solicitud, contactos.get(solicitud.contactoId), diasVigencia, new Map<Id, Account>());
        Database.insert(encuesta, AccessLevel.SYSTEM_MODE);
        return encuesta;
    }

    /**
     * @description Versión en bloque y tolerante para el flow del correo: devuelve la encuesta vigente de cada
     * solicitud, reutilizando una existente (Pendiente o Enviada y sin vencer) para que, si el flow corre dos veces
     * el mismo día, no se duplique ni cambie el enlace. Una solicitud con problemas (sin contacto, sin correo) NO
     * detiene a las demás: queda en `errores`.
     *
     * Las consultas y el DML van en SYSTEM_MODE: este código lo invoca un flow, sin un usuario con permisos sobre
     * `Encuesta_CE__c`.
     *
     * @param solicitudes Encuestas a crear.
     * @param diasVigencia Días de vida del enlace nuevo; null usa `DIAS_VIGENCIA_DEFAULT`.
     * @param forzarNueva true = no reutilizar nada: cada solicitud recibe una encuesta nueva (útil para pruebas).
     * @return Encuestas y errores por llave de solicitud.
     */
    public static ResultadoCreacion obtenerOCrear(List<Solicitud> solicitudes, Integer diasVigencia, Boolean forzarNueva) {
        ResultadoCreacion resultado = new ResultadoCreacion();
        resolverCapacitaciones(solicitudes);
        resolverImplementaciones(solicitudes);
        Set<Id> contactoIds = new Set<Id>();
        Set<String> correos = new Set<String>();
        Set<Id> cuentaIds = new Set<Id>();
        for (Solicitud s : solicitudes) {
            if (s.contactoId != null) {
                contactoIds.add(s.contactoId);
            } else if (String.isNotBlank(s.correo)) {
                correos.add(s.correo.toLowerCase());
                if (s.cuentaId != null) {
                    cuentaIds.add(s.cuentaId);
                }
            }
        }

        // 1) Lo que ya se le mandó a cada persona (para el candado y para contar los toques)
        Map<String, List<Encuesta_CE__c>> historial = forzarNueva == true
            ? new Map<String, List<Encuesta_CE__c>>() : historialDe(contactoIds, correos);

        // 2) Decidir: reutilizar la que nunca se mandó, bloquear, o crear la siguiente
        Map<Id, Contact> contactos = consultarContactos(contactoIds);
        Map<Id, Account> cuentas = cuentaIds.isEmpty() ? new Map<Id, Account>() : new Map<Id, Account>((List<Account>) Database.queryWithBinds(
            'SELECT Id, Name FROM Account WHERE Id IN :ids', new Map<String, Object>{ 'ids' => cuentaIds }, AccessLevel.SYSTEM_MODE
        ));
        List<Encuesta_CE__c> nuevas = new List<Encuesta_CE__c>();
        Set<String> llavesNuevas = new Set<String>();
        for (Solicitud s : solicitudes) {
            String llave = s.llave();
            if (s.error != null) {
                resultado.errores.put(llave, s.error);
                continue;
            }
            if (resultado.encuestas.containsKey(llave) || llavesNuevas.contains(llave)) {
                continue;
            }
            Decision d = decidir(historial.get(llave));
            if (d.motivo != null) {
                resultado.errores.put(llave, d.motivo);
                continue;
            }
            if (d.pendiente != null) { // creada pero nunca mandada: no cuenta como toque
                resultado.encuestas.put(llave, d.pendiente);
                continue;
            }
            try {
                Encuesta_CE__c nueva = construir(s, contactos.get(s.contactoId), diasVigencia, cuentas);
                nueva.Numero_Toque__c = d.toque;
                nuevas.add(nueva);
                llavesNuevas.add(llave);
            } catch (EncuestaException e) {
                resultado.errores.put(llave, e.getMessage());
            }
        }
        if (!nuevas.isEmpty()) {
            Database.insert(nuevas, AccessLevel.SYSTEM_MODE);
            for (Encuesta_CE__c e : nuevas) {
                resultado.encuestas.put(llaveDe(e), e);
            }
            reemplazarAnteriores(nuevas);
        }
        apuntarUltimaEncuesta(solicitudes, resultado);
        return resultado;
    }

    /**
     * Deja en la capacitación o implementación de origen la liga a la encuesta que se acaba de crear o reutilizar
     * (`Ultima_Encuesta__c`). De ahí salen, por fórmula, el estatus y las fechas que se ven y se filtran en esos registros:
     * como son fórmulas, los cambios de estatus posteriores (seguimiento, caducidad, respuesta del cliente) se reflejan solos
     * sin volver a tocar el registro. Si el registro no se puede actualizar, la encuesta queda creada igual.
     */
    private static void apuntarUltimaEncuesta(List<Solicitud> solicitudes, ResultadoCreacion resultado) {
        Map<Id, SObject> padres = new Map<Id, SObject>();
        for (Solicitud s : solicitudes) {
            Id padreId = s.capacitacionId != null ? s.capacitacionId : s.implementacionId;
            Encuesta_CE__c e = s.error == null ? resultado.encuestas.get(s.llave()) : null;
            if (padreId == null || e == null || s.esPrincipal == false) {
                continue; // la "última encuesta" del registro es la del contacto principal
            }
            SObject padre = padreId.getSObjectType().newSObject(padreId);
            padre.put('Ultima_Encuesta__c', e.Id);
            padres.put(padreId, padre);
        }
        if (padres.isEmpty()) {
            return;
        }
        for (Database.SaveResult r : Database.update(padres.values(), false, AccessLevel.SYSTEM_MODE)) {
            if (!r.isSuccess()) {
                System.debug(LoggingLevel.WARN, 'No se pudo guardar la última encuesta en el registro: ' + r.getErrors()[0].getMessage());
            }
        }
    }

    /**
     * @description Pone en cada capacitación e implementación la liga a su encuesta más reciente (la que no fue reemplazada).
     * Sirve para llenar de una vez los registros cuyas encuestas se enviaron antes de existir `Ultima_Encuesta__c`; después ya
     * no hace falta porque cada envío la mantiene.
     * @return Cuántos registros se actualizaron.
     */
    public static Integer sincronizarUltimasEncuestas() {
        Map<Id, SObject> padres = new Map<Id, SObject>();
        for (Encuesta_CE__c e : (List<Encuesta_CE__c>) Database.queryWithBinds(
            'SELECT Id, Capacitacion__c, Implementacion__c FROM Encuesta_CE__c ' +
            'WHERE (Capacitacion__c != NULL OR Implementacion__c != NULL) AND Estatus__c != :reemplazada ORDER BY CreatedDate ASC',
            new Map<String, Object>{ 'reemplazada' => ESTATUS_REEMPLAZADA }, AccessLevel.SYSTEM_MODE
        )) {
            Id padreId = e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c;
            SObject padre = padreId.getSObjectType().newSObject(padreId);
            padre.put('Ultima_Encuesta__c', e.Id); // la más reciente va al final y gana
            padres.put(padreId, padre);
        }
        if (padres.isEmpty()) {
            return 0;
        }
        Integer actualizados = 0;
        for (Database.SaveResult r : Database.update(padres.values(), false, AccessLevel.SYSTEM_MODE)) {
            actualizados += r.isSuccess() ? 1 : 0;
        }
        return actualizados;
    }

    /** Solución adquirida (`Capacitaci_n__c.Soluci_n_Adquirida__c`) que cuenta como familia Entorno+. */
    public static Boolean esFamiliaEntorno(String solucion) {
        return solucion != null && (solucion.startsWith('Entorno+') || solucion == 'Exprésate24h');
    }

    /**
     * Copia a cada solicitud lo que ya está en su capacitación: responsable (especialista) y tipo de sesión.
     * Además completa contacto y cuenta si el flow no los mandó. Una solicitud con problemas queda con `error`
     * y no detiene a las demás. Va en SYSTEM_MODE y con SOQL dinámico por la misma razón que el resto del flow.
     */
    private static void resolverCapacitaciones(List<Solicitud> solicitudes) {
        Set<Id> ids = new Set<Id>();
        for (Solicitud s : solicitudes) {
            if (s.capacitacionId != null) {
                ids.add(s.capacitacionId);
            }
        }
        if (ids.isEmpty()) {
            return;
        }
        Map<Id, SObject> capacitaciones = new Map<Id, SObject>(Database.queryWithBinds(
            'SELECT Id, Name, Contacto__c, Cuenta_Comercial__c, Soluci_n_Adquirida__c, ' +
            'Responsable_de_la_Capacitaci_n__c, Tipo_de_sesion__c FROM Capacitaci_n__c WHERE Id IN :ids',
            new Map<String, Object>{ 'ids' => ids }, AccessLevel.SYSTEM_MODE
        ));
        for (Solicitud s : solicitudes) {
            if (s.capacitacionId != null) {
                precargar(s, capacitaciones.get(s.capacitacionId));
            }
        }
    }

    /**
     * Copia a cada solicitud de Proyecto lo que ya está en su implementación o proyecto. Mismas reglas que
     * `resolverCapacitaciones`: una solicitud con problemas queda con `error` y no detiene a las demás.
     */
    private static void resolverImplementaciones(List<Solicitud> solicitudes) {
        Set<Id> ids = new Set<Id>();
        for (Solicitud s : solicitudes) {
            if (s.implementacionId != null) {
                ids.add(s.implementacionId);
            }
        }
        if (ids.isEmpty()) {
            return;
        }
        Map<Id, SObject> implementaciones = new Map<Id, SObject>(Database.queryWithBinds(
            'SELECT Id, Name, Contacto__c, Cuenta_Comercial__c, Responsable_de_la_Implementaci_n__c, Soluci_n_adquirida__c, Tipo_de_Ejecucion__c ' +
            'FROM Delivery_y_Desarrollo__c WHERE Id IN :ids',
            new Map<String, Object>{ 'ids' => ids }, AccessLevel.SYSTEM_MODE
        ));
        for (Solicitud s : solicitudes) {
            if (s.implementacionId != null) {
                precargarImplementacion(s, implementaciones.get(s.implementacionId));
            }
        }
    }

    /**
     * Aplica los datos de una implementación o proyecto a una solicitud de Proyecto (separado para probarlo sin insertar
     * nada). Completa contacto y cuenta si no vinieron, guarda al responsable como especialista de registro interno y usa
     * el nombre de la implementación como proyecto (el cliente lo puede corregir en la encuesta).
     */
    @TestVisible
    private static void precargarImplementacion(Solicitud s, SObject implementacion) {
        if (s.tipo != TIPO_EXPRESS_IMPL && s.tipo != TIPO_EXPRESS_PROY) {
            s.error = 'Los datos de una implementación solo se usan en las encuestas ' + TIPO_EXPRESS_IMPL + ' y ' + TIPO_EXPRESS_PROY + '.';
            return;
        }
        if (implementacion == null) {
            s.error = 'No se encontró la implementación.';
            return;
        }
        if (s.contactoId == null && String.isBlank(s.correo)) {
            s.contactoId = (Id) implementacion.get('Contacto__c');
        }
        if (s.cuentaId == null) {
            s.cuentaId = (Id) implementacion.get('Cuenta_Comercial__c');
        }
        if (s.consultor == null) {
            s.consultor = (String) implementacion.get('Responsable_de_la_Implementaci_n__c');
        }
        s.referencia = String.isBlank(s.referencia) ? (String) implementacion.get('Name') : s.referencia;
        s.solucion = (String) implementacion.get('Soluci_n_adquirida__c');
    }

    /**
     * Solución adquirida (`Capacitaci_n__c.Soluci_n_Adquirida__c`) de la familia Evaluatest: cualquiera que empiece con
     * "Evaluatest" (Evaluatest Clásico, Evaluatest I.A., Evaluatest Operativos). Todas llevan la encuesta de Evaluatest IA.
     */
    public static Boolean esFamiliaEvaluatest(String solucion) {
        return solucion != null && solucion.startsWith('Evaluatest');
    }

    /**
     * Solución adquirida (`Capacitaci_n__c.Soluci_n_Adquirida__c`) de la familia Evou: "Evou" y cualquier derivado que empiece
     * con "Evou". Todas llevan la encuesta de Evou.
     */
    public static Boolean esFamiliaEvou(String solucion) {
        return solucion != null && solucion.startsWith('Evou');
    }

    /**
     * Aplica los datos de una capacitación a una solicitud (separado para poder probarlo sin insertar nada).
     *  - Entorno+: copia responsable (especialista) y tipo de sesión, y exige una solución de la familia Entorno+.
     *  - Evaluatest IA: exige una solución de la familia Evaluatest y solo completa contacto, cuenta y referencia; el especialista y la
     *    sesión los elige el cliente en la encuesta.
     *  - Evou: igual que Evaluatest IA pero con una solución de la familia Evou; el especialista y el curso los elige el cliente.
     */
    @TestVisible
    private static void precargar(Solicitud s, SObject capacitacion) {
        if (s.tipo == TIPO_EXPRESS_CAP) {
            if (capacitacion == null) {
                s.error = 'No se encontró la capacitación.';
                return;
            }
            // Express: cualquier solución (también Etegrity); responsable, tipo de sesión y solución salen de la capacitación.
            s.especialista = (String) capacitacion.get('Responsable_de_la_Capacitaci_n__c');
            s.tipoSesion = (String) capacitacion.get('Tipo_de_sesion__c');
            s.solucion = (String) capacitacion.get('Soluci_n_Adquirida__c');
            if (s.contactoId == null && String.isBlank(s.correo)) {
                s.contactoId = (Id) capacitacion.get('Contacto__c');
            }
            if (s.cuentaId == null) {
                s.cuentaId = (Id) capacitacion.get('Cuenta_Comercial__c');
            }
            s.referencia = String.isBlank(s.referencia) ? (String) capacitacion.get('Name') : s.referencia;
            return;
        }
        s.error = 'Los datos de una capacitación solo se usan en la encuesta ' + TIPO_EXPRESS_CAP + '.';
    }

    private static String llaveDe(Encuesta_CE__c e) {
        Id origen = e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c;
        String quien = e.Contacto__c != null ? String.valueOf(e.Contacto__c) : 'correo:' + (e.Correo__c == null ? '' : e.Correo__c.toLowerCase());
        return quien + '|' + e.Tipo__c + '|' + (origen != null ? String.valueOf(origen) : (e.Referencia__c == null ? '' : e.Referencia__c));
    }

    /**
     * Cuando se manda un enlace nuevo, el anterior del mismo contacto, tipo y referencia y sin contestar deja de
     * servir: pasa a "Reemplazada". Así nadie puede contestar dos veces ni dejar un enlace viejo abierto que cuente
     * doble en los promedios. Se usa un estatus propio (y no "Expirada") para que, al medir la tasa de respuesta, una
     * encuesta reemplazada no cuente como un cliente que no contestó. Las ya contestadas no se tocan.
     */
    private static void reemplazarAnteriores(List<Encuesta_CE__c> nuevas) {
        Set<Id> contactos = new Set<Id>();
        Set<String> correos = new Set<String>();
        Set<Id> idsNuevas = new Set<Id>();
        Set<String> llaves = new Set<String>();
        for (Encuesta_CE__c e : nuevas) {
            if (e.Contacto__c != null) {
                contactos.add(e.Contacto__c);
            } else if (e.Correo__c != null) {
                correos.add(e.Correo__c.toLowerCase());
            }
            idsNuevas.add(e.Id);
            llaves.add(llaveDe(e));
        }
        List<Encuesta_CE__c> candidatas = (List<Encuesta_CE__c>) Database.queryWithBinds(
            'SELECT Id, Contacto__c, Correo__c, Tipo__c, Referencia__c, Capacitacion__c, Implementacion__c, Fecha_Expiracion__c FROM Encuesta_CE__c WHERE (Contacto__c IN :contactos OR Correo__c IN :correos) ' +
            'AND Estatus__c IN (:pendiente, :enviada, :sinRespuesta) AND Id NOT IN :idsNuevas',
            new Map<String, Object>{
                'contactos' => contactos, 'correos' => correos, 'pendiente' => ESTATUS_PENDIENTE, 'sinRespuesta' => ESTATUS_SIN_RESPUESTA,
                'enviada' => ESTATUS_ENVIADA, 'idsNuevas' => idsNuevas
            },
            AccessLevel.SYSTEM_MODE
        );
        List<Encuesta_CE__c> anteriores = new List<Encuesta_CE__c>();
        for (Encuesta_CE__c e : candidatas) {
            if (llaves.contains(llaveDe(e))) {
                // Si ya había vencido (el proceso horario aún no la marcaba), es una caducada, no una reemplazada.
                Boolean vencida = e.Fecha_Expiracion__c != null && e.Fecha_Expiracion__c <= Datetime.now();
                e.Estatus__c = vencida ? ESTATUS_EXPIRADA : ESTATUS_REEMPLAZADA;
                anteriores.add(e);
            }
        }
        if (!anteriores.isEmpty()) {
            Database.update(anteriores, AccessLevel.SYSTEM_MODE);
        }
    }

    /** Contactos con los datos que se precargan. SYSTEM_MODE por la misma razón que el resto del camino del flow. */
    private static Map<Id, Contact> consultarContactos(Set<Id> ids) {
        return new Map<Id, Contact>((List<Contact>) Database.queryWithBinds(
            'SELECT Id, Name, Email, AccountId, Account.Name FROM Contact WHERE Id IN :ids',
            new Map<String, Object>{ 'ids' => ids }, AccessLevel.SYSTEM_MODE
        ));
    }

    /** Arma (sin insertar) la encuesta de una solicitud; lanza EncuestaException si no hay a quién enviarla. */
    private static Encuesta_CE__c construir(Solicitud s, Contact c, Integer diasVigencia, Map<Id, Account> cuentas) {
        if (c == null && String.isNotBlank(s.correo)) {
            return construirDeAsistente(s, diasVigencia, cuentas);
        }
        if (c == null) {
            throw new EncuestaException('No se encontró el contacto.');
        }
        if (String.isBlank(c.Email)) {
            throw new EncuestaException('El contacto no tiene correo electrónico.');
        }
        if (!tipoValido(s.tipo)) {
            throw new EncuestaException('Tipo de encuesta no válido: ' + s.tipo);
        }
        Integer dias = diasVigencia == null ? DIAS_VIGENCIA_DEFAULT : diasVigencia;
        return new Encuesta_CE__c(
            Token__c = generarToken(),
            Tipo__c = s.tipo,
            Estatus__c = ESTATUS_PENDIENTE,
            Cuenta__c = s.cuentaId != null ? s.cuentaId : c.AccountId,
            Contacto__c = c.Id,
            Empresa__c = c.Account?.Name,
            Nombre_Completo__c = c.Name,
            Correo__c = c.Email,
            Referencia__c = s.referencia,
            Responsable__c = s.consultor != null ? s.consultor : s.especialista,
            Solucion_Servicio__c = solucionNormalizada(s.solucion),
            Capacitacion__c = s.capacitacionId,
            Implementacion__c = s.implementacionId,
            Tipo_Servicio__c = s.tipoSesion,
            Fecha_Expiracion__c = Datetime.now().addDays(dias),
            Es_Asistente_Adicional__c = s.esPrincipal == false
        );
    }

    /** Encuesta de un asistente adicional que no es contacto en Salesforce: se identifica por su correo. */
    private static Encuesta_CE__c construirDeAsistente(Solicitud s, Integer diasVigencia, Map<Id, Account> cuentas) {
        if (!CORREO_VALIDO.matcher(s.correo).matches()) {
            throw new EncuestaException('El correo del asistente no es válido: ' + s.correo);
        }
        if (!tipoValido(s.tipo)) {
            throw new EncuestaException('Tipo de encuesta no válido: ' + s.tipo);
        }
        Integer dias = diasVigencia == null ? DIAS_VIGENCIA_DEFAULT : diasVigencia;
        Account cuenta = s.cuentaId == null ? null : cuentas.get(s.cuentaId);
        return new Encuesta_CE__c(
            Token__c = generarToken(),
            Tipo__c = s.tipo,
            Estatus__c = ESTATUS_PENDIENTE,
            Cuenta__c = s.cuentaId,
            Empresa__c = cuenta?.Name,
            Nombre_Completo__c = String.isBlank(s.nombre) ? s.correo.substringBefore('@') : s.nombre,
            Correo__c = s.correo,
            Referencia__c = s.referencia,
            Responsable__c = s.consultor != null ? s.consultor : s.especialista,
            Solucion_Servicio__c = solucionNormalizada(s.solucion),
            Capacitacion__c = s.capacitacionId,
            Implementacion__c = s.implementacionId,
            Tipo_Servicio__c = s.tipoSesion,
            Fecha_Expiracion__c = Datetime.now().addDays(dias),
            Es_Asistente_Adicional__c = s.esPrincipal == false
        );
    }

    // ------------------------------------------------------------------ Lectura

    /**
     * @description Resuelve un token a lo que necesita el formulario.
     * Nunca lanza excepción por un token malo: devuelve estado NO_ENCONTRADA para no revelar
     * si un token "casi correcto" existe.
     * @param token Valor del parámetro `t` del enlace.
     * @return Vista con estado y, si el enlace está LISTA, tipo y preguntas con valores precargados.
     */
    public static EncuestaCEDto.Vista obtenerVista(String token) {
        EncuestaCEDto.Vista vista = new EncuestaCEDto.Vista();
        Encuesta_CE__c encuesta = buscarPorToken(token, false);
        vista.estado = estadoDe(encuesta);
        if (vista.estado != EncuestaCEDto.LISTA) {
            return vista;
        }
        vista.tipo = encuesta.Tipo__c;
        if (esExpress(encuesta.Tipo__c)) {
            vista.express = armarExpress(encuesta);
        }
        return vista;
    }

    // ------------------------------------------------------------------ Escritura

    // ------------------------------------------------------------------ Express

    /** Datos y catálogo de aspectos y temas de una encuesta express, para pintar el formulario. */
    private static EncuestaCEDto.Express armarExpress(Encuesta_CE__c e) {
        EncuestaCEDto.Express x = new EncuestaCEDto.Express();
        x.servicio = e.Tipo__c == TIPO_EXPRESS_CAP ? 'Capacitación' : 'Implementación';
        x.ejecucion = e.Tipo__c == TIPO_EXPRESS_PROY ? 'Proyecto' : (e.Tipo__c == TIPO_EXPRESS_IMPL ? 'Implementación' : null);
        x.responsable = e.Responsable__c;
        x.solucion = e.Solucion_Servicio__c;
        x.referencia = e.Referencia__c;
        x.tipoServicio = e.Tipo_Servicio__c;
        x.nombre = e.Nombre_Completo__c;
        x.empresa = e.Empresa__c;
        x.cargo = e.Cargo__c;
        x.correo = e.Correo__c;
        x.adicional = e.Es_Asistente_Adicional__c == true;
        x.vence = e.Fecha_Expiracion__c;
        x.aspectos = catalogoExpress(e.Tipo__c, e.Solucion_Servicio__c);
        return x;
    }

    /**
     * Aspectos activos del tipo, cada uno con sus temas. Los temas de Aprendizaje cambian según la solución: si la solución no
     * tiene temas propios se usan los de Entorno+ (comprender el tema, aplicarlo). SYSTEM_MODE: el guest no ve el metadata.
     */
    public static List<EncuestaCEDto.Aspecto> catalogoExpress(String tipo, String solucion) {
        List<Aspecto_Encuesta_CE__mdt> aspectos = (List<Aspecto_Encuesta_CE__mdt>) Database.queryWithBinds(
            'SELECT Aspecto__c, Orden__c FROM Aspecto_Encuesta_CE__mdt WHERE Activo__c = true AND Tipo_Encuesta__c = :tipo ORDER BY Orden__c ASC',
            new Map<String, Object>{ 'tipo' => tipo }, AccessLevel.SYSTEM_MODE
        );
        List<Tema_Encuesta_CE__mdt> temas = (List<Tema_Encuesta_CE__mdt>) Database.queryWithBinds(
            'SELECT Aspecto__c, Tema__c, Solucion__c, Orden__c FROM Tema_Encuesta_CE__mdt WHERE Activo__c = true AND Tipo_Encuesta__c = :tipo ORDER BY Orden__c ASC',
            new Map<String, Object>{ 'tipo' => tipo }, AccessLevel.SYSTEM_MODE
        );
        Set<String> conSolucionPropia = new Set<String>();
        for (Tema_Encuesta_CE__mdt t : temas) {
            if (String.isNotBlank(t.Solucion__c) && t.Solucion__c == solucion) {
                conSolucionPropia.add(t.Aspecto__c);
            }
        }
        List<EncuestaCEDto.Aspecto> resultado = new List<EncuestaCEDto.Aspecto>();
        for (Aspecto_Encuesta_CE__mdt a : aspectos) {
            EncuestaCEDto.Aspecto dto = new EncuestaCEDto.Aspecto();
            dto.nombre = a.Aspecto__c;
            for (Tema_Encuesta_CE__mdt t : temas) {
                if (t.Aspecto__c != a.Aspecto__c) {
                    continue;
                }
                Boolean aplica = String.isBlank(t.Solucion__c)
                    ? true
                    : (conSolucionPropia.contains(a.Aspecto__c) ? t.Solucion__c == solucion : t.Solucion__c == 'Entorno+');
                if (aplica) {
                    dto.temas.add(t.Tema__c);
                }
            }
            resultado.add(dto);
        }
        return resultado;
    }

    /** Un objeto JSON como mapa, venga como llegue desde el cliente (Aura, LWR o Apex); null si no es un objeto. */
    @TestVisible
    private static Map<String, Object> mapaDe(Object valor) {
        if (valor == null) {
            return null;
        }
        try {
            Object o = JSON.deserializeUntyped(JSON.serialize(valor));
            return o instanceof Map<String, Object> ? (Map<String, Object>) o : null;
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * @description Valida y guarda la respuesta de una encuesta express. Un enlace solo se contesta una vez.
     *
     * Reglas (todas del lado servidor): la calificación es un entero de 1 a 10 y es obligatoria; los aspectos y temas deben
     * existir en el catálogo del tipo (y de la solución); solo se aceptan temas de aspectos elegidos y hasta 2 por aspecto; el
     * comentario es opcional. Si hay un error no se guarda nada. Cada tema elegido queda como un registro de
     * Encuesta_CE_Tema__c para poder contarlos en reportes.
     *
     * @param token Token del enlace.
     * @param datos calificacion (1 a 10), aspectos (lista), temas (aspecto -> lista), comentario y nombre (opcional, corregido).
     */
    public static EncuestaCEDto.Resultado guardarExpress(String token, Map<String, Object> datos) {
        EncuestaCEDto.Resultado r = new EncuestaCEDto.Resultado();
        Encuesta_CE__c e = buscarPorToken(token, true);
        String estado = estadoDe(e);
        if (estado != EncuestaCEDto.LISTA) {
            r.mensaje = mensajePorEstado(estado);
            return r;
        }
        if (!esExpress(e.Tipo__c)) {
            r.mensaje = 'Esta encuesta no es de tipo express.';
            return r;
        }
        Map<String, Object> d = datos == null ? new Map<String, Object>() : datos;

        Integer calificacion = enteroDe(d.get('calificacion'));
        if (calificacion == null || calificacion < 1 || calificacion > 10) {
            r.errores.put('calificacion', 'Elige una calificación del 1 al 10.');
        }

        Map<String, Set<String>> permitidos = new Map<String, Set<String>>();
        for (EncuestaCEDto.Aspecto a : catalogoExpress(e.Tipo__c, e.Solucion_Servicio__c)) {
            permitidos.put(a.nombre, new Set<String>(a.temas));
        }
        List<String> aspectos = new List<String>();
        for (String a : textosDe(d.get('aspectos'))) {
            if (!permitidos.containsKey(a)) {
                r.errores.put('aspectos', 'Hay un aspecto que no existe: ' + a);
            } else if (!aspectos.contains(a)) {
                aspectos.add(a);
            }
        }
        Map<String, List<String>> temas = new Map<String, List<String>>();
        Map<String, Object> crudos = mapaDe(d.get('temas'));
        if (crudos != null) {
            for (String a : crudos.keySet()) {
                List<String> elegidos = new List<String>();
                for (String t : textosDe(crudos.get(a))) {
                    if (!aspectos.contains(a) || !permitidos.get(a).contains(t)) {
                        r.errores.put('temas', 'Hay un tema que no corresponde: ' + t);
                    } else if (!elegidos.contains(t)) {
                        elegidos.add(t);
                    }
                }
                if (elegidos.size() > MAX_TEMAS_POR_ASPECTO) {
                    r.errores.put('temas', 'Elige hasta ' + MAX_TEMAS_POR_ASPECTO + ' temas por aspecto.');
                }
                if (!elegidos.isEmpty()) {
                    temas.put(a, elegidos);
                }
            }
        }
        if (e.Es_Asistente_Adicional__c == true) {
            if (d.get('nombre') == null || String.isBlank(String.valueOf(d.get('nombre')))) {
                r.errores.put('nombre', 'Escribe tu nombre completo.');
            }
            if (d.get('cargo') == null || String.isBlank(String.valueOf(d.get('cargo')))) {
                r.errores.put('cargo', 'Escribe tu cargo o puesto.');
            }
        }
        String comentario = d.get('comentario') == null ? null : String.valueOf(d.get('comentario')).trim();
        if (comentario != null && comentario.length() > MAX_COMENTARIO) {
            r.errores.put('comentario', 'El comentario es demasiado largo.');
        }
        if (!r.errores.isEmpty()) {
            r.mensaje = 'Revisa tu respuesta.';
            return r;
        }

        List<String> resumen = new List<String>();
        List<Encuesta_CE_Tema__c> hijos = new List<Encuesta_CE_Tema__c>();
        for (String a : aspectos) {
            if (temas.containsKey(a)) {
                resumen.add(a + ': ' + String.join(temas.get(a), ', '));
                for (String t : temas.get(a)) {
                    hijos.add(new Encuesta_CE_Tema__c(Encuesta__c = e.Id, Aspecto__c = a, Tema__c = t));
                }
            }
        }
        String nombre = d.get('nombre') == null ? null : String.valueOf(d.get('nombre')).trim();
        String cargo = d.get('cargo') == null ? null : String.valueOf(d.get('cargo')).trim();
        if (String.isNotBlank(nombre)) {
            e.Nombre_Completo__c = nombre.abbreviate(120);
        }
        if (String.isNotBlank(cargo)) {
            e.Cargo__c = cargo.abbreviate(120);
        }
        e.Calificacion_Express__c = calificacion;
        e.Aspectos__c = aspectos.isEmpty() ? null : String.join(aspectos, SEPARADOR_MULTI);
        e.Temas_Resumen__c = resumen.isEmpty() ? null : String.join(resumen, ' · ');
        e.Mejora__c = String.isBlank(comentario) ? null : comentario;
        e.Estatus__c = ESTATUS_CONTESTADA;
        e.Fecha_Respuesta__c = Datetime.now();
        Database.update(e, AccessLevel.SYSTEM_MODE);
        if (!hijos.isEmpty()) {
            Database.insert(hijos, AccessLevel.SYSTEM_MODE);
        }
        r.exito = true;
        return r;
    }

    private static Integer enteroDe(Object valor) {
        if (valor == null) {
            return null;
        }
        try {
            Decimal n = Decimal.valueOf(String.valueOf(valor));
            return n == n.setScale(0) ? n.intValue() : null;
        } catch (Exception ex) {
            return null;
        }
    }

    private static List<String> textosDe(Object valor) {
        List<String> textos = new List<String>();
        if (valor instanceof List<Object>) {
            for (Object o : (List<Object>) valor) {
                String t = o == null ? null : String.valueOf(o).trim();
                if (String.isNotBlank(t)) {
                    textos.add(t);
                }
            }
        }
        return textos;
    }

    // ------------------------------------------------------------------ Internos

    /**
     * Todos los campos de la encuesta. Se derivan del describe en vez de listarse a mano: un campo nuevo no obliga a tocar esta clase.
     */
    private static String camposEncuesta() {
        return String.join(new List<String>(Schema.SObjectType.Encuesta_CE__c.fields.getMap().keySet()), ', ');
    }

    /**
     * Busca por token. `bloquear` aplica FOR UPDATE (solo al guardar). Devuelve null si no existe.
     *
     * Se consulta en SYSTEM_MODE a propósito: el cliente entra como guest user y, en este org, ni
     * `without sharing` ni los permisos del perfil bastan para que su SOQL normal vea el registro
     * (devuelve 0 filas). SYSTEM_MODE ignora sharing, CRUD y FLS; el único control de acceso es el token.
     */
    private static Encuesta_CE__c buscarPorToken(String token, Boolean bloquear) {
        if (String.isBlank(token) || token.length() != 64) {
            return null;
        }
        String soql = 'SELECT ' + camposEncuesta() + ' FROM Encuesta_CE__c WHERE Token__c = :token LIMIT 1'
            + (bloquear ? ' FOR UPDATE' : '');
        List<Encuesta_CE__c> filas = (List<Encuesta_CE__c>) Database.queryWithBinds(
            soql, new Map<String, Object>{ 'token' => token }, AccessLevel.SYSTEM_MODE
        );
        return filas.isEmpty() ? null : filas[0];
    }

    /** Traduce el registro a uno de los estados del contrato con el LWC. */
    private static String estadoDe(Encuesta_CE__c encuesta) {
        if (encuesta == null) {
            return EncuestaCEDto.NO_ENCONTRADA;
        }
        if (encuesta.Estatus__c == ESTATUS_CONTESTADA) {
            return EncuestaCEDto.CONTESTADA;
        }
        if (encuesta.Estatus__c == ESTATUS_REEMPLAZADA) {
            return EncuestaCEDto.REEMPLAZADA;
        }
        Boolean vencida = encuesta.Fecha_Expiracion__c != null && encuesta.Fecha_Expiracion__c < Datetime.now();
        if (encuesta.Estatus__c == ESTATUS_EXPIRADA || vencida) {
            return EncuestaCEDto.EXPIRADA;
        }
        return EncuestaCEDto.LISTA;
    }

    private static String mensajePorEstado(String estado) {
        if (estado == EncuestaCEDto.CONTESTADA) {
            return 'Esta encuesta ya fue contestada. ¡Gracias!';
        }
        if (estado == EncuestaCEDto.EXPIRADA) {
            return 'Este enlace ya no está vigente.';
        }
        if (estado == EncuestaCEDto.REEMPLAZADA) {
            return 'Este enlace fue reemplazado por uno más reciente. Revisa tu correo.';
        }
        return 'No encontramos esta encuesta.';
    }
}
