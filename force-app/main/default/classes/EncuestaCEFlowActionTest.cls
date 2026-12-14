/**
 * @description Pruebas de EncuestaCEFlowAction (la acción que el flow del correo invoca antes de enviarlo).
 */
@IsTest
private class EncuestaCEFlowActionTest {
    private static Contact crearContacto(String empresa, String correo) {
        Account cuenta = new Account(Name = empresa);
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = correo, AccountId = cuenta.Id);
        insert contacto;
        return contacto;
    }

    private static EncuestaCEFlowAction.Solicitud solicitud(Id contactoId, String tipo, String referencia) {
        EncuestaCEFlowAction.Solicitud s = new EncuestaCEFlowAction.Solicitud();
        s.contactoId = contactoId;
        s.tipo = tipo;
        s.referencia = referencia;
        s.consultor = 'Luis Raymondi';
        return s;
    }

    @IsTest
    static void creaLaEncuestaYDevuelveElEnlace() {
        Contact c = crearContacto('Acme', 'ana@acme.test');

        List<EncuestaCEFlowAction.Respuesta> r = EncuestaCEFlowAction.crear(
            new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Evaluatest IA', 'Proyecto Alfa') }
        );

        Assert.isTrue(r[0].exito, 'Error: ' + r[0].error);
        Assert.isTrue(Pattern.matches('https://.+/encuestasce/\\?t=[0-9a-f]{64}', r[0].enlace), 'Enlace inesperado: ' + r[0].enlace);
        Encuesta_CE__c e = [
            SELECT Token__c, Estatus__c, Fecha_Envio__c, Tipo__c, Empresa__c, Correo__c, Referencia__c, Consultor_Nombre__c
            FROM Encuesta_CE__c WHERE Contacto__c = :c.Id
        ];
        Assert.isTrue(r[0].enlace.endsWith(e.Token__c), 'El enlace lleva el token de la encuesta');
        Assert.areEqual('Enviada', e.Estatus__c);
        Assert.isNotNull(e.Fecha_Envio__c);
        Assert.areEqual('Acme', e.Empresa__c);
        Assert.areEqual('ana@acme.test', e.Correo__c);
        Assert.areEqual('Proyecto Alfa', e.Referencia__c);
        Assert.areEqual('Luis Raymondi', e.Consultor_Nombre__c);
    }

    @IsTest
    static void correrDosVecesReutilizaLaEncuestaYConservaLaFechaDeEnvio() {
        Contact c = crearContacto('Acme', 'ana@acme.test');
        EncuestaCEFlowAction.Respuesta primera = EncuestaCEFlowAction.crear(
            new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Capacitación Entorno+', 'Sesión 2026-10-21') }
        )[0];
        Datetime envio = [SELECT Fecha_Envio__c FROM Encuesta_CE__c WHERE Contacto__c = :c.Id].Fecha_Envio__c;

        EncuestaCEFlowAction.Respuesta segunda = EncuestaCEFlowAction.crear(
            new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Capacitación Entorno+', 'Sesión 2026-10-21') }
        )[0];

        Assert.areEqual(primera.enlace, segunda.enlace, 'Mismo enlace');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id]);
        Assert.areEqual(envio, [SELECT Fecha_Envio__c FROM Encuesta_CE__c WHERE Contacto__c = :c.Id].Fecha_Envio__c);
    }

    @IsTest
    static void alEnviarLaCaducidadSeCuentaDesdeElEnvioA15DiasNaturales() {
        Contact c = crearContacto('Acme', 'ana@acme.test');

        EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Proyecto', 'Proyecto Alfa') });

        Encuesta_CE__c e = [SELECT Estatus__c, Fecha_Envio__c, Fecha_Expiracion__c FROM Encuesta_CE__c WHERE Contacto__c = :c.Id];
        Assert.areEqual('Enviada', e.Estatus__c);
        Assert.areEqual(e.Fecha_Envio__c.addDays(15), e.Fecha_Expiracion__c, 'Caduca 15 días después de enviada, no de creada');
    }

    @IsTest
    static void volverAMandarNoCambiaLaFechaDeEnvioNiLaCaducidad() {
        Contact c = crearContacto('Acme', 'ana@acme.test');
        EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Proyecto', 'Proyecto Alfa') });
        Encuesta_CE__c antes = [SELECT Fecha_Envio__c, Fecha_Expiracion__c FROM Encuesta_CE__c WHERE Contacto__c = :c.Id];

        EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Proyecto', 'Proyecto Alfa') });

        Encuesta_CE__c despues = [SELECT Fecha_Envio__c, Fecha_Expiracion__c FROM Encuesta_CE__c WHERE Contacto__c = :c.Id];
        Assert.areEqual(antes.Fecha_Envio__c, despues.Fecha_Envio__c);
        Assert.areEqual(antes.Fecha_Expiracion__c, despues.Fecha_Expiracion__c);
    }

    @IsTest
    static void forzarNuevaReemplazaElEnlaceAnteriorSinContestar() {
        Contact c = crearContacto('Acme', 'ana@acme.test');
        EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Proyecto', 'Proyecto Alfa') });

        EncuestaCEFlowAction.procesar(new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Proyecto', 'Proyecto Alfa') }, true);

        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Estatus__c = 'Reemplazada']);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Estatus__c = 'Enviada']);
    }

    @IsTest
    static void referenciasDistintasSonEncuestasDistintas() {
        Contact c = crearContacto('Acme', 'ana@acme.test');

        List<EncuestaCEFlowAction.Respuesta> r = EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{
            solicitud(c.Id, 'Evaluatest IA', 'Sesión 1'), solicitud(c.Id, 'Evaluatest IA', 'Sesión 2')
        });

        Assert.isTrue(r[0].exito && r[1].exito);
        Assert.areNotEqual(r[0].enlace, r[1].enlace);
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id AND Estatus__c = 'Enviada']);
    }

    @IsTest
    static void unContactoSinCorreoNoDetieneAlResto() {
        Contact bueno = crearContacto('Acme', 'ana@acme.test');
        Contact sinCorreo = crearContacto('Sin correo SA', null);

        List<EncuestaCEFlowAction.Respuesta> r = EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{
            solicitud(sinCorreo.Id, 'Evaluatest IA', 'X'), solicitud(bueno.Id, 'Evaluatest IA', 'X')
        });

        Assert.isFalse(r[0].exito);
        Assert.isTrue(r[0].error.contains('correo'), 'Motivo: ' + r[0].error);
        Assert.isTrue(r[1].exito, 'El contacto válido sí recibe su enlace');
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :sinCorreo.Id]);
    }

    @IsTest
    static void unaCapacitacionQueNoExisteSeReportaSinLanzarExcepcion() {
        Contact c = crearContacto('Acme', 'ana@acme.test');
        EncuestaCEFlowAction.Solicitud s = solicitud(c.Id, 'Capacitación Entorno+', null);
        s.capacitacionId = Capacitaci_n__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001';

        EncuestaCEFlowAction.Respuesta r = EncuestaCEFlowAction.crear(new List<EncuestaCEFlowAction.Solicitud>{ s })[0];

        Assert.isFalse(r.exito);
        Assert.isTrue(r.error.contains('capacitación'), 'Motivo: ' + r.error);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c WHERE Contacto__c = :c.Id]);
    }

    @IsTest
    static void unTipoInvalidoSeReportaSinLanzarExcepcion() {
        Contact c = crearContacto('Acme', 'ana@acme.test');

        EncuestaCEFlowAction.Respuesta r = EncuestaCEFlowAction.crear(
            new List<EncuestaCEFlowAction.Solicitud>{ solicitud(c.Id, 'Mes 3', null) }
        )[0];

        Assert.isFalse(r.exito);
        Assert.isTrue(r.error.contains('Tipo'), 'Motivo: ' + r.error);
    }
}
