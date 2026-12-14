@IsTest
private class EncuestaCorreoTest {
    private static Messaging.SingleEmailMessage mensaje(String a) {
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ a });
        m.setSubject('Prueba');
        m.setPlainTextBody('Prueba');
        return m;
    }

    @IsTest
    static void enSandboxNoSaleNadaMasQueALasDireccionesPermitidas() {
        EncuestaCorreo.simularEnviado = false;
        EncuestaCorreo.simularSandboxDelCandado = true;
        List<String> permitidos = EncuestaCorreo.correosPermitidosEnSandbox();
        Assert.isFalse(permitidos.isEmpty());
        Assert.areEqual(permitidos[0], permitidos[0].toLowerCase());
        List<String> r = EncuestaCorreo.mandar(new List<Messaging.SingleEmailMessage>{ mensaje('cliente.real@empresa.test'), mensaje('colega@brivesoluciones.com') });
        Assert.areEqual(2, r.size());
        Assert.isTrue(r[0].startsWith('Bloqueado en sandbox'), r[0]);
        Assert.isTrue(r[1].startsWith('Bloqueado en sandbox'), 'Ni un colega de Brivé: solo las direcciones de la etiqueta');
    }

    @IsTest
    static void lasRedireccionesSeLeenDeLaEtiqueta() {
        Map<String, String> m = EncuestaCorreo.parsearRedirecciones('A@x.com=b@y.com; c@x.com = d@y.com ,basura, e=');
        Assert.areEqual(2, m.size());
        Assert.areEqual('b@y.com', m.get('a@x.com'));
        Assert.areEqual('d@y.com', m.get('c@x.com'));
        Assert.isTrue(EncuestaCorreo.parsearRedirecciones(null).isEmpty());
    }

    @IsTest
    static void unaDireccionPermitidaNoSeBloquea() {
        EncuestaCorreo.simularEnviado = false;
        EncuestaCorreo.simularSandboxDelCandado = true;
        List<String> r = EncuestaCorreo.mandar(new List<Messaging.SingleEmailMessage>{ mensaje(EncuestaCorreo.correosPermitidosEnSandbox()[0].toUpperCase()) });
        Assert.isTrue(r[0] == null || !r[0].startsWith('Bloqueado'), 'No importan las mayúsculas');
    }

    @IsTest
    static void fueraDeUnSandboxElCandadoNoAplica() {
        EncuestaCorreo.simularEnviado = false;
        EncuestaCorreo.simularSandboxDelCandado = false;
        List<String> r = EncuestaCorreo.mandar(new List<Messaging.SingleEmailMessage>{ mensaje('cliente.real@empresa.test') });
        Assert.isTrue(r[0] == null || !r[0].startsWith('Bloqueado'));
    }
}
