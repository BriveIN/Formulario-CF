@IsTest
private class EncuestaAsistentesTest {
    @TestSetup
    static void acceso() {
        EncuestaTestAcceso.asignar();
    }

    @IsTest
    static void sacaLosCorreosDeCualquierFormato() {
        System.runAs(EncuestaTestAcceso.actual()) {
        String texto = '"Gricel Reyes" <gricel.reyes@gazpro.com.mx>; "Grecia Saenz" <grecia.saenz@gazpro.com.mx>;\n'
            + 'otro@x.com, Otro@X.com y alguien.mas@sub.dominio.mx.';
        List<String> correos = EncuestaAsistentes.extraerCorreos(texto, null);
        Assert.areEqual(new List<String>{ 'gricel.reyes@gazpro.com.mx', 'grecia.saenz@gazpro.com.mx', 'otro@x.com', 'alguien.mas@sub.dominio.mx' }, correos);
    }
    }

    @IsTest
    static void ignoraLoQueNoEsCorreoYLosExcluidos() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Assert.isTrue(EncuestaAsistentes.extraerCorreos(null, null).isEmpty());
        Assert.isTrue(EncuestaAsistentes.extraerCorreos('2', null).isEmpty());
        Assert.isTrue(EncuestaAsistentes.extraerCorreos('Sara Gabriela Escobar Torres', null).isEmpty());
        List<String> correos = EncuestaAsistentes.extraerCorreos('a@x.com b@x.com', new Set<String>{ 'a@x.com' });
        Assert.areEqual(new List<String>{ 'b@x.com' }, correos);
    }
    }

    @IsTest
    static void porDefectoLaListaEstaAbiertaATodosLosDominios() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = null; // lo que diga la etiqueta (por defecto, abierta)
        EncuestaAsistentes.Resultado r = EncuestaAsistentes.clasificar('ana@acme.com; externo@otra.test, bruno@gmail.com, 12 personas', null, 'Comercial@ACME.com');
        Assert.areEqual(new List<String>{ 'ana@acme.com', 'externo@otra.test', 'bruno@gmail.com' }, r.aceptados);
        Assert.isTrue(r.descartados.isEmpty(), 'Ya no se descarta ningún dominio');
        // y sin contacto comercial tampoco hace falta un dominio de referencia
        Assert.areEqual(1, EncuestaAsistentes.clasificar('ana@acme.com', null, null).aceptados.size());
    }
    }

    @IsTest
    static void conLaRestriccionActivadaSoloSeAceptanLosDelDominioDeLaCuentaYElRestoSeDescarta() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = true;
        String texto = 'ana@acme.com; externo@otra.test, luis@ventas.acme.com, bruno@gmail.com, pedro@acmeX.com, 12 personas';
        EncuestaAsistentes.Resultado r = EncuestaAsistentes.clasificar(texto, null, 'Comercial@ACME.com');
        Assert.areEqual('acme.com', r.dominio);
        Assert.areEqual(new List<String>{ 'ana@acme.com', 'luis@ventas.acme.com' }, r.aceptados);
        Assert.areEqual(new List<String>{ 'externo@otra.test', 'bruno@gmail.com', 'pedro@acmex.com' }, r.descartados, 'acmeX.com no es un subdominio de acme.com');
    }
    }

    @IsTest
    static void conLaRestriccionActivadaSinDominioDeReferenciaNoSeAceptaNinguno() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaAsistentes.soloDominioDeLaCuenta = true;
        EncuestaAsistentes.Resultado r = EncuestaAsistentes.clasificar('ana@acme.com', null, null);
        Assert.isNull(r.dominio);
        Assert.isTrue(r.aceptados.isEmpty());
        Assert.areEqual(1, r.descartados.size());
    }
    }
}
