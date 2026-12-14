/**
 * @description Pruebas del candado de envíos y del calendario de toques: a cada persona, para un mismo registro, se le
 * manda hasta 3 veces mientras no conteste. El toque 2 se habilita a los 5 días del primer envío y el 3 a los 10 días, con
 * al menos 5 días entre un toque y el siguiente.
 */
@IsTest
private class EncuestaCEToquesTest {
    private static final String TIPO = 'Express Proyecto';

    private static Contact contacto() {
        Account cuenta = new Account(Name = 'Acme Toques SA');
        insert cuenta;
        Contact c = new Contact(FirstName = 'Ana', LastName = 'Toques', Email = 'ana.toques@acme.test', AccountId = cuenta.Id);
        insert c;
        return c;
    }

    private static EncuestaCEFlowAction.Respuesta enviar(Id contactoId, String referencia) {
        EncuestaCEFlowAction.Solicitud s = new EncuestaCEFlowAction.Solicitud();
        s.contactoId = contactoId;
        s.tipo = TIPO;
        s.referencia = referencia;
        return EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ s })[0];
    }

    /**
     * Hace como si hubieran pasado `dias` días (más una hora de margen, para no depender del milisegundo exacto) desde
     * todos los envíos de esa persona: mueve hacia atrás sus fechas de envío y de caducidad.
     */
    private static void pasanDias(Id contactoId, Integer dias) {
        List<Encuesta_CE__c> todas = [SELECT Id, Fecha_Envio__c, Fecha_Expiracion__c FROM Encuesta_CE__c WHERE Contacto__c = :contactoId];
        for (Encuesta_CE__c e : todas) {
            e.Fecha_Envio__c = e.Fecha_Envio__c == null ? null : e.Fecha_Envio__c.addDays(-dias).addHours(-1);
            e.Fecha_Expiracion__c = e.Fecha_Expiracion__c == null ? null : e.Fecha_Expiracion__c.addDays(-dias).addHours(-1);
        }
        update todas;
    }

    @IsTest
    static void elPrimerEnvioEsElToque1() {
        Contact c = contacto();

        EncuestaCEFlowAction.Respuesta r = enviar(c.Id, 'Proyecto Alfa');

        Assert.isTrue(r.exito, 'Error: ' + r.error);
        Assert.areEqual(1, r.toque);
        Assert.areEqual(1, [SELECT Numero_Toque__c FROM Encuesta_CE__c WHERE Contacto__c = :c.Id].Numero_Toque__c);
    }

    @IsTest
    static void elToque2NoSeHabilitaAntesDeLosCincoDias() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 4);

        EncuestaCEFlowAction.Respuesta r = enviar(c.Id, 'Proyecto Alfa');

        Assert.isFalse(r.exito);
        Assert.isTrue(r.error.contains('toque 1 de 3'), r.error);
        Assert.isTrue(r.error.contains('El toque 2 se podrá enviar a partir del'), r.error);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id]);
    }

    @IsTest
    static void aLosCincoDiasSeHabilitaElToque2YReemplazaAlAnterior() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 5);

        EncuestaCEFlowAction.Respuesta r = enviar(c.Id, 'Proyecto Alfa');

        Assert.isTrue(r.exito, 'Error: ' + r.error);
        Assert.areEqual(2, r.toque);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Estatus__c = 'Reemplazada'], 'El enlace del toque 1 ya no sirve');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Estatus__c = 'Enviada' AND Numero_Toque__c = 2]);
    }

    @IsTest
    static void elToque3SeHabilitaALosDiezDiasDelPrimerEnvio() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 5);
        Assert.areEqual(2, enviar(c.Id, 'Proyecto Alfa').toque);

        EncuestaCEFlowAction.Respuesta aunNo = enviar(c.Id, 'Proyecto Alfa');
        Assert.isFalse(aunNo.exito, 'Recién mandado el toque 2');
        Assert.isTrue(aunNo.error.contains('El toque 3 se podrá enviar a partir del'), aunNo.error);

        pasanDias(c.Id, 5); // el primer envío ya tiene 10 días y el toque 2 tiene 5
        EncuestaCEFlowAction.Respuesta tercero = enviar(c.Id, 'Proyecto Alfa');
        Assert.isTrue(tercero.exito, 'Error: ' + tercero.error);
        Assert.areEqual(3, tercero.toque);
    }

    @IsTest
    static void unToque2TardioNoSeEmpalmaConElToque3() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 8); // el toque 2 sale tarde, al día 8
        Assert.areEqual(2, enviar(c.Id, 'Proyecto Alfa').toque);

        pasanDias(c.Id, 3); // el primer envío ya tiene 11 días (toca el 3), pero el toque 2 solo 3
        Assert.isFalse(enviar(c.Id, 'Proyecto Alfa').exito, 'Deben pasar al menos 5 días desde el toque 2');

        pasanDias(c.Id, 2); // el toque 2 ya tiene 5 días
        Assert.areEqual(3, enviar(c.Id, 'Proyecto Alfa').toque);
    }

    @IsTest
    static void despuesDelToque3NoHayUnCuartoAunqueCaduque() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 5);
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 5);
        Assert.areEqual(3, enviar(c.Id, 'Proyecto Alfa').toque);

        pasanDias(c.Id, 40);
        EncuestaCEFlowAction.Respuesta cuarto = enviar(c.Id, 'Proyecto Alfa');

        Assert.isFalse(cuarto.exito);
        Assert.isTrue(cuarto.error.contains('3 toques'), cuarto.error);
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id]);
    }

    @IsTest
    static void unaEncuestaVencidaQueElProcesoHorarioNoMarcoQuedaCaducadaAlMandarElSiguienteToque() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        Encuesta_CE__c primera = [SELECT Id FROM Encuesta_CE__c WHERE Contacto__c = :c.Id];
        pasanDias(c.Id, 16); // venció hace un día y el job no la ha marcado

        EncuestaCEFlowAction.Respuesta r = enviar(c.Id, 'Proyecto Alfa');

        Assert.isTrue(r.exito, 'Error: ' + r.error);
        Assert.areEqual(2, r.toque);
        Assert.areEqual('Expirada', [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :primera.Id].Estatus__c, 'Queda caducada, no reemplazada');
    }

    @IsTest
    static void siYaContestoNoSeLeVuelveAMandarAunqueYaToque() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        Encuesta_CE__c e = [SELECT Id FROM Encuesta_CE__c WHERE Contacto__c = :c.Id];
        e.Estatus__c = 'Contestada';
        update e;
        pasanDias(c.Id, 30);

        EncuestaCEFlowAction.Respuesta r = enviar(c.Id, 'Proyecto Alfa');

        Assert.isFalse(r.exito);
        Assert.isTrue(r.error.contains('Ya contestó'), r.error);
    }

    @IsTest
    static void contestarElToque2TambienDetieneElToque3() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 5);
        enviar(c.Id, 'Proyecto Alfa');
        Encuesta_CE__c segunda = [SELECT Id FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Numero_Toque__c = 2];
        segunda.Estatus__c = 'Contestada';
        update segunda;
        pasanDias(c.Id, 10);

        Assert.isFalse(enviar(c.Id, 'Proyecto Alfa').exito);
    }

    @IsTest
    static void tambienSeBloqueaSiEstaEnSeguimientoAntesDeLosCincoDias() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        Encuesta_CE__c e = [SELECT Id FROM Encuesta_CE__c WHERE Contacto__c = :c.Id];
        e.Estatus__c = 'Sin respuesta';
        update e;

        Assert.isFalse(enviar(c.Id, 'Proyecto Alfa').exito);
    }

    @IsTest
    static void otroRegistroOTipoNoComparteElCandado() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');

        EncuestaCEFlowAction.Respuesta otroProyecto = enviar(c.Id, 'Proyecto Beta');

        Assert.isTrue(otroProyecto.exito, 'Error: ' + otroProyecto.error);
        Assert.areEqual(1, otroProyecto.toque, 'Cada registro cuenta sus propios toques');
    }

    @IsTest
    static void unaEncuestaCreadaPeroNuncaMandadaSeReutilizaYNoCuentaComoToque() {
        Contact c = contacto();
        Encuesta_CE__c pendiente = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = TIPO, Estatus__c = 'Pendiente', Contacto__c = c.Id,
            Referencia__c = 'Proyecto Alfa', Correo__c = 'ana.toques@acme.test', Empresa__c = 'Acme', Nombre_Completo__c = 'Ana',
            Fecha_Expiracion__c = Datetime.now().addDays(15)
        );
        insert pendiente;

        EncuestaCEFlowAction.Respuesta r = enviar(c.Id, 'Proyecto Alfa');

        Assert.isTrue(r.exito, 'Error: ' + r.error);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id], 'No se crea otra');
        Encuesta_CE__c g = [SELECT Estatus__c, Fecha_Envio__c FROM Encuesta_CE__c WHERE Id = :pendiente.Id];
        Assert.areEqual('Enviada', g.Estatus__c);
        Assert.isNotNull(g.Fecha_Envio__c);
    }

    @IsTest
    static void elEnvioDePruebaIgnoraElCandado() {
        Contact c = contacto();
        EncuestaCEFlowAction.Solicitud s = new EncuestaCEFlowAction.Solicitud();
        s.contactoId = c.Id;
        s.tipo = TIPO;
        s.referencia = 'Prueba Proyecto';

        EncuestaCEFlowAction.procesar(new List<EncuestaCEFlowAction.Solicitud>{ s }, true);
        EncuestaCEFlowAction.Respuesta otra = EncuestaCEFlowAction.procesar(new List<EncuestaCEFlowAction.Solicitud>{ s }, true)[0];

        Assert.isTrue(otra.exito, 'La herramienta de pruebas puede mandar varias veces');
    }

    @IsTest
    static void unAsistenteAdicionalTieneSuPropioCandadoPorCorreo() {
        EncuestaCEFlowAction.Solicitud s = new EncuestaCEFlowAction.Solicitud();
        s.tipo = TIPO;
        s.referencia = 'Proyecto Alfa';
        s.correo = 'beto@acme.test';
        s.esPrincipal = false;

        EncuestaCEFlowAction.Respuesta primera = EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ s })[0];
        EncuestaCEFlowAction.Respuesta segunda = EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ s })[0];

        Assert.isTrue(primera.exito, 'Error: ' + primera.error);
        Assert.areEqual(1, primera.toque);
        Assert.isFalse(segunda.exito);
        Assert.isTrue(segunda.error.contains('Ya se le envió'), segunda.error);
    }

    @IsTest
    static void laVistaPreviaDiceQueToqueSeriaSinCrearNada() {
        Contact c = contacto();
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(c.Id, TIPO, 'Proyecto Alfa', null);

        EncuestaCEService.Estado inicial = EncuestaCEService.evaluarEnvios(new List<EncuestaCEService.Solicitud>{ s })[0];
        Assert.isTrue(inicial.puede);
        Assert.areEqual(1, inicial.toque);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c], 'La vista previa no crea nada');

        enviar(c.Id, 'Proyecto Alfa');
        EncuestaCEService.Estado temprano = EncuestaCEService.evaluarEnvios(new List<EncuestaCEService.Solicitud>{ s })[0];
        Assert.isFalse(temprano.puede);
        Assert.isTrue(temprano.motivo.contains('El toque 2 se podrá enviar a partir del'), temprano.motivo);

        pasanDias(c.Id, 5);
        EncuestaCEService.Estado siguiente = EncuestaCEService.evaluarEnvios(new List<EncuestaCEService.Solicitud>{ s })[0];
        Assert.isTrue(siguiente.puede);
        Assert.areEqual(2, siguiente.toque, 'A los 5 días toca el toque 2');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c]);
    }

    @IsTest
    static void elCalendarioSeCuentaDesdeElPrimerEnvioConUnMinimoEntreToques() {
        Datetime primero = Datetime.newInstance(2026, 1, 1, 12, 0, 0);

        Assert.areEqual(primero.addDays(5), EncuestaCEService.fechaDelSiguienteToque(primero, primero, 2));
        Assert.areEqual(primero.addDays(10), EncuestaCEService.fechaDelSiguienteToque(primero, primero.addDays(5), 3));
        Assert.areEqual(
            primero.addDays(13), EncuestaCEService.fechaDelSiguienteToque(primero, primero.addDays(8), 3), 'Si el toque 2 salió tarde, el 3 espera 5 días más'
        );
    }

    @IsTest
    static void cadaEncuestaSinContestarDiceCuandoTocaElSiguienteToque() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        Encuesta_CE__c primera = [
            SELECT Id, Contacto__c, Correo__c, Tipo__c, Referencia__c, Capacitacion__c, Implementacion__c, Estatus__c, Es_Asistente_Adicional__c
            FROM Encuesta_CE__c WHERE Contacto__c = :c.Id
        ];

        EncuestaCEService.Estado temprano = EncuestaCEService.proximosToques(new List<Encuesta_CE__c>{ primera }).get(primera.Id);
        Assert.isFalse(temprano.puede);
        Assert.areEqual(2, temprano.toque);
        Assert.isNotNull(temprano.desde, 'Dice desde cuándo se habilita');
        Assert.isFalse(temprano.termino);

        pasanDias(c.Id, 5);
        Assert.isTrue(EncuestaCEService.proximosToques(new List<Encuesta_CE__c>{ primera }).get(primera.Id).puede, 'A los 5 días ya se puede');
    }

    @IsTest
    static void alLlegarAlToque3YaNoHayMasYLasContestadasNoTienenSiguiente() {
        Contact c = contacto();
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 5);
        enviar(c.Id, 'Proyecto Alfa');
        pasanDias(c.Id, 5);
        enviar(c.Id, 'Proyecto Alfa');
        Encuesta_CE__c tercera = [
            SELECT Id, Contacto__c, Correo__c, Tipo__c, Referencia__c, Capacitacion__c, Implementacion__c, Estatus__c, Es_Asistente_Adicional__c
            FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Numero_Toque__c = 3
        ];

        Assert.isTrue(EncuestaCEService.proximosToques(new List<Encuesta_CE__c>{ tercera }).get(tercera.Id).termino, 'Con 3 toques no hay más');

        Encuesta_CE__c segunda = [
            SELECT Id, Contacto__c, Correo__c, Tipo__c, Referencia__c, Capacitacion__c, Implementacion__c, Estatus__c, Es_Asistente_Adicional__c
            FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Numero_Toque__c = 2
        ];
        segunda.Estatus__c = 'Contestada';
        Assert.isFalse(EncuestaCEService.proximosToques(new List<Encuesta_CE__c>{ segunda }).containsKey(segunda.Id), 'Las contestadas no llevan siguiente');
    }
}