/**
 * @description Recuadro "Enviar encuesta" de las páginas de registro de Capacitación e Implementación (LWC `encuestaEnviarRegistro`).
 *
 * Qué encuesta corresponde la decide el registro: Capacitación -> "Express Capacitación"; Implementación (`Delivery_y_Desarrollo__c`)
 * -> "Express Implementación" o "Express Proyecto" según su Tipo de ejecución. Contacto, cuenta, especialista y solución salen del registro.
 *
 * Además del contacto del registro (su correo se puede cambiar) se puede mandar la misma encuesta a otros asistentes (hasta
 * `MAX_ADICIONALES`): cada uno recibe su propio enlace y su propia encuesta, marcada como asistente adicional.
 *
 * Toques (`EncuestaToques`): a cada persona se le manda hasta 3 veces por registro mientras no conteste (toque 2 a los 5 días del primero,
 * toque 3 a los 10). Es manual: el recuadro avisa cuándo toca y quién ya no puede recibir.
 *
 * Protecciones (manda correo con el remitente de clientes, así que son a propósito):
 *  - Exige el permiso personalizado `Enviar_Encuestas_Registro` (también del lado servidor, no solo oculta el recuadro).
 *  - Se niega a correr fuera de un sandbox.
 *  - Solo envía a dominios de `DOMINIOS_PERMITIDOS`: el correo real de un contacto de cliente NO sirve; hay que escribir uno permitido.
 *
 * @see EncuestaService.crearParaPersona crea la encuesta de cada persona
 * @see EncuestaToques candado y calendario
 */
