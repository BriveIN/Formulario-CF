/**
 * @description Datos del panel interno de encuestas (LWC `encuestaCePanel`): resumen por tipo, listado filtrable y
 * respuestas de una encuesta.
 *
 * Diferencias con `EncuestaCEController` (el del cliente):
 *  - Es `with sharing` y consulta en USER_MODE: lo usan personas con sesión (consultores, líderes, BI) que ya tienen el
 *    permission set `Encuesta_CE_Interno`; solo ven lo que su acceso permite.
 *  - NUNCA devuelve `Token__c`: es el secreto del enlace del cliente y quien lo conozca podría contestar por él.
 *  - Lee las preguntas del custom metadata en SYSTEM_MODE: es configuración, no datos del cliente.
 *
 * Indicador de satisfacción de una encuesta contestada (escala 1-10 o 0-10, no hay NPS):
 *  - Capacitación Entorno+: promedio de información, recursos visuales y claridad.
 *  - Evaluatest IA: promedio de contenido y desempeño del especialista.
 *  - Proyecto: la satisfacción general.
 */
public with sharing class EncuestaCEPanelController {
    private static final Integer LIMITE_DEFAULT = 200;
    private static final Integer LIMITE_MAXIMO = 500;
    private static final List<String> TIPOS = new List<String>{
        EncuestaCEService.TIPO_ENTORNO, EncuestaCEService.TIPO_EVALUATEST, EncuestaCEService.TIPO_PROYECTO
    };

    public class ResumenTipo {
        @AuraEnabled public String tipo;
        /** Todas las encuestas del tipo, sin contar las reemplazadas (esas ya no cuentan). */
        @AuraEnabled public Integer total = 0;
        @AuraEnabled public Integer pendientes = 0;
        /** Enviadas, aún sin contestar y todavía dentro de los 3 días hábiles. */
        @AuraEnabled public Integer enEspera = 0;
        /** Pasaron 3 días hábiles sin contestar: hay que darles seguimiento. */
        @AuraEnabled public Integer sinRespuesta = 0;
        @AuraEnabled public Integer contestadas = 0;
        @AuraEnabled public Integer expiradas = 0;
        /** Completadas / (completadas + en espera + sin respuesta + caducadas), en %. Null si todavía no se manda ninguna. */
        @AuraEnabled public Decimal tasaRespuesta;
        /** Promedio del indicador de satisfacción de las contestadas. Null si no hay. */
        @AuraEnabled public Decimal satisfaccion;
    }

    public class Fila {
        @AuraEnabled public Id id;
        @AuraEnabled public String folio;
        @AuraEnabled public String tipo;
        @AuraEnabled public String estatus;
        @AuraEnabled public String empresa;
        @AuraEnabled public String nombre;
        @AuraEnabled public String cargo;
        @AuraEnabled public String correo;
        @AuraEnabled public Datetime fechaEnvio;
        @AuraEnabled public Datetime fechaRespuesta;
        @AuraEnabled public Decimal satisfaccion;
    }

    public class Respuesta {
        @AuraEnabled public String texto;
        @AuraEnabled public String valor;
        @AuraEnabled public String tipoRespuesta;
        @AuraEnabled public Integer escalaMax;
    }

    /**
     * @description Conteos por estatus y promedio de satisfacción de cada tipo.
     * @return Un resumen por cada tipo, siempre en el mismo orden (aunque no tenga encuestas).
     */
    @AuraEnabled
    public static List<ResumenTipo> obtenerResumen() {
        Map<String, ResumenTipo> porTipo = new Map<String, ResumenTipo>();
        for (String tipo : TIPOS) {
            ResumenTipo r = new ResumenTipo();
            r.tipo = tipo;
            porTipo.put(tipo, r);
        }

        for (AggregateResult a : [
            SELECT Tipo__c t, Estatus__c e, COUNT(Id) n FROM Encuesta_CE__c WITH USER_MODE GROUP BY Tipo__c, Estatus__c
        ]) {
            ResumenTipo r = porTipo.get((String) a.get('t'));
            if (r == null) {
                continue;
            }
            Integer n = (Integer) a.get('n');
            String estatus = (String) a.get('e');
            if (estatus == EncuestaCEService.ESTATUS_REEMPLAZADA) {
                continue;
            }
            r.total += n;
            if (estatus == EncuestaCEService.ESTATUS_PENDIENTE) {
                r.pendientes += n;
            } else if (estatus == EncuestaCEService.ESTATUS_ENVIADA) {
                r.enEspera += n;
            } else if (estatus == EncuestaCEService.ESTATUS_SIN_RESPUESTA) {
                r.sinRespuesta += n;
            } else if (estatus == EncuestaCEService.ESTATUS_CONTESTADA) {
                r.contestadas += n;
            } else if (estatus == EncuestaCEService.ESTATUS_EXPIRADA) {
                r.expiradas += n;
            }
        }
        for (ResumenTipo r : porTipo.values()) {
            Integer enviadas = r.enEspera + r.sinRespuesta + r.contestadas + r.expiradas;
            r.tasaRespuesta = enviadas == 0 ? null : redondear(100.0 * r.contestadas / enviadas);
        }

        for (AggregateResult a : [
            SELECT Tipo__c t, AVG(Info_Suficiente__c) a1, AVG(Recursos_Visuales__c) a2, AVG(Claridad_Explicacion__c) a3,
                   AVG(Calificacion_Contenido__c) b1, AVG(Desempeno_Especialista__c) b2, AVG(Satisfaccion_General__c) c1
            FROM Encuesta_CE__c WHERE Estatus__c = :EncuestaCEService.ESTATUS_CONTESTADA WITH USER_MODE GROUP BY Tipo__c
        ]) {
            ResumenTipo r = porTipo.get((String) a.get('t'));
            if (r == null) {
                continue;
            }
            if (r.tipo == EncuestaCEService.TIPO_ENTORNO) {
                r.satisfaccion = promedio(new List<Object>{ a.get('a1'), a.get('a2'), a.get('a3') });
            } else if (r.tipo == EncuestaCEService.TIPO_EVALUATEST) {
                r.satisfaccion = promedio(new List<Object>{ a.get('b1'), a.get('b2') });
            } else {
                r.satisfaccion = promedio(new List<Object>{ a.get('c1') });
            }
        }
        return orden(porTipo);
    }

    /**
     * @description Encuestas más recientes, con filtros opcionales. Nunca incluye el token.
     * @param tipo Tipo de encuesta o vacío para todos.
     * @param estatus Estatus o vacío para todos.
     * @param texto Busca en empresa, nombre y correo (contiene).
     * @param limite Máximo de filas (por defecto 200, tope 500).
     * @return Filas de la más nueva a la más vieja.
     */
    @AuraEnabled
    public static List<Fila> listar(String tipo, String estatus, String texto, Integer limite) {
        List<String> condiciones = new List<String>();
        Map<String, Object> binds = new Map<String, Object>();
        if (String.isNotBlank(tipo)) {
            condiciones.add('Tipo__c = :tipo');
            binds.put('tipo', tipo);
        }
        if (String.isNotBlank(estatus)) {
            condiciones.add('Estatus__c = :estatus');
            binds.put('estatus', estatus);
        }
        if (String.isNotBlank(texto)) {
            condiciones.add('(Empresa__c LIKE :texto OR Nombre_Completo__c LIKE :texto OR Correo__c LIKE :texto)');
            binds.put('texto', '%' + texto.trim() + '%');
        }
        Integer tope = Math.min(limite == null || limite < 1 ? LIMITE_DEFAULT : limite, LIMITE_MAXIMO);
        binds.put('tope', tope);

        String soql = 'SELECT Id, Name, Tipo__c, Estatus__c, Empresa__c, Nombre_Completo__c, Cargo__c, Correo__c, ' +
            'Fecha_Envio__c, Fecha_Respuesta__c, Info_Suficiente__c, Recursos_Visuales__c, Claridad_Explicacion__c, ' +
            'Calificacion_Contenido__c, Desempeno_Especialista__c, Satisfaccion_General__c FROM Encuesta_CE__c' +
            (condiciones.isEmpty() ? '' : ' WHERE ' + String.join(condiciones, ' AND ')) +
            ' ORDER BY CreatedDate DESC LIMIT :tope';

        List<Fila> filas = new List<Fila>();
        for (Encuesta_CE__c e : (List<Encuesta_CE__c>) Database.queryWithBinds(soql, binds, AccessLevel.USER_MODE)) {
            Fila f = new Fila();
            f.id = e.Id;
            f.folio = e.Name;
            f.tipo = e.Tipo__c;
            f.estatus = e.Estatus__c;
            f.empresa = e.Empresa__c;
            f.nombre = e.Nombre_Completo__c;
            f.cargo = e.Cargo__c;
            f.correo = e.Correo__c;
            f.fechaEnvio = e.Fecha_Envio__c;
            f.fechaRespuesta = e.Fecha_Respuesta__c;
            f.satisfaccion = e.Estatus__c == EncuestaCEService.ESTATUS_CONTESTADA ? indicador(e) : null;
            filas.add(f);
        }
        return filas;
    }

    /**
     * @description Preguntas y respuestas de una encuesta, en el orden y con el texto que vio el cliente.
     * @param encuestaId Id de `Encuesta_CE__c`.
     * @return Una entrada por pregunta activa del tipo (la respuesta va vacía si no se contestó).
     */
    @AuraEnabled
    public static List<Respuesta> detalle(Id encuestaId) {
        List<Encuesta_CE__c> base = [SELECT Id, Tipo__c FROM Encuesta_CE__c WHERE Id = :encuestaId WITH USER_MODE LIMIT 1];
        if (base.isEmpty()) {
            return new List<Respuesta>();
        }
        List<Pregunta_Encuesta_CE__mdt> preguntas = (List<Pregunta_Encuesta_CE__mdt>) Database.queryWithBinds(
            'SELECT DeveloperName, Orden__c, Texto__c, Tipo_Respuesta__c, Campo_Destino__c, Escala_Max__c ' +
            'FROM Pregunta_Encuesta_CE__mdt WHERE Activa__c = true AND Tipo_Encuesta__c = :tipo ORDER BY Orden__c ASC',
            new Map<String, Object>{ 'tipo' => base[0].Tipo__c }, AccessLevel.SYSTEM_MODE
        );
        Set<String> campos = new Set<String>();
        for (Pregunta_Encuesta_CE__mdt p : preguntas) {
            campos.add(p.Campo_Destino__c);
        }
        campos.remove('Token__c'); // el secreto del enlace nunca sale de aquí, aunque alguien lo configure como pregunta
        if (campos.isEmpty()) {
            return new List<Respuesta>();
        }
        SObject registro = Database.queryWithBinds(
            'SELECT ' + String.join(new List<String>(campos), ', ') + ' FROM Encuesta_CE__c WHERE Id = :id LIMIT 1',
            new Map<String, Object>{ 'id' => encuestaId }, AccessLevel.USER_MODE
        )[0];

        List<Respuesta> respuestas = new List<Respuesta>();
        for (Pregunta_Encuesta_CE__mdt p : preguntas) {
            if (!campos.contains(p.Campo_Destino__c)) {
                continue;
            }
            Respuesta r = new Respuesta();
            r.texto = p.Texto__c;
            r.tipoRespuesta = p.Tipo_Respuesta__c;
            r.escalaMax = p.Escala_Max__c?.intValue();
            Object valor = registro.get(p.Campo_Destino__c);
            r.valor = valor == null ? null : String.valueOf(valor).replace(';', ', ');
            respuestas.add(r);
        }
        return respuestas;
    }

    // ------------------------------------------------------------------ Internos

    private static List<ResumenTipo> orden(Map<String, ResumenTipo> porTipo) {
        List<ResumenTipo> lista = new List<ResumenTipo>();
        for (String tipo : TIPOS) {
            lista.add(porTipo.get(tipo));
        }
        return lista;
    }

    /** Indicador de satisfacción de una encuesta contestada (ver la descripción de la clase). */
    @TestVisible
    private static Decimal indicador(Encuesta_CE__c e) {
        if (e.Tipo__c == EncuestaCEService.TIPO_ENTORNO) {
            return promedio(new List<Object>{ e.Info_Suficiente__c, e.Recursos_Visuales__c, e.Claridad_Explicacion__c });
        }
        if (e.Tipo__c == EncuestaCEService.TIPO_EVALUATEST) {
            return promedio(new List<Object>{ e.Calificacion_Contenido__c, e.Desempeno_Especialista__c });
        }
        return promedio(new List<Object>{ e.Satisfaccion_General__c });
    }

    /** Promedio de los valores que no son nulos, a un decimal; null si no hay ninguno. El cero cuenta como valor. */
    @TestVisible
    private static Decimal promedio(List<Object> valores) {
        Decimal suma = 0;
        Integer n = 0;
        for (Object v : valores) {
            if (v != null) {
                suma += Decimal.valueOf(String.valueOf(v)); // AVG puede llegar como Decimal o Double
                n++;
            }
        }
        return n == 0 ? null : redondear(suma / n);
    }

    private static Decimal redondear(Decimal valor) {
        return valor.setScale(1, RoundingMode.HALF_UP);
    }
}
