/**
 * @description Pruebas de la satisfacción que se escribe en la capacitación o implementación al contestar las encuestas de satisfacción.
 */
@IsTest
private class EncuestaSatisfaccionTest {
    @TestSetup
    static void acceso() {
        EncuestaTestAcceso.asignar();
    }

    private static Opportunity crearOportunidad(Account cuenta) {
        Opportunity op = new Opportunity(Name = 'Op ' + cuenta.Name, AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        return op;
    }

    private static Capacitaci_n__c crearCapacitacion() {
        return crearCapacitacion('uno');
    }

    /** `sufijo` distinto = cuenta y contacto distintos (si no, la regla de duplicados no deja crear el segundo). */
    private static Capacitaci_n__c crearCapacitacion(String sufijo) {
        Account cuenta = new Account(Name = 'Cuenta sat cap ' + sufijo);
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Luis ' + sufijo, LastName = 'Gómez ' + sufijo, Email = 'luis.' + sufijo + '.sat@acme.test', AccountId = cuenta.Id);
        insert contacto;
        Capacitaci_n__c c = new Capacitaci_n__c(
            Name = 'Cap sat', Oportunidad__c = crearOportunidad(cuenta).Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = contacto.Id, Soluci_n_Adquirida__c = 'Entorno+ Clima'
        );
        insert c;
        return c;
    }

    private static Delivery_y_Desarrollo__c crearImplementacion() {
        Account cuenta = new Account(Name = 'Cuenta sat imp');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Eva', LastName = 'Soto', Email = 'eva.sat@acme.test', AccountId = cuenta.Id);
        insert contacto;
        Delivery_y_Desarrollo__c d = new Delivery_y_Desarrollo__c(
            Name = 'Imp sat', Oportunidad__c = crearOportunidad(cuenta).Id, Cuenta_Comercial__c = cuenta.Id, Contacto__c = contacto.Id
        );
        insert d;
        return d;
    }

    /** Una encuesta nueva (otro asistente) del mismo registro; `forzarNueva` no reemplaza a las contestadas. */
    private static Encuesta__c nuevaEncuesta(Id registroId, String definicion) {
        return EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ registroId }, definicion, null, true).encuestas.get(registroId);
    }

    private static void contestar(Id encuestaId, Decimal puntaje) {
        update new Encuesta__c(Id = encuestaId, Estatus__c = EncuestaService.ESTATUS_CONTESTADA, Puntaje__c = puntaje, Fecha_Respuesta__c = Datetime.now());
    }

    private static Decimal satisfaccionCap(Id id) {
        return [SELECT Satisfacci_n_Capacitaci_n__c FROM Capacitaci_n__c WHERE Id = :id].Satisfacci_n_Capacitaci_n__c;
    }

    private static Decimal satisfaccionImp(Id id) {
        return [SELECT Satisfacion_del_Cliente__c FROM Delivery_y_Desarrollo__c WHERE Id = :id].Satisfacion_del_Cliente__c;
    }

    @IsTest
    static void contestarUnaCapacitacionLlenaElPorcentaje() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion();
        Encuesta__c e = nuevaEncuesta(c.Id, 'Satisfacción Capacitación');
        Assert.isNull(satisfaccionCap(c.Id), 'Sin contestar no se escribe nada');
        contestar(e.Id, 9);
        Assert.areEqual(9, satisfaccionCap(c.Id));
    }
    }

    @IsTest
    static void variosAsistentesPromedianSusPromediosYSeRedondea() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion();
        contestar(nuevaEncuesta(c.Id, 'Satisfacción Capacitación').Id, 9);
        contestar(nuevaEncuesta(c.Id, 'Satisfacción Capacitación').Id, 8);
        contestar(nuevaEncuesta(c.Id, 'Satisfacción Capacitación').Id, 8);
        Assert.areEqual(8.3, satisfaccionCap(c.Id), '(9 + 8 + 8) / 3 = 8.33 con un decimal');

        Delivery_y_Desarrollo__c d = crearImplementacion();
        contestar(nuevaEncuesta(d.Id, 'Satisfacción Proyecto').Id, 9);
        contestar(nuevaEncuesta(d.Id, 'Satisfacción Proyecto').Id, 8);
        contestar(nuevaEncuesta(d.Id, 'Satisfacción Proyecto').Id, 8);
        Assert.areEqual(8.3, satisfaccionImp(d.Id));
    }
    }

    @IsTest
    static void unaImplementacionSeActualizaPorSuPropioCampo() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Delivery_y_Desarrollo__c d = crearImplementacion();
        contestar(nuevaEncuesta(d.Id, 'Satisfacción Implementación').Id, 10);
        Assert.areEqual(10, satisfaccionImp(d.Id));
    }
    }

    @IsTest
    static void lasNoContestadasNoCuentanYUnaCorreccionRecalcula() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion();
        Encuesta__c primera = nuevaEncuesta(c.Id, 'Satisfacción Capacitación');
        contestar(primera.Id, 10);
        Encuesta__c segunda = nuevaEncuesta(c.Id, 'Satisfacción Capacitación'); // sin contestar: no entra
        Assert.areEqual(10, satisfaccionCap(c.Id));
        contestar(segunda.Id, 6);
        Assert.areEqual(8, satisfaccionCap(c.Id));
        update new Encuesta__c(Id = segunda.Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA); // deja de estar contestada
        Assert.areEqual(10, satisfaccionCap(c.Id), 'Se recalcula con las que siguen contestadas');
    }
    }

    @IsTest
    static void alQuedarseSinContestadasConservaElValorPrevio() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion();
        EncuestaSatisfaccionBloqueo.permitir = true;
        update new Capacitaci_n__c(Id = c.Id, Satisfacci_n_Capacitaci_n__c = 7); // valor previo, como si ya lo hubiera calculado el sistema
        EncuestaSatisfaccionBloqueo.permitir = false;
        Encuesta__c e = nuevaEncuesta(c.Id, 'Satisfacción Capacitación');
        contestar(e.Id, 9);
        Assert.areEqual(9, satisfaccionCap(c.Id));
        update new Encuesta__c(Id = e.Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA);
        Assert.areEqual(9, satisfaccionCap(c.Id), 'No se borra: puede ser un valor capturado a mano');
    }
    }

    @IsTest
    static void borrarUnaEncuestaContestadaRecalcula() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion();
        contestar(nuevaEncuesta(c.Id, 'Satisfacción Capacitación').Id, 10);
        Encuesta__c otra = nuevaEncuesta(c.Id, 'Satisfacción Capacitación');
        contestar(otra.Id, 6);
        Assert.areEqual(8, satisfaccionCap(c.Id));
        delete otra;
        Assert.areEqual(10, satisfaccionCap(c.Id));
    }
    }

    @IsTest
    static void unaEncuestaSinPuntajeOMoverlaDeRegistroTambienSeCuida() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c a = crearCapacitacion();
        Capacitaci_n__c b = crearCapacitacion('dos');
        Encuesta__c e = nuevaEncuesta(a.Id, 'Satisfacción Capacitación');
        update new Encuesta__c(Id = e.Id, Estatus__c = EncuestaService.ESTATUS_CONTESTADA, Fecha_Respuesta__c = Datetime.now());
        Assert.isNull(satisfaccionCap(a.Id), 'Contestada pero sin puntaje: no hay nada que promediar');
        contestar(e.Id, 8);
        Assert.areEqual(8, satisfaccionCap(a.Id));
        update new Encuesta__c(Id = e.Id, Capacitacion__c = b.Id);
        Assert.areEqual(8, satisfaccionCap(b.Id));
        Assert.areEqual(8, satisfaccionCap(a.Id), 'El anterior se queda con su último valor (ya no tiene contestadas)');
    }
    }

    @IsTest
    static void losProgramasSeIgnoranYContestarComoClienteLlenaElPorcentaje() {
        System.runAs(EncuestaTestAcceso.actual()) {
        // Mes 3 no tiene capacitación ni implementación: contestarla no debe tocar nada ni fallar.
        Account cuenta = new Account(Name = 'Cuenta prog');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana.sat@acme.test', AccountId = cuenta.Id);
        insert contacto;
        Programa_de_Acompa_amiento__c p = new Programa_de_Acompa_amiento__c(Name = 'Prog', Oportunidad__c = crearOportunidad(cuenta).Id, CuentaAsociada__c = cuenta.Id, Contacto__c = contacto.Id);
        insert p;
        Encuesta__c mes3 = EncuestaService.obtenerOCrearParaProgramas(new Set<Id>{ p.Id }, 'Mes 3', null, false).encuestas.get(p.Id);
        contestar(mes3.Id, 9);

        // De punta a punta, como lo hace el cliente: contesta la encuesta de satisfacción y el porcentaje queda en el proyecto.
        Delivery_y_Desarrollo__c d = crearImplementacion();
        Encuesta__c e = nuevaEncuesta(d.Id, 'Satisfacción Proyecto');
        EncuestaDto.Resultado r = EncuestaController.enviarRespuestas(
            [SELECT Token__c FROM Encuesta__c WHERE Id = :e.Id].Token__c, JSON.serialize(new Map<String, Object>{
                'asesoria' => new Map<String, Object>{ 'respuestas' => new Map<String, Object>{ 'a1' => 7, 'a2' => 7 } },
                'seguimiento' => new Map<String, Object>{ 'respuestas' => new Map<String, Object>{ 'seg1' => 7, 'seg2' => 7 } },
                'resultados' => new Map<String, Object>{ 'respuestas' => new Map<String, Object>{ 'r1' => 7, 'r2' => 7, 'r3' => 7 } },
                'cierre' => new Map<String, Object>{ 'respuestas' => new Map<String, Object>{ 'sat' => 7, 'volver' => 7 } }
            }), null
        );
        Assert.isTrue(r.exito, String.valueOf(r.errores));
        Assert.areEqual(7, satisfaccionImp(d.Id));
    }
    }

    @IsTest
    static void recalcularTodoLlenaLosQueYaEstabanContestados() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion();
        Encuesta__c e = nuevaEncuesta(c.Id, 'Satisfacción Capacitación');
        contestar(e.Id, 9);
        EncuestaSatisfaccionBloqueo.permitir = true;
        update new Capacitaci_n__c(Id = c.Id, Satisfacci_n_Capacitaci_n__c = 1);
        EncuestaSatisfaccionBloqueo.permitir = false;
        EncuestaSatisfaccion.recalcularTodo();
        Assert.areEqual(9, satisfaccionCap(c.Id));
    }
    }

    @IsTest
    static void conElCampoAbiertoSePuedeCapturarAManoYElRegistroSeDetecta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion('mano');
        Assert.isFalse(EncuestaSatisfaccion.calificacionCapturadaAMano(c.Id), 'Sin valor no es captura a mano');
        EncuestaSatisfaccionBloqueo.simularEditable = true;
        update new Capacitaci_n__c(Id = c.Id, Satisfacci_n_Capacitaci_n__c = 9);
        Assert.areEqual(9, satisfaccionCap(c.Id), 'Con el campo abierto se puede editar');
        Assert.isTrue(EncuestaSatisfaccion.calificacionCapturadaAMano(c.Id), 'Valor sin encuestas contestadas = capturado a mano');
        // un valor que calculó el sistema (hay encuesta contestada) NO cuenta como capturado a mano
        Capacitaci_n__c otra = crearCapacitacion('sistema');
        Encuesta__c e = nuevaEncuesta(otra.Id, 'Satisfacción Capacitación');
        contestar(e.Id, 8);
        Assert.areEqual(8, satisfaccionCap(otra.Id));
        Assert.isFalse(EncuestaSatisfaccion.calificacionCapturadaAMano(otra.Id));
    }
    }

    @IsTest
    static void nadieEditaElCampoAManoNiAunqueSeaAdmin() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion();
        Encuesta__c e = nuevaEncuesta(c.Id, 'Satisfacción Capacitación');
        contestar(e.Id, 9);
        Assert.areEqual(9, satisfaccionCap(c.Id));
        Database.SaveResult r = Database.update(new Capacitaci_n__c(Id = c.Id, Satisfacci_n_Capacitaci_n__c = 5), false);
        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('calcula el sistema'));
        Assert.areEqual(9, satisfaccionCap(c.Id), 'El valor no cambió');
        // al crear (por ejemplo clonar) no se copia el valor
        Capacitaci_n__c copia = c.clone(false, true, false, false);
        copia.Satisfacci_n_Capacitaci_n__c = 8;
        insert copia;
        Assert.isNull(satisfaccionCap(copia.Id));
    }
    }

    @IsTest
    static void conElPermisoManualSoloEseUsuarioPuedeEditar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Capacitaci_n__c c = crearCapacitacion('permiso');
        Encuesta__c e = nuevaEncuesta(c.Id, 'Satisfacción Capacitación');
        contestar(e.Id, 9);
        // sin el permiso, el cambio se rechaza
        EncuestaSatisfaccionBloqueo.simularPermisoManual = false;
        Database.SaveResult r = Database.update(new Capacitaci_n__c(Id = c.Id, Satisfacci_n_Capacitaci_n__c = 5), false);
        Assert.isFalse(r.isSuccess(), 'Sin el permiso no se puede editar');
        // con el permiso (el administrador), sí
        EncuestaSatisfaccionBloqueo.simularPermisoManual = true;
        update new Capacitaci_n__c(Id = c.Id, Satisfacci_n_Capacitaci_n__c = 7);
        Assert.areEqual(7, satisfaccionCap(c.Id), 'Con el permiso se puede editar');
        // y al clonar, quien tiene el permiso conserva el valor
        Capacitaci_n__c copia = c.clone(false, true, false, false);
        copia.Satisfacci_n_Capacitaci_n__c = 8;
        insert copia;
        Assert.areEqual(8, satisfaccionCap(copia.Id), 'Con el permiso el valor se conserva al crear');
    }
    }
}