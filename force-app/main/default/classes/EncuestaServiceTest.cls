/**
 * @description Pruebas del servicio, el controlador y la acción del flow. Usan las definiciones reales (Mes 3, 6, 9) del
 * metadata desplegado, así que también avisan si alguien rompe su configuración.
 */
@IsTest
private class EncuestaServiceTest {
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
        Encuesta__c e = crearEncuesta('Mes 3');
        Assert.isFalse(EncuestaController.enviarRespuestas(e.Token__c, '{no es json', null).exito);
        Assert.areEqual(EncuestaDto.LISTA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
    }

    @IsTest
    static void tokenesDistintosYDe64Hex() {
        String a = EncuestaService.generarToken();
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', a));
        Assert.areNotEqual(a, EncuestaService.generarToken());
    }

    @IsTest
    static void vistaTraeLasPantallasDeLaDefinicion() {
        Encuesta__c e = crearEncuesta('Mes 3');
        EncuestaDto.Vista v = EncuestaController.obtenerEncuesta(e.Token__c);
        Assert.areEqual(EncuestaDto.LISTA, v.estado);
        List<Object> pantallas = (List<Object>) v.definicion.get('pantallas');
        Assert.areEqual(4, pantallas.size());
        Assert.areEqual('objetivos', ((Map<String, Object>) pantallas[0]).get('codigo'));
        Assert.areEqual('OPCIONES', ((Map<String, Object>) pantallas[0]).get('tipo'));
        Assert.areEqual('Acme' + 'Mes 3', v.cliente.empresa);
    }

    @IsTest
    static void vistaDeMes6YMes9() {
        Assert.areEqual(4, ((List<Object>) EncuestaController.obtenerEncuesta(crearEncuesta('Mes 6').Token__c).definicion.get('pantallas')).size());
        Assert.areEqual(4, ((List<Object>) EncuestaController.obtenerEncuesta(crearEncuesta('Mes 9').Token__c).definicion.get('pantallas')).size());
    }

