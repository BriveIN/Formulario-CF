/**
 * Datos para el dashboard de análisis de encuestas (solo usuarios internos).
 * Devuelve una lista plana (una fila por Encuesta__c) y el cálculo de métricas se hace en el LWC.
 * Corre en USER_MODE: respeta permisos de campo y sharing de quien lo usa.
 * Modelo y campos: docs/CAMPOS_Y_DATOS.md
 */
public with sharing class EncuestaDashboardController {

    private static final Integer MAX_REGISTROS = 5000;
    private static final Set<String> ETAPAS = new Set<String>{ 'Mes 3', 'Mes 6', 'Mes 9' };
    private static final String NIVEL_BAJO = 'Baja';

    public class TemaElegido {
        @AuraEnabled public String aspecto;
        @AuraEnabled public String tema;
    }

    public class Registro {
        @AuraEnabled public Id id;
        @AuraEnabled public String nombre;
        @AuraEnabled public String definicion;
        @AuraEnabled public String etapa; // Mes 3 | Mes 6 | Mes 9 | Express
        @AuraEnabled public String area;
        @AuraEnabled public String cuenta;
        @AuraEnabled public String contacto;
        /** Registro del que sale la encuesta (programa, capacitación o implementación); sirve para agrupar a quienes comparten registro. */
        @AuraEnabled public Id origenId;
        /** Tipo del registro de origen (API name): Programa_de_Acompa_amiento__c, Capacitaci_n__c o Delivery_y_Desarrollo__c. */
        @AuraEnabled public String origenObjeto;
        /** Nombre del registro de origen (p. ej. de la capacitación). */
        @AuraEnabled public String referencia;
        @AuraEnabled public Integer toque;
        @AuraEnabled public Boolean adicional = false;
        /** Correo al que se mandó (o, si no consta, el del contacto). */
        @AuraEnabled public String correo;
        @AuraEnabled public String solucion;
        @AuraEnabled public String especialista;
        @AuraEnabled public String estatus; // estatus efectivo (incluye Vencida)
        @AuraEnabled public Date fecha;
        @AuraEnabled public Decimal puntaje;
        @AuraEnabled public Decimal diasParaContestar;
        @AuraEnabled public Decimal sesion;
        @AuraEnabled public Decimal ejecutivo;
        @AuraEnabled public String objetivo;
        @AuraEnabled public List<String> necesidades = new List<String>(); // Mes 6
        @AuraEnabled public List<String> proximosPasos = new List<String>(); // Mes 9
        @AuraEnabled public List<String> aspectos = new List<String>();
        @AuraEnabled public List<TemaElegido> temas = new List<TemaElegido>();
        @AuraEnabled public String comentario;
        @AuraEnabled public Boolean requiereSeguimiento = false;
    }

    public class RespuestaDetalle {
        @AuraEnabled public String clave;
        @AuraEnabled public String pregunta;
        @AuraEnabled public Decimal valorNumerico;
        @AuraEnabled public String valorTexto;
        @AuraEnabled public String frases;
        @AuraEnabled public String comentario;
        @AuraEnabled public String grupo;
        @AuraEnabled public String opcion;
    }

    public class Detalle {
        @AuraEnabled public Registro registro;
        @AuraEnabled public List<RespuestaDetalle> respuestas = new List<RespuestaDetalle>();
    }

    /** Encuestas creadas entre `desde` y `hasta` (ambas inclusivas). */
    @AuraEnabled(cacheable=true)
    public static List<Registro> getRegistros(Date desde, Date hasta) {
        if (desde == null || hasta == null || desde > hasta) {
            throw new AuraHandledException('El rango de fechas no es válido.');
        }
        Datetime desdeDt = Datetime.newInstance(desde, Time.newInstance(0, 0, 0, 0));
        Datetime hastaDt = Datetime.newInstance(hasta.addDays(1), Time.newInstance(0, 0, 0, 0));
        List<Registro> salida = new List<Registro>();
        try {
            for (Encuesta__c e : [
                SELECT Id, Name, Definicion__c, Area_Proceso__c, Cuenta__r.Name, Contacto_Nombre__c, Nombre_Respondiente__c,
                       Especialista__c, Solucion__c, Puntaje__c, Nivel_Satisfaccion__c, Estatus__c, Estatus_Efectivo__c,
                       Fecha_Envio__c, Fecha_Respuesta__c, CreatedDate, Dias_Para_Contestar__c,
                       Programa__c, Capacitacion__c, Implementacion__c, Origen_Objeto__c, Referencia__c, Numero_Toque__c, Es_Adicional__c, Correo_Destinatario__c, Contacto_Correo__c,
                       (SELECT Clave_Pregunta__c, Valor_Numerico__c, Opcion__c, Grupo__c, Comentario__c FROM Respuestas__r)
                FROM Encuesta__c
                WHERE CreatedDate >= :desdeDt AND CreatedDate < :hastaDt
                WITH USER_MODE
                ORDER BY CreatedDate DESC
                LIMIT :MAX_REGISTROS
            ]) {
                salida.add(aRegistro(e));
            }
        } catch (Exception ex) {
            throw new AuraHandledException('No se pudieron leer las encuestas: ' + ex.getMessage());
        }
        return salida;
    }

    /** Todas las respuestas de una encuesta, para el panel del explorador. */
    @AuraEnabled
    public static Detalle getDetalle(Id encuestaId) {
        if (encuestaId == null) {
            throw new AuraHandledException('Falta la encuesta.');
        }
        List<Encuesta__c> filas;
        try {
            filas = [
                SELECT Id, Name, Definicion__c, Area_Proceso__c, Cuenta__r.Name, Contacto_Nombre__c, Nombre_Respondiente__c,
                       Especialista__c, Solucion__c, Puntaje__c, Nivel_Satisfaccion__c, Estatus__c, Estatus_Efectivo__c,
                       Fecha_Envio__c, Fecha_Respuesta__c, CreatedDate, Dias_Para_Contestar__c,
                       Programa__c, Capacitacion__c, Implementacion__c, Origen_Objeto__c, Referencia__c, Numero_Toque__c, Es_Adicional__c, Correo_Destinatario__c, Contacto_Correo__c,
                       (SELECT Clave_Pregunta__c, Pregunta__c, Valor_Numerico__c, Valor_Texto__c, Frases__c, Comentario__c, Grupo__c, Opcion__c
                        FROM Respuestas__r ORDER BY CreatedDate, Id)
                FROM Encuesta__c
                WHERE Id = :encuestaId
                WITH USER_MODE
            ];
        } catch (Exception ex) {
            throw new AuraHandledException('No se pudo leer la encuesta: ' + ex.getMessage());
        }
        if (filas.isEmpty()) {
            throw new AuraHandledException('No se encontró la encuesta o no tienes acceso.');
        }
        Detalle d = new Detalle();
        d.registro = aRegistro(filas[0]);
        for (Respuesta_Encuesta__c r : filas[0].Respuestas__r) {
            RespuestaDetalle x = new RespuestaDetalle();
            x.clave = r.Clave_Pregunta__c;
            x.pregunta = r.Pregunta__c;
            x.valorNumerico = r.Valor_Numerico__c;
            x.valorTexto = r.Valor_Texto__c;
            x.frases = r.Frases__c;
            x.comentario = r.Comentario__c;
            x.grupo = r.Grupo__c;
            x.opcion = r.Opcion__c;
            d.respuestas.add(x);
        }
        return d;
    }

    @TestVisible
    private static Registro aRegistro(Encuesta__c e) {
        Registro r = new Registro();
        r.id = e.Id;
        r.nombre = e.Name;
        r.definicion = e.Definicion__c;
        r.etapa = ETAPAS.contains(e.Definicion__c) ? e.Definicion__c : 'Express';
        r.area = e.Area_Proceso__c;
        r.cuenta = e.Cuenta__r?.Name;
        r.contacto = String.isNotBlank(e.Contacto_Nombre__c) ? e.Contacto_Nombre__c : e.Nombre_Respondiente__c;
        r.solucion = e.Solucion__c;
        r.origenId = e.Programa__c != null ? e.Programa__c : (e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c);
        r.origenObjeto = e.Origen_Objeto__c;
        r.referencia = e.Referencia__c;
        r.toque = e.Numero_Toque__c == null ? null : e.Numero_Toque__c.intValue();
        r.adicional = e.Es_Adicional__c == true;
        r.correo = String.isNotBlank(e.Correo_Destinatario__c) ? e.Correo_Destinatario__c : e.Contacto_Correo__c;
        r.especialista = e.Especialista__c;
        r.estatus = String.isNotBlank(e.Estatus_Efectivo__c) ? e.Estatus_Efectivo__c : e.Estatus__c;
        Datetime ref = e.Estatus__c == 'Contestada' && e.Fecha_Respuesta__c != null ? e.Fecha_Respuesta__c
            : (e.Fecha_Envio__c != null ? e.Fecha_Envio__c : e.CreatedDate);
        r.fecha = ref.date();
        r.puntaje = e.Puntaje__c;
        r.diasParaContestar = e.Dias_Para_Contestar__c;

        for (Respuesta_Encuesta__c x : e.Respuestas__r) {
            String clave = x.Clave_Pregunta__c;
            if (clave == 'sesion') {
                r.sesion = x.Valor_Numerico__c;
            } else if (clave == 'ejecutivo') {
                r.ejecutivo = x.Valor_Numerico__c;
            } else if (clave == 'objetivos') {
                r.objetivo = x.Opcion__c;
            } else if (clave == 'necesidades_opcion') {
                if (String.isNotBlank(x.Opcion__c)) {
                    r.necesidades.add(x.Opcion__c);
                }
            } else if (clave == 'siguiente_opcion') {
                if (String.isNotBlank(x.Opcion__c)) {
                    r.proximosPasos.add(x.Opcion__c);
                }
            } else if (clave == 'detalles_aspecto') {
                if (String.isNotBlank(x.Opcion__c)) {
                    r.aspectos.add(x.Opcion__c);
                }
            } else if (clave == 'detalles_tema') {
                TemaElegido t = new TemaElegido();
                t.aspecto = x.Grupo__c;
                t.tema = x.Opcion__c;
                r.temas.add(t);
            }
            if (r.comentario == null && String.isNotBlank(x.Comentario__c)) {
                r.comentario = x.Comentario__c;
            }
        }

        Boolean contestada = e.Estatus__c == 'Contestada';
        // Un solo criterio para las dos áreas: la zona baja de la escala de 1 a 10 (Nivel_Satisfaccion__c = 'Baja', menos de 6).
        r.requiereSeguimiento = contestada && e.Nivel_Satisfaccion__c == NIVEL_BAJO;
        return r;
    }
}