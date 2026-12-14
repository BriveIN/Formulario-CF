/**
 * @description Herramienta SOLO PARA SANDBOX: manda una encuesta de prueba (Mes 3) al correo que se indique,
 * para que cualquiera del equipo pueda ver cómo llega y cómo se llena, sin esperar a que le toque a un cliente.
 *
 * Qué hace al enviar:
 *  1. Busca (o crea) una cuenta, un contacto con ese correo, una oportunidad y un programa de acompañamiento de
 *     PRUEBA. Nada de esto toca datos de clientes reales.
 *  2. Crea una encuesta NUEVA con su enlace (`EncuestaFlowAction`), cada vez: si se manda dos veces al mismo
 *     correo quedan dos registros y dos enlaces independientes. (El flow real, en cambio, reutiliza la vigente.)
 *  3. Manda el correo con la plantilla `PA_Mes_3_Prueba` desde `clientesfelices@brivesoluciones.com`.
 *
 * Protecciones (esta herramienta manda correo con el remitente de clientes, así que son a propósito):
 *  - Se niega a correr fuera de un sandbox.
 *  - Solo envía a dominios de `DOMINIOS_PERMITIDOS`.
 *  - Tope de envíos por hora entre todos los usuarios (`MAX_ENVIOS_POR_HORA`).
 *
 * Vive en la carpeta `sandbox-only/`, que no se despliega a producción.
 *
 * Nota: los programas de prueba quedan a 90 días de su fecha de seguimiento. Si el sandbox no se refresca
 * y el flow real sigue activo, a los ~87 días el flow les mandaría el correo de Mes 3 de producción.
 * Conviene borrar los datos de prueba antes (cuenta "PRUEBA Encuestas (envíos de prueba)").
 *
 * @see EncuestaFlowAction crea la encuesta y el enlace
 */
