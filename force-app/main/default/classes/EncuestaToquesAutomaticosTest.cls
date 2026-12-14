/**
 * @description Pruebas de los toques 2 y 3 automáticos (el trabajo diario de las 9:00).
 */
@IsTest
private class EncuestaToquesAutomaticosTest {
    @TestSetup
    static void acceso() {
        EncuestaTestAcceso.asignar();
    }

    private static final String RESPONSABLE = 'responsable@brivesoluciones.com';
    private static final String LISTA = 'ana@brivesoluciones.com; luis@brivesoluciones.com';

    private static Capacitaci_n__c capacitacion(String solucion, String tipoRegistro) {
        EncuestaToques.inicioDiasHabiles = Datetime.newInstance(2000, 1, 1); // las pruebas usan siempre la regla de días hábiles
        Account cuenta = new Account(Name = 'Cuenta toques auto');
        insert cuenta;
        Opportunity op = new Opportunity(Name = 'Op toques', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        Contact contacto = new Contact(FirstName = 'Rosa', LastName = 'Ríos', Email = RESPONSABLE, AccountId = cuenta.Id);
        insert contacto;
        Capacitaci_n__c c = new Capacitaci_n__c(
            Name = 'Cap toques', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id, Soluci_n_Adquirida__c = solucion,
            Contacto__c = contacto.Id, Responsable_de_la_Capacitaci_n__c = 'Alin Reyes', Estatus_de_sesion__c = 'En progreso', RecordTypeId = [SELECT Id FROM RecordType WHERE SobjectType = 'Capacitaci_n__c' AND DeveloperName = :tipoRegistro].Id
        );
        insert c;
        return c;
    }

    /** La completa (se manda el toque 1 a las 3 personas) y devuelve el registro. */
    private static Capacitaci_n__c conToque1(String solucion) {
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion(solucion, 'Pagada');
        Test.startTest();
        update new Capacitaci_n__c(
            Id = c.Id, Estatus_de_sesion__c = 'Completada', Tipo_de_sesion__c = 'Online', Fecha_Fin_de_Capacitaci_n__c = Date.today(), Lista_de_Asistentes__c = LISTA,
            Total_Participantes__c = 1, Concluyeron_Actividades__c = 1, Sin_Actividades_Iniciadas__c = 0, Ligas_de_Grabacion__c = 'https://zoom.test/x',
            Comentarios_Sesion_Online__c = 'ok', Horas__c = 1
        );
        Test.stopTest();
        return c;
    }

    /** Como si los envíos vigentes fueran de hace N días. */
    private static void retrasar(Id registroId, Integer dias) {
        List<Encuesta__c> es = [SELECT Id FROM Encuesta__c WHERE Capacitacion__c = :registroId AND Estatus__c = :EncuestaService.ESTATUS_ENVIADA];
        for (Encuesta__c e : es) {
            e.Fecha_Envio__c = Datetime.now().addDays(-diasNaturales(dias));
        }
        update es;
    }

    /** Días naturales que garantizan N días HÁBILES transcurridos, caiga el día que caiga la prueba (fin de semana incluido). */
    private static Integer diasNaturales(Integer habiles) {
        return habiles == 3 ? 5 : (habiles == 6 ? 9 : habiles);
    }


    private static Integer cuantas(Id registroId, Integer toque) {
        return [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :registroId AND Numero_Toque__c = :toque];
    }

    @IsTest
    static void alos3DiasSeMandaElToque2YAlos6ElToque3() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Capacitaci_n__c c = conToque1('Entorno+ Clima');
        Assert.areEqual(3, cuantas(c.Id, 1));

        // antes de tiempo no se manda nada
        retrasar(c.Id, 1);
        Assert.areEqual(0, EncuestaToquesAutomaticos.procesar(c.Id));

        // a los 3 días, el toque 2 a cada uno
        retrasar(c.Id, 3);
        Assert.areEqual(3, EncuestaToquesAutomaticos.procesar(c.Id));
        Assert.areEqual(3, cuantas(c.Id, 2));
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Estatus__c = :EncuestaService.ESTATUS_REEMPLAZADA], 'Los toques 1 quedan reemplazados');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Numero_Toque__c = 2 AND Es_Adicional__c = false]);
        Encuesta__c t1 = [SELECT Fecha_Expiracion__c FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Numero_Toque__c = 1 AND Es_Adicional__c = false LIMIT 1];
        Encuesta__c t2 = [SELECT Fecha_Expiracion__c FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Numero_Toque__c = 2 AND Es_Adicional__c = false LIMIT 1];
        Assert.areEqual(t1.Fecha_Expiracion__c, t2.Fecha_Expiracion__c, 'El toque 2 caduca junto con el primero (9 días desde el primer envío)');

        // el mismo día no se repite
        Assert.areEqual(0, EncuestaToquesAutomaticos.procesar(c.Id));

        // el toque 1 fue hace 6 días y el 2 hace 3: ya toca el 3
        List<Encuesta__c> primeros = [SELECT Id FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Numero_Toque__c = 1];
        for (Encuesta__c e : primeros) {
            e.Fecha_Envio__c = Datetime.now().addDays(-9);
        }
        update primeros;
        List<Encuesta__c> segundos = [SELECT Id FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Numero_Toque__c = 2];
        for (Encuesta__c e : segundos) {
            e.Fecha_Envio__c = Datetime.now().addDays(-5);
        }
        update segundos;
        Assert.areEqual(3, EncuestaToquesAutomaticos.procesar(c.Id));
        Assert.areEqual(3, cuantas(c.Id, 3));

        // no hay cuarto
        retrasar(c.Id, 10);
        Assert.areEqual(0, EncuestaToquesAutomaticos.procesar(c.Id));
        Assert.areEqual(9, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
    }
    }

    @IsTest
    static void quienYaContestoNoRecibeElToque() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Capacitaci_n__c c = conToque1('Evou');
        Encuesta__c contestada = [SELECT Id FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Es_Adicional__c = false];
        update new Encuesta__c(Id = contestada.Id, Estatus__c = EncuestaService.ESTATUS_CONTESTADA, Puntaje__c = 9, Fecha_Respuesta__c = Datetime.now());
        retrasar(c.Id, 3);
        Assert.areEqual(2, EncuestaToquesAutomaticos.procesar(c.Id), 'Solo los dos asistentes que no han contestado');
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Numero_Toque__c = 2 AND Es_Adicional__c = false]);
    }
    }

    @IsTest
    static void losToquesAplicanATodasLasSolucionesAunqueElPrimeroSeHayaMandadoAMano() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Evaluatest I.A.', 'Pagada');
        Encuesta__c e = EncuestaService.crearParaPersona(c.Id, 'Satisfacción Capacitación', RESPONSABLE, false, 1);
        update new Encuesta__c(Id = e.Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now().addDays(-5), Numero_Toque__c = 1, Correo_Destinatario__c = RESPONSABLE);
        Assert.areEqual(1, EncuestaToquesAutomaticos.procesar(c.Id));
        Assert.areEqual(1, cuantas(c.Id, 2));
    }
    }

    @IsTest
    static void laCapacitacionContinuaNoRecibeToques() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Evou', 'Continua');
        Encuesta__c e = EncuestaService.crearParaPersona(c.Id, 'Satisfacción Capacitación', RESPONSABLE, false, 1);
        update new Encuesta__c(Id = e.Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now().addDays(-5), Numero_Toque__c = 1, Correo_Destinatario__c = RESPONSABLE);
        Assert.areEqual(0, EncuestaToquesAutomaticos.procesar(c.Id));
    }
    }

    /** Corre el trabajo del día sobre los registros y manda el aviso final (como lo hace el lote). */
    private static void correrYAvisar(List<Id> registros) {
        EncuestaAutoEnvio.simularSandbox = true; // en sandbox todo va a quien corre el trabajo
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        for (Id r : registros) {
            EncuestaToquesAutomaticos.procesar(r, resumenes);
        }
        EncuestaToquesAutomaticos.despachar(resumenes);
    }

    @IsTest
    static void alResponsableLeLlegaUnSoloAvisoConElConteoDeSusRegistros() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaToquesAutomaticos.soloRegistrarAvisos = true;
        Capacitaci_n__c uno = conToque1('Entorno+ Clima');
        retrasar(uno.Id, 3);
        correrYAvisar(new List<Id>{ uno.Id });
        Assert.areEqual(1, EncuestaToquesAutomaticos.avisosDePrueba.size());
        String aviso = EncuestaToquesAutomaticos.avisosDePrueba[0];
        Assert.isTrue(aviso.startsWith(UserInfo.getUserId()), 'Va al propietario del registro');
        Assert.isTrue(aviso.contains('1 registro con novedades'), aviso);
        Assert.isTrue(aviso.contains('1 registro con toque 2'), 'Cuenta registros, no personas: ' + aviso);
        Assert.isFalse(aviso.contains('toque 3'), aviso);
        Assert.isTrue(aviso.contains('Toca para abrir el registro'), aviso);
        Assert.isTrue(aviso.endsWith('|registro'), 'Con un solo registro abre ese registro: ' + aviso);
    }
    }

    @IsTest
    static void variosRegistrosDelMismoResponsableSeJuntanEnUnAviso() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        Id usuario = UserInfo.getUserId();
        EncuestaToquesAutomaticos.Resumen r = new EncuestaToquesAutomaticos.Resumen();
        List<Id> ids = new List<Id>{ usuario, UserInfo.getOrganizationId(), '001000000000001AAA', '001000000000002AAA' };
        r.registros.addAll(ids);
        r.conToque2.addAll(new List<Id>{ ids[0], ids[1], ids[2] });
        r.conToque3.add(ids[3]);
        r.conCaducadas.addAll(new List<Id>{ ids[0], ids[1] });
        Assert.areEqual('De tus registros, hoy: 3 registros con toque 2 · 1 registro con toque 3 · 2 registros con encuesta caducada sin contestar. Toca para ver el detalle en el dashboard de encuestas.', EncuestaToquesAutomaticos.textoDelResumen(r));
        EncuestaToquesAutomaticos.Resumen uno = new EncuestaToquesAutomaticos.Resumen();
        uno.registros.add(ids[0]);
        uno.conCaducadas.add(ids[0]);
        Assert.areEqual('De tus registros, hoy: 1 registro con encuesta caducada sin contestar. Toca para abrir el registro.', EncuestaToquesAutomaticos.textoDelResumen(uno));
    }
    }

    @IsTest
    static void unaEncuestaQueCaducaSinContestarAvisaUnaSolaVez() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaToquesAutomaticos.soloRegistrarAvisos = true;
        Capacitaci_n__c c = conToque1('Evou');
        // todas caducaron: nadie contestó y ya pasó su plazo
        List<Encuesta__c> es = [SELECT Id FROM Encuesta__c WHERE Capacitacion__c = :c.Id];
        for (Encuesta__c e : es) {
            e.Fecha_Envio__c = Datetime.now().addDays(-20);
            e.Fecha_Expiracion__c = Datetime.now().addDays(-1);
            e.Numero_Toque__c = 3;
        }
        update es;
        Assert.isTrue(EncuestaToquesAutomaticos.registrosConPendientes().contains(c.Id));
        correrYAvisar(new List<Id>{ c.Id });
        Assert.areEqual(1, EncuestaToquesAutomaticos.avisosDePrueba.size());
        Assert.isTrue(EncuestaToquesAutomaticos.avisosDePrueba[0].contains('1 registro con encuesta caducada sin contestar'), 'Son 3 encuestas de un solo registro: ' + EncuestaToquesAutomaticos.avisosDePrueba[0]);
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Aviso_Caducidad__c = true AND Fecha_Aviso_Caducidad__c != null]);
        // al día siguiente no se vuelve a avisar
        correrYAvisar(new List<Id>{ c.Id });
        Assert.areEqual(1, EncuestaToquesAutomaticos.avisosDePrueba.size());
        Assert.isFalse(EncuestaToquesAutomaticos.registrosConPendientes().contains(c.Id));
    }
    }

    @IsTest
    static void sinResponsableDelRegistroNoHayAQuienAvisar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaToquesAutomaticos.soloRegistrarAvisos = true;
        Capacitaci_n__c c = conToque1('Evou');
        update new Capacitaci_n__c(Id = c.Id, Responsable_de_la_Capacitaci_n__c = null);
        retrasar(c.Id, 3);
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        Assert.areEqual(3, EncuestaToquesAutomaticos.procesar(c.Id, resumenes), 'Los toques salen igual');
        Assert.isTrue(resumenes.isEmpty());
        Assert.areEqual(0, EncuestaToquesAutomaticos.avisosDePrueba.size());
    }
    }

    @IsTest
    static void enSandboxNoLeEscribeAUnCorreoQueNoEsDePrueba() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Capacitaci_n__c c = conToque1('Entorno+');
        // el responsable pasa a ser un cliente real: en sandbox ya no se le manda
        List<Encuesta__c> es = [SELECT Id FROM Encuesta__c WHERE Capacitacion__c = :c.Id AND Es_Adicional__c = false];
        update new Encuesta__c(Id = es[0].Id, Correo_Destinatario__c = 'cliente@empresa.test');
        retrasar(c.Id, 3);
        EncuestaAutoEnvio.simularSandbox = true;
        Assert.areEqual(2, EncuestaToquesAutomaticos.procesar(c.Id));
        EncuestaAutoEnvio.simularSandbox = false;
    }
    }

    @IsTest
    static void elTrabajoDiarioProcesaLosRegistrosPendientes() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Capacitaci_n__c c = conToque1('Entorno+ Clima');
        retrasar(c.Id, 3);
        Assert.isTrue(EncuestaToquesAutomaticos.registrosConPendientes().contains(c.Id));
        // mismo flujo que el trabajo programado: sale por lote
        new EncuestaToquesAutomaticos().execute(null);
    }
    }

    @IsTest
    static void seProgramaUnaSolaVezATodasLas9() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Id uno = EncuestaToquesAutomaticos.programar();
        Id otro = EncuestaToquesAutomaticos.programar();
        Assert.areEqual(uno, otro, 'No se duplica');
        CronTrigger t = [SELECT CronExpression FROM CronTrigger WHERE Id = :uno];
        Assert.areEqual('0 0 9 * * ?', t.CronExpression);
    }
    }

    @IsTest
    static void fueraDeUnSandboxElCorreoDelAvisoLlevaCopiaALasDireccionesDeLaEtiqueta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = false;
        EncuestaCorreo.simularEnviado = true;
        EncuestaToquesAutomaticos.soloRegistrarAvisos = true;
        Id registro = '001000000000001';
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        EncuestaToquesAutomaticos.Resumen r = new EncuestaToquesAutomaticos.Resumen();
        r.registros.add(registro);
        r.conToque2.add(registro);
        r.detalles.put(registro, new EncuestaCorreoResumen.Detalle(registro, 'Reg', 'Capacitación', 'Cta', 'Evou'));
        resumenes.put('alin.reyes@brivesoluciones.com', r);
        EncuestaToquesAutomaticos.despachar(resumenes);
        Assert.areEqual(1, EncuestaToquesAutomaticos.correosDeResumen.size());
        Messaging.SingleEmailMessage m = EncuestaToquesAutomaticos.correosDeResumen[0];
        Assert.areEqual('alin.reyes@brivesoluciones.com', m.getToAddresses()[0], 'Va al responsable');
        Assert.isNotNull(m.getCcAddresses(), 'Lleva copia');
        Assert.isTrue(m.getCcAddresses().contains('carlos.gonzalez@brivesoluciones.com'));
        Assert.isTrue(m.getCcAddresses().contains('miguel.alvarado@brivesoluciones.com'));
    }
    }

    @IsTest
    static void elCorreoDiarioTraeLoNecesarioParaElSeguimiento() {
        Id registro = '001000000000001';
        EncuestaCorreoResumen.Detalle d = new EncuestaCorreoResumen.Detalle(registro, 'Reg seguimiento', 'Capacitación', 'Cuenta X', 'Evou');
        d.personasToque2 = 2;
        d.personasCaducadas = 1;
        d.seg.responsableNombre = 'Alin Reyes';
        d.seg.responsableCorreo = 'alin.reyes@brivesoluciones.com';
        d.seg.enviadas = 4;
        d.seg.contestadas = 1;
        d.seg.sinContestar = 3;
        d.seg.promedio = 9.5;
        d.seg.siguienteToque = 3;
        d.seg.siguienteFecha = Datetime.now().addDays(3);
        d.seg.caduca = Datetime.now().addDays(6);
        d.seg.personas.add(new EncuestaCorreoResumen.Persona('uno@cliente.com', 2, false, Datetime.now()));
        d.seg.personas.add(new EncuestaCorreoResumen.Persona('dos@cliente.com', 3, true, Datetime.now().addDays(-6)));
        Messaging.SingleEmailMessage comoResponsable = EncuestaCorreoResumen.armar('Alin', 'alin.reyes@brivesoluciones.com', new List<EncuestaCorreoResumen.Detalle>{ d }, null);
        String html = comoResponsable.getHtmlBody();
        Assert.isTrue(html.contains('Responsable'), 'Rol de quien es responsable');
        Assert.isFalse(html.contains('Consultor asociado'));
        Assert.isTrue(html.contains('1 de 4 contestaron (9.5)'), 'Estado en una línea: ' + html);
        Assert.isTrue(html.contains('toque 3 el '));
        Assert.isTrue(html.contains('caduca '));
        Assert.isTrue(html.contains('Sin contestar: dos@cliente.com'), 'Solo se listan quienes caducaron, para contactarlos');
        Assert.isFalse(html.contains('uno@cliente.com'), 'Quien solo recibió el toque no se lista: se mantiene corto');
        Assert.isTrue(html.contains('Ver el dashboard de encuestas'));
        Assert.isTrue(comoResponsable.getPlainTextBody().contains('1 de 4 contestaron (9.5)'));
        Messaging.SingleEmailMessage comoConsultor = EncuestaCorreoResumen.armar('Ale', 'alejandro.dejesus@brivesoluciones.com', new List<EncuestaCorreoResumen.Detalle>{ d }, null);
        Assert.isTrue(comoConsultor.getHtmlBody().contains('Consultor asociado de Alin Reyes'), 'Rol de quien es consultor asociado');
        // sin más toques: se dice en la misma línea
        d.seg.siguienteToque = null;
        d.seg.siguienteFecha = null;
        Assert.isTrue(EncuestaCorreoResumen.resumenCorto(d).contains('sin más toques'));
    }

    @IsTest
    static void elCorreoDiarioTraeLosEnlacesYLoQueLeTocaACadaRegistro() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Capacitaci_n__c uno = conToque1('Entorno+ Clima');
        retrasar(uno.Id, 3);
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        EncuestaToquesAutomaticos.procesar(uno.Id, resumenes);
        EncuestaToquesAutomaticos.Resumen r = resumenes.get('alin.reyes@brivesoluciones.com');
        Assert.areEqual(1, r.detalles.size());
        EncuestaCorreoResumen.Detalle d = r.detalles.get(uno.Id);
        Assert.areEqual(3, d.personasToque2);
        Assert.areEqual('Capacitación', d.tipo);
        Assert.areEqual('Cuenta toques auto', d.cuenta);

        d.personasCaducadas = 1;
        EncuestaCorreoResumen.Detalle otro = new EncuestaCorreoResumen.Detalle(UserInfo.getUserId(), 'Otro registro', 'Proyecto', 'Otra cuenta', 'Evou');
        otro.personasToque3 = 2;
        Messaging.SingleEmailMessage m = EncuestaCorreoResumen.armar('Ana', 'ana@brivesoluciones.com', new List<EncuestaCorreoResumen.Detalle>{ otro, d }, EncuestaCorreo.remitenteId());
        String html = m.getHtmlBody();
        Assert.isTrue(m.getSubject().contains('2 registros con novedades'), m.getSubject());
        Assert.isTrue(html.contains('2 registros con novedades'));
        Assert.isTrue(html.unescapeHtml4().contains('1 registro con toque 2 · 1 registro con toque 3 · 1 registro con encuesta caducada sin contestar'));
        Assert.isTrue(html.contains('/lightning/r/Capacitaci_n__c/' + uno.Id + '/view'), 'Enlace al registro');
        Assert.isTrue(html.contains('/lightning/n/Dashboard_Encuestas'), 'Enlace al dashboard');
        Assert.isTrue(html.unescapeHtml4().contains('Caducó sin contestar · 1 persona'));
        Assert.isTrue(html.unescapeHtml4().contains('Toque 2 · 3 personas'));
        Assert.isTrue(html.unescapeHtml4().contains('Toque 3 · 2 personas'));
        Assert.isTrue(html.unescapeHtml4().indexOf('Caducó') < html.unescapeHtml4().indexOf('Otro registro'), 'La caducada va primero');
        Assert.isTrue(m.getPlainTextBody().contains('toque 2 (3 personas)'));
        Assert.isTrue(m.getPlainTextBody().startsWith('Hola Ana,'));
    }
    }

    @IsTest
    static void elCruceDeResponsablesEncuentraSuCorreoPorNombre() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Assert.areEqual('alin.reyes@brivesoluciones.com', EncuestaToquesAutomaticos.correoDelResponsable('Alin Reyes'));
        Assert.areEqual('alin.reyes@brivesoluciones.com', EncuestaToquesAutomaticos.correoDelResponsable('  alin reyes '), 'No importan mayúsculas ni espacios');
        Assert.areEqual('paola.morales@brivesoluciones.com', EncuestaToquesAutomaticos.correoDelResponsable('Ana Paola Morales'));
        Assert.isNull(EncuestaToquesAutomaticos.correoDelResponsable('Persona que ya no está en Brivé'), 'Ya no está en Brivé');
        Assert.isNull(EncuestaToquesAutomaticos.correoDelResponsable(null));
    }
    }

    @IsTest
    static void enSandboxLosAvisosVanAQuienCorreElTrabajoConElDestinatarioRealEnElAsunto() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaToquesAutomaticos.soloRegistrarAvisos = true;
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        EncuestaToquesAutomaticos.Resumen r = new EncuestaToquesAutomaticos.Resumen();
        Id registro = UserInfo.getUserId();
        r.registros.add(registro);
        r.conToque2.add(registro);
        r.detalles.put(registro, new EncuestaCorreoResumen.Detalle(registro, 'Reg', 'Capacitación', 'Cta', 'Evou'));
        resumenes.put('alin.reyes@brivesoluciones.com', r);
        EncuestaToquesAutomaticos.despachar(resumenes);
        Assert.areEqual(1, EncuestaToquesAutomaticos.avisosDePrueba.size());
        Assert.isTrue(EncuestaToquesAutomaticos.avisosDePrueba[0].startsWith(UserInfo.getUserId()), 'La campanita va a quien corre el trabajo');
        String correo = EncuestaCorreo.correosPermitidosEnSandbox()[0];
        if (true) {
            Assert.areEqual(1, EncuestaToquesAutomaticos.correosDeResumen.size());
            Assert.areEqual(correo, EncuestaToquesAutomaticos.correosDeResumen[0].getToAddresses()[0]);
            Assert.isTrue(EncuestaToquesAutomaticos.correosDeResumen[0].getSubject().startsWith('[Sandbox · para alin.reyes@brivesoluciones.com]'));
            Assert.isTrue(EncuestaToquesAutomaticos.correosDeResumen[0].getPlainTextBody().startsWith('Hola Alin,'));
        }
    }
    }

    @IsTest
    static void elAvisoLlegaAlResponsableYAlConsultorAsociadoSinDobleConteo() {
        Capacitaci_n__c c = conToque1('Entorno+ Clima');
        // Alin Reyes es la responsable: aunque también aparezca como consultora asociada, no se duplica. "N/A" no cuenta.
        update new Capacitaci_n__c(Id = c.Id, Consultor_Asociado__c = 'Diana Valdemar;Alin Reyes;N/A');
        retrasar(c.Id, 3);
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        EncuestaToquesAutomaticos.procesar(c.Id, resumenes);
        String correoAsociado = null;
        for (Encuesta_Responsable__mdt m : Encuesta_Responsable__mdt.getAll().values()) {
            if (m.MasterLabel == 'Diana Valdemar') {
                correoAsociado = m.Correo__c.trim().toLowerCase();
            }
        }
        Assert.isNotNull(correoAsociado, 'Diana Valdemar debe estar en la lista de responsables');
        Assert.isTrue(resumenes.containsKey('alin.reyes@brivesoluciones.com'), 'El responsable');
        Assert.isTrue(resumenes.containsKey(correoAsociado), 'El consultor asociado');
        Assert.areEqual(2, resumenes.size(), 'Responsable y un consultor: sin duplicar a la responsable ni contar N/A');
        Assert.areEqual(3, resumenes.get('alin.reyes@brivesoluciones.com').detalles.get(c.Id).personasToque2);
        Assert.areEqual(3, resumenes.get(correoAsociado).detalles.get(c.Id).personasToque2, 'Cada uno ve lo mismo, no se duplica');
        EncuestaCorreoResumen.Seguimiento seg = resumenes.get(correoAsociado).detalles.get(c.Id).seg;
        Assert.areEqual(3, seg.personas.size(), 'Las tres personas a las que se les mandó hoy');
        Assert.areEqual(3, seg.enviadas);
        Assert.areEqual(3, seg.sinContestar);
        Assert.areEqual(0, seg.contestadas);
        Assert.areEqual('Alin Reyes', seg.responsableNombre);
        Assert.areEqual('alin.reyes@brivesoluciones.com', seg.responsableCorreo);
        Assert.isNotNull(seg.siguienteFecha, 'Falta el toque 3');
        Assert.areEqual(3, seg.siguienteToque);
        Assert.isNotNull(seg.caduca);
    }

    @IsTest
    static void unConsultorAsociadoSinCorreoEnLaListaNoRecibeAviso() {
        Capacitaci_n__c c = conToque1('Entorno+ Clima');
        update new Capacitaci_n__c(Id = c.Id, Consultor_Asociado__c = 'N/A');
        retrasar(c.Id, 3);
        Map<String, EncuestaToquesAutomaticos.Resumen> resumenes = new Map<String, EncuestaToquesAutomaticos.Resumen>();
        EncuestaToquesAutomaticos.procesar(c.Id, resumenes);
        Assert.areEqual(1, resumenes.size(), 'Solo el responsable');
    }

    @IsTest
    static void elDuenoDeLaOportunidadRecibeElAvisoDelToque3PeroNoElDelToque2() {
        User vendedor = [
            SELECT Id, Email FROM User
            WHERE IsActive = true AND Profile.Name = 'Venta a Negocios & Clientes Felices' ORDER BY CreatedDate LIMIT 1
        ];
        String correoVendedor = vendedor.Email.toLowerCase();
        System.runAs(EncuestaTestAcceso.actual()) {
            EncuestaAutoEnvio.simularAutomatico = true;
            EncuestaAutoEnvio.simularSandbox = true;
            Capacitaci_n__c c = conToque1('Entorno+ Clima');
            update new Opportunity(Id = c.Oportunidad__c, OwnerId = vendedor.Id);

            retrasar(c.Id, 3);
            Map<String, EncuestaToquesAutomaticos.Resumen> delToque2 = new Map<String, EncuestaToquesAutomaticos.Resumen>();
            Assert.areEqual(3, EncuestaToquesAutomaticos.procesar(c.Id, delToque2));
            Assert.isFalse(delToque2.containsKey(correoVendedor), 'en el toque 2 el dueño no recibe aviso');

            retrasar(c.Id, 6);
            Map<String, EncuestaToquesAutomaticos.Resumen> delToque3 = new Map<String, EncuestaToquesAutomaticos.Resumen>();
            Assert.areEqual(3, EncuestaToquesAutomaticos.procesar(c.Id, delToque3));
            Assert.isTrue(delToque3.containsKey(correoVendedor), 'en el toque 3 el dueño sí recibe aviso');
            EncuestaCorreoResumen.Detalle d = delToque3.get(correoVendedor).detalles.get(c.Id);
            Assert.areEqual(3, d.personasToque3);
            Assert.isTrue(d.comoDueno, 'su aviso es el del dueño, no el del responsable');
            Messaging.SingleEmailMessage m = EncuestaCorreoResumen.armarParaDueno('Vero', correoVendedor, new List<EncuestaCorreoResumen.Detalle>{ d }, null);
            Assert.isTrue(m.getSubject().startsWith('Apoya a conseguir la encuesta de satisfacción: Cuenta toques auto (caduca '), m.getSubject());
            Assert.isTrue(m.getPlainTextBody().contains('ya va el tercer intento'));
            Assert.isTrue(m.getPlainTextBody().contains('coordínate con tu especialista'));
            Assert.isTrue(m.getPlainTextBody().contains('Tu especialista: Alin Reyes'));
            Assert.isTrue(m.getPlainTextBody().contains('Sin contestar: '));
            Assert.isTrue(EncuestaCorreoResumen.avisoParaDueno(d).startsWith('Cuenta: Cuenta toques auto · Oportunidad: Op toques. Tercer intento: Alin Reyes'));
            Assert.isTrue(m.getPlainTextBody().contains('Cuenta: Cuenta toques auto'));
            Assert.isTrue(m.getPlainTextBody().contains('Oportunidad: Op toques'));

            // al despachar, la campanita del dueño lleva su propio mensaje
            EncuestaToquesAutomaticos.soloRegistrarAvisos = true;
            EncuestaToquesAutomaticos.despachar(new Map<String, EncuestaToquesAutomaticos.Resumen>{ correoVendedor => delToque3.get(correoVendedor) });
            Assert.areEqual(1, EncuestaToquesAutomaticos.avisosDePrueba.size());
            Assert.isTrue(EncuestaToquesAutomaticos.avisosDePrueba[0].contains('Apoya a conseguir la encuesta de tu cliente'));
            Assert.isTrue(EncuestaToquesAutomaticos.avisosDePrueba[0].endsWith('|registro'), 'la campanita abre el registro');

            // con dos registros el mismo día: una campanita por cada uno, y cada una abre el suyo
            EncuestaCorreoResumen.Detalle otro = new EncuestaCorreoResumen.Detalle(c.Oportunidad__c, 'Otro registro', 'Capacitación', 'Otra cuenta', null);
            otro.comoDueno = true;
            delToque3.get(correoVendedor).registros.add(otro.id);
            delToque3.get(correoVendedor).detalles.put(otro.id, otro);
            EncuestaToquesAutomaticos.avisosDePrueba.clear();
            EncuestaToquesAutomaticos.despachar(new Map<String, EncuestaToquesAutomaticos.Resumen>{ correoVendedor => delToque3.get(correoVendedor) });
            Assert.areEqual(2, EncuestaToquesAutomaticos.avisosDePrueba.size());
            for (String aviso : EncuestaToquesAutomaticos.avisosDePrueba) {
                Assert.isTrue(aviso.endsWith('|registro'), aviso);
            }
        }
    }

    @IsTest
    static void unDuenoInactivoOInexistenteNoRecibeElAviso() {
        Assert.isNull(EncuestaToquesAutomaticos.correoDelDueno(null));
        for (User u : [SELECT Id FROM User WHERE IsActive = false LIMIT 1]) {
            Assert.isNull(EncuestaToquesAutomaticos.correoDelDueno(u.Id));
        }
    }

    @IsTest
    static void conUnaCuentaDePruebaElDuenoNoRecibeElAviso() {
        User vendedor = [SELECT Id, Email FROM User WHERE IsActive = true AND Profile.Name = 'Venta a Negocios & Clientes Felices' ORDER BY CreatedDate LIMIT 1];
        System.runAs(EncuestaTestAcceso.actual()) {
            EncuestaAutoEnvio.simularAutomatico = true;
            EncuestaAutoEnvio.simularSandbox = true;
            Capacitaci_n__c c = conToque1('Entorno+ Clima');
            update new Account(Id = [SELECT Cuenta_Comercial__c FROM Capacitaci_n__c WHERE Id = :c.Id].Cuenta_Comercial__c, Name = 'Patito Sa de CV');
            update new Opportunity(Id = c.Oportunidad__c, OwnerId = vendedor.Id);
            retrasar(c.Id, 3);
            EncuestaToquesAutomaticos.procesar(c.Id);
            retrasar(c.Id, 6);
            Map<String, EncuestaToquesAutomaticos.Resumen> delToque3 = new Map<String, EncuestaToquesAutomaticos.Resumen>();
            Assert.areEqual(3, EncuestaToquesAutomaticos.procesar(c.Id, delToque3));
            Assert.isFalse(delToque3.containsKey(vendedor.Email.toLowerCase()), 'Patito es de prueba: no se avisa al dueño');
        }
    }
}
