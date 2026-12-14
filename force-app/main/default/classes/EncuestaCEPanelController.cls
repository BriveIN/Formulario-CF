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
 *  - Evaluatest IA: promedio de contenido y desempeño del especialista.
 *  - Evou: promedio de utilidad de las actividades, contenido y desempeño del especialista.
 *  - Proyecto: promedio de objetivos, asesoría, seguimiento, entregables y satisfacción general.
 * Es el mismo cálculo por encuesta con el que `EncuestaCESatisfaccion` llena la satisfacción de la capacitación o implementación.
 */
public with sharing class EncuestaCEPanelController {
    private static final Integer LIMITE_DEFAULT = 200;
    private static final Integer LIMITE_MAXIMO = 500;
    private static final String ORIGEN_CLIENTES_FELICES = 'Clientes Felices';
    private static final String CAMPOS_CENTRAL = 'Id, Name, Origen_Id__c, Origen_Objeto__c, Definicion__c, Estatus__c, Nombre_Comercial_de_la_Cuenta__c, Contacto_Nombre__c, Contacto_Correo__c, ' +
        'Fecha_Envio__c, Fecha_Respuesta__c, Fecha_Expiracion__c, Puntaje__c, Capacitacion__c, Capacitacion__r.Name, ' +
        'Implementacion__c, Implementacion__r.Name, Programa__c, Programa__r.Name';
    private static final List<String> TIPOS = new List<String>{
        EncuestaCEService.TIPO_EXPRESS_CAP, EncuestaCEService.TIPO_EXPRESS_IMPL, EncuestaCEService.TIPO_EXPRESS_PROY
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
        /** Capacitación o implementación de la que salió la encuesta (null si no tiene: pruebas, envíos sueltos). */
        @AuraEnabled public Id registroId;
        @AuraEnabled public String registroNombre;
        /** "Capacitación" o "Implementación". */
        @AuraEnabled public String registroTipo;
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
        /** Encuestas express: aspectos que eligió el cliente (separados por punto y coma) y responsable evaluado. */
        @AuraEnabled public String aspectos;
        @AuraEnabled public String responsable;
    }

    /** Un tema del catálogo de un aspecto y si el cliente lo eligió. */
    public class TemaDetalle {
        @AuraEnabled public String texto;
        @AuraEnabled public Boolean elegido;
    }

    /** Un aspecto del catálogo, si el cliente lo eligió y sus temas (con los elegidos marcados). */
    public class AspectoDetalle {
        @AuraEnabled public String nombre;
        @AuraEnabled public Boolean elegido;
        @AuraEnabled public List<TemaDetalle> temas = new List<TemaDetalle>();
    }

    /** La encuesta express tal como la vio y la contestó el cliente. */
    public class DetalleExpress {
        @AuraEnabled public String folio;
        @AuraEnabled public String tipo;
        /** "Capacitación" o "Implementación". */
        @AuraEnabled public String servicio;
        /** "Implementación" o "Proyecto"; null en capacitaciones. */
        @AuraEnabled public String ejecucion;
        @AuraEnabled public String solucion;
        @AuraEnabled public String empresa;
        @AuraEnabled public String responsable;
        @AuraEnabled public String nombre;
        @AuraEnabled public String correo;
        @AuraEnabled public String referencia;
        @AuraEnabled public String tipoServicio;
        @AuraEnabled public String estatus;
        @AuraEnabled public Integer calificacion;
        @AuraEnabled public String comentario;
        @AuraEnabled public Datetime fechaRespuesta;
        @AuraEnabled public List<AspectoDetalle> aspectos = new List<AspectoDetalle>();
    }

    /** Un tema elegido en una encuesta express. */
    public class TemaElegido {
        @AuraEnabled public String aspecto;
        @AuraEnabled public String tema;
    }

    /** Una respuesta express completa, para contar aspectos y temas en el panel. */
    public class FilaExpress {
        @AuraEnabled public Id id;
        @AuraEnabled public String folio;
        @AuraEnabled public String tipo;
        @AuraEnabled public String empresa;
        @AuraEnabled public String nombre;
        @AuraEnabled public String responsable;
        @AuraEnabled public String solucion;
        /** Sesión o proyecto. */
        @AuraEnabled public String referencia;
        @AuraEnabled public Integer calificacion;
        @AuraEnabled public List<String> aspectos = new List<String>();
        @AuraEnabled public List<TemaElegido> temas = new List<TemaElegido>();
        @AuraEnabled public String comentario;
        @AuraEnabled public Datetime fechaRespuesta;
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
        EncuestaCentralAlDia.ponerAlDia();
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
            SELECT Tipo__c t, AVG(Calificacion_Express__c) x1
            FROM Encuesta_CE__c WHERE Estatus__c = :EncuestaCEService.ESTATUS_CONTESTADA WITH USER_MODE GROUP BY Tipo__c
        ]) {
            ResumenTipo r = porTipo.get((String) a.get('t'));
            if (r == null) {
                continue;
            }
            r.satisfaccion = promedio(new List<Object>{ a.get('x1') });
        }
        return orden(porTipo);
    }

    /**
     * @description Encuestas más recientes de la vista central (`Encuesta__c`), con filtros opcionales. Nunca incluye el token.
     * Para las que vienen de `Encuesta_CE__c` completa el toque, el rol (principal o adicional) y el siguiente toque desde su origen.
     * @param tipo Tipo de encuesta o vacío para todos.
     * @param estatus Estatus o vacío para todos.
     * @param texto Busca en empresa, nombre y correo (contiene).
     * @param limite Máximo de filas (por defecto 200, tope 500).
     * @param origen "Capacitación", "Implementación" o "Clientes Felices"; vacío para todas.
     * @return Filas de la más nueva a la más vieja.
     */
    @AuraEnabled
    public static List<Fila> listar(String tipo, String estatus, String texto, Integer limite, String origen) {
        EncuestaCentralAlDia.ponerAlDia();
        List<String> condiciones = new List<String>();
        Map<String, Object> binds = new Map<String, Object>();
        if (String.isNotBlank(tipo)) {
            condiciones.add('Definicion__c = :tipo');
            binds.put('tipo', tipo);
        }
        if (origen == 'Capacitación') {
            condiciones.add('Capacitacion__c != NULL');
        } else if (origen == 'Implementación') {
            condiciones.add('Implementacion__c != NULL');
        } else if (origen == ORIGEN_CLIENTES_FELICES) {
            condiciones.add('Area_Proceso__c = :area');
            binds.put('area', ORIGEN_CLIENTES_FELICES);
        }
        if (String.isNotBlank(estatus)) {
            condiciones.add('Estatus__c = :estatus');
            binds.put('estatus', estatus);
        }
        if (String.isNotBlank(texto)) {
            condiciones.add('(Nombre_Comercial_de_la_Cuenta__c LIKE :texto OR Contacto_Nombre__c LIKE :texto OR Contacto_Correo__c LIKE :texto)');
            binds.put('texto', '%' + texto.trim() + '%');
        }
        binds.put('tope', Math.min(limite == null || limite < 1 ? LIMITE_DEFAULT : limite, LIMITE_MAXIMO));

        String soql = 'SELECT ' + CAMPOS_CENTRAL + ' FROM Encuesta__c' +
            (condiciones.isEmpty() ? '' : ' WHERE ' + String.join(condiciones, ' AND ')) +
            ' ORDER BY Fecha_Envio__c DESC NULLS LAST, CreatedDate DESC LIMIT :tope';
        return aFilas((List<Encuesta__c>) Database.queryWithBinds(soql, binds, AccessLevel.USER_MODE));
    }

    /**
     * @description Encuestas de las capacitaciones e implementaciones de una oportunidad (bloque de la barra lateral de su página):
     * las mismas filas que `listarPorCuenta`, pero solo las de esa oportunidad.
     * @param oportunidadId Id de la oportunidad (`Opportunity`).
     * @return Filas de la más nueva a la más vieja; vacío si no hay oportunidad.
     */
    @AuraEnabled
    public static List<Fila> listarPorOportunidad(Id oportunidadId) {
        if (oportunidadId == null) {
            return new List<Fila>();
        }
        EncuestaCentralAlDia.ponerAlDia();
        // SOQL no admite dos subconsultas unidas con OR: se resuelven primero los registros de la oportunidad.
        List<Id> capacitaciones = new List<Id>(new Map<Id, Capacitaci_n__c>([SELECT Id FROM Capacitaci_n__c WHERE Oportunidad__c = :oportunidadId WITH USER_MODE]).keySet());
        List<Id> implementaciones = new List<Id>(new Map<Id, Delivery_y_Desarrollo__c>([SELECT Id FROM Delivery_y_Desarrollo__c WHERE Oportunidad__c = :oportunidadId WITH USER_MODE]).keySet());
        if (capacitaciones.isEmpty() && implementaciones.isEmpty()) {
            return new List<Fila>();
        }
        return aFilas(Database.queryWithBinds(
            'SELECT ' + CAMPOS_CENTRAL + ' FROM Encuesta__c WHERE Capacitacion__c IN :capacitaciones OR Implementacion__c IN :implementaciones ' +
            'ORDER BY Fecha_Envio__c DESC NULLS LAST, CreatedDate DESC LIMIT :tope',
            new Map<String, Object>{ 'capacitaciones' => capacitaciones, 'implementaciones' => implementaciones, 'tope' => LIMITE_DEFAULT }, AccessLevel.USER_MODE
        ));
    }

    /**
     * @description Encuestas de una cuenta comercial (bloque de la barra lateral de su página): las mismas filas que `listar`
     * (con su capacitación o implementación, toque y estatus), solo las de esa cuenta. Sin token y con los permisos del usuario.
     * @param cuentaId Id de la cuenta (`Account`).
     * @return Filas de la más nueva a la más vieja; vacío si no hay cuenta.
     */
    @AuraEnabled
    public static List<Fila> listarPorCuenta(Id cuentaId) {
        if (cuentaId == null) {
            return new List<Fila>();
        }
        EncuestaCentralAlDia.ponerAlDia();
        return aFilas(Database.queryWithBinds(
            'SELECT ' + CAMPOS_CENTRAL + ' FROM Encuesta__c WHERE Cuenta__c = :cuentaId ' +
            'ORDER BY Fecha_Envio__c DESC NULLS LAST, CreatedDate DESC LIMIT :tope',
            new Map<String, Object>{ 'cuentaId' => cuentaId, 'tope' => LIMITE_DEFAULT }, AccessLevel.USER_MODE
        ));
    }

    /**
     * @description Respuestas express contestadas (con sus aspectos, temas y comentario) para el análisis del panel: qué aspectos y
     * temas se eligen, por servicio, tipo de ejecución, solución y especialista. Sin token; con los permisos del usuario.
     * @param origen "Capacitación" o "Implementación".
     * @param ejecucion "Implementación" o "Proyecto" (solo en la pestaña de implementaciones); vacío para ambas.
     * @param dias Cuántos días hacia atrás (por defecto 90).
     * @param solucion Solución normalizada o vacío.
     * @param responsable Especialista o vacío.
     * @return Las respuestas más recientes primero (tope 500).
     */
    @AuraEnabled
    public static List<FilaExpress> listarExpress(String origen, String ejecucion, Integer dias, String solucion, String responsable) {
        List<String> tipos = new List<String>();
        if (origen == 'Capacitación') {
            tipos.add(EncuestaCEService.TIPO_EXPRESS_CAP);
        } else {
            if (String.isBlank(ejecucion) || ejecucion == 'Implementación') {
                tipos.add(EncuestaCEService.TIPO_EXPRESS_IMPL);
            }
            if (String.isBlank(ejecucion) || ejecucion == 'Proyecto') {
                tipos.add(EncuestaCEService.TIPO_EXPRESS_PROY);
            }
        }
        List<String> condiciones = new List<String>{ 'Estatus__c = :contestada', 'Tipo__c IN :tipos', 'Fecha_Respuesta__c >= :desde' };
        Map<String, Object> binds = new Map<String, Object>{
            'contestada' => EncuestaCEService.ESTATUS_CONTESTADA, 'tipos' => tipos,
            'desde' => Datetime.now().addDays(-(dias == null || dias < 1 ? 90 : dias)), 'tope' => LIMITE_MAXIMO
        };
        if (String.isNotBlank(solucion)) {
            condiciones.add('Solucion_Servicio__c = :solucion');
            binds.put('solucion', solucion);
        }
        if (String.isNotBlank(responsable)) {
            condiciones.add('Responsable__c = :responsable');
            binds.put('responsable', responsable);
        }
        List<FilaExpress> filas = new List<FilaExpress>();
        for (Encuesta_CE__c e : (List<Encuesta_CE__c>) Database.queryWithBinds(
            'SELECT Id, Name, Tipo__c, Empresa__c, Nombre_Completo__c, Responsable__c, Solucion_Servicio__c, Referencia__c, ' +
            'Calificacion_Express__c, Aspectos__c, Mejora__c, Fecha_Respuesta__c, (SELECT Aspecto__c, Tema__c FROM Temas__r) ' +
            'FROM Encuesta_CE__c WHERE ' + String.join(condiciones, ' AND ') + ' ORDER BY Fecha_Respuesta__c DESC LIMIT :tope',
            binds, AccessLevel.USER_MODE
        )) {
            FilaExpress f = new FilaExpress();
            f.id = e.Id;
            f.folio = e.Name;
            f.tipo = e.Tipo__c;
            f.empresa = e.Empresa__c;
            f.nombre = e.Nombre_Completo__c;
            f.responsable = e.Responsable__c;
            f.solucion = e.Solucion_Servicio__c;
            f.referencia = e.Referencia__c;
            f.calificacion = e.Calificacion_Express__c == null ? null : e.Calificacion_Express__c.intValue();
            f.aspectos = String.isBlank(e.Aspectos__c) ? new List<String>() : e.Aspectos__c.split(';');
            for (Encuesta_CE_Tema__c t : e.Temas__r) {
                TemaElegido te = new TemaElegido();
                te.aspecto = t.Aspecto__c;
                te.tema = t.Tema__c;
                f.temas.add(te);
            }
            f.comentario = e.Mejora__c;
            f.fechaRespuesta = e.Fecha_Respuesta__c;
            filas.add(f);
        }
        return filas;
    }

    /**
     * @description La respuesta de una encuesta express como la contestó el cliente: la calificación, todos los aspectos con los que
     * eligió marcados, los temas de cada aspecto elegido y el comentario. Se lee en vivo de la encuesta, sin esperar la sincronización.
     * @param encuestaId Id de la encuesta de la vista central (`Encuesta__c`, el mismo que usa `detalle`) o de la propia encuesta (`Encuesta_CE__c`).
     * @return El detalle, o null si la encuesta no es express o no se puede ver.
     */
    @AuraEnabled
    public static DetalleExpress detalleExpress(Id encuestaId) {
        if (encuestaId == null) {
            return null;
        }
        Id origenId = encuestaId;
        if (encuestaId.getSObjectType() != Encuesta_CE__c.SObjectType) {
            List<Encuesta__c> central = [
                SELECT Origen_Id__c, Origen_Objeto__c, Name FROM Encuesta__c WHERE Id = :encuestaId WITH USER_MODE LIMIT 1
            ];
            if (central.isEmpty() || central[0].Origen_Objeto__c != 'Encuesta_CE__c' || central[0].Origen_Id__c == null) {
                return null;
            }
            origenId = central[0].Origen_Id__c;
        }
        List<Encuesta_CE__c> origen = [
            SELECT Name, Tipo__c, Estatus__c, Solucion_Servicio__c, Empresa__c, Responsable__c, Nombre_Completo__c, Correo__c, Referencia__c,
                   Tipo_Servicio__c, Calificacion_Express__c, Aspectos__c, Mejora__c, Fecha_Respuesta__c,
                   (SELECT Aspecto__c, Tema__c FROM Temas__r)
            FROM Encuesta_CE__c WHERE Id = :origenId WITH USER_MODE LIMIT 1
        ];
        if (origen.isEmpty() || !EncuestaCEService.esExpress(origen[0].Tipo__c)) {
            return null;
        }
        Encuesta_CE__c e = origen[0];
        DetalleExpress d = new DetalleExpress();
        d.folio = e.Name;
        d.tipo = e.Tipo__c;
        d.servicio = e.Tipo__c == EncuestaCEService.TIPO_EXPRESS_CAP ? 'Capacitación' : 'Implementación';
        d.ejecucion = e.Tipo__c == EncuestaCEService.TIPO_EXPRESS_PROY ? 'Proyecto' : (e.Tipo__c == EncuestaCEService.TIPO_EXPRESS_IMPL ? 'Implementación' : null);
        d.solucion = e.Solucion_Servicio__c;
        d.empresa = e.Empresa__c;
        d.responsable = e.Responsable__c;
        d.nombre = e.Nombre_Completo__c;
        d.correo = e.Correo__c;
        d.referencia = e.Referencia__c;
        d.tipoServicio = e.Tipo_Servicio__c;
        d.estatus = e.Estatus__c;
        d.calificacion = e.Calificacion_Express__c == null ? null : e.Calificacion_Express__c.intValue();
        d.comentario = e.Mejora__c;
        d.fechaRespuesta = e.Fecha_Respuesta__c;

        Set<String> aspectosElegidos = String.isBlank(e.Aspectos__c) ? new Set<String>() : new Set<String>(e.Aspectos__c.split(';'));
        Map<String, Set<String>> temasElegidos = new Map<String, Set<String>>();
        for (Encuesta_CE_Tema__c t : e.Temas__r) {
            if (!temasElegidos.containsKey(t.Aspecto__c)) {
                temasElegidos.put(t.Aspecto__c, new Set<String>());
            }
            temasElegidos.get(t.Aspecto__c).add(t.Tema__c);
        }
        for (EncuestaCEDto.Aspecto a : EncuestaCEService.catalogoExpress(e.Tipo__c, e.Solucion_Servicio__c)) {
            AspectoDetalle ad = new AspectoDetalle();
            ad.nombre = a.nombre;
            ad.elegido = aspectosElegidos.contains(a.nombre);
            Set<String> elegidos = temasElegidos.containsKey(a.nombre) ? temasElegidos.get(a.nombre) : new Set<String>();
            for (String tema : a.temas) {
                TemaDetalle td = new TemaDetalle();
                td.texto = tema;
                td.elegido = elegidos.contains(tema);
                ad.temas.add(td);
            }
            d.aspectos.add(ad);
        }
        return d;
    }

    private static List<Fila> aFilas(List<Encuesta__c> encuestas) {
        // Toque, rol y siguiente toque solo existen en Encuesta_CE__c: se leen desde el origen de las que vienen de ahí.
        Set<Id> idsCE = new Set<Id>();
        for (Encuesta__c e : encuestas) {
            if (e.Origen_Objeto__c == 'Encuesta_CE__c' && e.Origen_Id__c != null) {
                idsCE.add(e.Origen_Id__c);
            }
        }
        Map<Id, Encuesta_CE__c> origenes = new Map<Id, Encuesta_CE__c>();
        Map<Id, EncuestaCEService.Estado> siguientes = new Map<Id, EncuestaCEService.Estado>();
        if (!idsCE.isEmpty()) {
            origenes = new Map<Id, Encuesta_CE__c>([
                SELECT Id, Contacto__c, Referencia__c, Tipo__c, Estatus__c, Correo__c, Capacitacion__c, Implementacion__c,
                       Es_Asistente_Adicional__c, Numero_Toque__c, Fecha_Expiracion__c, Aspectos__c, Responsable__c, Nombre_Completo__c
                FROM Encuesta_CE__c WHERE Id IN :idsCE WITH USER_MODE
            ]);
            siguientes = EncuestaCEService.proximosToques(origenes.values());
        }

        List<Fila> filas = new List<Fila>();
        for (Encuesta__c e : encuestas) {
            Fila f = new Fila();
            f.id = e.Id;
            f.folio = e.Name;
            f.tipo = e.Definicion__c;
            f.estatus = e.Estatus__c;
            f.empresa = e.Nombre_Comercial_de_la_Cuenta__c;
            f.nombre = e.Contacto_Nombre__c;
            f.correo = e.Contacto_Correo__c;
            f.fechaEnvio = e.Fecha_Envio__c;
            f.fechaRespuesta = e.Fecha_Respuesta__c;
            f.fechaExpiracion = e.Fecha_Expiracion__c;
            f.satisfaccion = e.Estatus__c == EncuestaCEService.ESTATUS_CONTESTADA && e.Puntaje__c != null ? redondear(e.Puntaje__c) : null;
            f.adicional = false;
            Encuesta_CE__c origenCE = e.Origen_Id__c == null ? null : origenes.get(e.Origen_Id__c);
            if (origenCE != null) {
                f.adicional = origenCE.Es_Asistente_Adicional__c == true;
                f.toque = origenCE.Numero_Toque__c == null ? null : origenCE.Numero_Toque__c.intValue();
                f.fechaExpiracion = origenCE.Fecha_Expiracion__c;
                f.aspectos = origenCE.Aspectos__c;
                // Quien contesta puede no ser el contacto del registro (un asistente adicional, o el contacto que corrigió su nombre).
                if (String.isNotBlank(origenCE.Nombre_Completo__c)) {
                    f.nombre = origenCE.Nombre_Completo__c;
                }
                if (String.isNotBlank(origenCE.Correo__c)) {
                    f.correo = origenCE.Correo__c;
                }
                f.responsable = origenCE.Responsable__c;
                EncuestaCEService.Estado siguiente = siguientes.get(origenCE.Id);
                if (siguiente != null && siguiente.termino != true) {
                    f.proximoToque = siguiente.toque;
                    f.proximoToqueDesde = siguiente.desde;
                    f.proximoToqueListo = siguiente.puede;
                } else if (siguiente != null && origenCE.Numero_Toque__c != null && origenCE.Numero_Toque__c >= EncuestaCEService.MAX_TOQUES) {
                    f.sinMasToques = true;
                }
            }
            if (e.Capacitacion__c != null) {
                f.registroId = e.Capacitacion__c;
                f.registroNombre = e.Capacitacion__r.Name;
                f.registroTipo = 'Capacitación';
            } else if (e.Implementacion__c != null) {
                f.registroId = e.Implementacion__c;
                f.registroNombre = e.Implementacion__r.Name;
                f.registroTipo = 'Implementación';
            } else if (e.Programa__c != null) {
                f.registroId = e.Programa__c;
                f.registroNombre = e.Programa__r.Name;
                f.registroTipo = 'Programa de acompañamiento';
            }
            filas.add(f);
        }
        return filas;
    }

    /**
     * @description Preguntas y respuestas de una encuesta, en el orden y con el texto de `Pregunta_Central__mdt`.
     * Primero van los datos de contacto (empresa, nombre y correo, que viven en la propia encuesta) y luego cada pregunta activa
     * del tipo con su respuesta de `Respuesta_Encuesta__c` (vacía si no se contestó). Si el tipo aún no tiene preguntas activas
     * (borrador) se muestran todas.
     * @param encuestaId Id de `Encuesta__c`.
     * @return Una entrada por dato de contacto y por pregunta.
     */
    @AuraEnabled
    public static List<Respuesta> detalle(Id encuestaId) {
        List<Encuesta__c> base = [
            SELECT Id, Definicion__c, Nombre_Comercial_de_la_Cuenta__c, Contacto_Nombre__c, Contacto_Correo__c FROM Encuesta__c WHERE Id = :encuestaId WITH USER_MODE LIMIT 1
        ];
        if (base.isEmpty()) {
            return new List<Respuesta>();
        }
        List<Respuesta> respuestas = new List<Respuesta>();
        respuestas.add(simple('Empresa', base[0].Nombre_Comercial_de_la_Cuenta__c, 'Texto'));
        respuestas.add(simple('Nombre completo', base[0].Contacto_Nombre__c, 'Texto'));
        respuestas.add(simple('Correo electrónico', base[0].Contacto_Correo__c, 'Correo'));

        List<Pregunta_Central__mdt> preguntas = [
            SELECT Texto__c, Tipo_Respuesta__c, Campo_Origen__c, Escala_Max__c, Activa__c
            FROM Pregunta_Central__mdt WHERE Definicion__c = :base[0].Definicion__c ORDER BY Orden__c ASC
        ];
        Boolean hayActivas = false;
        for (Pregunta_Central__mdt p : preguntas) {
            hayActivas = hayActivas || p.Activa__c == true;
        }
        Map<String, Respuesta_Encuesta__c> porClave = new Map<String, Respuesta_Encuesta__c>();
        for (Respuesta_Encuesta__c r : [
            SELECT Clave_Pregunta__c, Valor_Numerico__c, Valor_Texto__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :encuestaId WITH USER_MODE
        ]) {
            porClave.put(r.Clave_Pregunta__c, r);
        }
        for (Pregunta_Central__mdt p : preguntas) {
            if (hayActivas && p.Activa__c != true) {
                continue;
            }
            Respuesta r = new Respuesta();
            r.texto = p.Texto__c;
            r.tipoRespuesta = p.Tipo_Respuesta__c;
            r.escalaMax = p.Escala_Max__c == null || p.Escala_Max__c == 0 ? null : p.Escala_Max__c.intValue();
            Respuesta_Encuesta__c guardada = porClave.get(p.Campo_Origen__c);
            if (guardada != null) {
                r.valor = guardada.Valor_Numerico__c != null
                    ? guardada.Valor_Numerico__c.stripTrailingZeros().toPlainString()
                    : (guardada.Valor_Texto__c == null ? null : guardada.Valor_Texto__c.replace(';', ', '));
            }
            respuestas.add(r);
        }
        return respuestas;
    }

    private static Respuesta simple(String texto, String valor, String tipo) {
        Respuesta r = new Respuesta();
        r.texto = texto;
        r.valor = valor;
        r.tipoRespuesta = tipo;
        return r;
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
        Decimal exacto = EncuestaCESatisfaccion.indicadorExacto(e);
        return exacto == null ? null : redondear(exacto);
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