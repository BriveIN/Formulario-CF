/**
 * @description Datos y envío del recuadro "Enviar encuesta de satisfacción" de las páginas de registro de Capacitación y de
 * Implementación (LWC `encuestaCeEnviarRegistro`).
 *
 * Qué encuesta corresponde lo decide el registro:
 *  - Capacitación, solución de la familia Entorno+ (empieza con "Entorno+" o "Exprésate24h") -> Capacitación Entorno+.
 *    Especialista (responsable) y tipo de sesión salen de la capacitación; el tema lo contesta el cliente.
 *  - Capacitación, familia Evaluatest (empieza con "Evaluatest": Clásico, I.A., Operativos) -> Evaluatest IA. El cliente
 *    elige especialista y sesión en la encuesta.
 *  - Capacitación con cualquier otra solución: no hay encuesta y el recuadro lo avisa.
 *  - Implementación o proyecto (`Delivery_y_Desarrollo__c`, tipo "Implementación" o "Proyecto"), con cualquier solución
 *    -> Proyecto. Contacto, cuenta y nombre del proyecto salen del registro; el cliente elige la solución y al especialista.
 *
 * Es SOLO PARA SANDBOX mientras no se decida cómo se enviará a clientes reales: reutiliza las protecciones de
 * `EncuestaCEEnviarController` (se niega a correr fuera de un sandbox y solo envía a dominios permitidos).
 * Si se manda dos veces el mismo registro se reutiliza el enlace vigente en lugar de crear otra encuesta; el correo sí
 * vuelve a salir. Cuando el cliente la contesta, el siguiente envío crea una encuesta nueva.
 *
 * Vive en `sandbox-only/`, que no se despliega a producción.
 *
 * @see EncuestaCEService.precargar copia los datos de la capacitación a la encuesta
 * @see EncuestaCEService.precargarImplementacion copia los datos de la implementación a la encuesta
 */
