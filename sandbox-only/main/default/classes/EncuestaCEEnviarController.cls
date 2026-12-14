/**
 * @description Herramienta SOLO PARA SANDBOX: manda una de las encuestas de satisfacción del Centro de Especialidad
 * (Capacitación Entorno+, Evaluatest IA o Proyecto) al correo que se indique, para ver cómo llega y cómo se llena.
 *
 * La usa la pestaña "Enviar encuesta de prueba" (LWC `encuestaPrueba`, que vive en Formulario-CF/sandbox-only y que
 * también ofrece la encuesta de Mes 3 de Clientes Felices con su propio controlador, `EncuestaPruebaController`).
 *
 * Qué hace al enviar:
 *  1. Busca (o crea) un contacto de PRUEBA con ese correo, en la cuenta "PRUEBA Encuestas (envíos de prueba)". Nunca
 *     reutiliza ni modifica un contacto real.
 *  2. Crea una encuesta NUEVA con su enlace (`EncuestaCEFlowAction`), cada vez: dos envíos al mismo correo son dos
 *     registros y dos enlaces independientes. En Entorno+ toma especialista, tipo de sesión y tema de una capacitación
 *     de ejemplo del sandbox (la más reciente de la familia Entorno+); si no hay ninguna, esos tres datos quedan vacíos.
 *  3. Manda el correo con el enlace desde el usuario que la usa (no suplanta el remitente de clientes).
 *
 * Protecciones (la herramienta manda correo, así que son a propósito):
 *  - Se niega a correr fuera de un sandbox.
 *  - Solo envía a dominios de `DOMINIOS_PERMITIDOS`.
 *  - Tope de envíos por hora entre todos los usuarios (`MAX_ENVIOS_POR_HORA`).
 *
 * Vive en `sandbox-only/`, que no se despliega a producción.
 *
 * @see EncuestaCEFlowAction crea la encuesta y el enlace
 */
