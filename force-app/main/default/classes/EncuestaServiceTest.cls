/**
 * @description Pruebas del servicio, el controlador y la acción del flow. Usan las definiciones reales (Mes 3, 6, 9) del
 * metadata desplegado, así que también avisan si alguien rompe su configuración.
 */
@IsTest
private class EncuestaServiceTest {
    @TestSetup
    static void acceso() {
        EncuestaTestAcceso.asignar();
    }

    private static Programa_de_Acompa_amiento__c crearPrograma(String nombre, String correo) {
        Account cuenta = new Account(Name = nombre);
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = correo, AccountId = cuenta.Id);
        insert contacto;
        Opportunity op = new Opportunity(Name = 'Op ' + nombre, AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        Programa_de_Acompa_amiento__c p = new Programa_de_Acompa_amiento__c(
            Name = 'Programa ' + nombre, Oportunidad__c = op.Id, CuentaAsociada__c = cuenta.Id, Contacto__c = contacto.Id
        );
        insert p;
        return p;
    }

    private static Encuesta__c crearEncuesta(String definicion) {
        Programa_de_Acompa_amiento__c p = crearPrograma('Acme' + definicion, 'ana.' + definicion.replace(' ', '') + '@acme.test');
        EncuestaService.ResultadoCreacion r = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, definicion, null, false);
        Assert.isTrue(r.errores.isEmpty(), String.valueOf(r.errores));
        return [SELECT Id, Token__c, Programa__c FROM Encuesta__c WHERE Id = :r.encuestas.get(p.Id).Id];
    }

    private static Map<String, Object> mes3Completo() {
        return new Map<String, Object>{
            'objetivos' => new Map<String, Object>{ 'valor' => 'Sí', 'frases' => new List<Object>{ 'Adopción del equipo' }, 'comentario' => 'Todo bien' },
            'sesion' => new Map<String, Object>{ 'puntaje' => 7, 'frases' => new List<Object>{ 'Sesión muy corta' } },
            'ejecutivo' => new Map<String, Object>{ 'puntaje' => 10 },
            'nps' => new Map<String, Object>{ 'puntaje' => 9 }
        };
    }

    /** Igual que el LWC: las respuestas viajan como JSON en texto. */
    private static EncuestaDto.Resultado enviar(String token, Map<String, Object> respuestas, String nombre) {
        return EncuestaController.enviarRespuestas(token, JSON.serialize(respuestas), nombre);
    }

    @IsTest
    static void jsonIlegibleNoGuardaNada() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c e = crearEncuesta('Mes 3');
        Assert.isFalse(EncuestaController.enviarRespuestas(e.Token__c, '{no es json', null).exito);
        Assert.areEqual(EncuestaDto.LISTA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
    }
    }

    @IsTest
    static void tokenesDistintosYDe64Hex() {
        System.runAs(EncuestaTestAcceso.actual()) {
        String a = EncuestaService.generarToken();
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', a));
        Assert.areNotEqual(a, EncuestaService.generarToken());
    }
    }

    @IsTest
    static void vistaTraeLasPantallasDeLaDefinicion() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c e = crearEncuesta('Mes 3');
        EncuestaDto.Vista v = EncuestaController.obtenerEncuesta(e.Token__c);
        Assert.areEqual(EncuestaDto.LISTA, v.estado);
        List<Object> pantallas = (List<Object>) v.definicion.get('pantallas');
        Assert.areEqual(4, pantallas.size());
        Assert.areEqual('objetivos', ((Map<String, Object>) pantallas[0]).get('codigo'));
        Assert.areEqual('OPCIONES', ((Map<String, Object>) pantallas[0]).get('tipo'));
        Assert.areEqual('Acme' + 'Mes 3', v.cliente.empresa);
    }
    }

    @IsTest
    static void vistaDeMes6YMes9() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Assert.areEqual(4, ((List<Object>) EncuestaController.obtenerEncuesta(crearEncuesta('Mes 6').Token__c).definicion.get('pantallas')).size());
        Assert.areEqual(4, ((List<Object>) EncuestaController.obtenerEncuesta(crearEncuesta('Mes 9').Token__c).definicion.get('pantallas')).size());
    }
    }

    @IsTest
    static void tokenInvalidoNoRevelaNada() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta('x').estado);
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta('a'.repeat(64)).estado);
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta(null).estado);
    }
    }

    @IsTest
    static void guardaUnaFilaPorPreguntaPuntajeYCategoria() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c e = crearEncuesta('Mes 3');
        EncuestaDto.Resultado r = enviar(e.Token__c, mes3Completo(), 'Ana María');
        Assert.isTrue(r.exito, String.valueOf(r.errores) + r.mensaje);

        Encuesta__c guardada = [SELECT Estatus__c, Puntaje__c, Categoria__c, Nivel_Satisfaccion__c, Nombre_Respondiente__c, Fecha_Respuesta__c FROM Encuesta__c WHERE Id = :e.Id];
        Assert.areEqual('Contestada', guardada.Estatus__c);
        Assert.areEqual(9, guardada.Puntaje__c, 'El puntaje es solo la pregunta NPS');
        Assert.areEqual('Promotor', guardada.Categoria__c);
        Assert.areEqual('Ana María', guardada.Nombre_Respondiente__c);
        Assert.isNotNull(guardada.Fecha_Respuesta__c);

        Map<String, Respuesta_Encuesta__c> filas = new Map<String, Respuesta_Encuesta__c>();
        for (Respuesta_Encuesta__c f : [SELECT Clave_Pregunta__c, Valor_Numerico__c, Valor_Texto__c, Frases__c, Comentario__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id]) {
            filas.put(f.Clave_Pregunta__c, f);
        }
        Assert.areEqual(4, filas.size());
        Assert.areEqual('Sí', filas.get('objetivos').Valor_Texto__c);
        Assert.areEqual('Sí', [SELECT Opcion__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'objetivos'].Opcion__c, 'La opción elegida también va en un texto corto agrupable');
        Assert.areEqual('Adopción del equipo', filas.get('objetivos').Frases__c);
        Assert.areEqual('Todo bien', filas.get('objetivos').Comentario__c);
        Assert.areEqual(7, filas.get('sesion').Valor_Numerico__c);
    }
    }

    @IsTest
    static void categoriaDetractorYPasivo() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Map<String, Object> r = mes3Completo();
        r.put('nps', new Map<String, Object>{ 'puntaje' => 6 });
        Encuesta__c e = crearEncuesta('Mes 3');
        Assert.isTrue(enviar(e.Token__c, r, null).exito);
        Assert.areEqual('Detractor', [SELECT Categoria__c FROM Encuesta__c WHERE Id = :e.Id].Categoria__c);
    }
    }

    @IsTest
    static void mes6AceptaMultipleYNecesidadesOpcional() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c e = crearEncuesta('Mes 6');
        Map<String, Object> r = new Map<String, Object>{
            'sesion' => new Map<String, Object>{ 'puntaje' => 8 },
            'ejecutivo' => new Map<String, Object>{ 'puntaje' => 8 },
            'nps' => new Map<String, Object>{ 'puntaje' => 8 }
        };
        Assert.isTrue(enviar(e.Token__c, r, null).exito, 'necesidades es opcional');
        Assert.areEqual('Pasivo', [SELECT Categoria__c FROM Encuesta__c WHERE Id = :e.Id].Categoria__c);
    }
    }

    @IsTest
    static void rechazaObligatoriasOpcionesYFrasesInvalidas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c e = crearEncuesta('Mes 3');
        Map<String, Object> r = new Map<String, Object>{
            'objetivos' => new Map<String, Object>{ 'valor' => 'Tal vez' },
            'sesion' => new Map<String, Object>{ 'puntaje' => 11 },
            'ejecutivo' => new Map<String, Object>{ 'puntaje' => 10, 'frases' => new List<Object>{ 'Sesión muy corta' } }
        };
        EncuestaDto.Resultado res = enviar(e.Token__c, r, null);
        Assert.isFalse(res.exito);
        Assert.isTrue(res.errores.containsKey('objetivos'));
        Assert.isTrue(res.errores.containsKey('sesion'));
        Assert.isTrue(res.errores.containsKey('ejecutivo'), 'Una frase de mejora no vale con 10');
        Assert.isTrue(res.errores.containsKey('nps'), 'Obligatoria sin respuesta');
        Assert.areEqual(0, [SELECT COUNT() FROM Respuesta_Encuesta__c]);
        Assert.areEqual('Pendiente', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :e.Id].Estatus__c);
    }
    }

    @IsTest
    static void unEnlaceSeContestaUnaSolaVez() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c e = crearEncuesta('Mes 3');
        Assert.isTrue(enviar(e.Token__c, mes3Completo(), null).exito);
        EncuestaDto.Resultado otra = enviar(e.Token__c, mes3Completo(), null);
        Assert.isFalse(otra.exito);
        Assert.areEqual(EncuestaDto.CONTESTADA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
        Assert.areEqual(4, [SELECT COUNT() FROM Respuesta_Encuesta__c]);
    }
    }

    @IsTest
    static void enlaceVencidoNoSirve() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c e = crearEncuesta('Mes 3');
        update new Encuesta__c(Id = e.Id, Fecha_Expiracion__c = Datetime.now().addDays(-1));
        Assert.areEqual(EncuestaDto.EXPIRADA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
        Assert.isFalse(enviar(e.Token__c, mes3Completo(), null).exito);
    }
    }

    @IsTest
    static void unEnlaceNuevoReemplazaAlAnteriorSinContestar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Programa_de_Acompa_amiento__c p = crearPrograma('Acme', 'ana@acme.test');
        Encuesta__c primera = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, 'Mes 3', null, false).encuestas.get(p.Id);
        Encuesta__c reutilizada = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, 'Mes 3', null, false).encuestas.get(p.Id);
        Assert.areEqual(primera.Id, reutilizada.Id, 'Sin forzar, se reutiliza');
        Encuesta__c segunda = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, 'Mes 3', null, true).encuestas.get(p.Id);
        Assert.areNotEqual(primera.Id, segunda.Id);
        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :primera.Id].Estatus__c);
    }
    }

    @IsTest
    static void sinCorreoOEncuestaInexistenteDaError() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Programa_de_Acompa_amiento__c sinCorreo = crearPrograma('SinCorreo', null);
        EncuestaService.ResultadoCreacion r = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ sinCorreo.Id }, 'Mes 3', null, false);
        Assert.isTrue(r.errores.containsKey(sinCorreo.Id));
        Assert.isTrue(EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ sinCorreo.Id }, 'No existe', null, false).errores.containsKey(sinCorreo.Id));
    }
    }

    @IsTest
    static void flowActionCreaEncuestaYEnlace() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Programa_de_Acompa_amiento__c p = crearPrograma('Acme', 'ana@acme.test');
        EncuestaFlowAction.Solicitud s = new EncuestaFlowAction.Solicitud();
        s.programaId = p.Id;
        s.tipo = 'Mes 9';
        EncuestaFlowAction.Respuesta r = EncuestaFlowAction.crear(new List<EncuestaFlowAction.Solicitud>{ s })[0];
        Assert.isTrue(r.exito, 'exito=' + r.exito + ' error=' + r.error + ' enlace=' + r.enlace);
        Assert.isTrue(Pattern.matches('https://.+/encuestas/\\?t=[0-9a-f]{64}', r.enlace));
        Encuesta__c e = [SELECT Estatus__c, Fecha_Envio__c, Definicion__c FROM Encuesta__c WHERE Programa__c = :p.Id];
        Assert.areEqual('Enviada', e.Estatus__c);
        Assert.areEqual('Mes 9', e.Definicion__c);
        Assert.areEqual(r.enlace, [SELECT Enlace_Encuesta__c FROM Programa_de_Acompa_amiento__c WHERE Id = :p.Id].Enlace_Encuesta__c);
        // Segunda corrida: mismo enlace, misma fecha de envío.
        Assert.areEqual(r.enlace, EncuestaFlowAction.crear(new List<EncuestaFlowAction.Solicitud>{ s })[0].enlace);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Programa__c = :p.Id]);
    }
    }

    // ------------------------------------------------------------------ Satisfacción (Centro de Especialidad)

    private static Capacitaci_n__c crearCapacitacion(String solucion, String correo) {
        Account cuenta = new Account(Name = 'Cuenta ' + solucion);
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Luis', LastName = 'Gómez', Email = correo, AccountId = cuenta.Id);
        insert contacto;
        Opportunity op = new Opportunity(Name = 'Op ' + solucion, AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        Capacitaci_n__c c = new Capacitaci_n__c(
            Name = 'Capacitación ' + solucion, Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = contacto.Id, Soluci_n_Adquirida__c = solucion
        );
        insert c;
        return c;
    }

    private static Delivery_y_Desarrollo__c crearImplementacion(String correo) {
        Account cuenta = new Account(Name = 'Cuenta impl');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Eva', LastName = 'Soto', Email = correo, AccountId = cuenta.Id);
        insert contacto;
        Opportunity op = new Opportunity(Name = 'Op impl', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        Delivery_y_Desarrollo__c d = new Delivery_y_Desarrollo__c(Name = 'Proyecto Alfa', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = contacto.Id);
        insert d;
        return d;
    }

    private static Encuesta__c crearSatisfaccion(Id registroId, String definicion) {
        EncuestaService.ResultadoCreacion r = EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ registroId }, definicion, null, false);
        Assert.isTrue(r.errores.isEmpty(), String.valueOf(r.errores));
        return [SELECT Id, Token__c FROM Encuesta__c WHERE Id = :r.encuestas.get(registroId).Id];
    }

    private static Capacitaci_n__c capacitacionConContacto() {
        return crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
    }

    /** Respuestas de una sección: { clave de pregunta: valor }. */
    private static Map<String, Object> seccion(Map<String, Object> respuestas) {
        return new Map<String, Object>{ 'respuestas' => respuestas };
    }

    private static Map<String, Object> cierre(Map<String, Object> respuestas, String comentario) {
        Map<String, Object> c = new Map<String, Object>{ 'respuestas' => respuestas };
        if (comentario != null) {
            c.put('comentario', comentario);
        }
        return c;
    }

    /** Capacitación completa: asistencia, 4 secciones (todas las preguntas con `nota`) y cierre. */
    private static Map<String, Object> capacitacionCompleta(Integer nota) {
        return new Map<String, Object>{
            'asistencia' => seccion(new Map<String, Object>{ 'puntual' => 'Sí', 'completa' => 'Sí' }),
            'contenido' => seccion(new Map<String, Object>{ 'c1' => nota, 'c2' => nota }),
            'especialista' => seccion(new Map<String, Object>{ 'e1' => nota, 'e2' => nota }),
            'organizacion' => seccion(new Map<String, Object>{ 'o1' => nota, 'o2' => nota }),
            'aprendizaje' => seccion(new Map<String, Object>{ 'a1' => nota, 'a2' => nota }),
            'cierre' => cierre(new Map<String, Object>{ 'sat' => 8 }, 'Todo bien')
        };
    }

    /** Implementación o proyecto completo: 3 secciones (todas las preguntas con `nota`) y cierre. */
    private static Map<String, Object> implementacionCompleta(Integer nota) {
        return new Map<String, Object>{
            'asesoria' => seccion(new Map<String, Object>{ 'a1' => nota, 'a2' => nota }),
            'seguimiento' => seccion(new Map<String, Object>{ 'seg1' => nota, 'seg2' => nota }),
            'resultados' => seccion(new Map<String, Object>{ 'r1' => nota, 'r2' => nota, 'r3' => nota }),
            'cierre' => cierre(new Map<String, Object>{ 'sat' => 9, 'volver' => 10 }, null)
        };
    }

    private static Map<String, Object> mejora(Map<String, Object> aspectosPorSeccion) {
        return new Map<String, Object>{ 'aspectos' => aspectosPorSeccion };
    }

    @IsTest
    static void dimensionesGuardaPromedioPorSeccionPuntajeYUnaFilaPorPregunta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Map<String, Object> r = capacitacionCompleta(10);
        r.put('contenido', seccion(new Map<String, Object>{ 'c1' => 10, 'c2' => 9 }));
        r.put('especialista', seccion(new Map<String, Object>{ 'e1' => 8, 'e2' => 8 }));
        r.put('aprendizaje', seccion(new Map<String, Object>{ 'a1' => 9, 'a2' => 9 }));
        EncuestaDto.Resultado res = enviar(e.Token__c, r, null);
        Assert.isTrue(res.exito, String.valueOf(res.errores) + res.mensaje);

        Encuesta__c g = [SELECT Estatus__c, Puntaje__c, Categoria__c FROM Encuesta__c WHERE Id = :e.Id];
        Assert.areEqual('Contestada', g.Estatus__c);
        Assert.areEqual(9.1, g.Puntaje__c, 'Promedio de las 4 secciones (9.5, 8, 10 y 9); el cierre no entra');
        Assert.isNull(g.Categoria__c, 'Las encuestas por dimensiones no tienen NPS');

        Assert.areEqual(9.5, [SELECT Valor_Numerico__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'contenido'].Valor_Numerico__c);
        Assert.areEqual(11, [SELECT COUNT() FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c LIKE '%_pregunta'], '2 de asistencia, 8 de las secciones y 1 del cierre');
        Respuesta_Encuesta__c detalle = [SELECT Grupo__c, Pregunta__c, Valor_Numerico__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'especialista_pregunta' ORDER BY Id LIMIT 1];
        Assert.areEqual('Especialista', detalle.Grupo__c);
        Assert.areEqual(8, detalle.Valor_Numerico__c);
        Assert.areEqual('Sí · Sí', [SELECT Valor_Texto__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'asistencia'].Valor_Texto__c);
        Respuesta_Encuesta__c cierreFila = [SELECT Comentario__c, Valor_Numerico__c, Valor_Texto__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'cierre'];
        Assert.areEqual('Todo bien', cierreFila.Comentario__c);
        Assert.isNull(cierreFila.Valor_Numerico__c, 'El cierre no entra al índice: no lleva promedio');
        Assert.areEqual('8', cierreFila.Valor_Texto__c);
    }
    }

    @IsTest
    static void mejoraGuardaAspectosSoloDeLasSeccionesQueBajaron() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = capacitacionConContacto();
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Map<String, Object> r = capacitacionCompleta(10);
        r.put('aprendizaje', seccion(new Map<String, Object>{ 'a1' => 6, 'a2' => 7 }));
        r.put('mejora', mejora(new Map<String, Object>{ 'aprendizaje' => new List<Object>{ 'Comprender el tema', 'Aplicarlo por mi cuenta', 'Comprender el tema' } }));
        EncuestaDto.Resultado res = enviar(e.Token__c, r, null);
        Assert.isTrue(res.exito, String.valueOf(res.errores) + res.mensaje);

        List<Respuesta_Encuesta__c> filas = [SELECT Grupo__c, Opcion__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'mejora_mejora' ORDER BY Opcion__c];
        Assert.areEqual(2, filas.size(), 'Una fila por aspecto, sin repetir');
        Assert.areEqual('Aprendizaje y aplicación', filas[0].Grupo__c);
        Assert.areEqual('Aplicarlo por mi cuenta', filas[0].Opcion__c);
        Respuesta_Encuesta__c pregunta = [SELECT Valor_Texto__c, Frases__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'mejora'];
        Assert.areEqual('Aprendizaje y aplicación', pregunta.Valor_Texto__c);
        Assert.isTrue(pregunta.Frases__c.contains('Aprendizaje y aplicación: Comprender el tema, Aplicarlo por mi cuenta'));
    }
    }

    @IsTest
    static void mejoraRechazaAspectosDeSeccionesQueNoBajaronOInventados() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = capacitacionConContacto();
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Map<String, Object> base = capacitacionCompleta(10);
        base.put('aprendizaje', seccion(new Map<String, Object>{ 'a1' => 6, 'a2' => 6 }));
        List<Map<String, Object>> malas = new List<Map<String, Object>>{
            mejora(new Map<String, Object>{ 'contenido' => new List<Object>{ 'Temario' } }), // contenido sacó 10: no pide mejora
            mejora(new Map<String, Object>{ 'aprendizaje' => new List<Object>{ 'Inventado' } }),
            mejora(new Map<String, Object>{ 'aprendizaje' => new List<Object>{ 'Temario' } }), // aspecto de otra sección
            mejora(new Map<String, Object>{ 'otra' => new List<Object>{ 'Temario' } })
        };
        for (Map<String, Object> mala : malas) {
            Map<String, Object> r = base.clone();
            r.put('mejora', mala);
            Assert.isTrue(enviar(e.Token__c, r, null).errores.containsKey('mejora'), String.valueOf(mala));
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Respuesta_Encuesta__c], 'Con un error no se guarda nada');
        Assert.areEqual('Pendiente', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :e.Id].Estatus__c);
    }
    }

    @IsTest
    static void unaSeccionConPromedioDeNueveYMedioOMenosPideMejoraYUnaDeDiezNo() {
        Capacitaci_n__c c = capacitacionConContacto();
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Map<String, Object> r = capacitacionCompleta(10);
        r.put('aprendizaje', seccion(new Map<String, Object>{ 'a1' => 10, 'a2' => 9 })); // promedio 9.5: SÍ pide mejora
        r.put('mejora', mejora(new Map<String, Object>{ 'aprendizaje' => new List<Object>{ 'Comprender el tema' } }));
        Assert.isFalse(enviar(e.Token__c, r, null).errores.containsKey('mejora'), 'Con 9.5 de promedio la sección sí pide mejora');
    }

    @IsTest
    static void unaSeccionConPromedioDeDiezNoPideMejora() {
        Capacitaci_n__c c = capacitacionConContacto();
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Map<String, Object> r = capacitacionCompleta(10);
        r.put('mejora', mejora(new Map<String, Object>{ 'aprendizaje' => new List<Object>{ 'Comprender el tema' } }));
        Assert.isTrue(enviar(e.Token__c, r, null).errores.containsKey('mejora'), 'Con 10 de promedio la sección no pide mejora');
    }

    @IsTest
    static void sinSeccionesBajasElPasoDeMejoraNoSeEnviaYLaEncuestaSeGuarda() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        Encuesta__c e = crearSatisfaccion(d.Id, 'Satisfacción Proyecto');
        EncuestaDto.Resultado res = enviar(e.Token__c, implementacionCompleta(10), null);
        Assert.isTrue(res.exito, String.valueOf(res.errores) + res.mensaje);
        Assert.areEqual(10, [SELECT Puntaje__c FROM Encuesta__c WHERE Id = :e.Id].Puntaje__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c LIKE 'mejora%']);
        Assert.areEqual([SELECT Name FROM Delivery_y_Desarrollo__c WHERE Id = :d.Id].Name, [SELECT Referencia__c FROM Encuesta__c WHERE Id = :e.Id].Referencia__c);
    }
    }

    @IsTest
    static void laImplementacionPuntuaConTresSeccionesIguales() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        Encuesta__c e = crearSatisfaccion(d.Id, 'Satisfacción Implementación');
        Map<String, Object> r = implementacionCompleta(10);
        r.put('asesoria', seccion(new Map<String, Object>{ 'a1' => 8, 'a2' => 9 })); // 8.5
        r.put('resultados', seccion(new Map<String, Object>{ 'r1' => 9, 'r2' => 9, 'r3' => 8 })); // 8.667
        r.put('mejora', mejora(new Map<String, Object>{ 'asesoria' => new List<Object>{ 'Dominio de la solución' }, 'resultados' => new List<Object>{ 'Dashboard de resultados' } }));
        Assert.isTrue(enviar(e.Token__c, r, null).exito);
        Assert.areEqual(9.1, [SELECT Puntaje__c FROM Encuesta__c WHERE Id = :e.Id].Puntaje__c, '(8.5 + 10 + 8.667) / 3');
        Assert.areEqual(2, [SELECT COUNT() FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'mejora_mejora']);
    }
    }

    @IsTest
    static void unaSeccionExigeTodasSusPreguntasYElRangoDeCeroADiez() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = capacitacionConContacto();
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Map<String, Object> base = capacitacionCompleta(10);
        List<Object> invalidos = new List<Object>{ 11, -1, 4.5, 'abc' };
        for (Object invalido : invalidos) {
            Map<String, Object> r = base.clone();
            r.put('contenido', seccion(new Map<String, Object>{ 'c1' => invalido, 'c2' => 10 }));
            Assert.isTrue(enviar(e.Token__c, r, null).errores.containsKey('contenido'), 'No debe aceptar ' + invalido);
        }
        Map<String, Object> incompleta = base.clone();
        incompleta.put('contenido', seccion(new Map<String, Object>{ 'c1' => 10 }));
        Assert.isTrue(enviar(e.Token__c, incompleta, null).errores.containsKey('contenido'), 'Faltó una pregunta de la sección');
        Map<String, Object> desconocida = base.clone();
        desconocida.put('contenido', seccion(new Map<String, Object>{ 'c1' => 10, 'c2' => 10, 'zzz' => 10 }));
        Assert.isTrue(enviar(e.Token__c, desconocida, null).errores.containsKey('contenido'));
        Map<String, Object> asistencia = base.clone();
        asistencia.put('asistencia', seccion(new Map<String, Object>{ 'puntual' => 'Quizás', 'completa' => 'Sí' }));
        Assert.isTrue(enviar(e.Token__c, asistencia, null).errores.containsKey('asistencia'));
        Map<String, Object> sinCierre = base.clone();
        sinCierre.remove('cierre');
        Assert.isTrue(enviar(e.Token__c, sinCierre, null).errores.containsKey('cierre'), 'El cierre es obligatorio');
        Assert.areEqual('Pendiente', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :e.Id].Estatus__c, 'Con cualquier error no se guarda nada');

        // El 0 sí vale (la escala de las secciones es de 0 a 10) y baja el puntaje.
        Map<String, Object> ceros = capacitacionCompleta(0);
        Assert.isTrue(enviar(e.Token__c, ceros, null).exito);
        Assert.areEqual(0, [SELECT Puntaje__c FROM Encuesta__c WHERE Id = :e.Id].Puntaje__c);
    }
    }

    @IsTest
    static void elComentarioDelCierreTieneLimite() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = capacitacionConContacto();
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Map<String, Object> r = capacitacionCompleta(10);
        r.put('cierre', cierre(new Map<String, Object>{ 'sat' => 8 }, 'x'.repeat(3001)));
        Assert.isTrue(enviar(e.Token__c, r, null).errores.containsKey('cierre'));
    }
    }

    @IsTest
    static void lasTresEncuestasTraenSusPantallasYElPasoDeMejoraConsuUmbral() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Map<String, Integer> pantallasEsperadas = new Map<String, Integer>{ 'Satisfacción Capacitación' => 7, 'Satisfacción Implementación' => 5, 'Satisfacción Proyecto' => 5 };
        Capacitaci_n__c c = capacitacionConContacto();
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        for (String def : pantallasEsperadas.keySet()) {
            Encuesta__c e = crearSatisfaccion(def == 'Satisfacción Capacitación' ? c.Id : d.Id, def);
            List<Object> pantallas = (List<Object>) EncuestaController.obtenerEncuesta(e.Token__c).definicion.get('pantallas');
            Assert.areEqual(pantallasEsperadas.get(def), pantallas.size(), def);
            Map<String, Object> mejora = (Map<String, Object>) pantallas[pantallas.size() - 2];
            Assert.areEqual('MEJORA', mejora.get('tipo'), def);
            Assert.areEqual(9.5, Decimal.valueOf(String.valueOf(mejora.get('umbral'))), def);
            Assert.isFalse(((List<Object>) mejora.get('secciones')).isEmpty(), def);
            Map<String, Object> ultima = (Map<String, Object>) pantallas[pantallas.size() - 1];
            Assert.areEqual('DIMENSION', ultima.get('tipo'), def);
            Assert.areEqual(true, ultima.get('comentario'), 'El comentario opcional va en el cierre');
        }
    }
    }

    @IsTest
    static void expressSeCreaDesdeLaCapacitacionConSusDatos() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
        Encuesta__c e = crearSatisfaccion(c.Id, 'Satisfacción Capacitación');
        Encuesta__c g = [SELECT Definicion__c, Area_Proceso__c, Capacitacion__c, Referencia__c, Contacto__c, Cuenta__c, Solucion__c, Fecha_Expiracion__c FROM Encuesta__c WHERE Id = :e.Id];
        Assert.areEqual('Centro de Especialidad', g.Area_Proceso__c);
        Assert.areEqual(c.Id, g.Capacitacion__c);
        Assert.areEqual([SELECT Name FROM Capacitaci_n__c WHERE Id = :c.Id].Name, g.Referencia__c, 'La referencia es el nombre del registro');
        Assert.areEqual(c.Contacto__c, g.Contacto__c);
        Assert.areEqual('Entorno+ Clima', g.Solucion__c);
        Datetime esperada = EncuestaToques.sumarDiasHabiles(Datetime.now(), 9);
        Assert.isTrue(g.Fecha_Expiracion__c > esperada.addMinutes(-10) && g.Fecha_Expiracion__c < esperada.addMinutes(10), 'Vigencia de 9 días hábiles');
        EncuestaDto.Vista v = EncuestaController.obtenerEncuesta(e.Token__c);
        Assert.areEqual('Especialista', v.cliente.rolConsultor);
        Assert.areEqual('Capacitación', v.cliente.etiquetaReferencia);
        Assert.areEqual(7, ((List<Object>) v.definicion.get('pantallas')).size(), 'Asistencia, 4 secciones, mejora y cierre');
    }
    }

    @IsTest
    static void expressSeReutilizaYElEnlaceNuevoReemplazaAlAnterior() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
        Id primera = EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Satisfacción Capacitación', null, false).encuestas.get(c.Id).Id;
        Assert.areEqual(primera, EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Satisfacción Capacitación', null, false).encuestas.get(c.Id).Id);
        Id segunda = EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Satisfacción Capacitación', null, true).encuestas.get(c.Id).Id;
        Assert.areNotEqual(primera, segunda);
        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :primera].Estatus__c);
    }
    }

    @IsTest
    static void expressRechazaRegistroDeOtroTipoSinContactoOEncuestaInexistente() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion('Evou', 'luis@acme.test');
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ d.Id }, 'Satisfacción Capacitación', null, false).errores.containsKey(d.Id), 'Una implementación no se contesta como capacitación');
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Satisfacción Proyecto', null, false).errores.containsKey(c.Id));
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Mes 3', null, false).errores.containsKey(c.Id), 'Mes 3 es de programas, no de capacitaciones');
        Assert.isTrue(EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ c.Id }, 'Satisfacción Capacitación', null, false).errores.containsKey(c.Id));
        update new Contact(Id = c.Contacto__c, Email = null);
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Satisfacción Capacitación', null, false).errores.containsKey(c.Id));
    }
    }

    @IsTest
    static void opcionMultipleValidaLaListaYLosEstadosDelEnlaceTienenMensaje() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Map<String, Object> base = new Map<String, Object>{
            'sesion' => new Map<String, Object>{ 'puntaje' => 8 }, 'ejecutivo' => new Map<String, Object>{ 'puntaje' => 8 }, 'nps' => new Map<String, Object>{ 'puntaje' => 8 }
        };
        Encuesta__c e = crearEncuesta('Mes 6');
        base.put('necesidades', new Map<String, Object>{ 'valores' => new List<Object>{ 'Clima', 'Inventada' } });
        Assert.isTrue(enviar(e.Token__c, base, null).errores.containsKey('necesidades'));
        base.put('necesidades', new Map<String, Object>{ 'valores' => new List<Object>{ 'Clima', 'NOM-035' } });
        Assert.isTrue(enviar(e.Token__c, base, null).exito);
        Assert.areEqual('Clima;NOM-035', [SELECT Valor_Texto__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'necesidades'].Valor_Texto__c);
        List<Respuesta_Encuesta__c> opciones = [SELECT Opcion__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'necesidades_opcion' ORDER BY Opcion__c];
        Assert.areEqual(2, opciones.size(), 'Una fila por opción elegida, para contarlas en reportes');
        Assert.areEqual('Clima', opciones[0].Opcion__c);
        Assert.areEqual('NOM-035', opciones[1].Opcion__c);

        Encuesta__c reemplazada = crearEncuesta('Mes 3');
        update new Encuesta__c(Id = reemplazada.Id, Estatus__c = 'Reemplazada');
        Assert.areEqual(EncuestaDto.REEMPLAZADA, EncuestaController.obtenerEncuesta(reemplazada.Token__c).estado);
        Assert.isTrue(enviar(reemplazada.Token__c, mes3Completo(), null).mensaje.contains('reemplazado'));
        Assert.isTrue(enviar('x', mes3Completo(), null).mensaje.contains('No encontramos'));
    }
    }

    @IsTest
    static void losAspectosMalFormadosSeIgnoran() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Assert.isTrue(EncuestaService.aspectosDe(new Map<String, Object>{ 'aspectos' => 'no es una lista' }, null).isEmpty());
        Assert.isTrue(EncuestaService.aspectosDe(new Map<String, Object>{ 'aspectos' => new List<Object>{ 'texto suelto' } }, null).isEmpty());
        Assert.isTrue(EncuestaService.aspectosDe(new Map<String, Object>(), null).isEmpty());
    }
    }

    @IsTest
    static void laEscalaEsDe1a10EnTodasLasEncuestas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Assert.areEqual(1, EncuestaService.PUNTAJE_MIN);
        Assert.areEqual(10, EncuestaService.PUNTAJE_MAX);
        // Estrellas (Mes 3, NPS): 0, 11, negativos, decimales y texto no valen y no guardan nada; el 10 sí vale.
        Encuesta__c mes3 = crearEncuesta('Mes 3');
        for (Object invalido : new List<Object>{ 0, 11, -1, 4.5, 'abc' }) {
            Map<String, Object> mala = mes3Completo();
            mala.put('nps', new Map<String, Object>{ 'puntaje' => invalido });
            EncuestaDto.Resultado res = enviar(mes3.Token__c, mala, null);
            Assert.isFalse(res.exito, 'No debe aceptar ' + invalido);
            Assert.isTrue(res.errores.containsKey('nps'));
        }
        Assert.areEqual('Pendiente', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :mes3.Id].Estatus__c, 'Con un puntaje inválido no se guarda nada');
        Map<String, Object> r = mes3Completo();
        r.put('nps', new Map<String, Object>{ 'puntaje' => 10 });
        Assert.isTrue(enviar(mes3.Token__c, r, null).exito);
        Assert.areEqual(10, [SELECT Puntaje__c FROM Encuesta__c WHERE Id = :mes3.Id].Puntaje__c);
    }
    }
    @IsTest
    static void elNombreQueSeMuestraNuncaEsSoloElId() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Id id = '001000000000001AAA';
        Assert.areEqual('Cuenta X · Evou', EncuestaService.nombreVisible(id, '001000000000001', 'Cuenta X', 'Evou'), 'Si el nombre es solo el Id (15 caracteres)');
        Assert.areEqual('Cuenta X · Evou', EncuestaService.nombreVisible(id, '001000000000001AAA', 'Cuenta X', 'Evou'), 'Si es el Id completo');
        Assert.areEqual('Cuenta X · Evou', EncuestaService.nombreVisible(id, null, 'Cuenta X', 'Evou'), 'Si viene vacío');
        Assert.areEqual('Acme Entorno+ Pagada 00123', EncuestaService.nombreVisible(id, 'Acme Entorno+ Pagada 00123', 'Cuenta X', 'Evou'), 'Un nombre de verdad se respeta');
    }
    }
}