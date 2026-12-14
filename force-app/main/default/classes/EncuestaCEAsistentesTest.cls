/**
 * @description Pruebas del envío a varios asistentes desde el recuadro de la capacitación: el contacto principal más
 * asistentes adicionales sin contacto en Salesforce, que se identifican por su correo.
 */
@IsTest
private class EncuestaCEAsistentesTest {
    private static Capacitaci_n__c capacitacionGuardada() {
        Account cuenta = new Account(Name = 'Acme Asistentes SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Principal', Email = 'ana.principal@acme.test', AccountId = cuenta.Id);
        insert contacto;
        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad Acme', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;
        Capacitaci_n__c cap = new Capacitaci_n__c(
            Name = 'Capacitación Acme', Oportunidad__c = oportunidad.Id, Contacto__c = contacto.Id, Cuenta_Comercial__c = cuenta.Id,
            Soluci_n_Adquirida__c = 'Evou', Responsable_de_la_Capacitaci_n__c = 'Lizbeth Hernández', Tipo_de_sesion__c = 'Online'
        );
        insert cap;
        return cap;
    }

    private static String errorAl(Id registroId, String principal, List<String> extras) {
        try {
            EncuestaCEEnviarRegistroController.enviarEncuestas(registroId, principal, extras);
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
        return null;
    }

    @IsTest
    static void elPrincipalYCadaAdicionalRecibenSuPropiaEncuesta() {
        Capacitaci_n__c cap = capacitacionGuardada();

        List<EncuestaCEEnviarRegistroController.Resultado> r = EncuestaCEEnviarRegistroController.enviarEncuestas(
            cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'Beto.Lopez@brivesoluciones.com', 'carla@brivesoluciones.com' }
        );

        Assert.areEqual(3, r.size());
        Assert.isFalse(r[0].adicional);
        Assert.isTrue(r[1].adicional);
        Assert.areEqual('beto.lopez@brivesoluciones.com', r[1].correo, 'El correo se normaliza');
        Assert.areEqual(3, new Set<String>{ r[0].enlace, r[1].enlace, r[2].enlace }.size(), 'Cada quien tiene su enlace');

        List<Encuesta_CE__c> todas = [
            SELECT Id, Contacto__c, Correo__c, Nombre_Completo__c, Empresa__c, Es_Asistente_Adicional__c, Estatus__c, Tipo__c
            FROM Encuesta_CE__c WHERE Capacitacion__c = :cap.Id ORDER BY CreatedDate, Correo__c
        ];
        Assert.areEqual(3, todas.size());
        Integer principales = 0;
        for (Encuesta_CE__c e : todas) {
            Assert.areEqual('Express Capacitación', e.Tipo__c);
            Assert.areEqual('Enviada', e.Estatus__c);
            Assert.areEqual('Acme Asistentes SA', e.Empresa__c, 'La empresa sale de la cuenta de la capacitación');
            if (e.Es_Asistente_Adicional__c) {
                Assert.isNull(e.Contacto__c, 'Un asistente adicional no es el contacto del registro');
            } else {
                principales++;
                Assert.areEqual(cap.Contacto__c, e.Contacto__c);
            }
        }
        Assert.areEqual(1, principales);
        Encuesta_CE__c beto = [SELECT Nombre_Completo__c FROM Encuesta_CE__c WHERE Correo__c = 'beto.lopez@brivesoluciones.com'];
        Assert.areEqual('Beto Lopez', beto.Nombre_Completo__c, 'El nombre se deduce del correo');
    }

    @IsTest
    static void laUltimaEncuestaDelRegistroSiguesiendoLaDelPrincipal() {
        Capacitaci_n__c cap = capacitacionGuardada();

        EncuestaCEEnviarRegistroController.enviarEncuestas(
            cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com' }
        );

        Encuesta_CE__c ultima = [
            SELECT Es_Asistente_Adicional__c FROM Encuesta_CE__c WHERE Id = :([SELECT Ultima_Encuesta__c FROM Capacitaci_n__c WHERE Id = :cap.Id].Ultima_Encuesta__c)
        ];
        Assert.isFalse(ultima.Es_Asistente_Adicional__c);
    }

