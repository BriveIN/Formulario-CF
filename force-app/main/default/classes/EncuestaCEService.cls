/**
 * @description Lógica de negocio de las encuestas de satisfacción del Centro de Especialidad
 * (capacitación Entorno+, Evaluatest IA y proyectos).
 *
 * Responsabilidades:
 *  1. Crear la encuesta de un cliente con su token y los datos precargados.
 *  2. Resolver un token a la vista que pinta el formulario (preguntas + valores precargados).
 *  3. Validar y guardar las respuestas del cliente.
 *
 * Diseño:
 *  - Las preguntas NO están escritas aquí: viven en el custom metadata `Pregunta_Encuesta_CE__mdt`.
 *    Cada pregunta apunta a un campo de `Encuesta_CE__c` (Campo_Destino__c), así los dashboards
 *    pueden usar campos reales. Para agregar una pregunta basta un registro de metadata y un campo.
 *  - La clase es `inherited sharing`: hereda el modo de quien la llama. `EncuestaCEController`
 *    (sin sharing, porque lo invoca el guest user) la usa con token; los procesos internos la usan con sharing.
 *  - Toda validación se repite aquí aunque el LWC ya valide: el navegador nunca es de fiar.
 *
 * Calificaciones: las de capacitación (Entorno+ y Evaluatest) van de 1 a 10 y las de proyecto de 0 a 10; el rango
 * de cada pregunta lo define `Pregunta_Encuesta_CE__mdt` (Escala_Min__c / Escala_Max__c). Ninguna encuesta pregunta
 * recomendación, así que no hay NPS: el indicador es el promedio de satisfacción por pregunta.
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

    /** Valores de `Encuesta_CE__c.Tipo__c`; deben coincidir con `Pregunta_Encuesta_CE__mdt.Tipo_Encuesta__c`. */
    public static final String TIPO_ENTORNO = 'Capacitación Entorno+';
    public static final String TIPO_EVALUATEST = 'Evaluatest IA';
    public static final String TIPO_PROYECTO = 'Proyecto';

    /** Días naturales que un enlace acepta respuestas, contados desde el envío (al crearla, desde la creación). */
    public static final Integer DIAS_VIGENCIA_DEFAULT = 15;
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
         * y tipo de sesión. Evaluatest IA (familia Evaluatest): solo contacto y cuenta. El tema y la sesión los contesta el cliente.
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
            return contactoId + '|' + tipo + '|' + (origen != null ? String.valueOf(origen) : (referencia == null ? '' : referencia));
        }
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
        Encuesta_CE__c encuesta = construir(solicitud, contactos.get(solicitud.contactoId), diasVigencia);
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
        for (Solicitud s : solicitudes) {
            if (s.contactoId != null) {
                contactoIds.add(s.contactoId);
            }
        }

        // 1) Reutilizar lo vigente
        if (forzarNueva != true && !contactoIds.isEmpty()) {
            List<Encuesta_CE__c> vigentes = (List<Encuesta_CE__c>) Database.queryWithBinds(
                'SELECT Id, Token__c, Contacto__c, Tipo__c, Referencia__c, Capacitacion__c, Implementacion__c, Estatus__c FROM Encuesta_CE__c ' +
                'WHERE Contacto__c IN :ids AND Estatus__c IN (:pendiente, :enviada, :sinRespuesta) ' +
                'AND (Fecha_Expiracion__c = NULL OR Fecha_Expiracion__c > :ahora) ORDER BY CreatedDate DESC',
                new Map<String, Object>{
                    'ids' => contactoIds, 'pendiente' => ESTATUS_PENDIENTE, 'sinRespuesta' => ESTATUS_SIN_RESPUESTA,
                    'enviada' => ESTATUS_ENVIADA, 'ahora' => Datetime.now()
                },
                AccessLevel.SYSTEM_MODE
            );
            for (Encuesta_CE__c e : vigentes) {
                String llave = llaveDe(e);
                if (!resultado.encuestas.containsKey(llave)) { // la más reciente gana
                    resultado.encuestas.put(llave, e);
                }
            }
        }

        // 2) Crear las que faltan
        Map<Id, Contact> contactos = consultarContactos(contactoIds);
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
            try {
                nuevas.add(construir(s, contactos.get(s.contactoId), diasVigencia));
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
            if (padreId == null || e == null) {
                continue;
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
            'SELECT Id, Name, Contacto__c, Cuenta_Comercial__c, Responsable_de_la_Implementaci_n__c ' +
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
        if (s.tipo != TIPO_PROYECTO) {
            s.error = 'Los datos de una implementación solo se usan en la encuesta de ' + TIPO_PROYECTO + '.';
            return;
        }
        if (implementacion == null) {
            s.error = 'No se encontró la implementación.';
            return;
        }
        if (s.contactoId == null) {
            s.contactoId = (Id) implementacion.get('Contacto__c');
        }
        if (s.cuentaId == null) {
            s.cuentaId = (Id) implementacion.get('Cuenta_Comercial__c');
        }
        if (s.consultor == null) {
            s.consultor = (String) implementacion.get('Responsable_de_la_Implementaci_n__c');
        }
        s.referencia = String.isBlank(s.referencia) ? (String) implementacion.get('Name') : s.referencia;
    }

    /**
     * Solución adquirida (`Capacitaci_n__c.Soluci_n_Adquirida__c`) de la familia Evaluatest: cualquiera que empiece con
     * "Evaluatest" (Evaluatest Clásico, Evaluatest I.A., Evaluatest Operativos). Todas llevan la encuesta de Evaluatest IA.
     */
    public static Boolean esFamiliaEvaluatest(String solucion) {
        return solucion != null && solucion.startsWith('Evaluatest');
    }

    /**
     * Aplica los datos de una capacitación a una solicitud (separado para poder probarlo sin insertar nada).
     *  - Entorno+: copia responsable (especialista) y tipo de sesión, y exige una solución de la familia Entorno+.
     *  - Evaluatest IA: exige una solución de la familia Evaluatest y solo completa contacto, cuenta y referencia; el especialista y la
     *    sesión los elige el cliente en la encuesta.
     */
    @TestVisible
    private static void precargar(Solicitud s, SObject capacitacion) {
        if (s.tipo != TIPO_ENTORNO && s.tipo != TIPO_EVALUATEST) {
            s.error = 'Los datos de una capacitación solo se usan en las encuestas de ' + TIPO_ENTORNO + ' y ' + TIPO_EVALUATEST + '.';
            return;
        }
        if (capacitacion == null) {
            s.error = 'No se encontró la capacitación.';
            return;
        }
        String solucion = (String) capacitacion.get('Soluci_n_Adquirida__c');
        Boolean esEntorno = s.tipo == TIPO_ENTORNO;
        if (esEntorno ? !esFamiliaEntorno(solucion) : !esFamiliaEvaluatest(solucion)) {
            s.error = 'La solución de la capacitación (' + solucion + ') no corresponde a la encuesta ' + s.tipo + '.';
            return;
        }
        if (esEntorno) {
            s.especialista = (String) capacitacion.get('Responsable_de_la_Capacitaci_n__c');
            s.tipoSesion = (String) capacitacion.get('Tipo_de_sesion__c');
        }
        if (s.contactoId == null) {
            s.contactoId = (Id) capacitacion.get('Contacto__c');
        }
        if (s.cuentaId == null) {
            s.cuentaId = (Id) capacitacion.get('Cuenta_Comercial__c');
        }
        // La referencia identifica la encuesta de esta capacitación: con ella se reutiliza el enlace vigente.
        s.referencia = String.isBlank(s.referencia) ? (String) capacitacion.get('Name') : s.referencia;
    }

    private static String llaveDe(Encuesta_CE__c e) {
        Id origen = e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c;
        return e.Contacto__c + '|' + e.Tipo__c + '|' + (origen != null ? String.valueOf(origen) : (e.Referencia__c == null ? '' : e.Referencia__c));
    }

    /**
     * Cuando se manda un enlace nuevo, el anterior del mismo contacto, tipo y referencia y sin contestar deja de
     * servir: pasa a "Reemplazada". Así nadie puede contestar dos veces ni dejar un enlace viejo abierto que cuente
     * doble en los promedios. Se usa un estatus propio (y no "Expirada") para que, al medir la tasa de respuesta, una
     * encuesta reemplazada no cuente como un cliente que no contestó. Las ya contestadas no se tocan.
     */
    private static void reemplazarAnteriores(List<Encuesta_CE__c> nuevas) {
        Set<Id> contactos = new Set<Id>();
        Set<Id> idsNuevas = new Set<Id>();
        Set<String> llaves = new Set<String>();
        for (Encuesta_CE__c e : nuevas) {
            contactos.add(e.Contacto__c);
            idsNuevas.add(e.Id);
            llaves.add(llaveDe(e));
        }
        List<Encuesta_CE__c> candidatas = (List<Encuesta_CE__c>) Database.queryWithBinds(
            'SELECT Id, Contacto__c, Tipo__c, Referencia__c, Capacitacion__c, Implementacion__c FROM Encuesta_CE__c WHERE Contacto__c IN :contactos ' +
            'AND Estatus__c IN (:pendiente, :enviada, :sinRespuesta) AND Id NOT IN :idsNuevas',
            new Map<String, Object>{
                'contactos' => contactos, 'pendiente' => ESTATUS_PENDIENTE, 'sinRespuesta' => ESTATUS_SIN_RESPUESTA,
                'enviada' => ESTATUS_ENVIADA, 'idsNuevas' => idsNuevas
            },
            AccessLevel.SYSTEM_MODE
        );
        List<Encuesta_CE__c> anteriores = new List<Encuesta_CE__c>();
        for (Encuesta_CE__c e : candidatas) {
            if (llaves.contains(llaveDe(e))) {
                e.Estatus__c = ESTATUS_REEMPLAZADA;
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
    private static Encuesta_CE__c construir(Solicitud s, Contact c, Integer diasVigencia) {
        if (c == null) {
            throw new EncuestaException('No se encontró el contacto.');
        }
        if (String.isBlank(c.Email)) {
            throw new EncuestaException('El contacto no tiene correo electrónico.');
        }
        if (!new Set<String>{ TIPO_ENTORNO, TIPO_EVALUATEST, TIPO_PROYECTO }.contains(s.tipo)) {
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
            Consultor_Nombre__c = s.consultor != null ? s.consultor : s.especialista,
            Capacitacion__c = s.capacitacionId,
            Implementacion__c = s.implementacionId,
            Especialista_Entorno__c = s.especialista,
            Tipo_Servicio__c = s.tipoSesion,
            Fecha_Expiracion__c = Datetime.now().addDays(dias)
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
        for (Pregunta_Encuesta_CE__mdt p : preguntasActivas(encuesta.Tipo__c)) {
            vista.preguntas.add(aDto(p, encuesta));
        }
        return vista;
    }

    // ------------------------------------------------------------------ Escritura

    /**
     * @description Valida y guarda las respuestas. Un enlace solo se puede contestar una vez.
     *
     * Reglas (todas del lado servidor):
     *  - Preguntas no visibles (por su dependencia) se ignoran aunque vengan en el envío.
     *  - Preguntas de solo lectura se ignoran: el valor precargado no se puede alterar.
     *  - Las obligatorias visibles deben tener valor.
     *  - Opciones y rangos se validan contra el picklist del campo y la escala configurada.
     *  - Si hay cualquier error, no se guarda nada.
     *
     * @param token Token del enlace.
     * @param respuestas Mapa código de pregunta -> valor (String, número o lista para opción múltiple).
     * @return Resultado con éxito, o con mensaje general / errores por pregunta.
     */
    public static EncuestaCEDto.Resultado guardarRespuestas(String token, Map<String, Object> respuestas) {
        EncuestaCEDto.Resultado resultado = new EncuestaCEDto.Resultado();
        // FOR UPDATE: dos envíos simultáneos del mismo enlace no pueden contestar ambos.
        Encuesta_CE__c encuesta = buscarPorToken(token, true);
        String estado = estadoDe(encuesta);
        if (estado != EncuestaCEDto.LISTA) {
            resultado.mensaje = mensajePorEstado(estado);
            return resultado;
        }

        Map<String, Object> enviadas = respuestas == null ? new Map<String, Object>() : respuestas;
        Map<String, String> valorEfectivo = new Map<String, String>(); // para evaluar dependencias
        Map<String, Schema.SObjectField> camposObjeto = Schema.SObjectType.Encuesta_CE__c.fields.getMap();

        for (Pregunta_Encuesta_CE__mdt p : preguntasActivas(encuesta.Tipo__c)) {
            if (!esVisible(p, valorEfectivo)) {
                continue;
            }
            Schema.SObjectField campo = camposObjeto.get(p.Campo_Destino__c);
            if (campo == null) {
                throw new EncuestaException('La pregunta ' + p.DeveloperName + ' apunta a un campo inexistente: ' + p.Campo_Destino__c);
            }
            if (p.Solo_Lectura__c == true) {
                valorEfectivo.put(p.DeveloperName, textoDe(encuesta.get(p.Campo_Destino__c)));
                continue;
            }

            String normalizado = normalizar(enviadas.get(p.DeveloperName));
            valorEfectivo.put(p.DeveloperName, normalizado);

            if (String.isBlank(normalizado)) {
                if (p.Obligatoria__c == true) {
                    resultado.errores.put(p.DeveloperName, 'Esta pregunta es obligatoria.');
                } else {
                    encuesta.put(p.Campo_Destino__c, null);
                }
                continue;
            }
            String error = validarYAsignar(p, campo.getDescribe(), normalizado, encuesta);
            if (error != null) {
                resultado.errores.put(p.DeveloperName, error);
            }
        }

        if (!resultado.errores.isEmpty()) {
            resultado.mensaje = 'Revisa las preguntas marcadas.';
            return resultado;
        }

        encuesta.Estatus__c = ESTATUS_CONTESTADA;
        encuesta.Fecha_Respuesta__c = Datetime.now();
        Database.update(encuesta, AccessLevel.SYSTEM_MODE);
        resultado.exito = true;
        return resultado;
    }

    // ------------------------------------------------------------------ Internos

    /**
     * Todos los campos de la encuesta. Se derivan del describe en vez de listarse a mano: así una pregunta nueva
     * (campo nuevo en `Encuesta_CE__c` + registro de metadata) no obliga a tocar esta clase.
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

    /**
     * Preguntas activas del tipo, ordenadas (el orden se resuelve en SOQL, no en memoria).
     * SYSTEM_MODE por la misma razón que `buscarPorToken`: el guest no tiene acceso directo al metadata.
     */
    private static List<Pregunta_Encuesta_CE__mdt> preguntasActivas(String tipo) {
        return (List<Pregunta_Encuesta_CE__mdt>) Database.queryWithBinds(
            'SELECT DeveloperName, Orden__c, Texto__c, Tipo_Respuesta__c, Campo_Destino__c, Obligatoria__c, ' +
            'Solo_Lectura__c, Depende_De__c, Depende_Valor__c, Escala_Min__c, Escala_Max__c ' +
            'FROM Pregunta_Encuesta_CE__mdt WHERE Activa__c = true AND Tipo_Encuesta__c = :tipo ORDER BY Orden__c ASC',
            new Map<String, Object>{ 'tipo' => tipo }, AccessLevel.SYSTEM_MODE
        );
    }

    private static EncuestaCEDto.Pregunta aDto(Pregunta_Encuesta_CE__mdt p, Encuesta_CE__c encuesta) {
        EncuestaCEDto.Pregunta dto = new EncuestaCEDto.Pregunta();
        dto.codigo = p.DeveloperName;
        dto.texto = p.Texto__c;
        dto.tipoRespuesta = p.Tipo_Respuesta__c;
        dto.obligatoria = p.Obligatoria__c == true;
        dto.soloLectura = p.Solo_Lectura__c == true;
        dto.dependeDe = p.Depende_De__c;
        dto.dependeValor = p.Depende_Valor__c;
        dto.escalaMin = p.Escala_Min__c?.intValue();
        dto.escalaMax = p.Escala_Max__c?.intValue();
        dto.valorInicial = textoDe(encuesta.get(p.Campo_Destino__c));
        if (p.Tipo_Respuesta__c == 'Opcion unica' || p.Tipo_Respuesta__c == 'Opcion multiple') {
            dto.opciones = opcionesDe(p.Campo_Destino__c);
        }
        return dto;
    }

    /** Opciones activas del picklist del campo destino: una sola fuente de verdad. */
    private static List<String> opcionesDe(String campoApi) {
        List<String> opciones = new List<String>();
        Schema.DescribeFieldResult d = Schema.SObjectType.Encuesta_CE__c.fields.getMap().get(campoApi).getDescribe();
        for (Schema.PicklistEntry e : d.getPicklistValues()) {
            if (e.isActive()) {
                opciones.add(e.getValue());
            }
        }
        return opciones;
    }

    /** Una pregunta es visible si no depende de otra, o si la otra es visible y tiene el valor esperado. */
    private static Boolean esVisible(Pregunta_Encuesta_CE__mdt p, Map<String, String> valorEfectivo) {
        if (String.isBlank(p.Depende_De__c)) {
            return true;
        }
        // Si la pregunta padre no se evaluó (oculta o inexistente), esta tampoco se muestra.
        return valorEfectivo.containsKey(p.Depende_De__c) && valorEfectivo.get(p.Depende_De__c) == p.Depende_Valor__c;
    }

    /** Convierte cualquier valor recibido del navegador a texto comparable ("" si no hay). */
    private static String normalizar(Object valor) {
        if (valor == null) {
            return '';
        }
        if (valor instanceof List<Object>) {
            List<String> partes = new List<String>();
            for (Object o : (List<Object>) valor) {
                if (o != null && String.isNotBlank(String.valueOf(o))) {
                    partes.add(String.valueOf(o).trim());
                }
            }
            return String.join(partes, SEPARADOR_MULTI);
        }
        return String.valueOf(valor).trim();
    }

    private static String textoDe(Object valor) {
        return valor == null ? null : String.valueOf(valor);
    }

    /**
     * Valida el valor según el tipo de pregunta y lo asigna al campo destino.
     * @return mensaje de error, o null si todo bien.
     */
    private static String validarYAsignar(Pregunta_Encuesta_CE__mdt p, Schema.DescribeFieldResult campo,
                                          String valor, Encuesta_CE__c encuesta) {
        String tipo = p.Tipo_Respuesta__c;
        if (tipo == 'Correo') {
            if (!CORREO_VALIDO.matcher(valor).matches()) {
                return 'Escribe un correo electrónico válido.';
            }
        } else if (tipo == 'Escala') {
            Integer n;
            try {
                n = Integer.valueOf(valor);
            } catch (Exception e) {
                return 'Elige un número de la escala.';
            }
            Integer min = p.Escala_Min__c?.intValue() ?? 1;
            Integer max = p.Escala_Max__c?.intValue() ?? 10;
            if (n < min || n > max) {
                return 'Elige un valor entre ' + min + ' y ' + max + '.';
            }
            encuesta.put(p.Campo_Destino__c, n);
            return null;
        } else if (tipo == 'Opcion unica' || tipo == 'Opcion multiple') {
            Set<String> permitidas = new Set<String>(opcionesDe(p.Campo_Destino__c));
            for (String parte : valor.split(SEPARADOR_MULTI)) {
                if (!permitidas.contains(parte)) {
                    return 'Selecciona una opción de la lista.';
                }
            }
            if (tipo == 'Opcion unica' && valor.contains(SEPARADOR_MULTI)) {
                return 'Selecciona una sola opción.';
            }
        }
        Integer maxLongitud = campo.getLength();
        if (maxLongitud > 0 && valor.length() > maxLongitud) {
            return 'Máximo ' + maxLongitud + ' caracteres.';
        }
        encuesta.put(p.Campo_Destino__c, valor);
        return null;
    }
}
