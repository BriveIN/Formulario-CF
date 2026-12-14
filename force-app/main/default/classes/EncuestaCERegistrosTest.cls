/**
 * @description Pruebas de dónde se ven las respuestas de las encuestas express: la tarjeta del registro (capacitación,
 * implementación o proyecto) y el bloque de la oportunidad.
 */
@IsTest
private class EncuestaCERegistrosTest {
    private static Opportunity oportunidad() {
        Account cuenta = new Account(Name = 'Acme Registros SA');
        insert cuenta;
        Opportunity o = new Opportunity(Name = 'Oportunidad Registros', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert o;
        return o;
    }

    private static Capacitaci_n__c capacitacion(Opportunity o) {
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Registros', Email = 'ana.registros@acme.test', AccountId = o.AccountId);
        Database.DMLOptions permitirDuplicados = new Database.DMLOptions();
        permitirDuplicados.duplicateRuleHeader.allowSave = true;
        Database.insert(contacto, permitirDuplicados);
        Capacitaci_n__c cap = new Capacitaci_n__c(
            Name = 'Capacitación Registros', Oportunidad__c = o.Id, Contacto__c = contacto.Id, Cuenta_Comercial__c = o.AccountId,
            Soluci_n_Adquirida__c = 'Evou', Responsable_de_la_Capacitaci_n__c = 'Lizbeth Hernández', Tipo_de_sesion__c = 'Online'
        );
        insert cap;
        return cap;
    }

    private static Encuesta_CE__c contestada(Capacitaci_n__c cap, Opportunity o) {
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Capacitación', Estatus__c = 'Contestada',
            Capacitacion__c = cap.Id, Cuenta__c = o.AccountId, Contacto__c = cap.Contacto__c, Correo__c = 'ana.registros@acme.test',
            Empresa__c = 'Acme Registros SA', Nombre_Completo__c = 'Ana Registros', Responsable__c = 'Lizbeth Hernández',
            Calificacion_Express__c = 8, Aspectos__c = 'Contenido;Tiempos', Temas_Resumen__c = 'Contenido: Temario', Mejora__c = 'Más ejemplos',
            Fecha_Envio__c = Datetime.now().addDays(-1), Fecha_Respuesta__c = Datetime.now()
        );
        insert e;
        return e;
    }

    @IsTest
    static void laTarjetaDelRegistroTraeLaRespuestaDeLaEncuestaContestada() {
        Opportunity o = oportunidad();
        Capacitaci_n__c cap = capacitacion(o);
        contestada(cap, o);

        EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id);