    @IsTest
    static void volverAMandarALosMismosNoCreaNadaMientrasEstenVigentes() {
        Capacitaci_n__c cap = capacitacionGuardada();
        List<String> extras = new List<String>{ 'beto@brivesoluciones.com' };
        EncuestaCEEnviarRegistroController.enviarEncuestas(cap.Id, 'principal@brivesoluciones.com', extras);

        String mensaje = errorAl(cap.Id, 'principal@brivesoluciones.com', extras);

        Assert.isNotNull(mensaje, 'A nadie se le puede volver a mandar');
        Assert.isTrue(mensaje.contains('Ya se le envió'), mensaje);
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta_CE__c WHERE Capacitacion__c = :cap.Id]);
    }

    @IsTest
    static void siAUnoNoSeLePuedeMandarSeLeAvisaYALosDemasSiSeLesManda() {
        Capacitaci_n__c cap = capacitacionGuardada();
        EncuestaCEEnviarRegistroController.enviarEncuestas(cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com' });

        List<EncuestaCEEnviarRegistroController.Resultado> r = EncuestaCEEnviarRegistroController.enviarEncuestas(
            cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com', 'carla@brivesoluciones.com' }
        );

        Assert.areEqual(3, r.size());
        Assert.isFalse(r[0].enviada, 'El principal ya tiene una vigente');
        Assert.isTrue(r[0].motivo.contains('Ya se le envió'), r[0].motivo);
        Assert.isFalse(r[1].enviada);
        Assert.isTrue(r[2].enviada, 'Carla es nueva');
        Assert.areEqual(1, r[2].toque);
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta_CE__c WHERE Capacitacion__c = :cap.Id]);
    }

    @IsTest
    static void elContextoDistingueAlPrincipalDeLosAdicionales() {
        Capacitaci_n__c cap = capacitacionGuardada();
        EncuestaCEEnviarRegistroController.enviarEncuestas(cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com' });

        EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id);

        Assert.areEqual(2, c.enviadas.size());
        Integer adicionales = 0;
        for (EncuestaCEEnviarRegistroController.Enviada e : c.enviadas) {
            Assert.isNotNull(e.id);
            Assert.isNotNull(e.correo);
            Assert.isNotNull(e.fechaExpiracion, 'El recuadro muestra cuánto falta para que caduque');
            adicionales += e.adicional ? 1 : 0;
        }
        Assert.areEqual(1, adicionales);
    }

    @IsTest
    static void unCorreoAdicionalNoPermitidoNoDejaEnviarNada() {
        Capacitaci_n__c cap = capacitacionGuardada();

        String mensaje = errorAl(cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com', 'alguien@gmail.com' });

        Assert.isNotNull(mensaje);
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c], 'Se valida todo antes de crear o mandar algo');
    }

    @IsTest
    static void losAdicionalesVaciosRepetidosOIgualesAlPrincipalSeIgnoran() {
        List<String> limpios = EncuestaCEEnviarRegistroController.depurarAdicionales(
            new List<String>{ ' ', null, 'Beto@x.com', 'beto@x.com ', 'principal@x.com', 'ana.principal@acme.test', 'carla@x.com' },
            'principal@x.com',
            'ana.principal@acme.test'
        );

        Assert.areEqual(new List<String>{ 'beto@x.com', 'carla@x.com' }, limpios);
        Assert.areEqual(0, EncuestaCEEnviarRegistroController.depurarAdicionales(null, 'a@x.com', null).size());
    }

    @IsTest
    static void hayUnTopeDeAsistentesAdicionales() {
        List<String> demasiados = new List<String>();
        for (Integer i = 0; i <= EncuestaCEEnviarRegistroController.MAX_ADICIONALES; i++) {
            demasiados.add('persona' + i + '@brivesoluciones.com');
        }
        try {
            EncuestaCEEnviarRegistroController.depurarAdicionales(demasiados, 'principal@brivesoluciones.com', null);
            Assert.fail('Debió rechazar demasiados asistentes');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains(String.valueOf(EncuestaCEEnviarRegistroController.MAX_ADICIONALES)), e.getMessage());
        }
    }

    @IsTest
    static void elNombreSeDeduceDelCorreo() {
        Assert.areEqual('Miguel Alvarado', EncuestaCEEnviarRegistroController.nombreDeCorreo('miguel.alvarado@x.com'));
        Assert.areEqual('Beto Perez Lopez', EncuestaCEEnviarRegistroController.nombreDeCorreo('beto_perez-lopez@x.com'));
        Assert.areEqual('Carla', EncuestaCEEnviarRegistroController.nombreDeCorreo('carla@x.com'));
    }

    @IsTest
    static void elPanelTraeElRegistroDeOrigenYSiEsAdicional() {
        Capacitaci_n__c cap = capacitacionGuardada();
        EncuestaCEEnviarRegistroController.enviarEncuestas(cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com' });
        insert new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Capacitación', Estatus__c = 'Enviada', Correo__c = 'suelta@acme.test',
            Empresa__c = 'Acme', Nombre_Completo__c = 'Suelta'
        );

        EncuestaCentralSync.sincronizar();
        String nombreGuardado = [SELECT Name FROM Capacitaci_n__c WHERE Id = :cap.Id].Name; // un flow lo reescribe al guardar
        Integer conRegistro = 0;
        Integer adicionales = 0;
        Integer sinRegistro = 0;
        for (EncuestaCEPanelController.Fila f : EncuestaCEPanelController.listar(null, null, null, null, null)) {
            if (f.registroId == null) {
                sinRegistro++;
                continue;
            }
            Assert.areEqual(cap.Id, f.registroId);
            Assert.areEqual('Capacitación', f.registroTipo);
            Assert.areEqual(nombreGuardado, f.registroNombre);
            Assert.isNotNull(f.fechaExpiracion, 'El panel muestra cuánto falta para que caduque');
            conRegistro++;
            adicionales += f.adicional ? 1 : 0;
        }
        Assert.areEqual(2, conRegistro);
        Assert.areEqual(1, adicionales);
        Assert.areEqual(1, sinRegistro);

        Assert.areEqual(2, EncuestaCEPanelController.listar(null, null, null, null, 'Capacitación').size(), 'La pestaña de capacitaciones');
        Assert.areEqual(0, EncuestaCEPanelController.listar(null, null, null, null, 'Implementación').size(), 'La de implementaciones');
        Assert.areEqual(3, EncuestaCEPanelController.listar(null, null, null, null, null).size(), 'Sin origen, todas');
    }

    @IsTest
    static void laVistaPreviaDiceElToqueDelPrincipalYDeCadaAdicional() {
        Capacitaci_n__c cap = capacitacionGuardada();

        List<EncuestaCEEnviarRegistroController.EstadoEnvio> antes = EncuestaCEEnviarRegistroController.estadoDeEnvio(
            cap.Id, new List<String>{ 'beto@brivesoluciones.com', 'esto no es un correo', ' ' }
        );
        Assert.areEqual(2, antes.size(), 'Lo que no parece correo se ignora');
        Assert.isTrue(antes[0].principal);
        Assert.areEqual('ana.principal@acme.test', antes[0].correo);
        Assert.isTrue(antes[0].puede);
        Assert.areEqual(1, antes[0].toque);
        Assert.areEqual('beto@brivesoluciones.com', antes[1].correo);
        Assert.areEqual(1, antes[1].toque);

        EncuestaCEEnviarRegistroController.enviarEncuestas(cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com' });

        List<EncuestaCEEnviarRegistroController.EstadoEnvio> despues = EncuestaCEEnviarRegistroController.estadoDeEnvio(
            cap.Id, new List<String>{ 'beto@brivesoluciones.com', 'carla@brivesoluciones.com' }
        );
        Assert.areEqual(3, despues.size());
        Assert.isFalse(despues[0].puede);
        Assert.isTrue(despues[0].motivo.contains('Ya se le envió'), despues[0].motivo);
        Assert.isFalse(despues[1].puede);
        Assert.isTrue(despues[2].puede, 'Carla es nueva');
        Assert.areEqual(1, despues[2].toque);
    }

    @IsTest
    static void elRecuadroYElPanelDicenCuandoTocaElSiguienteToque() {
        Capacitaci_n__c cap = capacitacionGuardada();
        EncuestaCEEnviarRegistroController.enviarEncuestas(cap.Id, 'principal@brivesoluciones.com', new List<String>{ 'beto@brivesoluciones.com' });

        for (EncuestaCEEnviarRegistroController.Enviada e : EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id).enviadas) {
            Assert.areEqual(2, e.proximoToque, 'Siguiente toque de ' + e.correo);
            Assert.isNotNull(e.proximoToqueDesde);
            Assert.isFalse(e.proximoToqueListo, 'Recién enviada: todavía no');
        }
        Integer conSiguiente = 0;
        EncuestaCentralSync.sincronizar();
        for (EncuestaCEPanelController.Fila f : EncuestaCEPanelController.listar(null, null, null, null, 'Capacitación')) {
            Assert.areEqual(2, f.proximoToque);
            Assert.isNotNull(f.proximoToqueDesde);
            conSiguiente++;
        }
        Assert.areEqual(2, conSiguiente);
    }
}