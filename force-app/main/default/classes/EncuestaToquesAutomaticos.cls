/**
 * @description Toques 2 y 3 AUTOMÁTICOS de la encuesta de satisfacción. Corre todos los días a las 9:00 de la mañana (ver `programar()`):
 * a cada persona que recibió la encuesta sin contestarla y a quien ya le toca el siguiente toque ese día (3 y 6 días después del primer
 * envío, con al menos 3 días entre uno y otro: las reglas de `EncuestaToques`), le manda el siguiente toque.
 *
 * Aplica a TODAS las soluciones (aunque el primer envío haya sido manual): capacitación Pagada e implementación/proyecto, con "Envío
 * automático" marcado en la definición. Continua no lleva encuesta. En un sandbox solo manda a los dominios de prueba. Cada registro se
 * procesa por separado (un fallo no detiene a los demás).
 *
 * Avisos: a cada RESPONSABLE (el nombre de "Responsable de la Capacitación/Implementación", con su correo en el metadato
 * Encuesta_Responsable__mdt) y a los CONSULTORES ASOCIADOS del registro (campo "Consultor Asociado") les llega UNA notificación de Salesforce (la campanita, si tiene usuario) y UN correo al terminar el trabajo del día,
 * con cuántos registros tienen novedades y qué pasó. Quien ya no está en Brivé no tiene correo en la lista: no se le avisa a nadie.
 * Cuando se manda el TOQUE 3, el aviso le llega además al DUEÑO DE LA OPORTUNIDAD del registro, si es un usuario activo y la cuenta no es de prueba (Patito).
 * En un sandbox la campanita va a quien corre el trabajo y el correo a la primera dirección permitida (etiqueta Encuesta_Correos_Sandbox).
 */