public with sharing class EncuestaCEEnviarController {
    /** Dominios a los que se permite enviar. Para probar con otro buzón (p. ej. Gmail), agregarlo aquí. */
    @TestVisible private static final Set<String> DOMINIOS_PERMITIDOS = new Set<String>{ 'brivesoluciones.com' };
    private static final Integer MAX_ENVIOS_POR_HORA = 20;
    private static final String NOMBRE_PRUEBA = 'PRUEBA Encuestas (envíos de prueba)';
    private static final String PREFIJO_REFERENCIA = 'Prueba';
    private static final Pattern CORREO_VALIDO = Pattern.compile('^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');

    /** Introducción que acompaña al enlace en el correo, según el tipo (las mismas que lleva el formulario). */
    private static final Map<String, String> INTRODUCCION = new Map<String, String>{
        EncuestaCEService.TIPO_ENTORNO => 'Gracias por confiar en nosotros para acompañarte en la mejora de los entornos laborales. ' +
            'Por favor compártenos cómo ha sido hasta este momento tu experiencia con el servicio que te brindamos.',
        EncuestaCEService.TIPO_EVALUATEST => 'Gracias por asistir a tu sesión de Evaluatest IA. ' +
            'Por favor compártenos cómo fue tu experiencia para seguir mejorando.',
        EncuestaCEService.TIPO_PROYECTO => 'Gracias por confiar en nosotros para acompañarte en tus procesos de Talento. ' +
            'Por favor compártenos cómo fue tu experiencia con el servicio que te brindamos.'
    };

    /** Solo para pruebas de la clase: hace como si el org fuera producción. */
    @TestVisible private static Boolean simularProduccion = false;

    /** Lo que ve la pantalla tras un envío exitoso. */
    public class Resultado {
        @AuraEnabled public String correo;
        @AuraEnabled public String enlace;
    }

    /**
     * @description Envía la encuesta de prueba del tipo elegido al correo indicado.
     * @param tipo "Capacitación Entorno+", "Evaluatest IA" o "Proyecto".
     * @param correo Dirección de destino (debe ser de un dominio permitido).
     * @return El correo al que se envió y el enlace de la encuesta.
     * @throws AuraHandledException con un mensaje claro si algo no se puede (la pantalla lo muestra tal cual).
     */
    @AuraEnabled
    public static Resultado enviarPrueba(String tipo, String correo) {
        String destino = String.isBlank(correo) ? '' : correo.trim().toLowerCase();
        validarEntorno();
        validarTipo(tipo);
        validarCorreo(destino);
        validarTopeDeEnvios();

        Contact contacto = contactoDePrueba(destino, cuentaDePrueba());

        EncuestaCEFlowAction.Solicitud solicitud = new EncuestaCEFlowAction.Solicitud();
        solicitud.contactoId = contacto.Id;
        solicitud.tipo = tipo;
        solicitud.referencia = PREFIJO_REFERENCIA + ' ' + tipo;
        if (tipo == EncuestaCEService.TIPO_ENTORNO) {
            solicitud.capacitacionId = capacitacionDeMuestra();
        }
        // forzarNueva = true: cada prueba es un registro de encuesta propio, con su enlace; no se reutiliza la anterior.
        EncuestaCEFlowAction.Respuesta respuesta = EncuestaCEFlowAction.procesar(new List<EncuestaCEFlowAction.Solicitud>{ solicitud }, true)[0];
        if (!respuesta.exito) {
            throw error('No se pudo crear la encuesta: ' + respuesta.error);
        }

        enviarCorreo(destino, tipo, respuesta.enlace);

        Resultado resultado = new Resultado();
        resultado.correo = destino;
        resultado.enlace = respuesta.enlace;
        return resultado;
    }

    // ---- Validaciones --------------------------------------------------------------

    public static void validarEntorno() {
        Boolean esSandbox = [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;
        if (!esSandbox || simularProduccion) {
            throw error('Esta herramienta solo funciona en un sandbox.');
        }
    }

    private static void validarTipo(String tipo) {
        if (!INTRODUCCION.containsKey(tipo)) {
            throw error('Elige la encuesta que quieres enviar.');
        }
    }

    public static void validarCorreo(String destino) {
        if (!CORREO_VALIDO.matcher(destino).matches()) {
            throw error('Escribe un correo electrónico válido.');
        }
        if (!DOMINIOS_PERMITIDOS.contains(destino.substringAfter('@'))) {
            throw error('Solo se puede enviar a correos de: ' + String.join(new List<String>(DOMINIOS_PERMITIDOS), ', ') + '.');
        }
    }

    /** Tope global por hora: evita que un uso desmedido mande decenas de correos. */
    private static void validarTopeDeEnvios() {
        List<AggregateResult> r = (List<AggregateResult>) Database.queryWithBinds(
            'SELECT COUNT(Id) total FROM Encuesta_CE__c WHERE Referencia__c LIKE :prefijo AND Fecha_Envio__c > :desde',
            new Map<String, Object>{ 'prefijo' => PREFIJO_REFERENCIA + '%', 'desde' => Datetime.now().addHours(-1) },
            AccessLevel.SYSTEM_MODE
        );
        if ((Integer) r[0].get('total') >= MAX_ENVIOS_POR_HORA) {
            throw error('Se alcanzó el tope de ' + MAX_ENVIOS_POR_HORA + ' envíos de prueba por hora. Intenta más tarde.');
        }
    }

    // ---- Datos de prueba (se buscan primero; solo se crean si no existen) ----------

    private static Id cuentaDePrueba() {
        List<Account> existentes = (List<Account>) Database.queryWithBinds(
            'SELECT Id FROM Account WHERE Name = :nombre LIMIT 1', new Map<String, Object>{ 'nombre' => NOMBRE_PRUEBA }, AccessLevel.SYSTEM_MODE
        );
        if (!existentes.isEmpty()) {
            return existentes[0].Id;
        }
        Account cuenta = new Account(Name = NOMBRE_PRUEBA);
        Database.insert(cuenta, AccessLevel.SYSTEM_MODE);
        return cuenta.Id;
    }

    /**
     * Contacto de PRUEBA con ese correo (en cualquier cuenta "PRUEBA Encuestas%"); si no hay, lo crea. El nombre se
     * deduce del correo (miguel.alvarado -> Miguel Alvarado). Se permite guardar aunque una regla de duplicados avise:
     * en el sandbox puede existir un contacto real con el mismo correo y aquí se quiere uno propio de prueba.
     */
    private static Contact contactoDePrueba(String destino, Id cuentaId) {
        List<Contact> existentes = (List<Contact>) Database.queryWithBinds(
            'SELECT Id FROM Contact WHERE Email = :correo AND Account.Name LIKE :prefijo LIMIT 1',
            new Map<String, Object>{ 'correo' => destino, 'prefijo' => 'PRUEBA Encuestas%' }, AccessLevel.SYSTEM_MODE
        );
        if (!existentes.isEmpty()) {
            return existentes[0];
        }
        List<String> partes = destino.substringBefore('@').split('[._\\-]+');
        for (Integer i = 0; i < partes.size(); i++) {
            partes[i] = partes[i].capitalize();
        }
        List<String> resto = new List<String>();
        for (Integer i = 1; i < partes.size(); i++) {
            resto.add(partes[i]);
        }
        Contact contacto = new Contact(
            FirstName = partes[0], LastName = resto.isEmpty() ? 'Prueba' : String.join(resto, ' '), Email = destino, AccountId = cuentaId
        );
        Database.DMLOptions opciones = new Database.DMLOptions();
        opciones.duplicateRuleHeader.allowSave = true;
        Database.insert(contacto, opciones);
        return contacto;
    }

    /**
     * Capacitación de ejemplo para la encuesta de Entorno+: la más reciente de la familia Entorno+ que tenga responsable
     * y tipo de sesión. Solo se lee; no se modifica. Null si el sandbox no tiene ninguna.
     */
    private static Id capacitacionDeMuestra() {
        List<SObject> filas = Database.queryWithBinds(
            'SELECT Id FROM Capacitaci_n__c WHERE Soluci_n_Adquirida__c LIKE \'Entorno+%\' ' +
            'AND Responsable_de_la_Capacitaci_n__c != null AND Tipo_de_sesion__c != null ORDER BY CreatedDate DESC LIMIT 1',
            new Map<String, Object>(), AccessLevel.SYSTEM_MODE
        );
        return filas.isEmpty() ? null : filas[0].Id;
    }

    // ---- Envío ------------------------------------------------------------------------

    public static void enviarCorreo(String destino, String tipo, String enlace) {
        String html = '<p>Hola,</p><p>' + INTRODUCCION.get(tipo).escapeHtml4() + '</p>' +
            '<p><a href="' + enlace + '" style="display:inline-block;padding:12px 24px;background:#b2c433;color:#2b2f33;' +
            'font-weight:bold;text-decoration:none;border-radius:8px">Contestar la encuesta</a></p>' +
            '<p style="color:#5b6670;font-size:13px">Esta es una encuesta de prueba en un sandbox (' + tipo.escapeHtml4() + '). ' +
            'Si la contestas, la respuesta queda guardada solo en el sandbox.</p>';
        Messaging.SingleEmailMessage mensaje = new Messaging.SingleEmailMessage();
        mensaje.setToAddresses(new List<String>{ destino });
        mensaje.setSubject('Encuesta de satisfacción: ' + tipo + ' (prueba)');
        mensaje.setSenderDisplayName('Centro de Especialidad');
        mensaje.setHtmlBody(html);
        mensaje.setSaveAsActivity(false);
        Messaging.SendEmailResult resultado = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mensaje }, false)[0];
        if (!resultado.isSuccess()) {
            String motivo = resultado.getErrors()[0].getMessage();
            throw error(motivo.contains('not enabled')
                ? 'El sandbox no permite enviar correos ahora. Pide que activen "Todo el correo electrónico" en Disponibilidad.'
                : 'No se pudo enviar el correo: ' + motivo);
        }
    }

    // ---- Utilidades -------------------------------------------------------------------

    /** AuraHandledException con su mensaje visible (sin setMessage, la pantalla solo vería "Script-thrown exception"). */
    public static AuraHandledException error(String mensaje) {
        AuraHandledException e = new AuraHandledException(mensaje);
        e.setMessage(mensaje);
        return e;
    }
}
