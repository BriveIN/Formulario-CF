@IsTest
private class EncuestaRegistroControllerTest {
    private static final String CORREO_CONTACTO = 'luis.gomez@brivesoluciones.com';

    @TestSetup
    static void datos() {
        EncuestaTestAcceso.asignar();
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        Account cuenta = new Account(Name = 'Cuenta toques');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Luis', LastName = 'Gómez', Email = CORREO_CONTACTO, AccountId = cuenta.Id);
        insert contacto;
        Contact sinCorreo = new Contact(FirstName = 'Sin', LastName = 'Correo', AccountId = cuenta.Id);
        insert sinCorreo;
        Opportunity op = new Opportunity(Name = 'Op toques', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        insert new Capacitaci_n__c(Name = 'Cap A', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = contacto.Id, Soluci_n_Adquirida__c = 'Entorno+ Clima');
        insert new Capacitaci_n__c(Name = 'Cap sin correo', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = sinCorreo.Id);
        insert new Delivery_y_Desarrollo__c(Name = 'Proy A', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = contacto.Id, Tipo_de_Ejecucion__c = 'Proyecto');
        insert new Delivery_y_Desarrollo__c(Name = 'Impl A', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = contacto.Id, Tipo_de_Ejecucion__c = 'Implementación');
    }
    }

    // El nombre de estos registros lo reescribe la org: se buscan por campos que no cambian.
    private static Id cap() {
        return [SELECT Id FROM Capacitaci_n__c WHERE Contacto__r.Email = :CORREO_CONTACTO LIMIT 1].Id;
    }

    private static Id capSinCorreo() {
        return [SELECT Id FROM Capacitaci_n__c WHERE Contacto__r.LastName = 'Correo' LIMIT 1].Id;
    }

    /** 'Proyecto', 'Implementación' o null (sin tipo de ejecución). */
    private static Id entrega(String tipo) {
        List<Delivery_y_Desarrollo__c> filas = tipo == null
            ? [SELECT Id FROM Delivery_y_Desarrollo__c WHERE Tipo_de_Ejecucion__c = NULL LIMIT 1]
            : [SELECT Id FROM Delivery_y_Desarrollo__c WHERE Tipo_de_Ejecucion__c = :tipo LIMIT 1];
        Assert.isFalse(filas.isEmpty(), 'No se creó el registro de prueba con tipo ' + tipo);
        return filas[0].Id;
    }

    private static void permitir() {
        EncuestaRegistroController.permisoForzado = true;
        EncuestaCorreo.simularEnviado = true;
    }

