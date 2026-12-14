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
        @AuraEnabled public String etapa; // Mes 3 | Mes 6 | Mes 9 | Satisfacción (capacitación, implementación y proyecto)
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
        /** Consultores asociados del registro (campo "Consultor Asociado", selección múltiple): comparten la calificación con el responsable. */
        @AuraEnabled public List<String> asociados = new List<String>();
        @AuraEnabled public String estatus; // estatus efectivo (incluye Vencida)
        @AuraEnabled public Date fecha;
        @AuraEnabled public Decimal puntaje;
        @AuraEnabled public Decimal diasParaContestar;
        @AuraEnabled public Decimal sesion;
        @AuraEnabled public Decimal ejecutivo;
        /** Comentario y motivos que el cliente dio sobre su ejecutivo (Mes 3/6/9). */
        @AuraEnabled public String ejecutivoComentario;
        @AuraEnabled public List<String> ejecutivoFrases = new List<String>();
        @AuraEnabled public String objetivo;
        @AuraEnabled public List<String> necesidades = new List<String>(); // Mes 6
        @AuraEnabled public List<String> proximosPasos = new List<String>(); // Mes 9
        @AuraEnabled public List<String> aspectos = new List<String>();
        @AuraEnabled public List<TemaElegido> temas = new List<TemaElegido>();
        @AuraEnabled public String comentario;
        @AuraEnabled public Boolean requiereSeguimiento = false;
        /** Cuándo se mandó y cuándo caduca: de ahí salen "sin respuesta" y la caducidad en el explorador. */
        @AuraEnabled public Datetime fechaEnvio;
        @AuraEnabled public Datetime fechaExpiracion;
        /** Siguiente toque que le tocaría a esta persona si no contesta, y desde cuándo (solo en su encuesta más reciente sin contestar). */
        @AuraEnabled public Integer proximoToque;
        @AuraEnabled public Datetime proximoToqueDesde;
        /** true = ya no habrá más toques (los 3 enviados o la encuesta caducó): lo que queda es la caducidad. */
        @AuraEnabled public Boolean sinMasToques = false;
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
        List<Encuesta__c> leidas = new List<Encuesta__c>();
        try {
            for (Encuesta__c e : [
                SELECT Id, Name, Definicion__c, Area_Proceso__c, Cuenta__r.Name, Contacto_Nombre__c, Nombre_Respondiente__c,
                       Especialista__c, Solucion__c, Puntaje__c, Nivel_Satisfaccion__c, Estatus__c, Estatus_Efectivo__c,
                       Fecha_Envio__c, Fecha_Respuesta__c, Fecha_Expiracion__c, CreatedDate, Dias_Para_Contestar__c,
                       Programa__c, Capacitacion__c, Implementacion__c, Origen_Objeto__c, Referencia__c, Numero_Toque__c, Es_Adicional__c, Correo_Destinatario__c, Contacto_Correo__c,
                       (SELECT Clave_Pregunta__c, Valor_Numerico__c, Opcion__c, Grupo__c, Comentario__c, Frases__c FROM Respuestas__r)
                FROM Encuesta__c
                WHERE CreatedDate >= :desdeDt AND CreatedDate < :hastaDt
                WITH USER_MODE
                ORDER BY CreatedDate DESC
                LIMIT :MAX_REGISTROS
            ]) {
                salida.add(aRegistro(e));
                leidas.add(e);
            }
        } catch (Exception ex) {
            throw new AuraHandledException('No se pudieron leer las encuestas: ' + ex.getMessage());
        }
        refrescarReferencias(salida);
        agregarAsociados(salida);
        agregarProximoToque(leidas, salida);
        return salida;
    }

    /** A la encuesta más reciente sin contestar de cada persona (por registro y encuesta) le pone qué toque sigue y desde cuándo. */
    private static void agregarProximoToque(List<Encuesta__c> leidas, List<Registro> salida) {
        Map<String, List<Encuesta__c>> grupos = new Map<String, List<Encuesta__c>>();
        for (Encuesta__c e : leidas) {
            String llave = e.Programa__c + '|' + e.Capacitacion__c + '|' + e.Implementacion__c + '|' + e.Definicion__c + '|' + EncuestaToques.llavePersona(e);
            if (!grupos.containsKey(llave)) {
                grupos.put(llave, new List<Encuesta__c>());
            }
            grupos.get(llave).add(e);
        }
        Datetime ahora = Datetime.now();
        Map<String, Id> masReciente = new Map<String, Id>();
        Map<String, Datetime> fechaMasReciente = new Map<String, Datetime>();
        for (String llave : grupos.keySet()) {
            for (Encuesta__c e : grupos.get(llave)) {
                if (e.Fecha_Envio__c != null && (!fechaMasReciente.containsKey(llave) || e.Fecha_Envio__c > fechaMasReciente.get(llave))) {
                    fechaMasReciente.put(llave, e.Fecha_Envio__c);
                    masReciente.put(llave, e.Id);
                }
            }
        }
        for (Integer i = 0; i < leidas.size(); i++) {
            Encuesta__c e = leidas[i];
            if (e.Area_Proceso__c != 'Centro de Especialidad' || e.Estatus__c == 'Contestada' || e.Estatus__c == 'Reemplazada' || e.Fecha_Envio__c == null) {
                continue;
            }
            String llave = e.Programa__c + '|' + e.Capacitacion__c + '|' + e.Implementacion__c + '|' + e.Definicion__c + '|' + EncuestaToques.llavePersona(e);
            if (masReciente.get(llave) != e.Id) {
                continue;
            }
            EncuestaToques.Decision d = EncuestaToques.decidir(grupos.get(llave), ahora);
            if (d.termino == true) {
                salida[i].sinMasToques = true;
            } else if (d.desde != null) {
                salida[i].proximoToque = d.toque;
                salida[i].proximoToqueDesde = d.desde;
            }
        }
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
                       Fecha_Envio__c, Fecha_Respuesta__c, Fecha_Expiracion__c, CreatedDate, Dias_Para_Contestar__c,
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
        refrescarReferencias(new List<Registro>{ d.registro });
        agregarAsociados(new List<Registro>{ d.registro });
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

    /** El nombre del servicio que se muestra es el vigente del registro (no la copia guardada al crear la encuesta, que podía ser solo el Id). */
    private static void refrescarReferencias(List<Registro> registros) {
        Set<Id> origenes = new Set<Id>();
        for (Registro r : registros) {
            if (r.origenId != null && r.origenObjeto != 'Programa_de_Acompa_amiento__c') {
                origenes.add(r.origenId);
            }
        }
        Map<Id, String> nombres = EncuestaService.nombresDe(origenes);
        for (Registro r : registros) {
            if (nombres.containsKey(r.origenId)) {
                r.referencia = nombres.get(r.origenId);
            }
        }
    }

    /**
     * Pone en cada encuesta del Centro de Especialidad los CONSULTORES ASOCIADOS de su registro (campo "Consultor Asociado", selección
     * múltiple, el mismo en Capacitación y en Implementación/Proyecto). Se lee en modo sistema: solo son nombres y no debe romper el
     * dashboard a quien no ve ese campo. "N/A" no cuenta.
     */
    private static void agregarAsociados(List<Registro> registros) {
        Set<Id> caps = new Set<Id>();
        Set<Id> imps = new Set<Id>();
        for (Registro r : registros) {
            if (r.origenId == null) {
                continue;
            }
            if (r.origenObjeto == 'Capacitaci_n__c') {
                caps.add(r.origenId);
            } else if (r.origenObjeto == 'Delivery_y_Desarrollo__c') {
                imps.add(r.origenId);
            }
        }
        Map<Id, String> valores = new Map<Id, String>();
        if (!caps.isEmpty()) {
            for (SObject c : Database.queryWithBinds('SELECT Id, Consultor_Asociado__c FROM Capacitaci_n__c WHERE Id IN :caps', new Map<String, Object>{ 'caps' => caps }, AccessLevel.SYSTEM_MODE)) {
                valores.put((Id) c.get('Id'), (String) c.get('Consultor_Asociado__c'));
            }
        }
        if (!imps.isEmpty()) {
            for (SObject d : Database.queryWithBinds('SELECT Id, Consultor_Asociado__c FROM Delivery_y_Desarrollo__c WHERE Id IN :imps', new Map<String, Object>{ 'imps' => imps }, AccessLevel.SYSTEM_MODE)) {
                valores.put((Id) d.get('Id'), (String) d.get('Consultor_Asociado__c'));
            }
        }
        for (Registro r : registros) {
            String valor = valores.get(r.origenId);
            if (String.isBlank(valor)) {
                continue;
            }
            for (String nombre : valor.split(';')) {
                String limpio = nombre.trim();
                if (String.isNotBlank(limpio) && limpio != 'N/A' && limpio != r.especialista && !r.asociados.contains(limpio)) {
                    r.asociados.add(limpio);
                }
            }
        }
    }

    @TestVisible
    private static Registro aRegistro(Encuesta__c e) {
        Registro r = new Registro();
        r.id = e.Id;
        r.nombre = e.Name;
        r.definicion = e.Definicion__c;
        r.etapa = ETAPAS.contains(e.Definicion__c) ? e.Definicion__c : 'Satisfacción';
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
        r.fechaEnvio = e.Fecha_Envio__c;
        r.fechaExpiracion = e.Fecha_Expiracion__c;

        for (Respuesta_Encuesta__c x : e.Respuestas__r) {
            String clave = x.Clave_Pregunta__c;
            if (clave == 'sesion') {
                r.sesion = x.Valor_Numerico__c;
            } else if (clave == 'ejecutivo') {
                r.ejecutivo = x.Valor_Numerico__c;
                r.ejecutivoComentario = String.isNotBlank(x.Comentario__c) ? x.Comentario__c : null;
                if (String.isNotBlank(x.Frases__c)) {
                    for (String f : x.Frases__c.split(';')) {
                        if (String.isNotBlank(f)) {
                            r.ejecutivoFrases.add(f.trim());
                        }
                    }
                }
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
            } else if (clave.endsWith('_mejora')) {
                // Encuestas por dimensiones: la sección que bajó es el aspecto y lo que el cliente eligió mejorar, el tema.
                if (String.isNotBlank(x.Grupo__c) && String.isNotBlank(x.Opcion__c)) {
                    TemaElegido t = new TemaElegido();
                    t.aspecto = x.Grupo__c;
                    t.tema = x.Opcion__c;
                    r.temas.add(t);
                    if (!r.aspectos.contains(x.Grupo__c)) {
                        r.aspectos.add(x.Grupo__c);
                    }
                }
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