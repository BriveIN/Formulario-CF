/**
 * @description Envío AUTOMÁTICO de la encuesta de satisfacción (toque 1) al contacto responsable cuando termina el servicio:
 *  - Capacitación Pagada: la sesión pasa a "Completada" (`Estatus_de_sesion__c`).
 *  - Implementación / Proyecto: la etapa pasa a "Implementación Finalizada" (`Etapa_del_Proyecto__c`).
 * Solo si la solución adquirida es de la familia Evou o Entorno+ (Evaluatest, Bundle, Exprésate24h, Etegrity y Suite Brivé se mandan a mano
 * desde el registro). La capacitación Continua no lleva encuesta.
 *
 * Además del contacto responsable, la encuesta le llega a cada correo de la "Lista de Asistentes" del registro (como asistente adicional).
 *
 * Reglas de seguridad:
 *  - Solo actúa en el CAMBIO a finalizada (no en registros que ya estaban terminados, ni al crear).
 *  - Una sola vez: si ya hay una encuesta del contacto responsable en ese registro, no manda otra.
 *  - Si la definición no tiene marcado "Envío automático" (`Encuesta_Definicion__mdt.Envio_Automatico__c`), no hace nada: es el interruptor.
 *  - En un sandbox solo manda a los dominios de prueba (`EncuestaRegistroController.DOMINIOS_PERMITIDOS`), para no escribirle a clientes reales.
 *  - Los toques 2 y 3 siguen siendo manuales (botón "Enviar toque" del registro).
 * El envío corre aparte (Queueable): un fallo nunca impide guardar el registro.
 */