public with sharing class EncuestaPruebaController {
    /** Dominios a los que se permite enviar. Para probar con otro buzón (p. ej. Gmail), agregarlo aquí. */
    @TestVisible private static final Set<String> DOMINIOS_PERMITIDOS = new Set<String>{ 'brivesoluciones.com' };
    private static final Integer MAX_ENVIOS_POR_HORA = 20;
    private static final String PLANTILLA = 'PA_Mes_3_Prueba';
    private static final String REMITENTE = 'clientesfelices@brivesoluciones.com';
    private static final String NOMBRE_PRUEBA = 'PRUEBA Encuestas (envíos de prueba)';
    private static final Pattern CORREO_VALIDO = Pattern.compile('^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');

    /** Solo para pruebas de la clase: hace como si el org fuera producción. */
    @TestVisible private static Boolean simularProduccion = false;

    /** Lo que ve la pantalla tras un envío exitoso. */
    public class Resultado {
        @AuraEnabled public String correo;
        @AuraEnabled public String enlace;
    }

    /**
     * @description Envía la encuesta de prueba de Mes 3 al correo indicado.
     * @param correo Dirección de destino (debe ser de un dominio permitido).
     * @return El correo al que se envió y el enlace de la encuesta.
     * @throws AuraHandledException con un mensaje claro si algo no se puede (la pantalla lo muestra tal cual).
     */
    @AuraEnabled
    public static Resultado enviarPrueba(String correo) {
        String destino = String.isBlank(correo) ? '' : correo.trim().toLowerCase();
        validarEntorno();
        validarCorreo(destino);
        validarTopeDeEnvios();

        Id cuentaId = cuentaDePrueba();
        Contact contacto = contactoDePrueba(destino, cuentaId);
        Programa_de_Acompa_amiento__c programa = programaDePrueba(contacto, cuentaId);

        EncuestaFlowAction.Solicitud solicitud = new EncuestaFlowAction.Solicitud();
        solicitud.programaId = programa.Id;
        solicitud.tipo = 'Mes 3';
        // forzarNueva = true: cada prueba es un registro de encuesta propio, con su enlace; no se reutiliza la anterior.
        EncuestaFlowAction.Respuesta respuesta = EncuestaFlowAction.procesar(new List<EncuestaFlowAction.Solicitud>{ solicitud }, true)[0];
        if (!respuesta.exito) {
            throw error('No se pudo crear la encuesta: ' + respuesta.error);
        }

        enviarCorreo(contacto.Id, programa.Id);

        Resultado resultado = new Resultado();
        resultado.correo = destino;
        resultado.enlace = respuesta.enlace;
        return resultado;
    }

    // ---- Validaciones --------------------------------------------------------------

    private static void validarEntorno() {
        Boolean esSandbox = [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;
        if (!esSandbox || simularProduccion) {
            throw error('Esta herramienta solo funciona en un sandbox.');
        }
    }

    private static void validarCorreo(String destino) {
        if (!CORREO_VALIDO.matcher(destino).matches()) {
            throw error('Escribe un correo electrónico válido.');
        }
        if (!DOMINIOS_PERMITIDOS.contains(destino.substringAfter('@'))) {
            throw error('Solo se puede enviar a correos de: ' + String.join(new List<String>(DOMINIOS_PERMITIDOS), ', ') + '.');
        }
    }

    /** Tope global por hora: evita que un uso desmedido mande decenas de correos con el remitente de clientes. */
    private static void validarTopeDeEnvios() {
        List<AggregateResult> r = (List<AggregateResult>) Database.queryWithBinds(
            'SELECT COUNT(Id) total FROM Encuesta_Calidad__c WHERE Programa__r.Name LIKE :prefijo AND Fecha_Envio__c > :desde',
            new Map<String, Object>{ 'prefijo' => 'PRUEBA Encuestas%', 'desde' => Datetime.now().addHours(-1) },
            AccessLevel.SYSTEM_MODE
        );
        if ((Integer) r[0].get('total') >= MAX_ENVIOS_POR_HORA) {
            throw error('Se alcanzó el tope de ' + MAX_ENVIOS_POR_HORA + ' envíos de prueba por hora. Intenta más tarde.');
        }
    }

    // ---- Datos de prueba (se buscan primero; solo se crean si no existen) ----------

    private static Id cuentaDePrueba() {
        List<Account> existentes = (List<Account>) consultar('SELECT Id FROM Account WHERE Name = :nombre LIMIT 1', 'nombre', NOMBRE_PRUEBA);
        if (!existentes.isEmpty()) {
            return existentes[0].Id;
        }
        Account cuenta = new Account(Name = NOMBRE_PRUEBA);
        Database.insert(cuenta, AccessLevel.SYSTEM_MODE);
        return cuenta.Id;
    }

    /**
     * Contacto de PRUEBA con ese correo (en cualquier cuenta de prueba); si no hay, lo crea. El nombre se deduce
     * del correo (miguel.alvarado -> Miguel Alvarado).
     *
     * El sandbox es una copia de producción y tiene reglas de duplicados: un contacto real con el mismo correo
     * (o uno de pruebas anteriores) haría fallar el insert. Aquí queremos justamente un contacto propio de
     * prueba, así que se permite guardar aunque la regla avise de un posible duplicado. Nunca se reutiliza ni se
     * modifica un contacto real: solo se busca entre los de cuentas "PRUEBA Encuestas%".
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
        String nombre = partes[0];
        String apellido = partes.size() > 1 ? String.join(slice(partes, 1), ' ') : 'Prueba';
        Contact contacto = new Contact(FirstName = nombre, LastName = apellido, Email = destino, AccountId = cuentaId);
        Database.DMLOptions opciones = new Database.DMLOptions();
        opciones.duplicateRuleHeader.allowSave = true;
        Database.insert(contacto, opciones);
        return contacto;
    }

    private static List<String> slice(List<String> lista, Integer desde) {
        List<String> resto = new List<String>();
        for (Integer i = desde; i < lista.size(); i++) {
            resto.add(lista[i]);
        }
        return resto;
    }

    private static Programa_de_Acompa_amiento__c programaDePrueba(Contact contacto, Id cuentaId) {
        List<Programa_de_Acompa_amiento__c> existentes = (List<Programa_de_Acompa_amiento__c>) Database.queryWithBinds(
            'SELECT Id FROM Programa_de_Acompa_amiento__c WHERE Contacto__c = :contacto AND Name LIKE :prefijo LIMIT 1',
            new Map<String, Object>{ 'contacto' => contacto.Id, 'prefijo' => 'PRUEBA Encuestas%' }, AccessLevel.SYSTEM_MODE
        );
        if (!existentes.isEmpty()) {
            return existentes[0];
        }
        List<Opportunity> oportunidades = (List<Opportunity>) consultar(
            'SELECT Id FROM Opportunity WHERE AccountId = :cuenta AND Name = :nombre LIMIT 1', 'cuenta', cuentaId, 'nombre', NOMBRE_PRUEBA
        );
        Opportunity oportunidad = oportunidades.isEmpty()
            ? new Opportunity(Name = NOMBRE_PRUEBA, AccountId = cuentaId, StageName = 'Prospecting', CloseDate = Date.today().addDays(30))
            : oportunidades[0];
        if (oportunidad.Id == null) {
            Database.insert(oportunidad, AccessLevel.SYSTEM_MODE);
        }
        Programa_de_Acompa_amiento__c programa = new Programa_de_Acompa_amiento__c(
            Name = 'PRUEBA Encuestas - ' + contacto.Id, Oportunidad__c = oportunidad.Id, CuentaAsociada__c = cuentaId,
            Contacto__c = contacto.Id, Propietario__c = UserInfo.getUserId()
        );
        Database.insert(programa, AccessLevel.SYSTEM_MODE);
        return programa;
    }

    // ---- Envío ------------------------------------------------------------------------

    private static void enviarCorreo(Id contactoId, Id programaId) {
        List<EmailTemplate> plantillas = [SELECT Id FROM EmailTemplate WHERE DeveloperName = :PLANTILLA LIMIT 1];
        List<OrgWideEmailAddress> remitentes = [SELECT Id FROM OrgWideEmailAddress WHERE Address = :REMITENTE LIMIT 1];
        if (plantillas.isEmpty() || remitentes.isEmpty()) {
            throw error('Falta la plantilla "' + PLANTILLA + '" o el remitente ' + REMITENTE + ' en este sandbox.');
        }
        Messaging.SingleEmailMessage mensaje = new Messaging.SingleEmailMessage();
        mensaje.setTemplateId(plantillas[0].Id);
        mensaje.setTargetObjectId(contactoId);
        mensaje.setWhatId(programaId);
        mensaje.setOrgWideEmailAddressId(remitentes[0].Id);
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

    /** Consulta en SYSTEM_MODE: los usuarios que usan la herramienta no tienen permisos sobre estos datos de prueba. */
    private static List<SObject> consultar(String soql, String nombre, Object valor) {
        return Database.queryWithBinds(soql, new Map<String, Object>{ nombre => valor }, AccessLevel.SYSTEM_MODE);
    }

    private static List<SObject> consultar(String soql, String nombre1, Object valor1, String nombre2, Object valor2) {
        return Database.queryWithBinds(soql, new Map<String, Object>{ nombre1 => valor1, nombre2 => valor2 }, AccessLevel.SYSTEM_MODE);
    }

    /** AuraHandledException con su mensaje visible (sin setMessage, la pantalla solo vería "Script-thrown exception"). */
    private static AuraHandledException error(String mensaje) {
        AuraHandledException e = new AuraHandledException(mensaje);
        e.setMessage(mensaje);
        return e;
    }
}