public without sharing class EncuestaToquesAutomaticos implements Schedulable, Database.Batchable<Id>, Database.Stateful {
    public static final String NOMBRE_TRABAJO = 'Toques automáticos de encuestas de satisfacción';
    /** Todos los días a las 9:00 (hora del usuario que lo programa). */
    public static final String CRON_9AM = '0 0 9 * * ?';
    @TestVisible private static final Integer MAX_ENVIOS_POR_REGISTRO = 40;
    @TestVisible private static final List<String> DEFINICIONES = new List<String>{
        'Satisfacción Capacitación', 'Satisfacción Implementación', 'Satisfacción Proyecto'
    };

    private static final String TIPO_AVISO = 'Encuesta_Seguimiento';
    /** Solo pruebas: los correos diarios que se armaron. */
    @TestVisible private static final List<Messaging.SingleEmailMessage> correosDeResumen = new List<Messaging.SingleEmailMessage>();
    /** Solo pruebas: avisos que se habrían mandado (usuario | título | cuerpo) y, si es true, no se manda la notificación de verdad. */
    @TestVisible private static final List<String> avisosDePrueba = new List<String>();
    @TestVisible private static Boolean soloRegistrarAvisos = false;

    /** Lo que pasó hoy con los registros de un responsable: cuáles tuvieron toque 2, toque 3 o una encuesta caducada (un registro puede estar en varios). */
    public class Resumen {
        public Set<Id> registros = new Set<Id>();
        public Set<Id> conToque2 = new Set<Id>();
        public Set<Id> conToque3 = new Set<Id>();
        public Set<Id> conCaducadas = new Set<Id>();
        /** Qué le pasó a cada registro (para el correo diario). */
        public Map<Id, EncuestaCorreoResumen.Detalle> detalles = new Map<Id, EncuestaCorreoResumen.Detalle>();
    }

    private List<Id> ids;
    /** Correo del responsable -> lo que pasó hoy (se junta en cada lote y se avisa al final). */
    private Map<String, Resumen> resumenes = new Map<String, Resumen>();

    public EncuestaToquesAutomaticos() {
    }

    private EncuestaToquesAutomaticos(List<Id> ids) {
        this.ids = ids;
    }

    /** Corre ahora el trabajo (toques y avisos del día) solo para estos registros; sirve para probar sin esperar a las 9:00. */
    public static Id correrAhora(List<Id> registros) {
        return Database.executeBatch(new EncuestaToquesAutomaticos(registros), 1);
    }

    /** Programa el trabajo diario de las 9:00. Si ya existe uno con ese nombre, no lo duplica. Devuelve el Id del trabajo. */
    public static Id programar() {
        for (CronTrigger t : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :NOMBRE_TRABAJO AND State != 'DELETED' LIMIT 1]) {
            return t.Id;
        }
        return System.schedule(NOMBRE_TRABAJO, CRON_9AM, new EncuestaToquesAutomaticos());
    }

    // ---- Schedulable: busca los registros con encuestas enviadas sin contestar y los procesa de uno en uno ----
    public void execute(SchedulableContext contexto) {
        Database.executeBatch(new EncuestaToquesAutomaticos(registrosConPendientes()), 1);
    }

    @TestVisible
    private static List<Id> registrosConPendientes() {
        Datetime ahoraConsulta = Datetime.now();
        Set<Id> registros = new Set<Id>();
        for (Encuesta__c e : [
            SELECT Capacitacion__c, Implementacion__c FROM Encuesta__c
            WHERE Estatus__c = :EncuestaService.ESTATUS_ENVIADA AND Definicion__c IN :DEFINICIONES AND Numero_Toque__c < :EncuestaToques.MAX_TOQUES
            AND Fecha_Envio__c = LAST_N_DAYS:14 AND (Capacitacion__c != NULL OR Implementacion__c != NULL)
            WITH SYSTEM_MODE LIMIT 5000
        ]) {
            registros.add(e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c);
        }
        for (Encuesta__c e : [
            SELECT Capacitacion__c, Implementacion__c FROM Encuesta__c
            WHERE Estatus__c = :EncuestaService.ESTATUS_ENVIADA AND Definicion__c IN :DEFINICIONES AND Fecha_Expiracion__c < :ahoraConsulta
            AND Fecha_Expiracion__c = LAST_N_DAYS:30 AND Aviso_Caducidad__c = false AND (Capacitacion__c != NULL OR Implementacion__c != NULL)
            WITH SYSTEM_MODE LIMIT 5000
        ]) {
            registros.add(e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c);
        }
        return new List<Id>(registros);
    }

    // ---- Batchable (de a un registro, para tener los límites de Salesforce completos en cada uno) ----
    public Iterable<Id> start(Database.BatchableContext contexto) {
        return ids == null ? new List<Id>() : ids;
    }

    public void execute(Database.BatchableContext contexto, List<Id> alcance) {
        for (Id registroId : alcance) {
            try {
                procesar(registroId, resumenes);
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'Toques automáticos fallaron en ' + registroId + ': ' + e.getMessage());
            }
        }
    }

    public void finish(Database.BatchableContext contexto) {
        despachar(resumenes);
    }

    /** Manda el toque que toque hoy a cada persona de este registro. Devuelve cuántos correos mandó. */
    @TestVisible
    private static Integer procesar(Id registroId) {
        return procesar(registroId, new Map<String, Resumen>());
    }

    @TestVisible
    private static Integer procesar(Id registroId, Map<String, Resumen> resumenes) {
        String objeto = registroId.getSObjectType().getDescribe().getName();
        Boolean esCapacitacion = objeto == 'Capacitaci_n__c';
        String consulta = esCapacitacion
            ? 'SELECT Id, Name, RecordType.DeveloperName, Soluci_n_Adquirida__c, Responsable_de_la_Capacitaci_n__c, Consultor_Asociado__c, Cuenta_Comercial__r.Name, Contacto__r.FirstName, Oportunidad__c, Oportunidad__r.Name, Oportunidad__r.OwnerId FROM Capacitaci_n__c WHERE Id = :id'
            : 'SELECT Id, Name, Tipo_de_Ejecucion__c, Soluci_n_adquirida__c, Responsable_de_la_Implementaci_n__c, Consultor_Asociado__c, Cuenta_Comercial__r.Name, Contacto__r.FirstName, Oportunidad__c, Oportunidad__r.Name, Oportunidad__r.OwnerId FROM Delivery_y_Desarrollo__c WHERE Id = :id';
        List<SObject> filas = Database.queryWithBinds(consulta, new Map<String, Object>{ 'id' => registroId }, AccessLevel.SYSTEM_MODE);
        if (filas.isEmpty()) {
            return 0;
        }
        SObject r = filas[0];
        String definicion;
        if (esCapacitacion) {
            if (r.getSObject('RecordType')?.get('DeveloperName') == EncuestaAutoEnvio.TIPO_SIN_ENCUESTA) {
                return 0;
            }
            definicion = 'Satisfacción Capacitación';
        } else {
            String tipo = (String) r.get('Tipo_de_Ejecucion__c');
            definicion = tipo == 'Proyecto' ? 'Satisfacción Proyecto' : (tipo == 'Implementación' ? 'Satisfacción Implementación' : null);
        }
        if (definicion == null) {
            return 0;
        }
        List<Encuesta_Definicion__mdt> defs = [SELECT Activa__c, Envio_Automatico__c FROM Encuesta_Definicion__mdt WHERE MasterLabel = :definicion LIMIT 1];
        if (defs.isEmpty() || defs[0].Activa__c != true || (EncuestaAutoEnvio.simularAutomatico != null ? EncuestaAutoEnvio.simularAutomatico != true : defs[0].Envio_Automatico__c != true)) {
            return 0;
        }
        if (EncuestaAutoEnvio.enviosPausados() || EncuestaSatisfaccion.calificacionCapturadaAMano(registroId)) {
            return 0; // en pausa, o el registro ya tiene la calificación capturada a mano: no hay toques ni avisos
        }
        Boolean esSandbox = EncuestaAutoEnvio.simularSandbox != null ? EncuestaAutoEnvio.simularSandbox : [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;

        String campoOrigen = esCapacitacion ? 'Capacitacion__c' : 'Implementacion__c';
        List<String> responsable = destinatariosDelRegistro(r, esCapacitacion);
        String tipoLegible = definicion == 'Satisfacción Capacitación' ? 'Capacitación' : (definicion == 'Satisfacción Proyecto' ? 'Proyecto' : 'Implementación');
        EncuestaCorreoResumen.Detalle info = new EncuestaCorreoResumen.Detalle(
            registroId, (String) r.get('Name'), tipoLegible, (String) r.getSObject('Cuenta_Comercial__r')?.get('Name'),
            (String) r.get(esCapacitacion ? 'Soluci_n_Adquirida__c' : 'Soluci_n_adquirida__c')
        );
        String nombreResponsable = (String) r.get(esCapacitacion ? 'Responsable_de_la_Capacitaci_n__c' : 'Responsable_de_la_Implementaci_n__c');
        info.seg.responsableNombre = nombreResponsable;
        info.seg.oportunidadId = (Id) r.get('Oportunidad__c');
        info.seg.oportunidadNombre = (String) r.getSObject('Oportunidad__r')?.get('Name');
        info.seg.responsableCorreo = correoDelResponsable(nombreResponsable);
        avisarCaducadas(registroId, campoOrigen, definicion, responsable, info, resumenes);

        Map<String, List<Encuesta__c>> porPersona = new Map<String, List<Encuesta__c>>();
        for (Encuesta__c e : (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id, Estatus__c, Es_Adicional__c, Correo_Destinatario__c, Contacto_Correo__c, Fecha_Envio__c, Fecha_Expiracion__c, Numero_Toque__c ' +
            'FROM Encuesta__c WHERE ' + campoOrigen + ' = :id AND Definicion__c = :definicion ORDER BY CreatedDate DESC LIMIT 500',
            new Map<String, Object>{ 'id' => registroId, 'definicion' => definicion }, AccessLevel.SYSTEM_MODE
        )) {
            String llave = EncuestaToques.llavePersona(e);
            if (!porPersona.containsKey(llave)) {
                porPersona.put(llave, new List<Encuesta__c>());
            }
            porPersona.get(llave).add(e);
        }

        // "Hoy" cuenta completo: a las 9:00 ya toca el toque que se vence en cualquier hora de hoy.
        Datetime finDeHoy = Datetime.newInstance(Date.today(), Time.newInstance(23, 59, 59, 0));
        List<String> correos = new List<String>();
        List<Boolean> sonAdicionales = new List<Boolean>();
        List<Integer> toques = new List<Integer>();
        for (String llave : porPersona.keySet()) {
            List<Encuesta__c> previas = porPersona.get(llave);
            EncuestaToques.Decision d = EncuestaToques.decidir(previas, finDeHoy);
            if (!d.puede || d.termino || d.toque < 2 || correos.size() >= MAX_ENVIOS_POR_REGISTRO) {
                continue;
            }
            // si el último envío ya caducó sin contestarse, ya no hay más toques (solo el aviso de que caducó)
            Encuesta__c ultima;
            for (Encuesta__c p : previas) {
                if (p.Fecha_Envio__c != null && (ultima == null || p.Fecha_Envio__c > ultima.Fecha_Envio__c)) {
                    ultima = p;
                }
            }
            if (ultima != null && ultima.Fecha_Expiracion__c != null && ultima.Fecha_Expiracion__c < Datetime.now()) {
                continue;
            }
            String correo = null;
            for (Encuesta__c p : previas) {
                correo = String.isNotBlank(p.Correo_Destinatario__c) ? p.Correo_Destinatario__c : p.Contacto_Correo__c;
                if (String.isNotBlank(correo)) {
                    break;
                }
            }
            correo = correo?.trim().toLowerCase();
            if (String.isBlank(correo) || !EncuestaAutoEnvio.permitido(correo, esSandbox)) {
                continue;
            }
            correos.add(correo);
            sonAdicionales.add(llave != EncuestaToques.llavePrincipal());
            toques.add(d.toque);
        }
        if (correos.isEmpty()) {
            completarSeguimiento(registroId, campoOrigen, definicion, info.seg);
            return 0;
        }

        Id remitente = EncuestaCorreo.remitenteId();
        List<Messaging.SingleEmailMessage> mensajes = new List<Messaging.SingleEmailMessage>();
        List<Encuesta__c> creadas = new List<Encuesta__c>();
        for (Integer i = 0; i < correos.size(); i++) {
            Encuesta__c e = EncuestaService.crearParaPersona(registroId, definicion, correos[i], sonAdicionales[i], toques[i]);
            String nombre = sonAdicionales[i] ? null : (String) r.getSObject('Contacto__r')?.get('FirstName');
            mensajes.add(EncuestaCorreo.armar(nombre, correos[i], definicion, e.Fecha_Expiracion__c, EncuestaService.urlEncuesta(e.Token__c), toques[i], remitente));
            creadas.add(e);
        }
        List<String> fallas = EncuestaCorreo.mandar(mensajes);
        List<Encuesta__c> enviadas = new List<Encuesta__c>();
        for (Integer i = 0; i < fallas.size(); i++) {
            if (fallas[i] == null) {
                enviadas.add(new Encuesta__c(
                    Id = creadas[i].Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now(), Numero_Toque__c = toques[i], Correo_Destinatario__c = correos[i]
                ));
            } else {
                System.debug(LoggingLevel.WARN, 'No se pudo mandar el toque ' + toques[i] + ' a ' + correos[i] + ': ' + fallas[i]);
            }
        }
        if (!enviadas.isEmpty()) {
            Database.update(enviadas, AccessLevel.SYSTEM_MODE);
            // el dueño de la oportunidad se suma solo en el toque 3, y solo si no recibía ya el aviso como responsable o consultor
            String dueno = correoDelDueno((Id) r.getSObject('Oportunidad__r')?.get('OwnerId'));
            if (responsable.contains(dueno) || esCuentaDePrueba(info.cuenta)) {
                dueno = null;
            }
            for (Encuesta__c e : enviadas) {
                info.seg.personas.add(new EncuestaCorreoResumen.Persona(e.Correo_Destinatario__c, (Integer) e.Numero_Toque__c, false, e.Fecha_Envio__c));
                anotarTodos(resumenes, responsable, registroId, info, (Integer) e.Numero_Toque__c, 0);
                if (dueno != null && e.Numero_Toque__c == EncuestaToques.MAX_TOQUES) {
                    anotar(resumenes, dueno, registroId, info, EncuestaToques.MAX_TOQUES, 0);
                    resumenes.get(dueno).detalles.get(registroId).comoDueno = true;
                }
            }
        }
        completarSeguimiento(registroId, campoOrigen, definicion, info.seg);
        return enviadas.size();
    }

    /** Estado del registro para el aviso: cuántos contestaron (y su promedio), cuántos faltan, qué toca después y cuándo caduca. */
    private static void completarSeguimiento(Id registroId, String campoOrigen, String definicion, EncuestaCorreoResumen.Seguimiento seg) {
        if (seg.personas.isEmpty()) {
            return; // este registro no aparece hoy en el aviso
        }
        Map<String, List<Encuesta__c>> porPersona = new Map<String, List<Encuesta__c>>();
        for (Encuesta__c e : (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id, Estatus__c, Es_Adicional__c, Correo_Destinatario__c, Contacto_Correo__c, Fecha_Envio__c, Fecha_Expiracion__c, Numero_Toque__c, Puntaje__c ' +
            'FROM Encuesta__c WHERE ' + campoOrigen + ' = :id AND Definicion__c = :definicion ORDER BY CreatedDate DESC LIMIT 500',
            new Map<String, Object>{ 'id' => registroId, 'definicion' => definicion }, AccessLevel.SYSTEM_MODE
        )) {
            String llave = EncuestaToques.llavePersona(e);
            if (!porPersona.containsKey(llave)) {
                porPersona.put(llave, new List<Encuesta__c>());
            }
            porPersona.get(llave).add(e);
        }
        Decimal suma = 0;
        Integer conPuntaje = 0;
        Datetime ahora = Datetime.now();
        for (List<Encuesta__c> previas : porPersona.values()) {
            Boolean contestada = false;
            Boolean seEnvio = false;
            Encuesta__c ultima;
            for (Encuesta__c e : previas) {
                if (e.Estatus__c == EncuestaService.ESTATUS_CONTESTADA) {
                    contestada = true;
                    if (e.Puntaje__c != null) {
                        suma += e.Puntaje__c;
                        conPuntaje++;
                    }
                }
                if (e.Fecha_Envio__c != null) {
                    seEnvio = true;
                    if (ultima == null || e.Fecha_Envio__c > ultima.Fecha_Envio__c) {
                        ultima = e;
                    }
                }
            }
            if (!seEnvio) {
                continue;
            }
            seg.enviadas++;
            if (contestada) {
                seg.contestadas++;
                continue;
            }
            seg.sinContestar++;
            EncuestaToques.Decision d = EncuestaToques.decidir(previas, ahora);
            if (!d.termino && d.desde != null && (seg.siguienteFecha == null || d.desde < seg.siguienteFecha)) {
                seg.siguienteFecha = d.desde;
                seg.siguienteToque = d.toque;
            }
            if (ultima != null && ultima.Fecha_Expiracion__c != null && (seg.caduca == null || ultima.Fecha_Expiracion__c > seg.caduca)) {
                seg.caduca = ultima.Fecha_Expiracion__c;
            }
        }
        seg.promedio = conPuntaje > 0 ? (suma / conPuntaje).setScale(1) : null;
    }

    /** Marca (una sola vez) las encuestas de este registro que caducaron sin contestarse y lo anota para el aviso del responsable. */
    private static void avisarCaducadas(Id registroId, String campoOrigen, String definicion, List<String> responsable, EncuestaCorreoResumen.Detalle info, Map<String, Resumen> resumenes) {
        List<Encuesta__c> caducadas = (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id, Correo_Destinatario__c, Contacto_Correo__c, Numero_Toque__c, Fecha_Envio__c FROM Encuesta__c WHERE ' + campoOrigen + ' = :id AND Definicion__c = :definicion AND Estatus__c = :enviada ' +
            'AND Fecha_Expiracion__c < :ahora AND Aviso_Caducidad__c = false',
            new Map<String, Object>{ 'id' => registroId, 'definicion' => definicion, 'enviada' => EncuestaService.ESTATUS_ENVIADA, 'ahora' => Datetime.now() },
            AccessLevel.SYSTEM_MODE
        );
        if (caducadas.isEmpty()) {
            return;
        }
        for (Encuesta__c e : caducadas) {
            String correoCad = String.isNotBlank(e.Correo_Destinatario__c) ? e.Correo_Destinatario__c : e.Contacto_Correo__c;
            info.seg.personas.add(new EncuestaCorreoResumen.Persona(correoCad, e.Numero_Toque__c == null ? null : e.Numero_Toque__c.intValue(), true, e.Fecha_Envio__c));
            e.Aviso_Caducidad__c = true;
            e.Fecha_Aviso_Caducidad__c = Datetime.now();
        }
        Database.update(caducadas, AccessLevel.SYSTEM_MODE);
        anotarTodos(resumenes, responsable, registroId, info, 0, caducadas.size());
    }

    /**
     * A quién se le avisa de este registro: su responsable y los CONSULTORES ASOCIADOS (campo "Consultor Asociado", selección múltiple;
     * "N/A" no cuenta). Todos se cruzan por nombre con su correo en Encuesta_Responsable__mdt, sin repetir.
     */
    @TestVisible
    private static List<String> destinatariosDelRegistro(SObject r, Boolean esCapacitacion) {
        List<String> destinatarios = new List<String>();
        String responsable = correoDelResponsable((String) r.get(esCapacitacion ? 'Responsable_de_la_Capacitaci_n__c' : 'Responsable_de_la_Implementaci_n__c'));
        if (String.isNotBlank(responsable)) {
            destinatarios.add(responsable);
        }
        String asociados = (String) r.get('Consultor_Asociado__c');
        if (String.isNotBlank(asociados)) {
            for (String nombre : asociados.split(';')) {
                String limpio = nombre.trim();
                if (String.isBlank(limpio) || limpio == 'N/A') {
                    continue;
                }
                String correo = correoDelResponsable(limpio);
                if (String.isNotBlank(correo) && !destinatarios.contains(correo)) {
                    destinatarios.add(correo);
                }
            }
        }
        return destinatarios;
    }

    /** Cuentas de prueba: las de nombre "Patito" (la misma regla que el dashboard). */
    private static Boolean esCuentaDePrueba(String cuenta) {
        return cuenta != null && cuenta.containsIgnoreCase('patito');
    }

    /** Correo del dueño de la oportunidad, solo si es un usuario activo; null en cualquier otro caso. */
    @TestVisible
    private static String correoDelDueno(Id duenoId) {
        for (User u : [SELECT Email FROM User WHERE Id = :duenoId AND IsActive = true WITH SYSTEM_MODE]) {
            return u.Email?.trim().toLowerCase();
        }
        return null;
    }

    private static void anotarTodos(Map<String, Resumen> resumenes, List<String> destinatarios, Id registroId, EncuestaCorreoResumen.Detalle info, Integer toque, Integer caducadas) {
        for (String correo : destinatarios) {
            anotar(resumenes, correo, registroId, info, toque, caducadas);
        }
    }

    /** Suma una novedad al resumen del responsable (toque 2 o 3 enviado a una persona, o encuestas caducadas). */
    private static void anotar(Map<String, Resumen> resumenes, String correoResponsable, Id registroId, EncuestaCorreoResumen.Detalle info, Integer toque, Integer caducadas) {
        if (String.isBlank(correoResponsable)) {
            return; // sin responsable con correo (ya no está en Brivé) no hay a quién avisar
        }
        Resumen r = resumenes.get(correoResponsable);
        if (r == null) {
            r = new Resumen();
            resumenes.put(correoResponsable, r);
        }
        r.registros.add(registroId);
        EncuestaCorreoResumen.Detalle d = r.detalles.get(registroId);
        if (d == null) {
            d = new EncuestaCorreoResumen.Detalle(info.id, info.nombre, info.tipo, info.cuenta, info.solucion); // una copia por destinatario
            d.seg = info.seg; // el seguimiento del registro es el mismo para todos
            r.detalles.put(registroId, d);
        }
        d.personasCaducadas += caducadas;
        if (toque == 2) {
            d.personasToque2++;
        } else if (toque == 3) {
            d.personasToque3++;
        }
        if (toque == 2) {
            r.conToque2.add(registroId);
        } else if (toque == 3) {
            r.conToque3.add(registroId);
        }
        if (caducadas > 0) {
            r.conCaducadas.add(registroId);
        }
    }

    private static String registros(Integer n) {
        return n + (n == 1 ? ' registro' : ' registros');
    }

    /** Texto de la campanita: cuántos registros y qué pasó, sin listar uno por uno. */
    @TestVisible
    private static String textoDelResumen(Resumen r) {
        List<String> partes = new List<String>();
        if (!r.conToque2.isEmpty()) {
            partes.add(registros(r.conToque2.size()) + ' con toque 2');
        }
        if (!r.conToque3.isEmpty()) {
            partes.add(registros(r.conToque3.size()) + ' con toque 3');
        }
        if (!r.conCaducadas.isEmpty()) {
            partes.add(registros(r.conCaducadas.size()) + ' con encuesta caducada sin contestar');
        }
        return 'De tus registros, hoy: ' + String.join(partes, ' · ') + (r.registros.size() == 1 ? '. Toca para abrir el registro.' : '. Toca para ver el detalle en el dashboard de encuestas.');
    }

    /** Correo de Brivé de un responsable (por el nombre que trae el registro); null si no está en la lista (ya no está en Brivé). */
    @TestVisible
    private static String correoDelResponsable(String nombre) {
        if (String.isBlank(nombre)) {
            return null;
        }
        for (Encuesta_Responsable__mdt r : Encuesta_Responsable__mdt.getAll().values()) {
            if (r.MasterLabel != null && r.MasterLabel.equalsIgnoreCase(nombre.trim()) && String.isNotBlank(r.Correo__c)) {
                return r.Correo__c.trim().toLowerCase();
            }
        }
        return null;
    }

    /** Cómo saludar a cada destinatario: el nombre corto de la lista de responsables o, si no está (dueño de oportunidad), su nombre de usuario. */
    private static Map<String, String> saludosDe(Set<String> correos) {
        Map<String, String> saludos = new Map<String, String>();
        Set<String> faltan = new Set<String>();
        for (String correo : correos) {
            String corto = nombreCorto(correo);
            if (String.isBlank(corto)) {
                faltan.add(correo);
            } else {
                saludos.put(correo, corto);
            }
        }
        if (!faltan.isEmpty()) {
            for (User u : [SELECT Email, FirstName FROM User WHERE IsActive = true AND Email IN :faltan WITH SYSTEM_MODE]) {
                saludos.put(u.Email.toLowerCase(), u.FirstName);
            }
        }
        return saludos;
    }

    /** Cómo se saluda a ese correo ("Paola"); null si no está en la lista. */
    private static String nombreCorto(String correo) {
        for (Encuesta_Responsable__mdt r : Encuesta_Responsable__mdt.getAll().values()) {
            if (r.Correo__c != null && r.Correo__c.trim().equalsIgnoreCase(correo)) {
                return r.Nombre_Corto__c;
            }
        }
        return null;
    }

    /**
     * Avisa a cada responsable: la campanita (solo si su correo es el de un usuario activo de Salesforce) y el correo diario. En un sandbox todo
     * va a quien corre el trabajo, con el destinatario real en el asunto, para no escribirle a nadie con datos de prueba. Un fallo no frena nada.
     */
    @TestVisible
    private static void despachar(Map<String, Resumen> resumenes) {
        if (resumenes.isEmpty()) {
            return;
        }
        try {
            Boolean esSandbox = EncuestaAutoEnvio.simularSandbox != null ? EncuestaAutoEnvio.simularSandbox : [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;
            Map<String, User> usuarios = new Map<String, User>();
            if (!esSandbox) {
                for (User u : [SELECT Id, Email FROM User WHERE IsActive = true AND Email IN :resumenes.keySet()]) {
                    usuarios.put(u.Email.toLowerCase(), u);
                }
            }
            List<String> permitidosPrueba = EncuestaCorreo.correosPermitidosEnSandbox();
            String correoPrueba = permitidosPrueba.isEmpty() ? '' : permitidosPrueba[0];
            Map<String, String> redirecciones = EncuestaCorreo.redireccionesSandbox();
            Id remitente = EncuestaCorreo.remitenteId();
            // Copias de los avisos (solo fuera de un sandbox) para comprobar que funcionan: correos en CC y usuarios que reciben también la campanita.
            List<String> copiasCorreo = esSandbox ? new List<String>() : listaDeCorreos(Label.Encuesta_Avisos_Copia);
            List<User> usuariosCopia = new List<User>();
            List<String> copiasUsuarios = esSandbox ? new List<String>() : listaDeCorreos(Label.Encuesta_Avisos_Copia_Usuarios);
            if (!copiasUsuarios.isEmpty()) {
                usuariosCopia = [SELECT Id, Email FROM User WHERE IsActive = true AND Email IN :copiasUsuarios];
            }
            List<Messaging.SingleEmailMessage> mensajes = new List<Messaging.SingleEmailMessage>();
            Map<String, String> saludos = saludosDe(resumenes.keySet());
            for (String correo : resumenes.keySet()) {
                Resumen r = parte(resumenes.get(correo), false); // como responsable o consultor
                Resumen comoDueno = parte(resumenes.get(correo), true); // como dueño de la oportunidad (toque 3)
                Id usuarioId = esSandbox ? UserInfo.getUserId() : usuarios.get(correo)?.Id;
                String prefijoCopia = 'Copia · ' + (saludos.get(correo) == null ? correo : saludos.get(correo)) + ': ';
                if (usuarioId != null && r != null) {
                    avisarResumen(usuarioId, r);
                }
                if (usuarioId != null && comoDueno != null) {
                    avisarDueno(usuarioId, comoDueno, '');
                }
                for (User copia : usuariosCopia) {
                    if (copia.Id == usuarioId) {
                        continue;
                    }
                    if (r != null) {
                        avisarResumen(copia.Id, r, prefijoCopia);
                    }
                    if (comoDueno != null) {
                        avisarDueno(copia.Id, comoDueno, prefijoCopia);
                    }
                }
                // sandbox: el correo va a su dirección real solo si es una de las permitidas, o a la que se le haya redirigido; si no, a la primera permitida
                String destino = !esSandbox ? correo : (redirecciones.containsKey(correo) ? redirecciones.get(correo) : (permitidosPrueba.contains(correo) ? correo : correoPrueba));
                if (String.isBlank(destino) || destino.endsWith('.invalid')) {
                    continue;
                }
                List<Messaging.SingleEmailMessage> deEste = new List<Messaging.SingleEmailMessage>();
                if (r != null) {
                    deEste.add(EncuestaCorreoResumen.armar(saludos.get(correo), destino, r.detalles.values(), remitente));
                }
                if (comoDueno != null) {
                    deEste.add(EncuestaCorreoResumen.armarParaDueno(saludos.get(correo), destino, comoDueno.detalles.values(), remitente));
                }
                List<String> cc = new List<String>();
                for (String copia : copiasCorreo) {
                    if (copia != destino) {
                        cc.add(copia);
                    }
                }
                for (Messaging.SingleEmailMessage m : deEste) {
                    if (!cc.isEmpty()) {
                        m.setCcAddresses(cc);
                    }
                    if (esSandbox) {
                        m.setSubject('[Sandbox · para ' + correo + '] ' + m.getSubject());
                    }
                    mensajes.add(m);
                }
            }
            if (!mensajes.isEmpty()) {
                correosDeResumen.addAll(mensajes);
                EncuestaCorreo.mandar(mensajes);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'No se pudieron mandar los avisos del día: ' + e.getMessage());
        }
    }

    /** UNA notificación de Salesforce (campanita) por responsable: cuántos registros y qué pasó; abre el registro (si es uno) o el dashboard de encuestas. */
    @TestVisible
    private static void avisarResumen(Id usuarioId, Resumen resumen) {
        avisarResumen(usuarioId, resumen, '');
    }

    /** Direcciones de una etiqueta (separadas por coma, punto y coma o espacio), en minúsculas. */
    private static List<String> listaDeCorreos(String valor) {
        List<String> salida = new List<String>();
        for (String c : (valor == null ? '' : valor).split('[,;\\s]+')) {
            if (String.isNotBlank(c)) {
                salida.add(c.trim().toLowerCase());
            }
        }
        return salida;
    }

    private static void avisarResumen(Id usuarioId, Resumen resumen, String prefijo) {
        Integer n = resumen.registros.size();
        String titulo = prefijo + 'Encuestas de satisfacción: ' + n + (n == 1 ? ' registro con novedades' : ' registros con novedades');
        campanita(usuarioId, titulo, textoDelResumen(resumen), resumen.registros);
    }

    /** Las campanitas del dueño de la oportunidad (toque 3): una por registro, para que cada una lo lleve a su capacitación, implementación o proyecto. */
    private static void avisarDueno(Id usuarioId, Resumen resumen, String prefijo) {
        for (EncuestaCorreoResumen.Detalle d : resumen.detalles.values()) {
            campanita(usuarioId, prefijo + 'Apoya a conseguir la encuesta de tu cliente', EncuestaCorreoResumen.avisoParaDueno(d), new Set<Id>{ d.id });
        }
    }

    /** De lo que pasó hoy, solo lo que se recibe como dueño (o solo lo que no); null si no hay nada. */
    private static Resumen parte(Resumen todo, Boolean comoDueno) {
        Resumen salida = new Resumen();
        for (Id registroId : todo.detalles.keySet()) {
            EncuestaCorreoResumen.Detalle d = todo.detalles.get(registroId);
            if (d.comoDueno != comoDueno) {
                continue;
            }
            salida.registros.add(registroId);
            salida.detalles.put(registroId, d);
            if (d.personasToque2 > 0) {
                salida.conToque2.add(registroId);
            }
            if (d.personasToque3 > 0) {
                salida.conToque3.add(registroId);
            }
            if (d.personasCaducadas > 0) {
                salida.conCaducadas.add(registroId);
            }
        }
        return salida.registros.isEmpty() ? null : salida;
    }

    private static void campanita(Id usuarioId, String titulo, String cuerpo, Set<Id> registrosDelAviso) {
        Integer n = registrosDelAviso.size();
        if (soloRegistrarAvisos) {
            avisosDePrueba.add(usuarioId + '|' + titulo + '|' + cuerpo + '|' + (n == 1 ? 'registro' : 'dashboard'));
            return;
        }
        try {
            List<CustomNotificationType> tipos = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :TIPO_AVISO LIMIT 1];
            if (tipos.isEmpty()) {
                return;
            }
            Messaging.CustomNotification aviso = new Messaging.CustomNotification();
            aviso.setNotificationTypeId(tipos[0].Id);
            if (n == 1) {
                aviso.setTargetId(new List<Id>(registrosDelAviso)[0]);
            } else {
                aviso.setTargetPageRef('{"type":"standard__navItemPage","attributes":{"apiName":"Dashboard_Encuestas"}}');
            }
            aviso.setTitle(titulo);
            aviso.setBody(cuerpo);
            aviso.send(new Set<String>{ usuarioId });
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'No se pudo mandar el aviso a ' + usuarioId + ': ' + e.getMessage());
        }
    }
}