    private static void esperarError(String fragmento, Id registro, String correo, List<String> extras) {
        try {
            EncuestaRegistroController.enviarEncuestas(registro, correo, extras, true);
            Assert.fail('Debía fallar: ' + fragmento);
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains(fragmento), fragmento + ' → ' + e.getMessage());
        }
    }

    /** Hace como si el primer envío fuera de hace N días (para probar los toques sin esperar). */
    private static void retrasar(Id encuestaId, Integer dias) {
        EncuestaToques.inicioDiasHabiles = Datetime.newInstance(2000, 1, 1); // las pruebas usan siempre la regla de días hábiles
        update new Encuesta__c(Id = encuestaId, Fecha_Envio__c = Datetime.now().addDays(-diasNaturales(dias)));
    }

    /** Días naturales que garantizan N días HÁBILES transcurridos, caiga el día que caiga la prueba (fin de semana incluido). */
    private static Integer diasNaturales(Integer habiles) {
        return habiles == 3 ? 5 : (habiles == 6 ? 9 : habiles);
    }


    // ---- permisos y entorno

    @IsTest
    static void sinPermisoNoSePuedeVerNiEnviar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        EncuestaRegistroController.permisoForzado = false;
        try {
            EncuestaRegistroController.obtenerContexto(cap());
            Assert.fail('Debía fallar');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('No tienes permiso'));
        }
        esperarError('No tienes permiso', cap(), CORREO_CONTACTO, null);
    }
    }

    @IsTest
    static void enProduccionNoHayCandadoDeDominios() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.simularProduccion = true;
        EncuestaRegistroController.Contexto c = EncuestaRegistroController.obtenerContexto(cap());
        Assert.isFalse(c.esSandbox);
        Assert.isTrue(c.dominios.isEmpty(), 'en producción no hay lista de dominios de prueba');
        List<EncuestaRegistroController.EstadoEnvio> estados = EncuestaRegistroController.estadoDeEnvio(cap(), null, new List<String>{ 'cliente@empresa.com' });
        Assert.isTrue(estados[estados.size() - 1].puede, 'un correo de cliente sí se puede en producción: ' + estados[estados.size() - 1].motivo);
    }
    }

    // ---- qué encuesta corresponde

    @IsTest
    static void elRegistroDecideLaEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.Contexto c = EncuestaRegistroController.obtenerContexto(cap());
        Assert.areEqual('Satisfacción Capacitación', c.tipoEncuesta);
        Assert.areEqual('Luis Gómez', c.contacto);
        Assert.areEqual(CORREO_CONTACTO, c.correo);
        Assert.areEqual('Entorno+ Clima', c.solucion);
        Assert.areEqual(new List<String>{ 'brivesoluciones.com' }, c.dominios);

        Assert.areEqual('Satisfacción Proyecto', EncuestaRegistroController.obtenerContexto(entrega('Proyecto')).tipoEncuesta);
        Assert.areEqual('Satisfacción Implementación', EncuestaRegistroController.obtenerContexto(entrega('Implementación')).tipoEncuesta);
    }
    }

    @IsTest
    static void soloFuncionaEnCapacitacionEImplementacion() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        try {
            EncuestaRegistroController.obtenerContexto([SELECT Id FROM Account LIMIT 1].Id);
            Assert.fail('Debía fallar');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('solo funciona en Capacitación e Implementación'));
        }
    }
    }

    // ---- envío

    @IsTest
    static void mandaAlContactoPrincipalConSuEnlaceYLeDaElToque1() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        List<EncuestaRegistroController.Resultado> r = EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        Assert.areEqual(1, r.size());
        Assert.isTrue(r[0].enviada, 'Motivo: ' + r[0].motivo);
        Assert.areEqual(1, r[0].toque);
        Assert.isFalse(r[0].adicional);
        Assert.isTrue(r[0].enlace.contains('/encuestas/?t='));
        Encuesta__c e = [SELECT Estatus__c, Numero_Toque__c, Es_Adicional__c, Correo_Destinatario__c, Contacto__c, Definicion__c, Fecha_Envio__c, Capacitacion__c, Solucion__c
                         FROM Encuesta__c];
        Assert.areEqual('Enviada', e.Estatus__c);
        Assert.areEqual(1, e.Numero_Toque__c);
        Assert.isFalse(e.Es_Adicional__c);
        Assert.areEqual(CORREO_CONTACTO, e.Correo_Destinatario__c);
        Assert.isNotNull(e.Contacto__c);
        Assert.areEqual('Satisfacción Capacitación', e.Definicion__c);
        Assert.areEqual(cap(), e.Capacitacion__c);
        Assert.areEqual('Entorno+ Clima', e.Solucion__c);
        Assert.isNotNull(e.Fecha_Envio__c);
    }
    }

    @IsTest
    static void losAdicionalesTienenSuPropiaEncuestaSinContactoYNoReemplazanAlPrincipal() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        List<EncuestaRegistroController.Resultado> r = EncuestaRegistroController.enviarEncuestas(
            cap(), null, new List<String>{ 'Ana@brivesoluciones.com', ' marta@brivesoluciones.com ', 'ana@brivesoluciones.com', CORREO_CONTACTO }, true
        );
        Assert.areEqual(3, r.size(), 'Sin repetidos ni el del contacto');
        Assert.isFalse(r[0].adicional);
        Assert.isTrue(r[1].adicional);
        for (EncuestaRegistroController.Resultado x : r) {
            Assert.isTrue(x.enviada, 'Motivo: ' + x.motivo);
        }
        List<Encuesta__c> todas = [SELECT Estatus__c, Es_Adicional__c, Contacto__c, Correo_Destinatario__c FROM Encuesta__c ORDER BY CreatedDate];
        Assert.areEqual(3, todas.size());
        for (Encuesta__c e : todas) {
            Assert.areEqual('Enviada', e.Estatus__c, 'Ninguna quedó reemplazada por otra persona');
            if (e.Es_Adicional__c) {
                Assert.isNull(e.Contacto__c);
            } else {
                Assert.areEqual(CORREO_CONTACTO, e.Correo_Destinatario__c);
            }
        }
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta__c WHERE Es_Adicional__c = true]);

        // un adicional nuevo no toca a los anteriores
        EncuestaRegistroController.enviarEncuestas(cap(), null, new List<String>{ 'nuevo@brivesoluciones.com' }, true);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Estatus__c = 'Reemplazada']);
    }
    }

    @IsTest
    static void sePuedeMandarSoloAAdicionalesSinTocarAlContacto() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        List<EncuestaRegistroController.Resultado> r = EncuestaRegistroController.enviarEncuestas(cap(), null, new List<String>{ 'ana@brivesoluciones.com' }, false);
        Assert.areEqual(1, r.size(), 'Solo el adicional');
        Assert.isTrue(r[0].adicional);
        Assert.isTrue(r[0].enviada, 'Motivo: ' + r[0].motivo);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Es_Adicional__c = false], 'El contacto no recibió nada');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Es_Adicional__c = true]);
    }
    }

    @IsTest
    static void siNoSeIncluyeAlContactoSuCorreoRealNoEstorba() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        Id registro = cap(); // antes de cambiar el correo (cap() lo busca por él)
        // el contacto tiene un correo de cliente (no permitido): con él incluido falla, sin él se puede mandar a los adicionales
        update new Contact(Id = [SELECT Id FROM Contact WHERE Email = :CORREO_CONTACTO].Id, Email = 'luis@cliente.com');
        esperarError('Solo se puede enviar a correos de', registro, null, new List<String>{ 'ana@brivesoluciones.com' });
        List<EncuestaRegistroController.Resultado> r = EncuestaRegistroController.enviarEncuestas(registro, null, new List<String>{ 'ana@brivesoluciones.com' }, false);
        Assert.isTrue(r[0].enviada, 'Motivo: ' + r[0].motivo);
    }
    }

    @IsTest
    static void sinContactoYSinAdicionalesNoHayAQuienEnviar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        try {
            EncuestaRegistroController.enviarEncuestas(cap(), null, null, false);
            Assert.fail('Debía fallar');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Elige a quién enviar'), e.getMessage());
        }
    }
    }

    @IsTest
    static void elCandadoImpideRepetirAntesDeTiempoYSeguirConLosDemas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        // mismo día: el contacto ya no puede, el adicional nuevo sí
        List<EncuestaRegistroController.Resultado> r = EncuestaRegistroController.enviarEncuestas(cap(), null, new List<String>{ 'ana@brivesoluciones.com' }, true);
        Assert.isFalse(r[0].enviada);
        Assert.isTrue(r[0].motivo.contains('toque 1 de 3'), 'Motivo: ' + r[0].motivo);
        Assert.isTrue(r[1].enviada, 'Motivo: ' + r[1].motivo);
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta__c]);
        // a nadie se le puede: error con los motivos
        esperarError('No se envió la encuesta', cap(), null, new List<String>{ 'ana@brivesoluciones.com' });
    }
    }

    @IsTest
    static void estadoDeEnvioAvisaAntesDeEnviar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        List<EncuestaRegistroController.EstadoEnvio> antes = EncuestaRegistroController.estadoDeEnvio(cap(), null, new List<String>{ 'ana@brivesoluciones.com', 'no-es-correo' });
        Assert.areEqual(2, antes.size(), 'Lo que no parece correo se ignora');
        Assert.isTrue(antes[0].puede);
        Assert.areEqual(1, antes[0].toque);
        Assert.isTrue(antes[0].principal);
        Assert.isFalse(antes[1].principal);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c], 'Mirar no crea nada');

        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        EncuestaRegistroController.EstadoEnvio despues = EncuestaRegistroController.estadoDeEnvio(cap(), null, null)[0];
        Assert.isFalse(despues.puede);
        Assert.areEqual(2, despues.toque);
        Assert.isNotNull(despues.desde);
    }
    }

    @IsTest
    static void elToque2SePuedeMandarAlPasarLosCincoDiasYReemplazaAlAnterior() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        Encuesta__c primera = [SELECT Id FROM Encuesta__c];
        retrasar(primera.Id, 6);

        Assert.isTrue(EncuestaRegistroController.estadoDeEnvio(cap(), null, null)[0].puede);
        List<EncuestaRegistroController.Resultado> r = EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        Assert.isTrue(r[0].enviada, 'Motivo: ' + r[0].motivo);
        Assert.areEqual(2, r[0].toque);
        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta__c WHERE Id = :primera.Id].Estatus__c);
        Assert.areEqual(2, [SELECT Numero_Toque__c FROM Encuesta__c WHERE Estatus__c = 'Enviada'].Numero_Toque__c);
    }
    }

    @IsTest
    static void despuesDeTresToquesNoSeMandaMasYSiContestoTampoco() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        retrasar([SELECT Id FROM Encuesta__c WHERE Estatus__c = 'Enviada'].Id, 12);
        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true); // toque 2
        retrasar([SELECT Id FROM Encuesta__c WHERE Estatus__c = 'Enviada'].Id, 6);
        List<EncuestaRegistroController.Resultado> r = EncuestaRegistroController.enviarEncuestas(cap(), null, null, true); // toque 3
        Assert.areEqual(3, r[0].toque, 'Motivo: ' + r[0].motivo);
        retrasar([SELECT Id FROM Encuesta__c WHERE Estatus__c = 'Enviada'].Id, 20);

        EncuestaRegistroController.EstadoEnvio fin = EncuestaRegistroController.estadoDeEnvio(cap(), null, null)[0];
        Assert.isFalse(fin.puede);
        Assert.isTrue(fin.termino);
        esperarError('3 toques', cap(), null, null);
    }
    }

    @IsTest
    static void siYaContestoNoSeLeVuelveAMandar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        update new Encuesta__c(Id = [SELECT Id FROM Encuesta__c].Id, Estatus__c = 'Contestada', Fecha_Respuesta__c = Datetime.now(), Puntaje__c = 9);
        EncuestaRegistroController.EstadoEnvio e = EncuestaRegistroController.estadoDeEnvio(cap(), null, null)[0];
        Assert.isFalse(e.puede);
        Assert.areEqual('Ya contestó esta encuesta.', e.motivo);
        // y el historial muestra su calificación
        List<EncuestaRegistroController.Enviada> h = EncuestaRegistroController.obtenerContexto(cap()).enviadas;
        Assert.areEqual(1, h.size());
        Assert.areEqual(9, h[0].calificacion);
        Assert.areEqual('Contestada', h[0].estatus);
    }
    }

    @IsTest
    static void elHistorialListaLoEnviadoConSuSiguienteToque() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(cap(), null, new List<String>{ 'ana@brivesoluciones.com' }, true);
        List<EncuestaRegistroController.Enviada> h = EncuestaRegistroController.obtenerContexto(cap()).enviadas;
        Assert.areEqual(2, h.size());
        for (EncuestaRegistroController.Enviada v : h) {
            Assert.areEqual(1, v.toque);
            Assert.areEqual(2, v.proximoToque, 'Si no contesta, sigue el toque 2');
            Assert.isFalse(v.proximoToqueListo);
            Assert.isNotNull(v.proximoToqueDesde);
        }
    }
    }

    // ---- reglas de correo

    @IsTest
    static void soloSeEnviaADominiosPermitidosYElCorreoRealDeUnClienteNoSirve() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        esperarError('Solo se puede enviar a correos de', cap(), 'luis@cliente.com', null);
        esperarError('Solo se puede enviar a correos de', cap(), null, new List<String>{ 'otro@gmail.com' });
        esperarError('no es un correo electrónico válido', cap(), 'sin-arroba', null);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c], 'No se creó nada');
        // el estado lo explica antes de enviar
        EncuestaRegistroController.EstadoEnvio e = EncuestaRegistroController.estadoDeEnvio(cap(), 'luis@cliente.com', null)[0];
        Assert.isFalse(e.puede);
        Assert.isTrue(e.motivo.contains('Solo se puede enviar'));
    }
    }

    @IsTest
    static void unContactoSinCorreoPideEscribirUno() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        Id sinCorreo = capSinCorreo();
        Assert.isFalse(EncuestaRegistroController.estadoDeEnvio(sinCorreo, null, null)[0].puede);
        esperarError('Falta el correo del contacto', sinCorreo, null, null);
        // escribiéndolo, sí
        Assert.isTrue(EncuestaRegistroController.enviarEncuestas(sinCorreo, 'otro.correo@brivesoluciones.com', null, true)[0].enviada);
    }
    }

    @IsTest
    static void hayUnTopeDeAsistentesAdicionales() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        List<String> muchos = new List<String>();
        for (Integer i = 0; i <= EncuestaRegistroController.MAX_ADICIONALES; i++) {
            muchos.add('asistente' + i + '@brivesoluciones.com');
        }
        esperarError('hasta ' + EncuestaRegistroController.MAX_ADICIONALES + ' asistentes', cap(), null, muchos);
    }
    }

    @IsTest
    static void proyectoEImplementacionUsanSuPropiaEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(entrega('Proyecto'), null, null, true);
        EncuestaRegistroController.enviarEncuestas(entrega('Implementación'), null, null, true);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Definicion__c = 'Satisfacción Proyecto' AND Implementacion__c != null]);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Definicion__c = 'Satisfacción Implementación' AND Implementacion__c != null]);
    }
    }

    @IsTest
    static void crearParaPersonaRechazaUnTipoQueNoCorresponde() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        try {
            EncuestaService.crearParaPersona(cap(), 'Satisfacción Proyecto', 'a@brivesoluciones.com', false, 1);
            Assert.fail('Debía fallar');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(e.getMessage().contains('no corresponde a este tipo de registro'), e.getMessage());
        }
        try {
            EncuestaService.crearParaPersona(cap(), 'Mes 3', 'a@brivesoluciones.com', false, 1);
            Assert.fail('Debía fallar');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(e.getMessage().contains('no existe o no está activa') || e.getMessage().contains('no corresponde'), e.getMessage());
        }
    }
    }

    @IsTest
    static void elCorreoDiceDeQueSeTrataYSiEsRecordatorio() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        Id remitente = EncuestaCorreo.remitenteId();
        Messaging.SingleEmailMessage primero = EncuestaCorreo.armar('Luis', 'a@brivesoluciones.com', 'Satisfacción Proyecto', Datetime.now().addDays(15), 'https://x/encuestas/?t=abc', 1, remitente);
        Messaging.SingleEmailMessage recordatorio = EncuestaCorreo.armar('Luis', 'a@brivesoluciones.com', 'Satisfacción Proyecto', Datetime.now().addDays(15), 'https://x/encuestas/?t=abc', 2, remitente);
        Assert.isTrue(primero.getSubject().contains('proyecto'));
        Assert.areEqual(primero.getSubject(), recordatorio.getSubject(), 'El correo es el mismo en cualquier toque');
        Assert.areEqual(primero.getHtmlBody(), recordatorio.getHtmlBody());
        Assert.isTrue(recordatorio.getPlainTextBody().contains('https://x/encuestas/?t=abc'));
        Assert.isTrue(primero.getHtmlBody().unescapeHtml4().contains('Hola Luis,'));
        Assert.isTrue(primero.getHtmlBody().unescapeHtml4().contains('Cuéntanos cómo te fue con tu proyecto'));
        Assert.isFalse(primero.getSubject().contains('Prueba'));
        Messaging.SingleEmailMessage sinNombre = EncuestaCorreo.armar(null, 'a@brivesoluciones.com', 'Satisfacción Capacitación', null, 'https://x/encuestas/?t=abc', 1, remitente);
        Assert.isTrue(sinNombre.getHtmlBody().unescapeHtml4().contains('Hola, estimado(a) cliente,'));
        Assert.isTrue(sinNombre.getHtmlBody().unescapeHtml4().contains('Cuéntanos cómo te fue en tu capacitación'));
    }
    }

    @IsTest
    static void verRespuestasTraeLasDeLaEncuestaDeEsteRegistro() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        Encuesta__c e = [SELECT Id FROM Encuesta__c];
        insert new List<Respuesta_Encuesta__c>{
            new Respuesta_Encuesta__c(Encuesta__c = e.Id, Clave_Pregunta__c = 'especialista', Pregunta__c = 'Calificación', Valor_Numerico__c = 9),
            new Respuesta_Encuesta__c(Encuesta__c = e.Id, Clave_Pregunta__c = 'detalles_aspecto', Pregunta__c = 'Detalles', Opcion__c = 'Contenido', Grupo__c = 'Contenido'),
            new Respuesta_Encuesta__c(Encuesta__c = e.Id, Clave_Pregunta__c = 'detalles', Pregunta__c = 'Detalles', Comentario__c = 'Muy bien')
        };
        List<EncuestaRegistroController.RespuestaDetalle> r = EncuestaRegistroController.obtenerRespuestas(cap(), e.Id);
        Assert.areEqual(3, r.size());
        Assert.areEqual('especialista', r[0].clave);
        Assert.areEqual(9, r[0].valorNumerico);
        Assert.areEqual('Contenido', r[1].grupo);
        Assert.areEqual('Muy bien', r[2].comentario);
    }
    }

    @IsTest
    static void verRespuestasNoMuestraEncuestasDeOtroRegistroNiSinPermiso() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(entrega('Proyecto'), null, null, true);
        Id deOtroRegistro = [SELECT Id FROM Encuesta__c].Id;
        try {
            EncuestaRegistroController.obtenerRespuestas(cap(), deOtroRegistro);
            Assert.fail('Debía fallar');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('No se encontró esa encuesta'), ex.getMessage());
        }
        EncuestaRegistroController.permisoForzado = false;
        try {
            EncuestaRegistroController.obtenerRespuestas(entrega('Proyecto'), deOtroRegistro);
            Assert.fail('Debía fallar');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('No tienes permiso'), ex.getMessage());
        }
    }
    }

    @IsTest
    static void elHistorialTraeLaCuentaYElNombreDelRegistro() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        EncuestaRegistroController.enviarEncuestas(cap(), null, null, true);
        EncuestaRegistroController.Enviada v = EncuestaRegistroController.obtenerContexto(cap()).enviadas[0];
        Assert.areEqual('Cuenta toques', v.cuenta);
        Assert.isNotNull(v.referencia);
    }
    }

    @IsTest
    static void laCapacitacionContinuaNoLlevaEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        Id continua = [SELECT Id FROM RecordType WHERE SobjectType = 'Capacitaci_n__c' AND DeveloperName = 'Continua'].Id;
        Id registro = cap();
        update new Capacitaci_n__c(Id = registro, RecordTypeId = continua);
        EncuestaRegistroController.Contexto ctx = EncuestaRegistroController.obtenerContexto(registro);
        Assert.isNull(ctx.tipoEncuesta);
        Assert.isTrue(ctx.mensaje.contains('Continua'));
        Assert.isTrue(ctx.sinEncuesta, 'El recuadro se oculta por completo');
        esperarError('Continua', registro, null, null);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c]);
    }
    }

    @IsTest
    static void elRecuadroSugiereALosAsistentesDeLaListaQueFaltan() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        Id registro = cap();
        update new Capacitaci_n__c(Id = registro, Lista_de_Asistentes__c = '"Ana" <ana@brivesoluciones.com>; ' + CORREO_CONTACTO + '; luis@brivesoluciones.com; Sara Gabriela');
        Assert.areEqual(new List<String>{ 'ana@brivesoluciones.com', 'luis@brivesoluciones.com' }, EncuestaRegistroController.obtenerContexto(registro).asistentesSugeridos,
            'No se sugiere al contacto responsable ni texto que no es correo');
        // quien ya recibió la encuesta ya no se sugiere
        EncuestaRegistroController.enviarEncuestas(registro, null, new List<String>{ 'ana@brivesoluciones.com' }, false);
        Assert.areEqual(new List<String>{ 'luis@brivesoluciones.com' }, EncuestaRegistroController.obtenerContexto(registro).asistentesSugeridos);
    }
    }

    @IsTest
    static void conLaListaAbiertaElRecuadroSugiereATodosYNoDescartaNinguno() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = null;
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        Id registro = cap();
        update new Capacitaci_n__c(Id = registro, Lista_de_Asistentes__c = 'ana@brivesoluciones.com; externo@otra.test, bruno@gmail.com');
        EncuestaRegistroController.Contexto ctx = EncuestaRegistroController.obtenerContexto(registro);
        Assert.areEqual(new List<String>{ 'ana@brivesoluciones.com', 'externo@otra.test', 'bruno@gmail.com' }, ctx.asistentesSugeridos);
        Assert.areEqual(0, ctx.correosDescartados);
    }
    }

    @IsTest
    static void conLaRestriccionActivadaElRecuadroAvisaCuantosCorreosDeLaListaSeDescartanPorElDominio() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = true;
        EncuestaRegistroController.simularSandbox = true;
        permitir();
        Id registro = cap();
        update new Capacitaci_n__c(Id = registro, Lista_de_Asistentes__c = 'ana@brivesoluciones.com; externo@otra.test, bruno@gmail.com');
        EncuestaRegistroController.Contexto ctx = EncuestaRegistroController.obtenerContexto(registro);
        Assert.areEqual(new List<String>{ 'ana@brivesoluciones.com' }, ctx.asistentesSugeridos);
        Assert.areEqual(2, ctx.correosDescartados);
        Assert.areEqual('brivesoluciones.com', ctx.dominioCuenta);
    }
    }
}