public without sharing class EncuestaAutoEnvio {
    @TestVisible private static final String SESION_COMPLETADA = 'Completada';
    @TestVisible private static final String ETAPA_FINALIZADA = 'Implementación Finalizada';
    @TestVisible public static final String TIPO_SIN_ENCUESTA = 'Continua';
    /** Tope de asistentes por registro en un envío (cuidar los límites de Salesforce y no mandar de más por error). */
    /** Tope de correos adicionales (de la lista de asistentes) por registro. */
    @TestVisible private static final Integer MAX_ASISTENTES = 100;
    /** Cuántas encuestas se mandan en cada corrida (para no pasar los límites de Salesforce); si faltan más, se vuelve a poner en cola el mismo registro. */
    @TestVisible private static Integer MAX_POR_CORRIDA = 30;
    /** Lo deja encendido enviar() cuando quedaron correos sin mandar por el tope de la corrida. */
    @TestVisible private static Boolean quedanPorEnviar = false;

    /** Solo pruebas: null = lo real; true/false = simula un sandbox o una producción. */
    @TestVisible public static Boolean simularSandbox;
    /** Solo pruebas: simula la casilla "Envío automático" de la definición (los metadatos no se pueden cambiar desde una prueba). */
    @TestVisible public static Boolean simularAutomatico;

    /** Familia de soluciones que se manda sola: Evou y todo lo que empiece con "Entorno+" (el Bundle trae Evaluatest: manual). */
    @TestVisible
    public static Boolean esFamiliaAutomatica(String solucion) {
        return solucion != null && (solucion == 'Evou' || solucion.startsWith('Entorno+'));
    }

    /** Llamado desde los triggers (after update): pone en cola solo los registros que ACABAN de terminar. */
    public static void alActualizar(List<SObject> nuevos, Map<Id, SObject> anteriores) {
        List<Id> ids = new List<Id>();
        for (SObject n : nuevos) {
            SObject antes = anteriores.get(n.Id);
            if (antes != null && acabaDeTerminar(n) && !acabaDeTerminar(antes)) {
                ids.add(n.Id);
            }
        }
        if (!ids.isEmpty()) {
            System.enqueueJob(new Trabajo(ids));
        }
    }

    /** ¿Está terminado y es de los que se mandan solos? (sirve para el registro nuevo y el anterior: la diferencia es el "cambio"). */
    @TestVisible
    private static Boolean acabaDeTerminar(SObject r) {
        if (r.getSObjectType() == Capacitaci_n__c.SObjectType) {
            return (String) r.get('Estatus_de_sesion__c') == SESION_COMPLETADA && esFamiliaAutomatica((String) r.get('Soluci_n_Adquirida__c'));
        }
        return (String) r.get('Etapa_del_Proyecto__c') == ETAPA_FINALIZADA && esFamiliaAutomatica((String) r.get('Soluci_n_adquirida__c'));
    }

    public class Trabajo implements Queueable {
        private List<Id> ids;
        public Trabajo(List<Id> ids) {
            this.ids = ids;
        }
        public void execute(QueueableContext contexto) {
            List<Id> faltan = new List<Id>();
            for (Id id : ids) {
                try {
                    quedanPorEnviar = false;
                    enviar(id);
                    if (quedanPorEnviar) {
                        faltan.add(id);
                    }
                } catch (Exception e) {
                    System.debug(LoggingLevel.WARN, 'Envío automático de la encuesta falló en ' + id + ': ' + e.getMessage());
                }
            }
            // Quedaron asistentes sin encuesta por el tope de la corrida: el mismo trabajo sigue con los que faltan (ya no repite a los que la recibieron).
            if (!faltan.isEmpty() && !Test.isRunningTest()) {
                try {
                    System.enqueueJob(new Trabajo(faltan));
                } catch (Exception e) {
                    System.debug(LoggingLevel.WARN, 'No se pudo continuar el envío automático: ' + e.getMessage());
                }
            }
        }
    }

    /** Pruebas: fuerza la pausa (true) o la reanudación (false); null = lo que diga la etiqueta (en pruebas, sin pausa). */
    @TestVisible public static Boolean simularPausa;

    /** true = los envíos de encuestas de satisfacción están en pausa (etiqueta Encuesta_Envios_Pausados = "true"): no sale ninguna, ni sola ni a mano. */
    public static Boolean enviosPausados() {
        if (simularPausa != null) {
            return simularPausa;
        }
        return !Test.isRunningTest() && Label.Encuesta_Envios_Pausados.trim().toLowerCase() == 'true';
    }

    /** Manda (o descarta, con motivo) la encuesta de un registro. Devuelve null si se mandó, o el motivo por el que no. */
    @TestVisible
    private static String enviar(Id registroId) {
        quedanPorEnviar = false;
        String objeto = registroId.getSObjectType().getDescribe().getName();
        String consulta = objeto == 'Capacitaci_n__c'
            ? 'SELECT Id, RecordType.DeveloperName, Lista_de_Asistentes__c, Contacto__r.FirstName, Contacto__r.Email FROM Capacitaci_n__c WHERE Id = :id'
            : 'SELECT Id, Tipo_de_Ejecucion__c, Lista_de_Asistentes__c, Contacto__r.FirstName, Contacto__r.Email FROM Delivery_y_Desarrollo__c WHERE Id = :id';
        List<SObject> filas = Database.queryWithBinds(consulta, new Map<String, Object>{ 'id' => registroId }, AccessLevel.SYSTEM_MODE);
        if (filas.isEmpty()) {
            return 'No se encontró el registro.';
        }
        SObject r = filas[0];
        String definicion;
        String campoOrigen;
        if (objeto == 'Capacitaci_n__c') {
            if (r.getSObject('RecordType')?.get('DeveloperName') == TIPO_SIN_ENCUESTA) {
                return 'La capacitación Continua no lleva encuesta.';
            }
            definicion = 'Satisfacción Capacitación';
            campoOrigen = 'Capacitacion__c';
        } else {
            String tipo = (String) r.get('Tipo_de_Ejecucion__c');
            definicion = tipo == 'Proyecto' ? 'Satisfacción Proyecto' : (tipo == 'Implementación' ? 'Satisfacción Implementación' : null);
            campoOrigen = 'Implementacion__c';
            if (definicion == null) {
                return 'La implementación no tiene tipo de ejecución.';
            }
        }
        List<Encuesta_Definicion__mdt> defs = [SELECT Activa__c, Envio_Automatico__c FROM Encuesta_Definicion__mdt WHERE MasterLabel = :definicion LIMIT 1];
        if (defs.isEmpty() || defs[0].Activa__c != true || (simularAutomatico != null ? simularAutomatico != true : defs[0].Envio_Automatico__c != true)) {
            return 'El envío automático está apagado para ' + definicion + '.';
        }
        if (enviosPausados()) {
            return 'Los envíos de encuestas están en pausa.';
        }
        if (EncuestaSatisfaccion.calificacionCapturadaAMano(registroId)) {
            return 'El registro ya tiene la calificación capturada a mano: no se envía encuesta.';
        }
        // La encuesta va al "Contacto" del registro (que también da el dominio de la cuenta).
        SObject contacto = r.getSObject('Contacto__r');
        String correoResponsable = ((String) contacto?.get('Email'))?.trim().toLowerCase();
        Boolean esSandbox = simularSandbox != null ? simularSandbox : [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;

        // Lo que ya se mandó en este registro (para no repetir a nadie)
        Boolean yaSeMandoAlResponsable = false;
        Set<String> yaRecibieron = new Set<String>();
        for (Encuesta__c previa : (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Es_Adicional__c, Correo_Destinatario__c FROM Encuesta__c WHERE ' + campoOrigen + ' = :id AND Definicion__c = :definicion',
            new Map<String, Object>{ 'id' => registroId, 'definicion' => definicion }, AccessLevel.SYSTEM_MODE
        )) {
            if (previa.Es_Adicional__c == true) {
                if (String.isNotBlank(previa.Correo_Destinatario__c)) {
                    yaRecibieron.add(previa.Correo_Destinatario__c.trim().toLowerCase());
                }
            } else {
                yaSeMandoAlResponsable = true;
            }
        }

        List<String> correos = new List<String>();
        List<Boolean> sonAdicionales = new List<Boolean>();
        if (String.isNotBlank(correoResponsable) && !yaSeMandoAlResponsable && permitido(correoResponsable, esSandbox)) {
            correos.add(correoResponsable);
            sonAdicionales.add(false);
        }
        Set<String> excluir = new Set<String>(yaRecibieron);
        if (String.isNotBlank(correoResponsable)) {
            excluir.add(correoResponsable);
        }
        Integer asistentes = 0;
        // Solo los correos del dominio de la cuenta (el del contacto comercial); los demás se descartan y no reciben encuesta.
        EncuestaAsistentes.Resultado lista = EncuestaAsistentes.clasificar(
            (String) r.get('Lista_de_Asistentes__c'), excluir, (String) r.getSObject('Contacto__r')?.get('Email')
        );
        if (!lista.descartados.isEmpty()) {
            System.debug(LoggingLevel.INFO, lista.descartados.size() + ' correo(s) de la lista descartados por no ser del dominio de la cuenta (' + lista.dominio + ')');
        }
        for (String asistente : lista.aceptados) {
            if (!permitido(asistente, esSandbox)) {
                continue;
            }
            if (yaRecibieron.size() + asistentes >= MAX_ASISTENTES) {
                break;
            }
            if (correos.size() >= MAX_POR_CORRIDA) {
                quedanPorEnviar = true;
                break;
            }
            correos.add(asistente);
            sonAdicionales.add(true);
            asistentes++;
        }
        if (correos.isEmpty()) {
            return 'No hay a quién mandársela: el contacto responsable no tiene correo (o ya la recibió) y la lista de asistentes no trae correos nuevos.';
        }

        Id remitente = EncuestaCorreo.remitenteId();
        List<Messaging.SingleEmailMessage> mensajes = new List<Messaging.SingleEmailMessage>();
        List<Encuesta__c> creadas = new List<Encuesta__c>();
        for (Integer i = 0; i < correos.size(); i++) {
            Encuesta__c e = EncuestaService.crearParaPersona(registroId, definicion, correos[i], sonAdicionales[i], 1);
            String nombre = sonAdicionales[i] ? null : (String) contacto?.get('FirstName');
            mensajes.add(EncuestaCorreo.armar(nombre, correos[i], definicion, e.Fecha_Expiracion__c, EncuestaService.urlEncuesta(e.Token__c), 1, remitente));
            creadas.add(e);
        }
        List<String> fallas = EncuestaCorreo.mandar(mensajes);
        List<Encuesta__c> enviadas = new List<Encuesta__c>();
        String primeraFalla = null;
        for (Integer i = 0; i < fallas.size(); i++) {
            if (fallas[i] == null) {
                enviadas.add(new Encuesta__c(
                    Id = creadas[i].Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now(), Numero_Toque__c = 1, Correo_Destinatario__c = correos[i]
                ));
            } else {
                primeraFalla = primeraFalla == null ? fallas[i] : primeraFalla;
                System.debug(LoggingLevel.WARN, 'No se pudo mandar la encuesta automática de ' + registroId + ' a ' + correos[i] + ': ' + fallas[i]);
            }
        }
        if (!enviadas.isEmpty()) {
            Database.update(enviadas, AccessLevel.SYSTEM_MODE);
        }
        return primeraFalla;
    }

    /** En un sandbox solo se manda a los dominios de prueba; en producción, a cualquiera. */
    public static Boolean permitido(String correo, Boolean esSandbox) {
        return !esSandbox || EncuestaRegistroController.DOMINIOS_PERMITIDOS.contains(correo.substringAfter('@'));
    }
}