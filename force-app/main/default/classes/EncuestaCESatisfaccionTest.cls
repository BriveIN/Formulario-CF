/**
 * @description Pruebas de la satisfacción por registro: promedio de promedios de las encuestas contestadas, guardado como
 * porcentaje en la capacitación y en la implementación (EncuestaCESatisfaccion + EncuestaCETrigger).
 */
@IsTest
private class EncuestaCESatisfaccionTest {
    private static Capacitaci_n__c capacitacion() {
        Account cuenta = new Account(Name = 'Acme Satisfacción SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Satis', Email = 'ana.satis@acme.test', AccountId = cuenta.Id);
        insert contacto;
        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad Satis', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;
        Capacitaci_n__c cap = new Capacitaci_n__c(
            Name = 'Capacitación Satis', Oportunidad__c = oportunidad.Id, Contacto__c = contacto.Id, Cuenta_Comercial__c = cuenta.Id,
            Soluci_n_Adquirida__c = 'Evou', Responsable_de_la_Capacitaci_n__c = 'Lizbeth Hernández', Tipo_de_sesion__c = 'Online'
        );
        insert cap;
        return cap;
    }

    private static Delivery_y_Desarrollo__c implementacion() {
        Account cuenta = new Account(Name = 'Beta Satisfacción SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Beto', LastName = 'Satis', Email = 'beto.satis@beta.test', AccountId = cuenta.Id);
        insert contacto;
        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad Beta Satis', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;
        Delivery_y_Desarrollo__c d = new Delivery_y_Desarrollo__c(
            Name = 'Implementación Satis', Oportunidad__c = oportunidad.Id, Contacto__c = contacto.Id, Cuenta_Comercial__c = cuenta.Id,
            Soluci_n_adquirida__c = 'Evaluatest', Tipo_de_Ejecucion__c = 'Proyecto', Responsable_de_la_Implementaci_n__c = 'Paola Zetina'
        );
        insert d;
        return d;
    }

    /** Promedio de lo que viene (ignora nulos), a un entero: la encuesta express tiene una sola calificación. */
    private static Decimal promedioDe(Decimal a, Decimal b, Decimal c) {
        Decimal suma = 0;
        Integer n = 0;
        for (Decimal v : new List<Decimal>{ a, b, c }) {
            if (v != null) {
                suma += v;
                n++;
            }
        }
        return n == 0 ? null : (suma / n).setScale(0);
    }

