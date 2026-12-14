/**
 * @description Apartado oculto "Enviar encuestas" del dashboard: manda encuestas de PRUEBA a uno o más correos.
 * Solo para sandbox. Reutiliza `EncuestaService` / `EncuestaFlowAction` para crear la encuesta y su enlace, y manda un
 * correo sencillo (armado aquí, igual para las 6 encuestas) con el remitente de Clientes Felices.
 *
 * Qué hace por cada correo y cada tipo de encuesta elegido:
 *  1. Busca (o crea) cuenta, contacto con ese correo y el registro de origen de PRUEBA (programa, capacitación o
 *     implementación). Nada toca datos de clientes reales.
 *  2. Crea una encuesta NUEVA con su enlace (no reutiliza la vigente).
 *  3. Manda el correo y, solo si salió bien, la marca "Enviada".
 *
 * Protecciones (a propósito, porque manda correo con el remitente de clientes):
 *  - Exige el permiso personalizado `Enviar_Encuestas_Dashboard` (también del lado servidor, no solo oculta el menú).
 *  - Se niega a correr fuera de un sandbox.
 *  - Solo envía a dominios de `DOMINIOS_PERMITIDOS`.
 *  - Tope de encuestas enviadas por hora entre todos los usuarios (`maxPorHora`).
 *
 * La pantalla llama a `enviar` una vez por correo (cada llamada es una transacción), para respetar los límites de Salesforce.
 */
