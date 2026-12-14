/**
 * @description Datos y envío del recuadro "Enviar encuesta de satisfacción" de las páginas de registro de Capacitación y de
 * Implementación (LWC `encuestaCeEnviarRegistro`).
 *
 * Qué encuesta corresponde lo decide el registro:
 *  - Capacitación, solución de la familia Entorno+ (empieza con "Entorno+" o "Exprésate24h") -> Capacitación Entorno+.
 *    Especialista (responsable) y tipo de sesión salen de la capacitación; el tema lo contesta el cliente.
 *  - Capacitación, familia Evaluatest (empieza con "Evaluatest": Clásico, I.A., Operativos) -> Evaluatest IA. El cliente
 *    elige especialista y sesión en la encuesta.
 *  - Capacitación, familia Evou (empieza con "Evou") -> Evou. El cliente elige especialista y curso en la encuesta.
 *  - Capacitación con cualquier otra solución: no hay encuesta y el recuadro lo avisa.
 *  - Implementación o proyecto (`Delivery_y_Desarrollo__c`, tipo "Implementación" o "Proyecto"), con cualquier solución
 *    -> Proyecto. Contacto, cuenta y nombre del proyecto salen del registro; el cliente elige la solución y al especialista.
 *
 * Además del contacto principal (su correo se puede cambiar) se puede mandar la misma encuesta a otros asistentes: cada uno
 * recibe su propio enlace y su propia encuesta, marcada como "asistente adicional". La "última encuesta" del registro sigue
 * siendo la del contacto principal.
 *
 * Candado: a cada persona se le manda hasta 3 veces por registro ("toques") mientras no conteste: el toque 2 a partir de los
 * 5 días del primer envío y el toque 3 a partir de los 10. A quien no se le puede mandar se le avisa el motivo y a los
 * demás sí se les manda.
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

    /** Máximo de asistentes adicionales por envío. */
    @TestVisible private static final Integer MAX_ADICIONALES = 10;

    public class Enviada {
        @AuraEnabled public Id id;
        @AuraEnabled public String nombre;
        @AuraEnabled public String correo;
        /** true = asistente adicional; false = contacto principal. */
        @AuraEnabled public Boolean adicional;
        /** Número de toque (1 a 3); null en las encuestas anteriores al candado. */
        @AuraEnabled public Integer toque;
        /** Hasta cuándo se puede contestar (o cuándo caducó). */
        @AuraEnabled public Datetime fechaExpiracion;
        /** Siguiente toque si no contesta: cuál es, desde cuándo se puede y si ya se puede. Null si no aplica. */
        @AuraEnabled public Integer proximoToque;
        @AuraEnabled public Datetime proximoToqueDesde;
        @AuraEnabled public Boolean proximoToqueListo;
        /** true = ya no habrá más toques (los 3 enviados). */
        @AuraEnabled public Boolean sinMasToques;
        @AuraEnabled public String tipo;
        @AuraEnabled public String referencia;
        @AuraEnabled public String estatus;
        @AuraEnabled public Datetime fechaEnvio;
        @AuraEnabled public Datetime fechaRespuesta;
        /** Respuesta de la encuesta express, solo si ya la contestó. */
        @AuraEnabled public Integer calificacion;
        @AuraEnabled public String aspectos;
        @AuraEnabled public String temas;
        @AuraEnabled public String comentario;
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

    /** Qué pasaría si se mandara ahora la encuesta a un destinatario (el principal o un adicional). */
    public class EstadoEnvio {
        @AuraEnabled public String correo;
        @AuraEnabled public Boolean principal;
        @AuraEnabled public Boolean puede;
        /** Toque que sería (1 a 3). */
        @AuraEnabled public Integer toque;
        @AuraEnabled public String motivo;
    }

    public class Resultado {
        @AuraEnabled public String correo;
        @AuraEnabled public String enlace;
        @AuraEnabled public String tipoEncuesta;
        /** true = asistente adicional; false = contacto principal. */
        @AuraEnabled public Boolean adicional = false;
        /** false = no se pudo mandar (ver `motivo`). */
        @AuraEnabled public Boolean enviada = true;
        @AuraEnabled public String motivo;
        @AuraEnabled public Integer toque;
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
            List<Encuesta_CE__c> historial = [
                SELECT Id, Contacto__c, Capacitacion__c, Implementacion__c, Nombre_Completo__c, Correo__c, Es_Asistente_Adicional__c, Numero_Toque__c, Fecha_Expiracion__c, Tipo__c, Referencia__c, Estatus__c,
                       Fecha_Envio__c, Fecha_Respuesta__c, Calificacion_Express__c, Aspectos__c, Temas_Resumen__c, Mejora__c
                FROM Encuesta_CE__c
                WHERE (Capacitacion__c = :registroId OR Implementacion__c = :registroId)
                  AND Estatus__c != :EncuestaCEService.ESTATUS_REEMPLAZADA
                WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 50
            ];
            Map<Id, EncuestaCEService.Estado> siguientes = EncuestaCEService.proximosToques(historial);
            for (Encuesta_CE__c e : historial) {
                Enviada v = new Enviada();
                v.id = e.Id;
                v.nombre = e.Nombre_Completo__c;
                v.correo = e.Correo__c;
                v.adicional = e.Es_Asistente_Adicional__c == true;
                v.toque = e.Numero_Toque__c == null ? null : e.Numero_Toque__c.intValue();
                v.fechaExpiracion = e.Fecha_Expiracion__c;
                EncuestaCEService.Estado siguiente = siguientes.get(e.Id);
                if (siguiente != null && siguiente.termino != true) {
                    v.proximoToque = siguiente.toque;
                    v.proximoToqueDesde = siguiente.desde;
                    v.proximoToqueListo = siguiente.puede;
                } else if (siguiente != null && e.Numero_Toque__c != null && e.Numero_Toque__c >= EncuestaCEService.MAX_TOQUES) {
                    v.sinMasToques = true;
                }
                v.tipo = e.Tipo__c;
                v.referencia = e.Referencia__c;
                v.estatus = e.Estatus__c;
                v.fechaEnvio = e.Fecha_Envio__c;
                v.fechaRespuesta = e.Fecha_Respuesta__c;
                if (e.Estatus__c == EncuestaCEService.ESTATUS_CONTESTADA) {
                    v.calificacion = e.Calificacion_Express__c == null ? null : e.Calificacion_Express__c.intValue();
                    v.aspectos = e.Aspectos__c == null ? null : e.Aspectos__c.replace(';', ', ');
                    v.temas = e.Temas_Resumen__c;
                    v.comentario = e.Mejora__c;
                }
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
    public static Resultado enviar(Id registroId, String correo) {
        Resultado r = enviarEncuestas(registroId, correo, null)[0];
        if (!r.enviada) {
            throw EncuestaCEEnviarController.error(r.motivo);
        }
        return r;
    }

    /**
     * @description Vista previa del candado antes de enviar: para el contacto principal y para cada asistente adicional
     * escrito, si se le puede mandar la encuesta ahora y qué toque sería. No crea nada.
     * @param registroId Id de la capacitación o de la implementación de la página.
     * @param adicionales Correos de los asistentes adicionales escritos hasta ahora (los que no parecen correo se ignoran).
     * @return El primero es el contacto principal; después, los adicionales en el orden recibido (ya depurados).
     */
    @AuraEnabled
    public static List<EstadoEnvio> estadoDeEnvio(Id registroId, List<String> adicionales) {
        SObject reg = registro(registroId);
        Contexto c = contextoDeRegistro(reg);
        List<EstadoEnvio> salida = new List<EstadoEnvio>();
        if (c.tipoEncuesta == null || reg.get('Contacto__c') == null) {
            return salida;
        }
        List<String> validos = new List<String>();
        for (String a : adicionales == null ? new List<String>() : adicionales) {
            if (String.isNotBlank(a) && Pattern.matches('^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$', a.trim())) {
                validos.add(a.trim());
            }
        }
        List<String> extras = depurarAdicionales(validos, '', c.correo);
        List<EncuestaCEService.Solicitud> solicitudes = new List<EncuestaCEService.Solicitud>();
        for (Integer i = 0; i <= extras.size(); i++) {
            EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, c.tipoEncuesta, null, null);
            if (esImplementacion(registroId)) {
                s.implementacionId = registroId;
            } else {
                s.capacitacionId = registroId;
            }
            if (i > 0) {
                s.correo = extras[i - 1];
                s.esPrincipal = false;
            }
            solicitudes.add(s);
        }
        List<EncuestaCEService.Estado> estados = EncuestaCEService.evaluarEnvios(solicitudes);
        for (Integer i = 0; i < estados.size(); i++) {
            EstadoEnvio e = new EstadoEnvio();
            e.principal = i == 0;
            e.correo = i == 0 ? c.correo : extras[i - 1];
            e.puede = estados[i].puede;
            e.toque = estados[i].toque;
            e.motivo = estados[i].motivo;
            salida.add(e);
        }
        return salida;
    }

    /**
     * @description Crea la encuesta del contacto principal y la de cada asistente adicional, y manda a cada uno su enlace.
     * Los correos se validan todos antes de crear algo. A quien no se le puede mandar (ya contestó, todavía no toca el siguiente toque o ya
     * se le mandaron los 3) se le devuelve el motivo y a los demás sí se les manda; si a nadie se le puede, lanza error.
     * @param registroId Id de la capacitación o de la implementación de la página.
     * @param correo Destino del contacto principal (dominio permitido).
     * @param adicionales Correos de otros asistentes; se ignoran los vacíos, los repetidos y los que coinciden con el principal.
     * @return Un resultado por destinatario; el primero es el contacto principal.
     * @throws AuraHandledException con un mensaje claro si algo no se puede.
     */
    @AuraEnabled
    public static List<Resultado> enviarEncuestas(Id registroId, String correo, List<String> adicionales) {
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

        List<String> extras = depurarAdicionales(adicionales, destino, c.correo);
        for (String extra : extras) {
            EncuestaCEEnviarController.validarCorreo(extra);
        }

        List<String> destinos = new List<String>{ destino };
        destinos.addAll(extras);
        List<EncuestaCEFlowAction.Solicitud> solicitudes = new List<EncuestaCEFlowAction.Solicitud>();
        for (Integer i = 0; i < destinos.size(); i++) {
            EncuestaCEFlowAction.Solicitud s = new EncuestaCEFlowAction.Solicitud();
            s.tipo = c.tipoEncuesta;
            if (esImplementacion(registroId)) {
                s.implementacionId = registroId;
            } else {
                s.capacitacionId = registroId;
            }
            if (i > 0) { // asistente adicional: no es el contacto del registro, se identifica por su correo
                s.correo = destinos[i];
                s.nombre = nombreDeCorreo(destinos[i]);
                s.esPrincipal = false;
            }
            solicitudes.add(s);
        }
        List<EncuestaCEFlowAction.Respuesta> respuestas = EncuestaCEFlowAction.procesar(solicitudes, false);

        List<Resultado> resultados = new List<Resultado>();
        List<String> motivos = new List<String>();
        for (Integer i = 0; i < respuestas.size(); i++) {
            Resultado r = new Resultado();
            r.correo = destinos[i];
            r.tipoEncuesta = c.tipoEncuesta;
            r.adicional = i > 0;
            if (respuestas[i].exito) {
                EncuestaCEEnviarController.enviarCorreo(destinos[i], c.tipoEncuesta, respuestas[i].enlace);
                r.enlace = respuestas[i].enlace;
                r.toque = respuestas[i].toque;
            } else {
                r.enviada = false;
                r.motivo = respuestas[i].error;
                motivos.add(destinos[i] + ': ' + respuestas[i].error);
            }
            resultados.add(r);
        }
        if (motivos.size() == resultados.size()) { // a nadie se le pudo mandar
            throw EncuestaCEEnviarController.error('No se envió la encuesta. ' + String.join(motivos, ' '));
        }
        return resultados;
    }

    // ------------------------------------------------------------------ Internos

    /** Correos adicionales listos para usar: sin vacíos, repetidos, ni el del principal (lo escrito o el del contacto). */
    @TestVisible
    private static List<String> depurarAdicionales(List<String> adicionales, String principal, String correoContacto) {
        Set<String> vistos = new Set<String>{ principal };
        if (String.isNotBlank(correoContacto)) {
            vistos.add(correoContacto.trim().toLowerCase());
        }
        List<String> limpios = new List<String>();
        for (String a : adicionales == null ? new List<String>() : adicionales) {
            String correo = String.isBlank(a) ? '' : a.trim().toLowerCase();
            if (correo != '' && vistos.add(correo)) {
                limpios.add(correo);
            }
        }
        if (limpios.size() > MAX_ADICIONALES) {
            throw EncuestaCEEnviarController.error('Se pueden agregar hasta ' + MAX_ADICIONALES + ' asistentes adicionales por envío.');
        }
        return limpios;
    }

    /** Nombre deducido del correo (miguel.alvarado@x.com -> Miguel Alvarado). */
    @TestVisible
    private static String nombreDeCorreo(String correo) {
        List<String> partes = new List<String>();
        for (String p : correo.substringBefore('@').split('[._\\-]+')) {
            if (String.isNotBlank(p)) {
                partes.add(p.capitalize());
            }
        }
        return partes.isEmpty() ? correo : String.join(partes, ' ');
    }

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

        // Encuesta express: una sola para toda capacitación, sea cual sea su solución (también Etegrity).
        c.tipoEncuesta = EncuestaCEService.TIPO_EXPRESS_CAP;
        c.detalle = unir(new List<String>{
            dato('Especialista', (String) cap.get('Responsable_de_la_Capacitaci_n__c')),
            dato('Tipo de sesión', (String) cap.get('Tipo_de_sesion__c')),
            dato('Solución', EncuestaCEService.solucionNormalizada(solucion))
        });
        return c;
    }

    /** Una implementación o proyecto siempre lleva la encuesta de Proyecto, sea cual sea su solución. */
    @TestVisible
    private static Contexto contextoDeImplementacion(SObject implementacion) {
        Contexto c = new Contexto();
        c.solucion = (String) implementacion.get('Soluci_n_adquirida__c');
        datosDeContacto(c, implementacion);
        // Implementación o proyecto: la encuesta express cambia sus temas según el tipo de ejecución del registro.
        c.tipoEncuesta = 'Proyecto' == (String) implementacion.get('Tipo_de_Ejecucion__c')
            ? EncuestaCEService.TIPO_EXPRESS_PROY
            : EncuestaCEService.TIPO_EXPRESS_IMPL;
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