    private static Encuesta_CE__c evou(Id capId, String correo, String estatus, Decimal utilidad, Decimal contenido, Decimal desempeno) {
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Capacitación', Estatus__c = estatus, Capacitacion__c = capId, Correo__c = correo,
            Empresa__c = 'Acme', Nombre_Completo__c = 'Asistente', Calificacion_Express__c = promedioDe(utilidad, contenido, desempeno)
        );
        insert e;
        return e;
    }

    private static Decimal satisfaccionDe(Id capId) {
        return [SELECT Satisfaccion_capacitacion__c FROM Capacitaci_n__c WHERE Id = :capId].Satisfaccion_capacitacion__c;
    }

    @IsTest
    static void elRegistroGuardaElPromedioDePromediosEnPorcentaje() {
        Capacitaci_n__c cap = capacitacion();

        evou(cap.Id, 'a@acme.test', 'Contestada', 9, 8, 10); // 9.0
        Assert.areEqual(90, satisfaccionDe(cap.Id), 'Con una encuesta es su propio promedio x 10');
        evou(cap.Id, 'b@acme.test', 'Contestada', 7, 7, 7); // 7.0

        Assert.areEqual(80, satisfaccionDe(cap.Id), 'Promedio de 9.0 y 7.0');
    }

    @IsTest
    static void cadaAsistentePesaLoMismoAunqueDejePreguntasVacias() {
        Capacitaci_n__c cap = capacitacion();

        evou(cap.Id, 'a@acme.test', 'Contestada', 10, null, null); // 10.0 con una sola pregunta
        evou(cap.Id, 'b@acme.test', 'Contestada', 4, 4, 4); // 4.0

        Assert.areEqual(70, satisfaccionDe(cap.Id), 'Promedio de promedios (10 y 4), no de las 4 respuestas juntas (55)');
    }

    @IsTest
    static void soloCuentanLasEncuestasContestadas() {
        Capacitaci_n__c cap = capacitacion();
        evou(cap.Id, 'a@acme.test', 'Contestada', 10, 10, 10);

        evou(cap.Id, 'b@acme.test', 'Enviada', 2, 2, 2);
        evou(cap.Id, 'c@acme.test', 'Reemplazada', 2, 2, 2);
        evou(cap.Id, 'd@acme.test', 'Expirada', 2, 2, 2);

        Assert.areEqual(100, satisfaccionDe(cap.Id), 'Cabe el 100 %');
    }

    @IsTest
    static void alContestarseUnaEncuestaPendienteElPromedioSeActualiza() {
        Capacitaci_n__c cap = capacitacion();
        evou(cap.Id, 'a@acme.test', 'Contestada', 10, 10, 10);
        Encuesta_CE__c b = evou(cap.Id, 'b@acme.test', 'Enviada', 6, 6, 6);
        Assert.areEqual(100, satisfaccionDe(cap.Id));

        b.Estatus__c = 'Contestada';
        update b;

        Assert.areEqual(80, satisfaccionDe(cap.Id));
    }

    @IsTest
    static void siUnaEncuestaContestadaSeReemplazaOSeBorraSeRecalcula() {
        Capacitaci_n__c cap = capacitacion();
        evou(cap.Id, 'a@acme.test', 'Contestada', 10, 10, 10);
        Encuesta_CE__c b = evou(cap.Id, 'b@acme.test', 'Contestada', 6, 6, 6);
        Encuesta_CE__c c = evou(cap.Id, 'c@acme.test', 'Contestada', 2, 2, 2);
        Assert.areEqual(60, satisfaccionDe(cap.Id));

        b.Estatus__c = 'Reemplazada';
        update b;
        Assert.areEqual(60, satisfaccionDe(cap.Id), 'Promedio de 10 y 2');

        delete c;
        Assert.areEqual(100, satisfaccionDe(cap.Id));
    }

    @IsTest
    static void sinEncuestasContestadasNoSeTocaUnValorCapturadoAMano() {
        Capacitaci_n__c cap = capacitacion();
        cap.Satisfaccion_capacitacion__c = 55;
        update cap;

        Encuesta_CE__c e = evou(cap.Id, 'a@acme.test', 'Enviada', 10, 10, 10);
        Assert.areEqual(55, satisfaccionDe(cap.Id));

        e.Estatus__c = 'Expirada';
        update e;
        Assert.areEqual(55, satisfaccionDe(cap.Id));
    }

    @IsTest
    static void laImplementacionPromediaTodasLasPreguntasDeEscalaDeProyectoYSobrescribeElValorManual() {
        Delivery_y_Desarrollo__c d = implementacion();
        d.Satisfacion_del_Cliente__c = 50;
        Database.update(d, AccessLevel.SYSTEM_MODE); // el valor capturado a mano

        insert new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Proyecto', Estatus__c = 'Contestada', Implementacion__c = d.Id,
            Correo__c = 'p@beta.test', Empresa__c = 'Beta', Nombre_Completo__c = 'Principal', Calificacion_Express__c = 9
        );

        Assert.areEqual(90, [SELECT Satisfacion_del_Cliente__c FROM Delivery_y_Desarrollo__c WHERE Id = :d.Id].Satisfacion_del_Cliente__c);
    }

    @IsTest
    static void recalcularTodoLlenaLosRegistrosYaContestados() {
        Capacitaci_n__c cap = capacitacion();
        evou(cap.Id, 'a@acme.test', 'Contestada', 8, 8, 8);
        cap.Satisfaccion_capacitacion__c = 10;
        update cap;

        EncuestaCESatisfaccion.recalcularTodo();

        Assert.areEqual(80, satisfaccionDe(cap.Id));
    }

    @IsTest
    static void elIndicadorIgnoraLoQueNoEsEscalaYElCeroCuenta() {
        Assert.isNull(EncuestaCESatisfaccion.indicadorExacto(new Encuesta_CE__c(Tipo__c = 'Express Capacitación')));
        Assert.areEqual(5.0, EncuestaCESatisfaccion.indicadorExacto(
            new Encuesta_CE__c(Tipo__c = 'Express Proyecto', Calificacion_Express__c = 5)
        ));
    }
}