@IsTest
private class EncuestaEnvioControllerTest {
    private static final String CORREO = 'ana.prueba@brivesoluciones.com';
    private static final List<String> LAS_SEIS = new List<String>{ 'Mes 3', 'Mes 6', 'Mes 9', 'Satisfacción Capacitación', 'Satisfacción Implementación', 'Satisfacción Proyecto' };

    private static void esperarError(String tipoDeProblema, List<String> tipos, String correo, String fragmento) {
        try {
            EncuestaEnvioController.enviar(tipos, correo);
            Assert.fail('Debía fallar: ' + tipoDeProblema);
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains(fragmento), tipoDeProblema + ' → ' + e.getMessage());
        }
    }

    @IsTest
    static void sinPermisoNoSePuedeUsarNiVerLaConfiguracion() {
        // Sin el permiso personalizado la clase se niega aunque la llamen directo.
        EncuestaEnvioController.permisoForzado = false;
        esperarError('sin permiso', LAS_SEIS, CORREO, 'No tienes permiso');
        try {
            EncuestaEnvioController.getConfiguracion();
            Assert.fail('Debía fallar');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('No tienes permiso'));
        }
    }

    @IsTest
    static void enProduccionNoFunciona() {
        EncuestaEnvioController.permisoForzado = true;
        EncuestaEnvioController.simularProduccion = true;
        esperarError('producción', LAS_SEIS, CORREO, 'solo funciona en un sandbox');
    }

    @IsTest
    static void soloCorreosValidosYDelDominioPermitido() {
        EncuestaEnvioController.permisoForzado = true;
        esperarError('formato', LAS_SEIS, 'no-es-correo', 'no es un correo electrónico válido');
        esperarError('dominio', LAS_SEIS, 'ana@gmail.com', 'Solo se puede enviar a correos de');
        esperarError('vacío', LAS_SEIS, '', 'no es un correo electrónico válido');
    }

    @IsTest
    static void hayQueElegirEncuestasValidas() {
        EncuestaEnvioController.permisoForzado = true;
        esperarError('ninguna', new List<String>(), CORREO, 'al menos una encuesta');
        esperarError('inexistente', new List<String>{ 'Mes 99' }, CORREO, 'no existe o no está activa');
    }

    @IsTest
    static void laConfiguracionListaLasSeisEnOrdenYElDominio() {
        EncuestaEnvioController.permisoForzado = true;
        EncuestaEnvioController.Configuracion c = EncuestaEnvioController.getConfiguracion();
        List<String> nombres = new List<String>();
        for (EncuestaEnvioController.Opcion o : c.opciones) {
            nombres.add(o.valor);
        }
        Assert.areEqual(LAS_SEIS, nombres);
        Assert.areEqual(new List<String>{ 'brivesoluciones.com' }, c.dominios);
        Assert.areEqual('Clientes Felices', c.opciones[0].area);
        Assert.areEqual('Centro de Especialidad', c.opciones[5].area);
    }

    @IsTest
    static void enviaLasSeisEncuestasAUnCorreo() {
        EncuestaEnvioController.permisoForzado = true;
        EncuestaEnvioController.simularCorreoEnviado = true;
        Test.startTest();
        List<EncuestaEnvioController.ResultadoEnvio> r = EncuestaEnvioController.enviar(LAS_SEIS, CORREO);
        Test.stopTest();

        Assert.areEqual(6, r.size());
        for (EncuestaEnvioController.ResultadoEnvio x : r) {
            Assert.isTrue(x.exito, x.tipo + ' → ' + x.mensaje);
            Assert.isTrue(x.enlace.contains('/encuestas/?t='), 'Trae el enlace: ' + x.enlace);
        }
        Assert.areEqual(LAS_SEIS, new List<String>{ r[0].tipo, r[1].tipo, r[2].tipo, r[3].tipo, r[4].tipo, r[5].tipo }, 'Sale en el orden del negocio');
        List<Encuesta__c> encuestas = [SELECT Definicion__c, Estatus__c, Fecha_Envio__c, Contacto__r.Email, Cuenta__r.Name FROM Encuesta__c];
        Assert.areEqual(6, encuestas.size());
        for (Encuesta__c e : encuestas) {
            Assert.areEqual('Enviada', e.Estatus__c);
            Assert.isNotNull(e.Fecha_Envio__c);
            Assert.areEqual(CORREO, e.Contacto__r.Email);
            Assert.isTrue(e.Cuenta__r.Name.startsWith('PRUEBA Encuestas'));
        }
    }

    @IsTest
    static void cadaEnvioCreaEncuestaNuevaPeroReutilizaLosDatosDePrueba() {
        EncuestaEnvioController.permisoForzado = true;
        EncuestaEnvioController.simularCorreoEnviado = true;
        EncuestaEnvioController.enviar(new List<String>{ 'Mes 3', 'Satisfacción Capacitación' }, CORREO);
        EncuestaEnvioController.enviar(new List<String>{ 'Mes 3', 'Satisfacción Capacitación' }, CORREO);
        Assert.areEqual(4, [SELECT COUNT() FROM Encuesta__c], 'Dos envíos = dos encuestas por tipo');
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = :CORREO], 'El contacto de prueba se reutiliza');
        Assert.areEqual(1, [SELECT COUNT() FROM Programa_de_Acompa_amiento__c]);
        Assert.areEqual(1, [SELECT COUNT() FROM Capacitaci_n__c]);
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta__c WHERE Estatus__c = 'Reemplazada'], 'La anterior sin contestar deja de servir');
    }

    @IsTest
    static void respetaElTopeDeEnviosPorHora() {
        EncuestaEnvioController.permisoForzado = true;
        EncuestaEnvioController.simularCorreoEnviado = true;
        EncuestaEnvioController.maxPorHora = 3;
        EncuestaEnvioController.enviar(new List<String>{ 'Mes 3', 'Mes 6' }, CORREO);
        esperarError('tope', new List<String>{ 'Mes 9', 'Satisfacción Proyecto' }, CORREO, 'Se alcanzó el tope de 3');
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta__c]);
    }

    @IsTest
    static void elCorreoDiceDeQueSeTrata() {
        Assert.isTrue(EncuestaEnvioController.frase('Mes 6').contains('Mes 6'));
        Assert.isTrue(EncuestaEnvioController.frase('Satisfacción Capacitación').contains('capacitación'));
        Assert.isTrue(EncuestaEnvioController.frase('Satisfacción Implementación').contains('implementación'));
        Assert.isTrue(EncuestaEnvioController.frase('Satisfacción Proyecto').contains('proyecto'));
    }

    @IsTest
    static void siElCorreoNoSaleLaEncuestaNoQuedaEnviada() {
        // Sin simular el correo, en un sandbox con el correo desactivado el envío falla: la encuesta queda Pendiente.
        EncuestaEnvioController.permisoForzado = true;
        List<EncuestaEnvioController.ResultadoEnvio> r = EncuestaEnvioController.enviar(new List<String>{ 'Mes 3' }, CORREO);
        Assert.areEqual(1, r.size());
        Assert.isNotNull(r[0].enlace, 'La encuesta se creó y el enlace existe');
        if (!r[0].exito) {
            Assert.areEqual('Pendiente', [SELECT Estatus__c FROM Encuesta__c LIMIT 1].Estatus__c);
        } else {
            Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta__c LIMIT 1].Estatus__c);
        }
    }
}