public with sharing class EncuestaRegistroController {
    @TestVisible private static final Set<String> DOMINIOS_PERMITIDOS = new Set<String>{ 'brivesoluciones.com' };
    @TestVisible private static final Integer MAX_ADICIONALES = 10;
    private static final String PERMISO = 'Enviar_Encuestas_Registro';
    private static final String OBJETO_CAPACITACION = 'Capacitaci_n__c';
    private static final String OBJETO_IMPLEMENTACION = 'Delivery_y_Desarrollo__c';
    private static final Pattern CORREO_VALIDO = Pattern.compile('^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');

    @TestVisible private static Boolean permisoForzado; // solo pruebas: null = permiso real
    @TestVisible private static Boolean simularProduccion = false;

    public class Enviada {
        @AuraEnabled public Id id;
        @AuraEnabled public String folio;
        @AuraEnabled public String nombre;
        @AuraEnabled public String correo;
        @AuraEnabled public String cuenta;
        @AuraEnabled public String referencia;
        @AuraEnabled public Boolean adicional;
        @AuraEnabled public Integer toque;
        @AuraEnabled public String estatus;
        @AuraEnabled public Datetime fechaEnvio;
        @AuraEnabled public Datetime fechaExpiracion;
        @AuraEnabled public Datetime fechaRespuesta;
        /** Siguiente toque si no contesta (null si no aplica). */
        @AuraEnabled public Integer proximoToque;
        @AuraEnabled public Datetime proximoToqueDesde;
        @AuraEnabled public Boolean proximoToqueListo;
        @AuraEnabled public Boolean sinMasToques;
        /** Respuesta, solo si ya contestó. */
        @AuraEnabled public Decimal calificacion;
        @AuraEnabled public String aspectos;
        @AuraEnabled public String temas;
        @AuraEnabled public String comentario;
    }

    /** Una respuesta de la encuesta contestada por una persona (para la ventana "Ver respuestas"). */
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

    public class Contexto {
        /** Encuesta que corresponde al registro, o null si no tiene (ver `mensaje`). */
        @AuraEnabled public String tipoEncuesta;
        @AuraEnabled public String mensaje;
        @AuraEnabled public String registro;
        @AuraEnabled public String contacto;
        @AuraEnabled public String correo;
        @AuraEnabled public String solucion;
        @AuraEnabled public String especialista;
        @AuraEnabled public List<String> dominios = new List<String>();
        @AuraEnabled public Integer maxAdicionales;
        @AuraEnabled public List<Enviada> enviadas = new List<Enviada>();
    }

    /** Qué pasaría si se mandara ahora a un destinatario. */
    public class EstadoEnvio {
        @AuraEnabled public String correo;
        @AuraEnabled public Boolean principal;
        @AuraEnabled public Boolean puede;
        @AuraEnabled public Integer toque;
        @AuraEnabled public Datetime desde;
        @AuraEnabled public Boolean termino;
        @AuraEnabled public String motivo;
    }

    public class Resultado {
        @AuraEnabled public String correo;
        @AuraEnabled public Boolean adicional = false;
        @AuraEnabled public Boolean enviada = false;
        @AuraEnabled public Integer toque;
        @AuraEnabled public String enlace;
        @AuraEnabled public String motivo;
    }

    /** Datos del registro de la página, ya interpretados. */
    private class Registro {
        Id id;
        String campoOrigen;
        String definicion;
        String mensaje;
        String nombre;
        Id contactoId;
        String contactoNombre;
        String contactoPrimerNombre;
        String contactoCorreo;
        String especialista;
        String solucion;
    }

    // ------------------------------------------------------------------ API para el recuadro

    @AuraEnabled
    public static Contexto obtenerContexto(Id registroId) {
        validarPermiso();
        Registro r = registro(registroId);
        Contexto c = new Contexto();
        c.tipoEncuesta = r.definicion;
        c.mensaje = r.mensaje;
        c.registro = r.nombre;
        c.contacto = r.contactoNombre;
        c.correo = r.contactoCorreo;
        c.solucion = r.solucion;
        c.especialista = r.especialista;
        c.dominios = new List<String>(DOMINIOS_PERMITIDOS);
        c.maxAdicionales = MAX_ADICIONALES;
        if (r.definicion != null) {
            c.enviadas = enviadas(r);
        }
        return c;
    }

    /** Todas las respuestas de una encuesta contestada de este registro, para la ventana "Ver respuestas". */
    @AuraEnabled
    public static List<RespuestaDetalle> obtenerRespuestas(Id registroId, Id encuestaId) {
        validarPermiso();
        Registro r = registro(registroId);
        List<Encuesta__c> encuestas = (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id, (SELECT Clave_Pregunta__c, Pregunta__c, Valor_Numerico__c, Valor_Texto__c, Frases__c, Comentario__c, Grupo__c, Opcion__c ' +
            'FROM Respuestas__r ORDER BY CreatedDate, Id) FROM Encuesta__c WHERE Id = :encuesta AND ' + r.campoOrigen + ' = :registro',
            new Map<String, Object>{ 'encuesta' => encuestaId, 'registro' => registroId }, AccessLevel.SYSTEM_MODE
        );
        if (encuestas.isEmpty()) {
            throw error('No se encontró esa encuesta en este registro.');
        }
        List<RespuestaDetalle> salida = new List<RespuestaDetalle>();
        for (Respuesta_Encuesta__c x : encuestas[0].Respuestas__r) {
            RespuestaDetalle d = new RespuestaDetalle();
            d.clave = x.Clave_Pregunta__c;
            d.pregunta = x.Pregunta__c;
            d.valorNumerico = x.Valor_Numerico__c;
            d.valorTexto = x.Valor_Texto__c;
            d.frases = x.Frases__c;
            d.comentario = x.Comentario__c;
            d.grupo = x.Grupo__c;
            d.opcion = x.Opcion__c;
            salida.add(d);
        }
        return salida;
    }

    /** Vista previa del candado: para el contacto y cada adicional escrito, si se le puede mandar ahora y qué toque sería. No crea nada. */
    @AuraEnabled
    public static List<EstadoEnvio> estadoDeEnvio(Id registroId, String correoPrincipal, List<String> adicionales) {
        validarPermiso();
        Registro r = registro(registroId);
        List<EstadoEnvio> salida = new List<EstadoEnvio>();
        if (r.definicion == null || r.contactoId == null) {
            return salida;
        }
        String principal = correoPrincipal(r, correoPrincipal);
        List<String> extras = depurarAdicionales(soloConFormato(adicionales), principal, r.contactoCorreo);
        Map<String, List<Encuesta__c>> porPersona = agrupar(historial(r));
        Datetime ahora = Datetime.now();
        salida.add(estado(principal, true, porPersona.get(EncuestaToques.llavePrincipal()), ahora));
        for (String extra : extras) {
            salida.add(estado(extra, false, porPersona.get(EncuestaToques.llaveAdicional(extra)), ahora));
        }
        return salida;
    }

    /**
     * @description Crea la encuesta del contacto (si se incluye) y la de cada asistente adicional, y manda a cada uno su enlace. Los correos
     * se validan todos antes de crear algo. A quien no se le puede mandar (ya contestó, no toca todavía, ya van 3) se le devuelve el motivo y
     * a los demás sí se les manda; si a nadie se le puede, lanza error.
     * @param incluirPrincipal false = no mandarle al contacto del registro (solo a los adicionales); null se toma como true.
     */
    @AuraEnabled
    public static List<Resultado> enviarEncuestas(Id registroId, String correoPrincipal, List<String> adicionales, Boolean incluirPrincipal) {
        validarPermiso();
        validarEntorno();
        Registro r = registro(registroId);
        if (r.definicion == null) {
            throw error(r.mensaje);
        }
        Boolean conPrincipal = incluirPrincipal != false;
        if (conPrincipal && r.contactoId == null) {
            throw error('El registro no tiene contacto: agrégalo para poder crear la encuesta, o envía solo a asistentes adicionales.');
        }
        String principal = correoPrincipal(r, correoPrincipal);
        if (conPrincipal) {
            validarCorreo(principal); // si no se le manda al contacto, su correo (real o no) no estorba
        }
        List<String> extras = depurarAdicionales(adicionales, principal, r.contactoCorreo);
        for (String extra : extras) {
            validarCorreo(extra);
        }
        List<String> destinos = new List<String>();
        List<Boolean> sonAdicionales = new List<Boolean>();
        if (conPrincipal) {
            destinos.add(principal);
            sonAdicionales.add(false);
        }
        for (String extra : extras) {
            destinos.add(extra);
            sonAdicionales.add(true);
        }
        if (destinos.isEmpty()) {
            throw error('Elige a quién enviar la encuesta: el contacto del registro o algún asistente adicional.');
        }

        Map<String, List<Encuesta__c>> porPersona = agrupar(historial(r));
        Id remitenteId;
        try {
            remitenteId = EncuestaCorreo.remitenteId();
        } catch (EncuestaCorreo.CorreoException e) {
            throw error(e.getMessage());
        }

        List<Resultado> resultados = new List<Resultado>();
        List<Messaging.SingleEmailMessage> mensajes = new List<Messaging.SingleEmailMessage>();
        List<Integer> posiciones = new List<Integer>();
        List<Encuesta__c> creadas = new List<Encuesta__c>();
        List<EncuestaToques.Decision> decisiones = new List<EncuestaToques.Decision>();
        Datetime ahora = Datetime.now();
        for (Integer i = 0; i < destinos.size(); i++) {
            Boolean adicional = sonAdicionales[i];
            Resultado res = new Resultado();
            res.correo = destinos[i];
            res.adicional = adicional;
            EncuestaToques.Decision d = EncuestaToques.decidir(
                porPersona.get(adicional ? EncuestaToques.llaveAdicional(destinos[i]) : EncuestaToques.llavePrincipal()), ahora
            );
            res.toque = d.toque;
            if (!d.puede) {
                res.motivo = d.motivo;
            } else {
                try {
                    Encuesta__c e = d.pendiente != null ? d.pendiente : EncuestaService.crearParaPersona(r.id, r.definicion, destinos[i], adicional, d.toque);
                    res.enlace = EncuestaService.urlEncuesta(e.Token__c);
                    String nombre = adicional ? EncuestaCorreo.nombreDeCorreo(destinos[i]) : r.contactoPrimerNombre;
                    mensajes.add(EncuestaCorreo.armar(nombre, destinos[i], r.definicion, e.Fecha_Expiracion__c, res.enlace, d.toque, remitenteId));
                    posiciones.add(resultados.size());
                    creadas.add(e);
                    decisiones.add(d);
                } catch (Exception ex) {
                    res.motivo = 'No se pudo crear la encuesta: ' + ex.getMessage();
                }
            }
            resultados.add(res);
        }

        if (!mensajes.isEmpty()) {
            List<String> fallas = EncuestaCorreo.mandar(mensajes);
            List<Encuesta__c> enviadas = new List<Encuesta__c>();
            for (Integer i = 0; i < fallas.size(); i++) {
                Resultado res = resultados[posiciones[i]];
                if (fallas[i] == null) {
                    res.enviada = true;
                    enviadas.add(new Encuesta__c(
                        Id = creadas[i].Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now(),
                        Numero_Toque__c = decisiones[i].toque, Correo_Destinatario__c = res.correo
                    ));
                } else {
                    res.motivo = EncuestaCorreo.explicar(fallas[i]);
                }
            }
            if (!enviadas.isEmpty()) {
                Database.update(enviadas, AccessLevel.SYSTEM_MODE);
            }
        }

        Boolean algunaSalio = false;
        List<String> motivos = new List<String>();
        for (Resultado res : resultados) {
            algunaSalio = algunaSalio || res.enviada;
            if (!res.enviada) {
                motivos.add(res.correo + ': ' + res.motivo);
            }
        }
        if (!algunaSalio) {
            throw error('No se envió la encuesta. ' + String.join(motivos, ' '));
        }
        return resultados;
    }

    // ------------------------------------------------------------------ Internos

    private static Registro registro(Id registroId) {
        if (registroId == null) {
            throw error('Falta el registro.');
        }
        String objeto = registroId.getSObjectType().getDescribe().getName();
        String campos;
        Registro r = new Registro();
        r.id = registroId;
        if (objeto == OBJETO_CAPACITACION) {
            campos = 'Id, Name, Contacto__c, Contacto__r.Name, Contacto__r.FirstName, Contacto__r.Email, Responsable_de_la_Capacitaci_n__c, Soluci_n_Adquirida__c';
            r.campoOrigen = 'Capacitacion__c';
            r.definicion = 'Express Capacitación';
        } else if (objeto == OBJETO_IMPLEMENTACION) {
            campos = 'Id, Name, Contacto__c, Contacto__r.Name, Contacto__r.FirstName, Contacto__r.Email, Responsable_de_la_Implementaci_n__c, Soluci_n_adquirida__c, Tipo_de_Ejecucion__c';
            r.campoOrigen = 'Implementacion__c';
        } else {
            throw error('Este recuadro solo funciona en Capacitación e Implementación.');
        }
        List<SObject> filas = Database.queryWithBinds(
            'SELECT ' + campos + ' FROM ' + objeto + ' WHERE Id = :id', new Map<String, Object>{ 'id' => registroId }, AccessLevel.SYSTEM_MODE
        );
        if (filas.isEmpty()) {
            throw error('No se encontró el registro.');
        }
        SObject f = filas[0];
        SObject contacto = f.getSObject('Contacto__r');
        r.nombre = (String) f.get('Name');
        r.contactoId = (Id) f.get('Contacto__c');
        r.contactoNombre = (String) contacto?.get('Name');
        r.contactoPrimerNombre = (String) contacto?.get('FirstName');
        r.contactoCorreo = ((String) contacto?.get('Email'))?.trim().toLowerCase();
        if (objeto == OBJETO_CAPACITACION) {
            r.especialista = (String) f.get('Responsable_de_la_Capacitaci_n__c');
            r.solucion = (String) f.get('Soluci_n_Adquirida__c');
        } else {
            r.especialista = (String) f.get('Responsable_de_la_Implementaci_n__c');
            r.solucion = (String) f.get('Soluci_n_adquirida__c');
            String tipo = (String) f.get('Tipo_de_Ejecucion__c');
            if (tipo == 'Proyecto') {
                r.definicion = 'Express Proyecto';
            } else if (tipo == 'Implementación') {
                r.definicion = 'Express Implementación';
            } else {
                r.mensaje = 'La implementación no tiene "Tipo de ejecución" (Implementación o Proyecto): complétalo para saber qué encuesta mandar.';
            }
        }
        return r;
    }

    private static String correoPrincipal(Registro r, String escrito) {
        return String.isBlank(escrito) ? (r.contactoCorreo == null ? '' : r.contactoCorreo) : escrito.trim().toLowerCase();
    }

    /** Todo lo que ya se mandó de esta encuesta en este registro (cualquier estatus), lo más nuevo primero. */
    private static List<Encuesta__c> historial(Registro r) {
        return (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id, Name, Token__c, Estatus__c, Estatus_Efectivo__c, Es_Adicional__c, Correo_Destinatario__c, Contacto__c, Contacto_Nombre__c, Contacto_Correo__c, ' +
            'Nombre_Respondiente__c, Cuenta__r.Name, Referencia__c, Numero_Toque__c, Fecha_Envio__c, Fecha_Respuesta__c, Fecha_Expiracion__c, Puntaje__c, CreatedDate, ' +
            '(SELECT Clave_Pregunta__c, Opcion__c, Grupo__c, Comentario__c FROM Respuestas__r) ' +
            'FROM Encuesta__c WHERE ' + r.campoOrigen + ' = :id AND Definicion__c = :definicion ORDER BY CreatedDate DESC LIMIT 200',
            new Map<String, Object>{ 'id' => r.id, 'definicion' => r.definicion }, AccessLevel.SYSTEM_MODE
        );
    }

    private static Map<String, List<Encuesta__c>> agrupar(List<Encuesta__c> historial) {
        Map<String, List<Encuesta__c>> porPersona = new Map<String, List<Encuesta__c>>();
        for (Encuesta__c e : historial) {
            String llave = EncuestaToques.llavePersona(e);
            if (!porPersona.containsKey(llave)) {
                porPersona.put(llave, new List<Encuesta__c>());
            }
            porPersona.get(llave).add(e);
        }
        return porPersona;
    }

    private static EstadoEnvio estado(String correo, Boolean principal, List<Encuesta__c> previas, Datetime ahora) {
        EstadoEnvio e = new EstadoEnvio();
        e.correo = correo;
        e.principal = principal;
        if (String.isBlank(correo)) {
            e.puede = false;
            e.termino = false;
            e.toque = 1;
            e.motivo = principal ? 'El contacto no tiene correo: escribe uno.' : 'Falta el correo.';
            return e;
        }
        EncuestaToques.Decision d = EncuestaToques.decidir(previas, ahora);
        e.puede = d.puede;
        e.toque = d.toque;
        e.desde = d.desde;
        e.termino = d.termino;
        e.motivo = d.motivo;
        if (d.puede && !dominioPermitido(correo)) {
            e.puede = false;
            e.motivo = 'Solo se puede enviar a correos de: ' + String.join(new List<String>(DOMINIOS_PERMITIDOS), ', ') + '.';
        }
        return e;
    }

    private static List<Enviada> enviadas(Registro r) {
        List<Encuesta__c> todas = historial(r);
        Map<String, List<Encuesta__c>> porPersona = agrupar(todas);
        Set<String> yaConSiguiente = new Set<String>();
        Datetime ahora = Datetime.now();
        List<Enviada> salida = new List<Enviada>();
        for (Encuesta__c e : todas) {
            if (e.Estatus__c == EncuestaService.ESTATUS_REEMPLAZADA) {
                continue;
            }
            Enviada v = new Enviada();
            v.id = e.Id;
            v.folio = e.Name;
            v.adicional = e.Es_Adicional__c == true;
            v.cuenta = e.Cuenta__r?.Name;
            v.referencia = e.Referencia__c;
            v.nombre = String.isNotBlank(e.Contacto_Nombre__c) ? e.Contacto_Nombre__c : e.Nombre_Respondiente__c;
            v.correo = String.isNotBlank(e.Correo_Destinatario__c) ? e.Correo_Destinatario__c : e.Contacto_Correo__c;
            v.toque = e.Numero_Toque__c == null ? null : e.Numero_Toque__c.intValue();
            v.estatus = e.Estatus_Efectivo__c;
            v.fechaEnvio = e.Fecha_Envio__c;
            v.fechaExpiracion = e.Fecha_Expiracion__c;
            v.fechaRespuesta = e.Fecha_Respuesta__c;
            String llave = EncuestaToques.llavePersona(e);
            if (yaConSiguiente.add(llave) && e.Estatus__c != EncuestaService.ESTATUS_CONTESTADA) { // solo en la más reciente de cada persona
                EncuestaToques.Decision d = EncuestaToques.decidir(porPersona.get(llave), ahora);
                if (d.termino == true) {
                    v.sinMasToques = true;
                } else if (e.Fecha_Envio__c != null) {
                    v.proximoToque = d.toque;
                    v.proximoToqueDesde = d.desde;
                    v.proximoToqueListo = d.puede;
                }
            }
            if (e.Estatus__c == EncuestaService.ESTATUS_CONTESTADA) {
                v.calificacion = e.Puntaje__c;
                List<String> aspectos = new List<String>();
                List<String> temas = new List<String>();
                for (Respuesta_Encuesta__c x : e.Respuestas__r) {
                    if (x.Clave_Pregunta__c != null && x.Clave_Pregunta__c.endsWith('_aspecto') && String.isNotBlank(x.Opcion__c)) {
                        aspectos.add(x.Opcion__c);
                    } else if (x.Clave_Pregunta__c != null && x.Clave_Pregunta__c.endsWith('_tema') && String.isNotBlank(x.Opcion__c)) {
                        temas.add(x.Opcion__c);
                    }
                    if (v.comentario == null && String.isNotBlank(x.Comentario__c)) {
                        v.comentario = x.Comentario__c;
                    }
                }
                v.aspectos = aspectos.isEmpty() ? null : String.join(aspectos, ', ');
                v.temas = temas.isEmpty() ? null : String.join(temas, ', ');
            }
            salida.add(v);
        }
        return salida;
    }

    private static List<String> soloConFormato(List<String> correos) {
        List<String> validos = new List<String>();
        for (String c : correos == null ? new List<String>() : correos) {
            if (String.isNotBlank(c) && CORREO_VALIDO.matcher(c.trim()).matches()) {
                validos.add(c.trim());
            }
        }
        return validos;
    }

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
            throw error('Se pueden agregar hasta ' + MAX_ADICIONALES + ' asistentes adicionales por envío.');
        }
        return limpios;
    }

    // ---- Validaciones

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

    private static Boolean dominioPermitido(String correo) {
        return CORREO_VALIDO.matcher(correo).matches() && DOMINIOS_PERMITIDOS.contains(correo.substringAfter('@'));
    }

    private static void validarCorreo(String destino) {
        if (!CORREO_VALIDO.matcher(destino).matches()) {
            throw error(String.isBlank(destino) ? 'Falta el correo del contacto: escríbelo.' : '"' + destino + '" no es un correo electrónico válido.');
        }
        if (!DOMINIOS_PERMITIDOS.contains(destino.substringAfter('@'))) {
            throw error('Solo se puede enviar a correos de: ' + String.join(new List<String>(DOMINIOS_PERMITIDOS), ', ') + '. (' + destino + ' no está permitido)');
        }
    }

    /** AuraHandledException con su mensaje visible (sin setMessage, la pantalla solo vería "Script-thrown exception"). */
    private static AuraHandledException error(String mensaje) {
        AuraHandledException e = new AuraHandledException(mensaje);
        e.setMessage(mensaje);
        return e;
    }
}
