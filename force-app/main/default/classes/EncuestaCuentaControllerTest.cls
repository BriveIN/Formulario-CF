@IsTest
private class EncuestaCuentaControllerTest {
    @TestSetup
    static void acceso() {
        EncuestaTestAcceso.asignar();
    }


    private static Encuesta__c encuesta(Id cuenta, String token, String definicion, String area, String estatus, Decimal puntaje) {
        return new Encuesta__c(
            Token__c = token, Definicion__c = definicion, Area_Proceso__c = area, Cuenta__c = cuenta,
            Estatus__c = estatus, Puntaje__c = puntaje
        );
    }

    @IsTest
    static void promediaSoloContestadasYDesglosaPorArea() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Account cuenta = new Account(Name = 'PRUEBA Promedio');
        insert cuenta;
        insert new List<Encuesta__c>{
            encuesta(cuenta.Id, 't1', 'Mes 3', 'Clientes Felices', 'Contestada', 10),
            encuesta(cuenta.Id, 't2', 'Mes 6', 'Clientes Felices', 'Contestada', 7),
            encuesta(cuenta.Id, 't3', 'Satisfacción Capacitación', 'Centro de Especialidad', 'Contestada', 4),
            encuesta(cuenta.Id, 't4', 'Mes 9', 'Clientes Felices', 'Enviada', null),
            encuesta(cuenta.Id, 't5', 'Mes 9', 'Clientes Felices', 'Reemplazada', 1)
        };

        EncuestaCuentaController.Resumen r = EncuestaCuentaController.getResumen(cuenta.Id);

        Assert.areEqual(3, r.total);
        Assert.areEqual(7.0, r.promedio, 'Promedio de 10, 7 y 4');
        Assert.areEqual(3, r.recientes.size(), 'Solo contestadas con puntaje');
        Assert.areEqual(2, r.porArea.size());
        for (EncuestaCuentaController.Grupo g : r.porArea) {
            if (g.area == 'Clientes Felices') {
                Assert.areEqual(8.5, g.promedio);
                Assert.areEqual(2, g.total);
            } else {
                Assert.areEqual(4.0, g.promedio);
            }
        }
    }
    }

    @IsTest
    static void cuentaSinEncuestasContestadasNoTienePromedio() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Account cuenta = new Account(Name = 'PRUEBA Sin encuestas');
        insert cuenta;
        EncuestaCuentaController.Resumen r = EncuestaCuentaController.getResumen(cuenta.Id);
        Assert.isNull(r.promedio);
        Assert.areEqual(0, r.total);
        Assert.isTrue(r.porArea.isEmpty());
    }
    }

    @IsTest
    static void sinCuentaFalla() {
        System.runAs(EncuestaTestAcceso.actual()) {
        try {
            EncuestaCuentaController.getResumen(null);
            Assert.fail('Debía fallar sin cuenta');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }
    }
}