public with sharing class EncuestaEnvioController {
    @TestVisible private static final Set<String> DOMINIOS_PERMITIDOS = new Set<String>{ 'brivesoluciones.com' };
    @TestVisible private static Integer maxPorHora = 40;
    private static final String PERMISO = 'Enviar_Encuestas_Dashboard';
    private static final String NOMBRE_PRUEBA = 'PRUEBA Encuestas (envíos de prueba)';
    private static final String PREFIJO_PRUEBA = 'PRUEBA Encuestas%';
    private static final String REMITENTE = 'clientesfelices@brivesoluciones.com';
    private static final Pattern CORREO_VALIDO = Pattern.compile('^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
    private static final List<String> ORDEN = new List<String>{ 'Mes 3', 'Mes 6', 'Mes 9', 'Express Capacitación', 'Express Implementación', 'Express Proyecto' };
    /** Solución con la que se crean las capacitaciones de prueba (debe existir en su lista de valores). */
    private static final String SOLUCION_CAPACITACION = 'Entorno+ Clima';
    private static final String SOLUCION_IMPLEMENTACION = 'Evou';

    @TestVisible private static Boolean simularProduccion = false;
    /** Solo pruebas de la clase: true/false fuerzan tener/no tener el permiso; null usa el permiso real del usuario. */
    @TestVisible private static Boolean permisoForzado;
    /** Solo pruebas de la clase: da por enviado el correo sin mandarlo (el envío real depende de la configuración del sandbox). */
    @TestVisible private static Boolean simularCorreoEnviado = false;

    public class Opcion {
        @AuraEnabled public String valor;
        @AuraEnabled public String area;
    }

    public class Configuracion {
        @AuraEnabled public List<Opcion> opciones = new List<Opcion>();
        @AuraEnabled public List<String> dominios = new List<String>();
        @AuraEnabled public Integer maxPorHora;
        @AuraEnabled public String remitente;
    }

    public class ResultadoEnvio {
        @AuraEnabled public String tipo;
        @AuraEnabled public Boolean exito = false;
        @AuraEnabled public String enlace;
        @AuraEnabled public String mensaje;
    }

    /** Encuestas activas que se pueden enviar y las reglas vigentes (la pantalla las muestra). */
    @AuraEnabled(cacheable=true)
    public static Configuracion getConfiguracion() {
        validarPermiso();
        Configuracion c = new Configuracion();
        Map<String, Encuesta_Definicion__mdt> activas = definicionesActivas();
        List<String> nombres = ordenar(activas.keySet());
        for (String n : nombres) {
            Opcion o = new Opcion();
            o.valor = n;
            o.area = activas.get(n).Area__c;
            c.opciones.add(o);
        }
        c.dominios = new List<String>(DOMINIOS_PERMITIDOS);
        c.maxPorHora = maxPorHora;
        c.remitente = REMITENTE;
        return c;
    }

    /**
     * @description Envía las encuestas elegidas a UN correo. Un tipo con problemas no detiene a los demás.
     * @throws AuraHandledException con un mensaje claro si no se puede enviar nada (permiso, entorno, correo o tope).
     */
    @AuraEnabled
    public static List<ResultadoEnvio> enviar(List<String> tipos, String correo) {
        validarPermiso();
        validarEntorno();
        String destino = String.isBlank(correo) ? '' : correo.trim().toLowerCase();
        validarCorreo(destino);
        Map<String, Encuesta_Definicion__mdt> activas = definicionesActivas();
        Set<String> elegidos = new Set<String>();
        for (String t : tipos == null ? new List<String>() : tipos) {
            if (String.isNotBlank(t)) {
                elegidos.add(t.trim());
            }
        }
        if (elegidos.isEmpty()) {
            throw error('Elige al menos una encuesta.');
        }
        for (String t : elegidos) {
            if (!activas.containsKey(t)) {
                throw error('La encuesta "' + t + '" no existe o no está activa.');
            }
        }

        Id cuentaId = cuentaDePrueba();
        validarTope(cuentaId, elegidos.size());
        Id oportunidadId = oportunidadDePrueba(cuentaId);
        Contact contacto = contactoDePrueba(destino, cuentaId);
        OrgWideEmailAddress remitente = remitente();

        List<ResultadoEnvio> salida = new List<ResultadoEnvio>();
        List<Messaging.SingleEmailMessage> mensajes = new List<Messaging.SingleEmailMessage>();
        List<Integer> posiciones = new List<Integer>();
        List<Encuesta__c> creadas = new List<Encuesta__c>();
        for (String tipo : ordenar(elegidos)) {
            ResultadoEnvio r = new ResultadoEnvio();
            r.tipo = tipo;
            try {
                Encuesta__c e = crearEncuesta(activas.get(tipo), contacto, cuentaId, oportunidadId);
                r.enlace = EncuestaService.urlEncuesta(e.Token__c);
                mensajes.add(armarCorreo(contacto, destino, tipo, e.Fecha_Expiracion__c, r.enlace, remitente.Id));
                posiciones.add(salida.size());
                creadas.add(e);
            } catch (Exception ex) {
                r.mensaje = 'No se pudo crear la encuesta: ' + ex.getMessage();
            }
            salida.add(r);
        }
        if (mensajes.isEmpty()) {
            return salida;
        }

        List<String> fallas = mandar(mensajes);
        List<Encuesta__c> enviadas = new List<Encuesta__c>();
        for (Integer i = 0; i < fallas.size(); i++) {
            ResultadoEnvio r = salida[posiciones[i]];
            if (fallas[i] == null) {
                r.exito = true;
                r.mensaje = 'Enviada a ' + destino;
                enviadas.add(new Encuesta__c(Id = creadas[i].Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now()));
            } else {
                String motivo = fallas[i];
                r.mensaje = motivo.contains('not enabled')
                    ? 'El sandbox no permite enviar correos ahora. Pide que activen "Todo el correo electrónico" en Disponibilidad.'
                    : 'No se pudo enviar el correo: ' + motivo;
            }
        }
        if (!enviadas.isEmpty()) {
            Database.update(enviadas, AccessLevel.SYSTEM_MODE);
        }
        return salida;
    }

    // ---- Validaciones --------------------------------------------------------------

    private static void validarPermiso() {
        Boolean tiene = permisoForzado != null ? permisoForzado : FeatureManagement.checkPermission(PERMISO);
        if (!tiene) {
            throw error('No tienes permiso para enviar encuestas.');
        }
    }

    private static void validarEntorno() {
        Boolean esSandbox = [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;
        if (!esSandbox || simularProduccion) {
            throw error('Esta herramienta solo funciona en un sandbox.');
        }
    }

    private static void validarCorreo(String destino) {
        if (!CORREO_VALIDO.matcher(destino).matches()) {
            throw error('"' + destino + '" no es un correo electrónico válido.');
        }
        if (!DOMINIOS_PERMITIDOS.contains(destino.substringAfter('@'))) {
            throw error('Solo se puede enviar a correos de: ' + String.join(new List<String>(DOMINIOS_PERMITIDOS), ', ') + '.');
        }
    }

    /** Tope global por hora: evita mandar decenas de correos con el remitente de clientes. */
    private static void validarTope(Id cuentaId, Integer aEnviar) {
        Datetime desde = Datetime.now().addHours(-1);
        Integer ya = [SELECT COUNT() FROM Encuesta__c WHERE Cuenta__c = :cuentaId AND Fecha_Envio__c > :desde];
        if (ya + aEnviar > maxPorHora) {
            throw error('Se alcanzó el tope de ' + maxPorHora + ' encuestas de prueba por hora (van ' + ya + '). Intenta más tarde.');
        }
    }

    // ---- Encuestas y datos de prueba (se buscan primero; solo se crean si no existen) -----

    private static Map<String, Encuesta_Definicion__mdt> definicionesActivas() {
        Map<String, Encuesta_Definicion__mdt> mapa = new Map<String, Encuesta_Definicion__mdt>();
        for (Encuesta_Definicion__mdt d : [SELECT MasterLabel, Area__c, Origen__c FROM Encuesta_Definicion__mdt WHERE Activa__c = true]) {
            mapa.put(d.MasterLabel, d);
        }
        return mapa;
    }

    /** Orden del negocio (Mes 3, 6, 9 y las express); lo desconocido va al final, alfabético. */
    private static List<String> ordenar(Set<String> nombres) {
        List<String> salida = new List<String>();
        for (String n : ORDEN) {
            if (nombres.contains(n)) {
                salida.add(n);
            }
        }
        List<String> resto = new List<String>();
        for (String n : nombres) {
            if (!ORDEN.contains(n)) {
                resto.add(n);
            }
        }
        resto.sort();
        salida.addAll(resto);
        return salida;
    }

    private static Encuesta__c crearEncuesta(Encuesta_Definicion__mdt def, Contact contacto, Id cuentaId, Id oportunidadId) {
        // forzarNueva = true: cada envío es un registro de encuesta propio, con su enlace.
        if (def.Origen__c == EncuestaService.ORIGEN_PROGRAMA) {
            Id origen = programaDePrueba(contacto, cuentaId, oportunidadId);
            return tomar(EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ origen }, def.MasterLabel, null, true), origen);
        }
        Id origen = def.Origen__c == EncuestaService.ORIGEN_CAPACITACION
            ? capacitacionDePrueba(contacto, cuentaId, oportunidadId)
            : implementacionDePrueba(contacto, cuentaId, oportunidadId);
        return tomar(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ origen }, def.MasterLabel, null, true), origen);
    }

    private static Encuesta__c tomar(EncuestaService.ResultadoCreacion r, Id origen) {
        if (r.errores.containsKey(origen)) {
            throw error(r.errores.get(origen));
        }
        return r.encuestas.get(origen);
    }

    private static Id cuentaDePrueba() {
        List<Account> existentes = [SELECT Id FROM Account WHERE Name = :NOMBRE_PRUEBA LIMIT 1];
        if (!existentes.isEmpty()) {
            return existentes[0].Id;
        }
        Account cuenta = new Account(Name = NOMBRE_PRUEBA);
        Database.insert(cuenta, AccessLevel.SYSTEM_MODE);
        return cuenta.Id;
    }

    private static Id oportunidadDePrueba(Id cuentaId) {
        List<Opportunity> existentes = [SELECT Id FROM Opportunity WHERE AccountId = :cuentaId AND Name = :NOMBRE_PRUEBA LIMIT 1];
        if (!existentes.isEmpty()) {
            return existentes[0].Id;
        }
        Opportunity op = new Opportunity(Name = NOMBRE_PRUEBA, AccountId = cuentaId, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        Database.insert(op, AccessLevel.SYSTEM_MODE);
        return op.Id;
    }

    /**
     * Contacto de PRUEBA con ese correo (solo entre las cuentas "PRUEBA Encuestas%"); si no hay, lo crea con el nombre
     * deducido del correo (miguel.alvarado -> Miguel Alvarado). Nunca se reutiliza ni modifica un contacto real; se permite
     * guardar aunque una regla de duplicados avise, porque justamente queremos un contacto propio de prueba.
     */
    private static Contact contactoDePrueba(String destino, Id cuentaId) {
        List<Contact> existentes = [SELECT Id, FirstName FROM Contact WHERE Email = :destino AND Account.Name LIKE :PREFIJO_PRUEBA LIMIT 1];
        if (!existentes.isEmpty()) {
            return existentes[0];
        }
        List<String> partes = destino.substringBefore('@').split('[._\\-]+');
        for (Integer i = 0; i < partes.size(); i++) {
            partes[i] = partes[i].capitalize();
        }
        List<String> apellidos = new List<String>();
        for (Integer i = 1; i < partes.size(); i++) {
            apellidos.add(partes[i]);
        }
        Contact contacto = new Contact(
            FirstName = partes[0], LastName = apellidos.isEmpty() ? 'Prueba' : String.join(apellidos, ' '), Email = destino, AccountId = cuentaId
        );
        Database.DMLOptions opciones = new Database.DMLOptions();
        opciones.duplicateRuleHeader.allowSave = true;
        Database.insert(contacto, opciones);
        return contacto;
    }

    private static Id programaDePrueba(Contact contacto, Id cuentaId, Id oportunidadId) {
        List<Programa_de_Acompa_amiento__c> existentes =
            [SELECT Id FROM Programa_de_Acompa_amiento__c WHERE Contacto__c = :contacto.Id AND CuentaAsociada__c = :cuentaId LIMIT 1];
        if (!existentes.isEmpty()) {
            return existentes[0].Id;
        }
        Programa_de_Acompa_amiento__c programa = new Programa_de_Acompa_amiento__c(
            Name = 'PRUEBA Encuestas - ' + contacto.Id, Oportunidad__c = oportunidadId, CuentaAsociada__c = cuentaId,
            Contacto__c = contacto.Id, Propietario__c = UserInfo.getUserId()
        );
        Database.insert(programa, AccessLevel.SYSTEM_MODE);
        return programa.Id;
    }

    /** No se llena "Responsable": son listas con nombres de personas reales y la prueba no debe atribuirse a nadie. */
    private static Id capacitacionDePrueba(Contact contacto, Id cuentaId, Id oportunidadId) {
        List<Capacitaci_n__c> existentes = [SELECT Id FROM Capacitaci_n__c WHERE Contacto__c = :contacto.Id AND Cuenta_Comercial__c = :cuentaId LIMIT 1];
        if (!existentes.isEmpty()) {
            return existentes[0].Id;
        }
        Capacitaci_n__c c = new Capacitaci_n__c(
            Name = 'PRUEBA Encuestas - capacitación', Oportunidad__c = oportunidadId, Cuenta_Comercial__c = cuentaId,
            Contacto__c = contacto.Id, Soluci_n_Adquirida__c = SOLUCION_CAPACITACION
        );
        Database.insert(c, AccessLevel.SYSTEM_MODE);
        return c.Id;
    }

    private static Id implementacionDePrueba(Contact contacto, Id cuentaId, Id oportunidadId) {
        List<Delivery_y_Desarrollo__c> existentes = [SELECT Id FROM Delivery_y_Desarrollo__c WHERE Contacto__c = :contacto.Id AND Cuenta_Comercial__c = :cuentaId LIMIT 1];
        if (!existentes.isEmpty()) {
            return existentes[0].Id;
        }
        Delivery_y_Desarrollo__c d = new Delivery_y_Desarrollo__c(
            Name = 'PRUEBA Encuestas - proyecto', Oportunidad__c = oportunidadId, Cuenta_Comercial__c = cuentaId,
            Contacto__c = contacto.Id, Soluci_n_adquirida__c = SOLUCION_IMPLEMENTACION
        );
        Database.insert(d, AccessLevel.SYSTEM_MODE);
        return d.Id;
    }

    // ---- Correo -----------------------------------------------------------------------

    /** Manda los correos y devuelve, por cada uno, null si salió bien o el motivo si falló (un fallo no detiene a los demás). */
    private static List<String> mandar(List<Messaging.SingleEmailMessage> mensajes) {
        List<String> fallas = new List<String>();
        if (simularCorreoEnviado) {
            for (Integer i = 0; i < mensajes.size(); i++) {
                fallas.add(null);
            }
            return fallas;
        }
        for (Messaging.SendEmailResult r : Messaging.sendEmail(mensajes, false)) {
            fallas.add(r.isSuccess() ? null : r.getErrors()[0].getMessage());
        }
        return fallas;
    }

    private static OrgWideEmailAddress remitente() {
        List<OrgWideEmailAddress> remitentes = [SELECT Id FROM OrgWideEmailAddress WHERE Address = :REMITENTE LIMIT 1];
        if (remitentes.isEmpty()) {
            throw error('Falta el remitente ' + REMITENTE + ' en este sandbox.');
        }
        return remitentes[0];
    }

    /** Qué se está evaluando, en palabras del correo. */
    @TestVisible
    private static String frase(String tipo) {
        if (tipo == 'Express Capacitación') {
            return 'la capacitación que tomaste';
        }
        if (tipo == 'Express Implementación') {
            return 'la implementación de tu solución';
        }
        if (tipo == 'Express Proyecto') {
            return 'el proyecto que realizamos contigo';
        }
        return 'tu acompañamiento con Brivé (' + tipo + ')';
    }

    private static Messaging.SingleEmailMessage armarCorreo(Contact contacto, String destino, String tipo, Datetime vence, String enlace, Id remitenteId) {
        String nombre = String.isBlank(contacto.FirstName) ? '' : contacto.FirstName;
        String hasta = vence == null ? '' : ' El enlace está vigente hasta el ' + vence.format('d/M/yyyy') + '.';
        String texto = 'Hola ' + nombre + ',\n\nEste es un correo de prueba del equipo de Brivé. Nos gustaría conocer tu opinión sobre '
            + frase(tipo) + '.\n\nContesta la encuesta en este enlace: ' + enlace + '\n' + hasta
            + '\n\nGracias por ayudarnos a mejorar.\nEquipo de Brivé';
        String html = '<p>Hola ' + nombre.escapeHtml4() + ',</p><p>Este es un correo de <strong>prueba</strong> del equipo de Brivé. '
            + 'Nos gustaría conocer tu opinión sobre ' + frase(tipo).escapeHtml4() + '.</p>'
            + '<p><a href="' + enlace.escapeHtml4() + '">Contestar la encuesta</a></p>'
            + (String.isBlank(hasta) ? '' : '<p>' + hasta.trim().escapeHtml4() + '</p>')
            + '<p>Gracias por ayudarnos a mejorar.<br/>Equipo de Brivé</p>';
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ destino });
        m.setOrgWideEmailAddressId(remitenteId);
        m.setSubject('[Prueba] Tu opinión sobre ' + frase(tipo));
        m.setPlainTextBody(texto);
        m.setHtmlBody(html);
        m.setSaveAsActivity(false);
        return m;
    }

    /** AuraHandledException con su mensaje visible (sin setMessage, la pantalla solo vería "Script-thrown exception"). */
    private static AuraHandledException error(String mensaje) {
        AuraHandledException e = new AuraHandledException(mensaje);
        e.setMessage(mensaje);
        return e;
    }
}