/**
 * @description Acción invocable para el flow que manda la encuesta de satisfacción del Centro de Especialidad.
 *
 * Para Capacitación Entorno+, Evaluatest IA y Proyecto basta mandar la capacitación (o la implementación, en Proyecto): el contacto y la cuenta salen de ahí si no se
 * mandan y, en Entorno+, también el especialista (responsable) y el tipo de sesión. El tema y la sesión los contesta el
 * cliente en la encuesta. Solo aplica si la solución de la capacitación es de la familia de la encuesta.
 *
 * Se coloca justo ANTES del Email Alert / acción de correo. Por cada solicitud (contacto + tipo + referencia; la referencia distingue sesiones o proyectos del mismo contacto):
 *  1. Crea la encuesta con su token y los datos precargados (o reutiliza la vigente si el flow corre dos veces).
 *  2. La marca como Enviada.
 *  3. Devuelve el enlace para que el flow lo ponga en el correo (variable del flow, campo del registro, etc.).
 *
 * Diseño:
 *  - Es en bloque: el flow puede pasar muchas solicitudes a la vez.
 *  - Nunca lanza excepción por una solicitud con problemas (sin contacto o sin correo): la devuelve con `exito = false`
 *    para que el flow decida, y no tira el envío de los demás clientes.
 *  - Todo el DML va en SYSTEM_MODE: lo ejecuta un flow, sin un usuario con permisos sobre la encuesta.
 *  - No escribe en ningún objeto del negocio (proyecto, sesión): así no depende de cómo estén modelados.
 *
 * @see EncuestaCEService.obtenerOCrear
 */
public inherited sharing class EncuestaCEFlowAction {
    /** Entrada: a quién se le manda, de qué tipo y sobre qué. */
    public class Solicitud {
        @InvocableVariable(label='Id del contacto (si no, el de la capacitación)')
        public Id contactoId;

        @InvocableVariable(label='Tipo (Capacitación Entorno+, Evaluatest IA o Proyecto)' required=true)
        public String tipo;

        @InvocableVariable(label='Referencia (nombre del proyecto o identificador de la sesión)')
        public String referencia;

        @InvocableVariable(label='Especialista (solo registro interno)')
        public String consultor;

        @InvocableVariable(label='Id de la cuenta (si no, se usa la del contacto)')
        public Id cuentaId;

        @InvocableVariable(label='Id de la capacitación (Entorno+: especialista y tipo de sesión; Evaluatest: contacto y cuenta)')
        public Id capacitacionId;

        @InvocableVariable(label='Id de la implementación o proyecto (Proyecto: contacto, cuenta y nombre del proyecto)')
        public Id implementacionId;

    }

    /** Salida: el enlace generado o el motivo por el que no se pudo. */
    public class Respuesta {
        @InvocableVariable(label='Se creó el enlace')
        public Boolean exito = false;

        @InvocableVariable(label='Enlace de la encuesta')
        public String enlace;

        @InvocableVariable(label='Motivo del error')
        public String error;
    }

    /**
     * @description Crea o reutiliza la encuesta de cada solicitud y devuelve su enlace.
     * @param solicitudes Contactos con su tipo de encuesta.
     * @return Una respuesta por solicitud, en el mismo orden.
     */
    @InvocableMethod(
        label='Crear encuesta del Centro de Especialidad y enlace'
        description='Crea la encuesta (con token) del contacto y devuelve el enlace. Colocar antes del envío del correo.'
        category='Encuestas CE'
    )
    public static List<Respuesta> crear(List<Solicitud> solicitudes) {
        return procesar(solicitudes, false);
    }

    /**
     * @description Lógica de `crear`, con la opción de generar siempre una encuesta nueva.
     * @param solicitudes Contactos con su tipo de encuesta.
     * @param forzarNueva true = no reutilizar la vigente (pruebas). El flow real pasa por `crear`, que es false.
     * @return Una respuesta por solicitud, en el mismo orden.
     */
    public static List<Respuesta> procesar(List<Solicitud> solicitudes, Boolean forzarNueva) {
        List<EncuestaCEService.Solicitud> entradas = new List<EncuestaCEService.Solicitud>();
        for (Solicitud s : solicitudes) {
            EncuestaCEService.Solicitud e = new EncuestaCEService.Solicitud(s.contactoId, s.tipo, s.referencia, s.consultor);
            e.cuentaId = s.cuentaId;
            e.capacitacionId = s.capacitacionId;
            e.implementacionId = s.implementacionId;
            entradas.add(e);
        }
        EncuestaCEService.ResultadoCreacion r = EncuestaCEService.obtenerOCrear(entradas, null, forzarNueva);

        // Solo la primera vez: si la encuesta ya estaba Enviada o en seguimiento (se volvió a mandar el enlace), la fecha del
        // primer envío se conserva y con ella los plazos de seguimiento y caducidad. La caducidad cuenta desde el envío.
        Datetime ahora = Datetime.now();
        Map<Id, Encuesta_CE__c> aMarcar = new Map<Id, Encuesta_CE__c>();
        for (Encuesta_CE__c e : r.encuestas.values()) {
            if (e.Estatus__c == EncuestaCEService.ESTATUS_PENDIENTE) {
                aMarcar.put(e.Id, new Encuesta_CE__c(
                    Id = e.Id, Estatus__c = EncuestaCEService.ESTATUS_ENVIADA, Fecha_Envio__c = ahora,
                    Fecha_Expiracion__c = ahora.addDays(EncuestaCEService.DIAS_VIGENCIA_DEFAULT)
                ));
            }
        }
        if (!aMarcar.isEmpty()) {
            Database.update(aMarcar.values(), AccessLevel.SYSTEM_MODE);
        }

        List<Respuesta> respuestas = new List<Respuesta>();
        for (EncuestaCEService.Solicitud e : entradas) {
            Respuesta resp = new Respuesta();
            Encuesta_CE__c encuesta = r.encuestas.get(e.llave());
            if (e.error != null) {
                resp.error = e.error;
            } else if (encuesta != null) {
                resp.exito = true;
                resp.enlace = EncuestaCEService.urlEncuesta(encuesta.Token__c);
            } else {
                resp.error = r.errores.get(e.llave());
            }
            respuestas.add(resp);
        }
        return respuestas;
    }
}