        Assert.areEqual(1, c.enviadas.size());
        EncuestaCEEnviarRegistroController.Enviada e = c.enviadas[0];
        Assert.areEqual(8, e.calificacion);
        Assert.areEqual('Contenido, Tiempos', e.aspectos);
        Assert.areEqual('Contenido: Temario', e.temas);
        Assert.areEqual('Más ejemplos', e.comentario);
    }

    @IsTest
    static void unaEncuestaSinContestarNoTraeRespuesta() {
        Opportunity o = oportunidad();
        Capacitaci_n__c cap = capacitacion(o);
        insert new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Capacitación', Estatus__c = 'Enviada', Capacitacion__c = cap.Id,
            Correo__c = 'ana.registros@acme.test', Calificacion_Express__c = 3, Fecha_Envio__c = Datetime.now()
        );

        EncuestaCEEnviarRegistroController.Enviada e = EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id).enviadas[0];

        Assert.isNull(e.calificacion, 'Un dato suelto de una encuesta sin contestar no se enseña');
        Assert.isNull(e.comentario);
    }

    @IsTest
    static void laOportunidadTraeLasEncuestasDeSusRegistrosYLaCuentaLasDeTodasSusOportunidades() {
        Opportunity o = oportunidad();
        Capacitaci_n__c cap = capacitacion(o);
        contestada(cap, o);
        Opportunity otra = new Opportunity(Name = 'Otra oportunidad', AccountId = o.AccountId, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert otra;
        Capacitaci_n__c capOtra = capacitacion(otra);
        contestada(capOtra, otra);
        EncuestaCentralSync.sincronizar();

        Assert.areEqual(1, EncuestaCEPanelController.listarPorOportunidad(o.Id).size(), 'Solo las de esa oportunidad');
        Assert.areEqual(2, EncuestaCEPanelController.listarPorCuenta(o.AccountId).size(), 'La cuenta junta las de todas');
        Assert.isTrue(EncuestaCEPanelController.listarPorOportunidad(null).isEmpty());
    }

    @IsTest
    static void elDetalleMuestraLaEncuestaTalComoSeContestoSinEsperarLaSincronizacion() {
        Opportunity o = oportunidad();
        Capacitaci_n__c cap = capacitacion(o);
        Encuesta_CE__c e = contestada(cap, o);
        e.Solucion_Servicio__c = 'Evaluatest IA';
        update e;
        insert new Encuesta_CE_Tema__c(Encuesta__c = e.Id, Aspecto__c = 'Contenido', Tema__c = 'Temario');
        EncuestaCentralSync.sincronizar();
        // La respuesta se cambia después de sincronizar: el detalle lee la encuesta, no la copia central.
        e.Calificacion_Express__c = 6;
        update e;
        Id central = [SELECT Id FROM Encuesta__c WHERE Origen_Id__c = :e.Id].Id;

        EncuestaCEPanelController.DetalleExpress d = EncuestaCEPanelController.detalleExpress(central);

        Assert.areEqual(6, d.calificacion, 'Lee en vivo, sin esperar al proceso de sincronización');
        Assert.areEqual('Capacitación', d.servicio);
        Assert.areEqual(4, d.aspectos.size(), 'Todos los aspectos que vio el cliente');
        Map<String, EncuestaCEPanelController.AspectoDetalle> porNombre = new Map<String, EncuestaCEPanelController.AspectoDetalle>();
        for (EncuestaCEPanelController.AspectoDetalle a : d.aspectos) {
            porNombre.put(a.nombre, a);
        }
        Assert.isTrue(porNombre.get('Contenido').elegido && porNombre.get('Tiempos').elegido);
        Assert.isFalse(porNombre.get('Especialista').elegido);
        Integer marcados = 0;
        for (EncuestaCEPanelController.TemaDetalle t : porNombre.get('Contenido').temas) {
            marcados += t.elegido ? 1 : 0;
            Assert.isTrue(t.elegido == (t.texto == 'Temario'));
        }
        Assert.areEqual(1, marcados);
        Assert.areEqual('Más ejemplos', d.comentario);
    }

    @IsTest
    static void elDetalleDeAlgoQueNoEsExpressDevuelveNull() {
        Assert.isNull(EncuestaCEPanelController.detalleExpress(null));
    }

    @IsTest
    static void elPanelMuestraElNombreDeQuienContestoYNoElDelContactoDelRegistro() {
        Opportunity o = oportunidad();
        Capacitaci_n__c cap = capacitacion(o);
        Encuesta_CE__c e = contestada(cap, o);
        e.Nombre_Completo__c = 'Beto Asistente';
        e.Correo__c = 'beto.asistente@acme.test';
        e.Es_Asistente_Adicional__c = true;
        update e;
        EncuestaCentralSync.sincronizar();

        EncuestaCEPanelController.Fila f = EncuestaCEPanelController.listar(null, null, null, null, 'Capacitación')[0];

        Assert.areEqual('Beto Asistente', f.nombre, 'Sale quien contestó, no el contacto principal del registro');
        Assert.areEqual('beto.asistente@acme.test', f.correo);
        Assert.areEqual('Beto Asistente', EncuestaCEPanelController.listarPorCuenta(o.AccountId)[0].nombre);
    }

    @IsTest
    static void elPanelPoneAlDiaLoQueElClienteContestoSinEsperarLaCorridaPorHora() {
        Opportunity o = oportunidad();
        Capacitaci_n__c cap = capacitacion(o);
        Encuesta_CE__c e = contestada(cap, o);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c], 'Todavía no se ha copiado');

        List<EncuestaCEPanelController.Fila> filas = EncuestaCEPanelController.listar(null, null, null, null, 'Capacitación');

        Assert.areEqual(1, filas.size(), 'El panel la copia al consultar');
        Assert.areEqual(8.0, filas[0].satisfaccion);
        Assert.areEqual(0, EncuestaCentralAlDia.ponerAlDia(), 'Con todo copiado no hay nada que hacer');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Origen_Id__c = :e.Id]);
    }
}