    @IsTest
    static void tokenInvalidoNoRevelaNada() {
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta('x').estado);
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta('a'.repeat(64)).estado);
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta(null).estado);
    }

    @IsTest
    static void guardaUnaFilaPorPreguntaPuntajeYCategoria() {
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

    @IsTest
    static void categoriaDetractorYPasivo() {
        Map<String, Object> r = mes3Completo();
        r.put('nps', new Map<String, Object>{ 'puntaje' => 6 });
        Encuesta__c e = crearEncuesta('Mes 3');
        Assert.isTrue(enviar(e.Token__c, r, null).exito);
        Assert.areEqual('Detractor', [SELECT Categoria__c FROM Encuesta__c WHERE Id = :e.Id].Categoria__c);
    }

    @IsTest
    static void mes6AceptaMultipleYNecesidadesOpcional() {
        Encuesta__c e = crearEncuesta('Mes 6');
        Map<String, Object> r = new Map<String, Object>{
            'sesion' => new Map<String, Object>{ 'puntaje' => 8 },
            'ejecutivo' => new Map<String, Object>{ 'puntaje' => 8 },
            'nps' => new Map<String, Object>{ 'puntaje' => 8 }
        };
        Assert.isTrue(enviar(e.Token__c, r, null).exito, 'necesidades es opcional');
        Assert.areEqual('Pasivo', [SELECT Categoria__c FROM Encuesta__c WHERE Id = :e.Id].Categoria__c);
    }

    @IsTest
    static void rechazaObligatoriasOpcionesYFrasesInvalidas() {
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

    @IsTest
    static void unEnlaceSeContestaUnaSolaVez() {
        Encuesta__c e = crearEncuesta('Mes 3');
        Assert.isTrue(enviar(e.Token__c, mes3Completo(), null).exito);
        EncuestaDto.Resultado otra = enviar(e.Token__c, mes3Completo(), null);
        Assert.isFalse(otra.exito);
        Assert.areEqual(EncuestaDto.CONTESTADA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
        Assert.areEqual(4, [SELECT COUNT() FROM Respuesta_Encuesta__c]);
    }

    @IsTest
    static void enlaceVencidoNoSirve() {
        Encuesta__c e = crearEncuesta('Mes 3');
        update new Encuesta__c(Id = e.Id, Fecha_Expiracion__c = Datetime.now().addDays(-1));
        Assert.areEqual(EncuestaDto.EXPIRADA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
        Assert.isFalse(enviar(e.Token__c, mes3Completo(), null).exito);
    }

    @IsTest
    static void unEnlaceNuevoReemplazaAlAnteriorSinContestar() {
        Programa_de_Acompa_amiento__c p = crearPrograma('Acme', 'ana@acme.test');
        Encuesta__c primera = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, 'Mes 3', null, false).encuestas.get(p.Id);
        Encuesta__c reutilizada = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, 'Mes 3', null, false).encuestas.get(p.Id);
        Assert.areEqual(primera.Id, reutilizada.Id, 'Sin forzar, se reutiliza');
        Encuesta__c segunda = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, 'Mes 3', null, true).encuestas.get(p.Id);
        Assert.areNotEqual(primera.Id, segunda.Id);
        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :primera.Id].Estatus__c);
    }

    @IsTest
    static void sinCorreoOEncuestaInexistenteDaError() {
        Programa_de_Acompa_amiento__c sinCorreo = crearPrograma('SinCorreo', null);
        EncuestaService.ResultadoCreacion r = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ sinCorreo.Id }, 'Mes 3', null, false);
        Assert.isTrue(r.errores.containsKey(sinCorreo.Id));
        Assert.isTrue(EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ sinCorreo.Id }, 'No existe', null, false).errores.containsKey(sinCorreo.Id));
    }

    @IsTest
    static void flowActionCreaEncuestaYEnlace() {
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

    // ------------------------------------------------------------------ Express (Centro de Especialidad)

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

    private static Encuesta__c crearExpress(Id registroId, String definicion) {
        EncuestaService.ResultadoCreacion r = EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ registroId }, definicion, null, false);
        Assert.isTrue(r.errores.isEmpty(), String.valueOf(r.errores));
        return [SELECT Id, Token__c FROM Encuesta__c WHERE Id = :r.encuestas.get(registroId).Id];
    }

    private static Map<String, Object> detalles(List<String> aspectos, Map<String, Object> temas, String comentario) {
        Map<String, Object> d = new Map<String, Object>{ 'valores' => aspectos, 'temas' => temas };
        if (comentario != null) {
            d.put('comentario', comentario);
        }
        return new Map<String, Object>{ 'especialista' => new Map<String, Object>{ 'puntaje' => 9 }, 'detalles' => d };
    }

    private static Set<String> temasDelAspecto(Map<String, Object> pantalla, String aspecto) {
        for (Object a : (List<Object>) pantalla.get('aspectos')) {
            Map<String, Object> m = (Map<String, Object>) a;
            if (m.get('nombre') == aspecto) {
                return new Set<String>((List<String>) m.get('temas'));
            }
        }
        return null;
    }

    @IsTest
    static void expressSeCreaDesdeLaCapacitacionConSusDatos() {
        Capacitaci_n__c c = crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
        Encuesta__c e = crearExpress(c.Id, 'Express Capacitación');
        Encuesta__c g = [SELECT Definicion__c, Area_Proceso__c, Capacitacion__c, Referencia__c, Contacto__c, Cuenta__c, Solucion__c, Fecha_Expiracion__c FROM Encuesta__c WHERE Id = :e.Id];
        Assert.areEqual('Centro de Especialidad', g.Area_Proceso__c);
        Assert.areEqual(c.Id, g.Capacitacion__c);
        Assert.areEqual([SELECT Name FROM Capacitaci_n__c WHERE Id = :c.Id].Name, g.Referencia__c, 'La referencia es el nombre del registro');
        Assert.areEqual(c.Contacto__c, g.Contacto__c);
        Assert.areEqual('Entorno+ Clima', g.Solucion__c);
        Assert.isTrue(g.Fecha_Expiracion__c > Datetime.now().addDays(14), 'Vigencia de 15 días');
        EncuestaDto.Vista v = EncuestaController.obtenerEncuesta(e.Token__c);
        Assert.areEqual('Especialista', v.cliente.rolConsultor);
        Assert.areEqual('Capacitación', v.cliente.etiquetaReferencia);
        Assert.areEqual(2, ((List<Object>) v.definicion.get('pantallas')).size());
    }

    @IsTest
    static void expressSeReutilizaYElEnlaceNuevoReemplazaAlAnterior() {
        Capacitaci_n__c c = crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
        Id primera = EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Express Capacitación', null, false).encuestas.get(c.Id).Id;
        Assert.areEqual(primera, EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Express Capacitación', null, false).encuestas.get(c.Id).Id);
        Id segunda = EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Express Capacitación', null, true).encuestas.get(c.Id).Id;
        Assert.areNotEqual(primera, segunda);
        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :primera].Estatus__c);
    }

    @IsTest
    static void expressRechazaRegistroDeOtroTipoSinContactoOEncuestaInexistente() {
        Capacitaci_n__c c = crearCapacitacion('Evou', 'luis@acme.test');
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ d.Id }, 'Express Capacitación', null, false).errores.containsKey(d.Id), 'Una implementación no se contesta como capacitación');
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Express Proyecto', null, false).errores.containsKey(c.Id));
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Mes 3', null, false).errores.containsKey(c.Id), 'Mes 3 es de programas, no de capacitaciones');
        Assert.isTrue(EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ c.Id }, 'Express Capacitación', null, false).errores.containsKey(c.Id));
        update new Contact(Id = c.Contacto__c, Email = null);
        Assert.isTrue(EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ c.Id }, 'Express Capacitación', null, false).errores.containsKey(c.Id));
    }

    @IsTest
    static void expressGuardaCalificacionAspectosYUnaFilaPorTema() {
        Capacitaci_n__c c = crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
        Encuesta__c e = crearExpress(c.Id, 'Express Capacitación');
        Map<String, Object> r = detalles(new List<String>{ 'Especialista', 'Tiempos', 'Contenido' }, new Map<String, Object>{
            'Especialista' => new List<Object>{ 'Claridad', 'Amabilidad' }, 'Tiempos' => new List<Object>{ 'Puntualidad' }
        }, 'Muy buena sesión');
        EncuestaDto.Resultado res = enviar(e.Token__c, r, null);
        Assert.isTrue(res.exito, String.valueOf(res.errores) + res.mensaje);

        Encuesta__c g = [SELECT Estatus__c, Puntaje__c, Categoria__c, Nivel_Satisfaccion__c FROM Encuesta__c WHERE Id = :e.Id];
        Assert.areEqual('Contestada', g.Estatus__c);
        Assert.areEqual(9, g.Puntaje__c, 'El puntaje es solo la calificación del especialista');
        Assert.isNull(g.Categoria__c, 'Las express no tienen NPS');

        Respuesta_Encuesta__c pregunta = [SELECT Valor_Texto__c, Frases__c, Comentario__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'detalles'];
        Assert.areEqual('Especialista;Tiempos;Contenido', pregunta.Valor_Texto__c);
        Assert.areEqual('Muy buena sesión', pregunta.Comentario__c);
        Assert.isTrue(pregunta.Frases__c.contains('Especialista: Claridad, Amabilidad'));

        Assert.areEqual(3, [SELECT COUNT() FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'detalles_aspecto']);
        List<Respuesta_Encuesta__c> temas = [SELECT Grupo__c, Opcion__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'detalles_tema' ORDER BY Opcion__c];
        Assert.areEqual(3, temas.size());
        Assert.areEqual('Amabilidad', temas[0].Opcion__c);
        Assert.areEqual('Especialista', temas[0].Grupo__c);
        Assert.areEqual('Tiempos', temas[2].Grupo__c);
    }

    @IsTest
    static void expressSoloConCalificacionEsValida() {
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        Encuesta__c e = crearExpress(d.Id, 'Express Proyecto');
        EncuestaDto.Resultado res = enviar(e.Token__c, new Map<String, Object>{ 'especialista' => new Map<String, Object>{ 'puntaje' => 4 } }, null);
        Assert.isTrue(res.exito, String.valueOf(res.errores));
        Assert.areEqual(1, [SELECT COUNT() FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id], 'Aspectos, temas y comentario son opcionales');
        Assert.areEqual([SELECT Name FROM Delivery_y_Desarrollo__c WHERE Id = :d.Id].Name, [SELECT Referencia__c FROM Encuesta__c WHERE Id = :e.Id].Referencia__c);
    }

    @IsTest
    static void expressSoloComentarioSinAspectosSeGuarda() {
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        Encuesta__c e = crearExpress(d.Id, 'Express Implementación');
        Assert.isTrue(enviar(e.Token__c, detalles(new List<String>(), new Map<String, Object>(), 'Todo bien'), null).exito);
        Assert.areEqual('Todo bien', [SELECT Comentario__c FROM Respuesta_Encuesta__c WHERE Encuesta__c = :e.Id AND Clave_Pregunta__c = 'detalles'].Comentario__c);
    }

    @IsTest
    static void expressValidaCalificacionAspectosYTemas() {
        Capacitaci_n__c c = crearCapacitacion('Entorno+ Clima', 'luis@acme.test');
        Encuesta__c e = crearExpress(c.Id, 'Express Capacitación');
        Assert.isTrue(enviar(e.Token__c, new Map<String, Object>(), null).errores.containsKey('especialista'), 'La calificación es obligatoria');
        Assert.isTrue(enviar(e.Token__c, new Map<String, Object>{ 'especialista' => new Map<String, Object>{ 'puntaje' => 11 } }, null).errores.containsKey('especialista'));

        List<Map<String, Object>> malas = new List<Map<String, Object>>{
            detalles(new List<String>{ 'Inventado' }, new Map<String, Object>(), null),
            detalles(new List<String>{ 'Especialista' }, new Map<String, Object>{ 'Especialista' => new List<Object>{ 'Metodología ESIC' } }, null),
            detalles(new List<String>{ 'Especialista' }, new Map<String, Object>{ 'Contenido' => new List<Object>{ 'Temario' } }, null),
            detalles(new List<String>{ 'Especialista' }, new Map<String, Object>{ 'Especialista' => new List<Object>{ 'Claridad', 'Amabilidad', 'Tono de voz' } }, null)
        };
        for (Map<String, Object> mala : malas) {
            Assert.isTrue(enviar(e.Token__c, mala, null).errores.containsKey('detalles'), String.valueOf(mala));
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Respuesta_Encuesta__c]);
        Assert.areEqual('Pendiente', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :e.Id].Estatus__c);
    }

    @IsTest
    static void losTemasDeAprendizajeDependenDeLaSolucion() {
        Map<String, Set<String>> porSolucion = new Map<String, Set<String>>();
        for (String solucion : new List<String>{ 'Evaluatest I.A.', 'Evou', 'Entorno+ Clima', 'Etegrity' }) {
            Encuesta__c e = crearExpress(crearCapacitacion(solucion, solucion.replace(' ', '').replace('+', '').replace('.', '') + '@acme.test').Id, 'Express Capacitación');
            EncuestaDto.Vista v = EncuestaController.obtenerEncuesta(e.Token__c);
            Map<String, Object> detalle = (Map<String, Object>) ((List<Object>) v.definicion.get('pantallas'))[1];
            Assert.isNull(((Map<String, Object>) ((List<Object>) detalle.get('aspectos'))[2]).get('porSolucion'), 'El cliente no recibe los temas de otras soluciones');
            porSolucion.put(solucion, temasDelAspecto(detalle, 'Aprendizaje'));
        }
        Assert.isTrue(porSolucion.get('Evaluatest I.A.').contains('Metodología ESIC'));
        Assert.isFalse(porSolucion.get('Evaluatest I.A.').contains('Cargar biblioteca'));
        Assert.isTrue(porSolucion.get('Evou').contains('Cargar biblioteca'));
        Assert.areEqual(new Set<String>{ 'Comprender el tema', 'Aplicarlo' }, porSolucion.get('Entorno+ Clima'));
        Assert.areEqual(new Set<String>{ 'Comprender el tema', 'Aplicarlo' }, porSolucion.get('Etegrity'));
    }

    @IsTest
    static void unTemaDeOtraSolucionNoSeAcepta() {
        Encuesta__c e = crearExpress(crearCapacitacion('Entorno+ Clima', 'luis@acme.test').Id, 'Express Capacitación');
        EncuestaDto.Resultado res = enviar(e.Token__c, detalles(new List<String>{ 'Aprendizaje' }, new Map<String, Object>{ 'Aprendizaje' => new List<Object>{ 'Cargar perfiles' } }, null), null);
        Assert.isTrue(res.errores.containsKey('detalles'));
    }

    @IsTest
    static void lasTresExpressTienenSuCatalogo() {
        Map<String, Integer> aspectosEsperados = new Map<String, Integer>{ 'Express Capacitación' => 4, 'Express Implementación' => 4, 'Express Proyecto' => 4 };
        Capacitaci_n__c c = crearCapacitacion('Evou', 'luis@acme.test');
        Delivery_y_Desarrollo__c d = crearImplementacion('eva@acme.test');
        for (String def : aspectosEsperados.keySet()) {
            Encuesta__c e = crearExpress(def == 'Express Capacitación' ? c.Id : d.Id, def);
            Map<String, Object> detalle = (Map<String, Object>) ((List<Object>) EncuestaController.obtenerEncuesta(e.Token__c).definicion.get('pantallas'))[1];
            Assert.areEqual(aspectosEsperados.get(def), ((List<Object>) detalle.get('aspectos')).size(), def);
            Assert.areEqual('TEMAS', detalle.get('tipo'));
        }
    }

    @IsTest
    static void opcionMultipleValidaLaListaYLosEstadosDelEnlaceTienenMensaje() {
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

    @IsTest
    static void comentarioDemasiadoLargoYAspectosMalFormadosSeRechazan() {
        Encuesta__c e = crearExpress(crearCapacitacion('Entorno+ Clima', 'luis@acme.test').Id, 'Express Capacitación');
        Assert.isTrue(enviar(e.Token__c, detalles(new List<String>{ 'Tiempos' }, new Map<String, Object>(), 'x'.repeat(3001)), null).errores.containsKey('detalles'));
        Assert.isTrue(EncuestaService.aspectosDe(new Map<String, Object>{ 'aspectos' => 'no es una lista' }, null).isEmpty());
        Assert.isTrue(EncuestaService.aspectosDe(new Map<String, Object>{ 'aspectos' => new List<Object>{ 'texto suelto' } }, null).isEmpty());
        Assert.isTrue(EncuestaService.aspectosDe(new Map<String, Object>(), null).isEmpty());
    }

    @IsTest
    static void laEscalaEsDe1a10EnTodasLasEncuestas() {
        Assert.areEqual(1, EncuestaService.PUNTAJE_MIN);
        Assert.areEqual(10, EncuestaService.PUNTAJE_MAX);
        // Mes 3 (NPS): el 10 vale.
        Encuesta__c mes3 = crearEncuesta('Mes 3');
        Map<String, Object> r = mes3Completo();
        r.put('nps', new Map<String, Object>{ 'puntaje' => 10 });
        Assert.isTrue(enviar(mes3.Token__c, r, null).exito);
        Assert.areEqual(10, [SELECT Puntaje__c FROM Encuesta__c WHERE Id = :mes3.Id].Puntaje__c);

        // Express (especialista): 0, 11, negativos, decimales y texto no valen y no guardan nada; el 1 sí vale.
        Encuesta__c ex = crearExpress(crearCapacitacion('Entorno+ Clima', 'luis@acme.test').Id, 'Express Capacitación');
        for (Object invalido : new List<Object>{ 0, 11, -1, 4.5, 'abc' }) {
            EncuestaDto.Resultado res = enviar(ex.Token__c, new Map<String, Object>{ 'especialista' => new Map<String, Object>{ 'puntaje' => invalido } }, null);
            Assert.isFalse(res.exito, 'No debe aceptar ' + invalido);
            Assert.isTrue(res.errores.containsKey('especialista'));
        }
        Assert.areEqual('Pendiente', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :ex.Id].Estatus__c, 'Con un puntaje inválido no se guarda nada');
        Assert.isTrue(enviar(ex.Token__c, new Map<String, Object>{ 'especialista' => new Map<String, Object>{ 'puntaje' => 1 } }, null).exito);
        Assert.areEqual(1, [SELECT Puntaje__c FROM Encuesta__c WHERE Id = :ex.Id].Puntaje__c);
    }
}
