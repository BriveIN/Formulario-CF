/**
 * @description Pruebas del envío automático de la encuesta al terminar una capacitación o implementación.
 */
@IsTest
private class EncuestaAutoEnvioTest {
    @TestSetup
    static void acceso() {
        EncuestaTestAcceso.asignar();
    }

    private static final String CORREO_OK = 'responsable@brivesoluciones.com';
    private static Integer cuenta_n = 0;

    /** El contacto comercial del registro: de su correo sale el dominio de la cuenta. */
    private static Id comercial(Account cuenta, String dominio) {
        cuenta_n++;
        return contacto(cuenta, 'comercial' + cuenta_n + '@' + dominio).Id;
    }

    private static Opportunity oportunidad(Account cuenta) {
        Opportunity op = new Opportunity(Name = 'Op ' + cuenta.Name, AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        return op;
    }

    private static Contact contacto(Account cuenta, String correo) {
        Contact c = new Contact(FirstName = 'Rosa', LastName = 'Ríos ' + correo.substringBefore('@'), Email = correo, AccountId = cuenta.Id);
        insert c;
        return c;
    }

    private static String dominioComercial = 'brivesoluciones.com';

    private static Capacitaci_n__c capacitacion(String solucion, String correoResponsable, String tipoRegistro) {
        Account cuenta = new Account(Name = 'Cuenta auto cap');
        insert cuenta;
        Capacitaci_n__c c = new Capacitaci_n__c(
            Name = 'Cap auto', Oportunidad__c = oportunidad(cuenta).Id, Cuenta_Comercial__c = cuenta.Id, Soluci_n_Adquirida__c = solucion,
            Estatus_de_sesion__c = 'En progreso'
        );
        // En capacitación la encuesta va al "Contacto" (que también da el dominio de la cuenta).
        c.Contacto__c = correoResponsable != null ? contacto(cuenta, correoResponsable).Id : null;
        if (tipoRegistro != null) {
            c.RecordTypeId = [SELECT Id FROM RecordType WHERE SobjectType = 'Capacitaci_n__c' AND DeveloperName = :tipoRegistro].Id;
        }
        insert c;
        return c;
    }

    private static Delivery_y_Desarrollo__c implementacion(String solucion, String tipo, String correoResponsable) {
        Account cuenta = new Account(Name = 'Cuenta auto imp ' + correoResponsable.substringBefore('@'));
        insert cuenta;
        Delivery_y_Desarrollo__c d = new Delivery_y_Desarrollo__c(
            Name = 'Imp auto', Oportunidad__c = oportunidad(cuenta).Id, Cuenta_Comercial__c = cuenta.Id, Soluci_n_adquirida__c = solucion,
            Tipo_de_Ejecucion__c = tipo, Etapa_del_Proyecto__c = 'Entrega Final', Contacto__c = contacto(cuenta, correoResponsable).Id
        );
        insert d;
        return d;
    }

    /** La capacitación exige estos datos para poder pasar a Completada (regla de validación de la org). */
    private static Capacitaci_n__c completada(Id id, String lista) {
        return new Capacitaci_n__c(
            Id = id, Estatus_de_sesion__c = 'Completada', Tipo_de_sesion__c = 'Online', Fecha_Fin_de_Capacitaci_n__c = Date.today(), Lista_de_Asistentes__c = lista == null ? 'Ana' : lista,
            Total_Participantes__c = 1, Concluyeron_Actividades__c = 1, Sin_Actividades_Iniciadas__c = 0, Ligas_de_Grabacion__c = 'https://zoom.test/x',
            Comentarios_Sesion_Online__c = 'ok', Horas__c = 1
        );
    }

    private static void terminar(Capacitaci_n__c c) {
        terminar(c, null);
    }

    private static void terminar(Capacitaci_n__c c, String lista) {
        Test.startTest();
        update completada(c.Id, lista);
        Test.stopTest();
    }

    @IsTest
    static void conLosEnviosEnPausaNoSaleNada() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularPausa = true;
        Capacitaci_n__c c = capacitacion('Evou', CORREO_OK, 'Pagada');
        Assert.areEqual('Los envíos de encuestas están en pausa.', EncuestaAutoEnvio.enviar(c.Id));
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
        EncuestaAutoEnvio.simularPausa = false;
        Assert.isNull(EncuestaAutoEnvio.enviar(c.Id), 'Al reanudar sale normal');
        Assert.isTrue([SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id] > 0);
    }
    }

    @IsTest
    static void siLaCalificacionSeCapturoAManoNoSeMandaEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Evou', CORREO_OK, 'Pagada');
        EncuestaSatisfaccionBloqueo.simularEditable = true;
        update new Capacitaci_n__c(Id = c.Id, Satisfacci_n_Capacitaci_n__c = 9);
        Assert.areEqual('El registro ya tiene la calificación capturada a mano: no se envía encuesta.', EncuestaAutoEnvio.enviar(c.Id));
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id], 'No se duplica a quien ya contestó fuera de Salesforce');
    }
    }

    @IsTest
    static void lasSolucionesDeLaFamiliaSeMandanSolas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Assert.isTrue(EncuestaAutoEnvio.esFamiliaAutomatica('Evou'));
        Assert.isTrue(EncuestaAutoEnvio.esFamiliaAutomatica('Entorno+'));
        Assert.isTrue(EncuestaAutoEnvio.esFamiliaAutomatica('Entorno+ Clima y NOM035'));
        Assert.isFalse(EncuestaAutoEnvio.esFamiliaAutomatica('Evaluatest I.A.'));
        Assert.isFalse(EncuestaAutoEnvio.esFamiliaAutomatica('Bundle Evaluatest y Entorno+'));
        Assert.isFalse(EncuestaAutoEnvio.esFamiliaAutomatica('Etegrity'));
        Assert.isFalse(EncuestaAutoEnvio.esFamiliaAutomatica(null));
    }
    }

    @IsTest
    static void alCompletarseUnaCapacitacionEntornoSeManda() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Entorno+ Clima', CORREO_OK, 'Pagada');
        terminar(c);
        List<Encuesta__c> es = [SELECT Estatus__c, Numero_Toque__c, Correo_Destinatario__c, Definicion__c, Es_Adicional__c FROM Encuesta__c WHERE Capacitacion__c = :c.Id];
        Assert.areEqual(1, es.size());
        Assert.areEqual('Satisfacción Capacitación', es[0].Definicion__c);
        Assert.areEqual(EncuestaService.ESTATUS_ENVIADA, es[0].Estatus__c);
        Assert.areEqual(1, es[0].Numero_Toque__c);
        Assert.areEqual(CORREO_OK, es[0].Correo_Destinatario__c);
        Assert.isFalse(es[0].Es_Adicional__c);
    }
    }

    @IsTest
    static void evaluatestSeQuedaManual() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Evaluatest I.A.', CORREO_OK, 'Pagada');
        terminar(c);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
    }
    }

    @IsTest
    static void laCapacitacionContinuaNoLlevaEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Entorno+ Clima', CORREO_OK, 'Continua');
        terminar(c);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
    }
    }

    @IsTest
    static void soloActuaEnElCambioYUnaSolaVez() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Evou', CORREO_OK, 'Pagada');
        terminar(c);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
        // intentar otra vez (reabrirla y terminarla de nuevo, por ejemplo) no manda otra: ya se le mandó
        String motivo = EncuestaAutoEnvio.enviar(c.Id);
        Assert.isNotNull(motivo, 'No hay a quién mandársela otra vez');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
        // un registro que ya estaba terminado y solo se edita no se pone en cola
        Capacitaci_n__c terminada = [SELECT Id, Estatus_de_sesion__c, Soluci_n_Adquirida__c FROM Capacitaci_n__c WHERE Id = :c.Id];
        EncuestaAutoEnvio.alActualizar(new List<SObject>{ terminada }, new Map<Id, SObject>{ terminada.Id => terminada });
        Assert.areEqual(0, Limits.getQueueableJobs());
    }
    }

    @IsTest
    static void sinContactoResponsableNoHaceNada() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Evou', null, 'Pagada');
        terminar(c);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
    }
    }

    @IsTest
    static void enSandboxNoLeEscribeAUnClienteReal() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Capacitaci_n__c c = capacitacion('Evou', 'cliente.real@empresa.test', 'Pagada');
        terminar(c);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
    }
    }

    @IsTest
    static void enProduccionSiLeEscribeAlCliente() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularSandbox = false;
        Capacitaci_n__c c = capacitacion('Evou', 'cliente.real@empresa.test', 'Pagada');
        terminar(c);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
    }
    }

    @IsTest
    static void alFinalizarUnaImplementacionOUnProyectoSeManda() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Delivery_y_Desarrollo__c imp = implementacion('Entorno+', 'Implementación', CORREO_OK);
        Delivery_y_Desarrollo__c proy = implementacion('Evou', 'Proyecto', 'otro.responsable@brivesoluciones.com');
        Delivery_y_Desarrollo__c manual = implementacion('Evaluatest', 'Implementación', 'manual@brivesoluciones.com');
        Test.startTest();
        update new List<Delivery_y_Desarrollo__c>{
            new Delivery_y_Desarrollo__c(Id = imp.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada'),
            new Delivery_y_Desarrollo__c(Id = proy.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada'),
            new Delivery_y_Desarrollo__c(Id = manual.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada')
        };
        Test.stopTest();
        Assert.areEqual('Satisfacción Implementación', [SELECT Definicion__c FROM Encuesta__c WHERE Implementacion__c = :imp.Id].Definicion__c);
        Assert.areEqual('Satisfacción Proyecto', [SELECT Definicion__c FROM Encuesta__c WHERE Implementacion__c = :proy.Id].Definicion__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :manual.Id]);
    }
    }

    @IsTest
    static void losContactosAdicionalesDeLaImplementacionRecibenEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Delivery_y_Desarrollo__c imp = implementacion('Entorno+', 'Implementación', CORREO_OK);
        update new Delivery_y_Desarrollo__c(Id = imp.Id, Lista_de_Asistentes__c = 'ana@brivesoluciones.com; luis@brivesoluciones.com, ' + CORREO_OK + ', externo@otra.test');
        Test.startTest();
        update new Delivery_y_Desarrollo__c(Id = imp.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada');
        Test.stopTest();
        List<Encuesta__c> enc = [SELECT Correo_Destinatario__c, Es_Adicional__c FROM Encuesta__c WHERE Implementacion__c = :imp.Id];
        Assert.areEqual(3, enc.size(), 'El contacto principal y los dos contactos adicionales del dominio; ni el repetido ni el de otro dominio.');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id AND Es_Adicional__c = false]);
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id AND Es_Adicional__c = true]);
    }
    }

    @IsTest
    static void siLaListaEsMuyLargaSeMandaPorTandasYSinRepetir() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.MAX_POR_CORRIDA = 3;
        Delivery_y_Desarrollo__c imp = implementacion('Entorno+', 'Implementación', CORREO_OK);
        update new Delivery_y_Desarrollo__c(Id = imp.Id, Lista_de_Asistentes__c = 'a1@brivesoluciones.com a2@brivesoluciones.com a3@brivesoluciones.com a4@brivesoluciones.com a5@brivesoluciones.com');
        Test.startTest();
        update new Delivery_y_Desarrollo__c(Id = imp.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada');
        Test.stopTest();
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id], 'La primera tanda: el contacto principal y 2 asistentes.');
        Assert.isTrue(EncuestaAutoEnvio.quedanPorEnviar, 'Debe quedar marcado que faltan asistentes.');
        EncuestaAutoEnvio.enviar(imp.Id);
        Assert.areEqual(6, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id], 'La segunda tanda manda a los 3 que faltaban, sin repetir al contacto principal: 1 + 5.');
        Assert.isFalse(EncuestaAutoEnvio.quedanPorEnviar);
        EncuestaAutoEnvio.enviar(imp.Id);
        Assert.areEqual(6, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id], 'Una tercera vez no repite a nadie.');
        Assert.areEqual(5, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id AND Es_Adicional__c = true]);
    }
    }

    @IsTest
    static void unRegistroDeLaListaSinEnvioNoRecibeEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Delivery_y_Desarrollo__c imp = implementacion('Entorno+', 'Implementación', CORREO_OK);
        Delivery_y_Desarrollo__c otra = implementacion('Entorno+', 'Implementación', 'otra.persona@brivesoluciones.com');
        EncuestaSatisfaccion.simularSinEnvio = 'a0N000000000001, ' + imp.Id;
        Assert.isTrue(EncuestaSatisfaccion.registroSinEnvio(imp.Id));
        Assert.isFalse(EncuestaSatisfaccion.registroSinEnvio(otra.Id));
        Test.startTest();
        update new List<Delivery_y_Desarrollo__c>{
            new Delivery_y_Desarrollo__c(Id = imp.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada'),
            new Delivery_y_Desarrollo__c(Id = otra.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada')
        };
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id], 'El registro de la lista no recibe encuesta.');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :otra.Id], 'Los demás siguen igual.');
    }
    }

    @IsTest
    static void unaImplementacionQueSoloAvanzaDeEtapaNoManda() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Delivery_y_Desarrollo__c imp = implementacion('Entorno+', 'Implementación', CORREO_OK);
        Test.startTest();
        update new Delivery_y_Desarrollo__c(Id = imp.Id, Etapa_del_Proyecto__c = 'Recepción de Insumos');
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id]);
    }
    }

    @IsTest
    static void ademasDelResponsableSeManda_aCadaAsistenteDeLaLista() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Capacitaci_n__c c = capacitacion('Entorno+ Clima', CORREO_OK, 'Pagada');
        terminar(c, '"Ana Pérez" <ana@brivesoluciones.com>; luis@brivesoluciones.com\nresponsable@brivesoluciones.com, Ana@BRIVESOLUCIONES.com');
        List<Encuesta__c> es = [SELECT Correo_Destinatario__c, Es_Adicional__c, Estatus__c, Numero_Toque__c FROM Encuesta__c WHERE Capacitacion__c = :c.Id ORDER BY Es_Adicional__c, Correo_Destinatario__c];
        Assert.areEqual(3, es.size(), 'El responsable y 2 asistentes; el responsable repetido en la lista y el correo repetido no cuentan');
        Assert.areEqual(CORREO_OK, es[0].Correo_Destinatario__c);
        Assert.isFalse(es[0].Es_Adicional__c);
        Assert.areEqual('ana@brivesoluciones.com', es[1].Correo_Destinatario__c);
        Assert.areEqual('luis@brivesoluciones.com', es[2].Correo_Destinatario__c);
        for (Encuesta__c e : es) {
            Assert.areEqual(EncuestaService.ESTATUS_ENVIADA, e.Estatus__c);
            Assert.areEqual(1, e.Numero_Toque__c);
        }
        // si se vuelve a intentar no se repite a nadie
        Assert.isNotNull(EncuestaAutoEnvio.enviar(c.Id));
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id]);
    }
    }

    @IsTest
    static void enSandboxLosAsistentesDeOtroDominioNoRecibenEncuesta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularSandbox = true;
        Capacitaci_n__c c = capacitacion('Evou', CORREO_OK, 'Pagada');
        terminar(c, 'prueba@brivesoluciones.com, cliente@empresa.test, Sara Gabriela Escobar, 12');
        List<Encuesta__c> es = [SELECT Correo_Destinatario__c, Es_Adicional__c FROM Encuesta__c WHERE Capacitacion__c = :c.Id];
        Assert.areEqual(2, es.size(), 'El contacto y el asistente del dominio; cliente@empresa.test se descarta');
        Set<String> destinos = new Set<String>();
        for (Encuesta__c e : es) {
            destinos.add(e.Correo_Destinatario__c);
        }
        Assert.isTrue(destinos.contains('prueba@brivesoluciones.com'));
        Assert.isFalse(destinos.contains('cliente@empresa.test'));
    }
    }

    @IsTest
    static void laListaDeUnaImplementacionTambienSeUsa() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        Delivery_y_Desarrollo__c imp = implementacion('Evou', 'Implementación', CORREO_OK);
        update new Delivery_y_Desarrollo__c(Id = imp.Id, Lista_de_Asistentes__c = 'asistente.uno@brivesoluciones.com');
        Test.startTest();
        update new Delivery_y_Desarrollo__c(Id = imp.Id, Etapa_del_Proyecto__c = 'Implementación Finalizada');
        Test.stopTest();
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id]);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta__c WHERE Implementacion__c = :imp.Id AND Es_Adicional__c = true AND Correo_Destinatario__c = 'asistente.uno@brivesoluciones.com']);
    }
    }

    @IsTest
    static void deLaListaSeTomanLosCorreosDeTodosLosDominios() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = null; // abierta (la etiqueta por defecto)
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularSandbox = false;
        Capacitaci_n__c c = capacitacion('Entorno+ Clima', CORREO_OK, 'Pagada');
        terminar(c, 'ana@brivesoluciones.com; externo@otra.test, luis@ventas.brivesoluciones.com\nsin correo: Juan Pérez, bruno@gmail.com');
        Set<String> destinos = new Set<String>();
        for (Encuesta__c e : [SELECT Correo_Destinatario__c FROM Encuesta__c WHERE Capacitacion__c = :c.Id]) {
            destinos.add(e.Correo_Destinatario__c);
        }
        Assert.areEqual(new Set<String>{ CORREO_OK, 'ana@brivesoluciones.com', 'externo@otra.test', 'luis@ventas.brivesoluciones.com', 'bruno@gmail.com' }, destinos, 'Reciben encuesta los de cualquier dominio');
    }
    }

    @IsTest
    static void conLaRestriccionActivadaDeLaListaSoloSeTomanLosCorreosDelDominioDeLaCuenta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = true;
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularSandbox = false; // el dominio de la cuenta, no el candado de sandbox, es lo que filtra
        Capacitaci_n__c c = capacitacion('Entorno+ Clima', CORREO_OK, 'Pagada');
        terminar(c, 'ana@brivesoluciones.com; externo@otra.test, luis@ventas.brivesoluciones.com\nsin correo: Juan Pérez, bruno@gmail.com');
        Set<String> destinos = new Set<String>();
        for (Encuesta__c e : [SELECT Correo_Destinatario__c FROM Encuesta__c WHERE Capacitacion__c = :c.Id]) {
            destinos.add(e.Correo_Destinatario__c);
        }
        Assert.areEqual(new Set<String>{ CORREO_OK, 'ana@brivesoluciones.com', 'luis@ventas.brivesoluciones.com' }, destinos, 'Los de otro dominio no reciben encuesta (un subdominio sí)');
    }
    }

    @IsTest
    static void conLaRestriccionActivadaSinCorreoEnElContactoComercialNoSeTomaNadaDeLaLista() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = true;
        EncuestaAutoEnvio.simularAutomatico = true;
        EncuestaAutoEnvio.simularSandbox = true;
        EncuestaCorreo.simularEnviado = true;
        EncuestaAutoEnvio.simularSandbox = false;
        Capacitaci_n__c c = capacitacion('Evou', CORREO_OK, 'Pagada');
        update new Capacitaci_n__c(Id = c.Id, Contacto__c = null);
        terminar(c, 'ana@brivesoluciones.com');
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta__c WHERE Capacitacion__c = :c.Id], 'Sin contacto no hay a quién mandarle ni dominio contra el cual tomar la lista');
    }
    }
}