public with sharing class EncuestaCEEnviarRegistroController {
    private static final String OBJETO_IMPLEMENTACION = 'Delivery_y_Desarrollo__c';

    public class Enviada {
        @AuraEnabled public String tipo;
        @AuraEnabled public String referencia;
        @AuraEnabled public String estatus;
        @AuraEnabled public Datetime fechaEnvio;
        @AuraEnabled public Datetime fechaRespuesta;
    }

    public class Contexto {
        /** Encuesta que corresponde al registro, o null si no tiene encuesta. */
        @AuraEnabled public String tipoEncuesta;
        @AuraEnabled public String solucion;
        @AuraEnabled public String mensaje;
        @AuraEnabled public String contacto;
        @AuraEnabled public String correo;
        /** Línea con los datos del registro que se precargan (especialista, tipo de sesión, proyecto, responsable...). */
        @AuraEnabled public String detalle;
        @AuraEnabled public List<Enviada> enviadas = new List<Enviada>();
    }

    public class Resultado {
        @AuraEnabled public String correo;
        @AuraEnabled public String enlace;
        @AuraEnabled public String tipoEncuesta;
    }

    /**
     * @description Qué encuesta corresponde y con qué datos, más las encuestas ya enviadas de este registro.
     * @param registroId Id de la capacitación o de la implementación de la página.
     * @return El contexto que pinta el recuadro.
     */
    @AuraEnabled
    public static Contexto obtenerContexto(Id registroId) {
        Contexto c = contextoDeRegistro(registro(registroId));
        // El historial es un extra: si el usuario no tiene permiso sobre las encuestas, el recuadro sigue funcionando sin él.
        try {
            for (Encuesta_CE__c e : [
                SELECT Tipo__c, Referencia__c, Estatus__c, Fecha_Envio__c, Fecha_Respuesta__c
                FROM Encuesta_CE__c
                WHERE (Capacitacion__c = :registroId OR Implementacion__c = :registroId)
                  AND Estatus__c != :EncuestaCEService.ESTATUS_REEMPLAZADA
                WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 50
            ]) {
                Enviada v = new Enviada();
                v.tipo = e.Tipo__c;
                v.referencia = e.Referencia__c;
                v.estatus = e.Estatus__c;
                v.fechaEnvio = e.Fecha_Envio__c;
                v.fechaRespuesta = e.Fecha_Respuesta__c;
                c.enviadas.add(v);
            }
        } catch (QueryException e) {
            c.enviadas.clear();
        }
        return c;
    }

    /**
     * @description Crea (o reutiliza) la encuesta de este registro y manda el enlace al correo indicado.
     * @param registroId Id de la capacitación o de la implementación de la página.
     * @param correo Destino (dominio permitido).
     * @return Correo, enlace y tipo de encuesta enviada.
     * @throws AuraHandledException con un mensaje claro si algo no se puede.
     */
    @AuraEnabled
    public static Resultado enviar(Id registroId, String correo) {
        String destino = String.isBlank(correo) ? '' : correo.trim().toLowerCase();
        EncuestaCEEnviarController.validarEntorno();
        EncuestaCEEnviarController.validarCorreo(destino);

        SObject reg = registro(registroId);
        Contexto c = contextoDeRegistro(reg);
        if (c.tipoEncuesta == null) {
            throw EncuestaCEEnviarController.error(c.mensaje);
        }
        if (reg.get('Contacto__c') == null) {
            throw EncuestaCEEnviarController.error('El registro no tiene contacto: agrégalo para poder crear la encuesta.');
        }

        EncuestaCEFlowAction.Solicitud solicitud = new EncuestaCEFlowAction.Solicitud();
        solicitud.tipo = c.tipoEncuesta;
        if (esImplementacion(registroId)) {
            solicitud.implementacionId = registroId;
        } else {
            solicitud.capacitacionId = registroId;
        }
        EncuestaCEFlowAction.Respuesta respuesta = EncuestaCEFlowAction.procesar(new List<EncuestaCEFlowAction.Solicitud>{ solicitud }, false)[0];
        if (!respuesta.exito) {
            throw EncuestaCEEnviarController.error('No se pudo crear la encuesta: ' + respuesta.error);
        }
        EncuestaCEEnviarController.enviarCorreo(destino, c.tipoEncuesta, respuesta.enlace);

        Resultado r = new Resultado();
        r.correo = destino;
        r.enlace = respuesta.enlace;
        r.tipoEncuesta = c.tipoEncuesta;
        return r;
    }

    // ------------------------------------------------------------------ Internos

    private static Boolean esImplementacion(Id registroId) {
        return registroId != null && registroId.getSObjectType().getDescribe().getName() == OBJETO_IMPLEMENTACION;
    }

    /** Lee el registro con los permisos del usuario (si no lo puede ver, falla con el mensaje estándar). */
    private static SObject registro(Id registroId) {
        String soql = esImplementacion(registroId)
            ? 'SELECT Id, Name, Contacto__c, Contacto__r.Name, Contacto__r.Email, Soluci_n_adquirida__c, Tipo_de_Ejecucion__c, ' +
              'Etapa_del_Proyecto__c, Responsable_de_la_Implementaci_n__c FROM Delivery_y_Desarrollo__c WHERE Id = :id LIMIT 1'
            : 'SELECT Id, Name, Contacto__c, Contacto__r.Name, Contacto__r.Email, Soluci_n_Adquirida__c, ' +
              'Responsable_de_la_Capacitaci_n__c, Tipo_de_sesion__c FROM Capacitaci_n__c WHERE Id = :id LIMIT 1';
        List<SObject> filas = Database.queryWithBinds(soql, new Map<String, Object>{ 'id' => registroId }, AccessLevel.USER_MODE);
        if (filas.isEmpty()) {
            throw EncuestaCEEnviarController.error('No se encontró el registro.');
        }
        return filas[0];
    }

    private static Contexto contextoDeRegistro(SObject reg) {
        return reg.getSObjectType().getDescribe().getName() == OBJETO_IMPLEMENTACION ? contextoDeImplementacion(reg) : contextoDe(reg);
    }

    /** Qué encuesta corresponde a una capacitación y con qué datos (separado para probarlo sin insertar nada). */
    @TestVisible
    private static Contexto contextoDe(SObject cap) {
        Contexto c = new Contexto();
        String solucion = (String) cap.get('Soluci_n_Adquirida__c');
        c.solucion = solucion;
        datosDeContacto(c, cap);

        if (EncuestaCEService.esFamiliaEntorno(solucion)) {
            c.tipoEncuesta = EncuestaCEService.TIPO_ENTORNO;
            c.detalle = unir(new List<String>{
                dato('Especialista', (String) cap.get('Responsable_de_la_Capacitaci_n__c')),
                dato('Tipo de sesión', (String) cap.get('Tipo_de_sesion__c'))
            });
        } else if (EncuestaCEService.esFamiliaEvaluatest(solucion)) {
            c.tipoEncuesta = EncuestaCEService.TIPO_EVALUATEST;
        } else {
            c.mensaje = solucion == null
                ? 'La capacitación no tiene solución adquirida: no se sabe qué encuesta corresponde.'
                : 'La solución "' + solucion + '" todavía no tiene encuesta de satisfacción.';
        }
        return c;
    }

    /** Una implementación o proyecto siempre lleva la encuesta de Proyecto, sea cual sea su solución. */
    @TestVisible
    private static Contexto contextoDeImplementacion(SObject implementacion) {
        Contexto c = new Contexto();
        c.solucion = (String) implementacion.get('Soluci_n_adquirida__c');
        datosDeContacto(c, implementacion);
        c.tipoEncuesta = EncuestaCEService.TIPO_PROYECTO;
        c.detalle = unir(new List<String>{
            dato('Proyecto', (String) implementacion.get('Name')),
            dato('Tipo', (String) implementacion.get('Tipo_de_Ejecucion__c')),
            dato('Etapa', (String) implementacion.get('Etapa_del_Proyecto__c')),
            dato('Responsable', (String) implementacion.get('Responsable_de_la_Implementaci_n__c'))
        });
        return c;
    }

    private static void datosDeContacto(Contexto c, SObject registro) {
        SObject contacto = registro.getSObject('Contacto__r');
        c.contacto = contacto == null ? null : (String) contacto.get('Name');
        c.correo = contacto == null ? null : (String) contacto.get('Email');
    }

    private static String dato(String etiqueta, String valor) {
        return String.isBlank(valor) ? null : etiqueta + ': ' + valor;
    }

    private static String unir(List<String> datos) {
        List<String> presentes = new List<String>();
        for (String d : datos) {
            if (d != null) {
                presentes.add(d);
            }
        }
        return String.join(presentes, ' · ');
    }
}
