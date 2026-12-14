/**
 * @description Correo diario al responsable de capacitaciones e implementaciones con lo que pasó hoy en sus registros: cuántos tienen
 * toque 2, toque 3 o una encuesta caducada sin contestar, y para cada uno su enlace y qué le tocó. Misma estética que el correo de la
 * encuesta al cliente. Es informativo: los toques ya salieron solos.
 */
public with sharing class EncuestaCorreoResumen {
    /** Lo que pasó hoy en un registro. */
    public class Detalle {
        public Id id;
        public String nombre;
        public String tipo; // Capacitación, Implementación o Proyecto
        public String cuenta;
        public String solucion;
        public Integer personasToque2 = 0;
        public Integer personasToque3 = 0;
        public Integer personasCaducadas = 0;
        /** Quien recibe este detalle lo recibe como DUEÑO DE LA OPORTUNIDAD (toque 3): lleva otro mensaje, que pide apoyar. */
        public Boolean comoDueno = false;
        /** Lo necesario para dar seguimiento (la comparten todas las copias del detalle de un mismo registro). */
        public Seguimiento seg = new Seguimiento();

        public Detalle(Id id, String nombre, String tipo, String cuenta, String solucion) {
            this.id = id;
            this.nombre = nombre;
            this.tipo = tipo;
            this.cuenta = cuenta;
            this.solucion = solucion;
        }
    }

    /** Una persona a la que le tocó algo hoy: se le mandó un toque o su encuesta caducó sin contestar. */
    public class Persona {
        public String correo;
        public Integer toque;
        public Boolean caduco = false;
        public Datetime envio;

        public Persona(String correo, Integer toque, Boolean caduco, Datetime envio) {
            this.correo = correo;
            this.toque = toque;
            this.caduco = caduco;
            this.envio = envio;
        }
    }

    /** Estado del registro para el seguimiento: responsable, cuántos contestaron, qué sigue y cuándo caduca. */
    public class Seguimiento {
        public String responsableNombre;
        public String responsableCorreo;
        public Id oportunidadId;
        public String oportunidadNombre;
        public Integer enviadas = 0; // personas con encuesta enviada
        public Integer contestadas = 0;
        public Integer sinContestar = 0;
        public Decimal promedio;
        public Integer siguienteToque;
        public Datetime siguienteFecha;
        public Datetime caduca;
        public List<Persona> personas = new List<Persona>();
    }

    private static final List<String> DIAS_CORTOS = new List<String>{ 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom' };
    private static final List<String> MESES_CORTOS = new List<String>{ 'ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic' };

    /** "vie 27 nov" en la zona horaria del usuario. */
    @TestVisible
    private static String fecha(Datetime d) {
        return DIAS_CORTOS[Integer.valueOf(d.format('u')) - 1] + ' ' + d.format('d') + ' ' + MESES_CORTOS[Integer.valueOf(d.format('M')) - 1];
    }

    private static String rolDe(Detalle d, String destino) {
        Boolean esResponsable = d.seg.responsableCorreo != null && destino != null && destino.equalsIgnoreCase(d.seg.responsableCorreo);
        return esResponsable ? 'Responsable' : 'Consultor asociado';
    }

    /** Una sola línea para ver rápido: "2 de 5 contestaron (9.1) · toque 3 el vie 27 nov · caduca vie 27 nov". Vacía si no hay datos. */
    @TestVisible
    private static String resumenCorto(Detalle d) {
        List<String> partes = new List<String>();
        Seguimiento s = d.seg;
        if (s.enviadas > 0) {
            partes.add(s.contestadas + ' de ' + s.enviadas + ' contestaron' + (s.promedio != null && s.contestadas > 0 ? ' (' + s.promedio + ')' : ''));
        }
        if (s.siguienteToque != null && s.siguienteFecha != null) {
            partes.add('toque ' + s.siguienteToque + ' el ' + fecha(s.siguienteFecha));
            if (s.caduca != null) {
                partes.add('caduca ' + fecha(s.caduca));
            }
        } else if (s.sinContestar > 0) {
            partes.add('sin más toques' + (s.caduca != null ? (s.caduca < Datetime.now() ? ' · caducó ' : ' · caduca ') + fecha(s.caduca) : ''));
        }
        return String.join(partes, ' · ');
    }

    /** Correos de quienes caducaron sin contestar (para contactarlos), de a lo más tres y cuántos más. */
    @TestVisible
    private static String caducadosTexto(Detalle d) {
        List<String> correos = new List<String>();
        for (Persona pe : d.seg.personas) {
            if (pe.caduco == true && String.isNotBlank(pe.correo)) {
                correos.add(pe.correo);
            }
        }
        if (correos.isEmpty()) {
            return '';
        }
        List<String> primeros = new List<String>();
        for (Integer i = 0; i < correos.size() && i < 3; i++) {
            primeros.add(correos[i]);
        }
        return String.join(primeros, ', ') + (correos.size() > 3 ? ' y ' + (correos.size() - 3) + ' más' : '');
    }

    private static String personas(Integer n) {
        return n + (n == 1 ? ' persona' : ' personas');
    }

    private static String registros(Integer n) {
        return n + (n == 1 ? ' registro' : ' registros');
    }

    /** Enlace directo al registro (la dirección de la organización abre Lightning). */
    @TestVisible
    private static String enlaceDelRegistro(Id id) {
        return URL.getOrgDomainUrl().toExternalForm() + '/lightning/r/' + id.getSObjectType().getDescribe().getName() + '/' + id + '/view';
    }

    @TestVisible
    private static String enlaceDelDashboard() {
        return URL.getOrgDomainUrl().toExternalForm() + '/lightning/n/Dashboard_Encuestas';
    }

    /** Las caducadas primero (es donde hay que actuar), luego los toques; dentro de cada grupo, por nombre. */
    @TestVisible
    private static List<Detalle> ordenar(List<Detalle> detalles) {
        List<Detalle> conCaducadas = new List<Detalle>();
        List<Detalle> resto = new List<Detalle>();
        for (Detalle d : detalles) {
            if (d.personasCaducadas > 0) {
                conCaducadas.add(d);
            } else {
                resto.add(d);
            }
        }
        conCaducadas.addAll(resto);
        return conCaducadas;
    }

    public static Messaging.SingleEmailMessage armar(String nombre, String destino, List<Detalle> detalles, Id remitenteId) {
        List<Detalle> lista = ordenar(detalles);
        Integer con2 = 0;
        Integer con3 = 0;
        Integer conCad = 0;
        for (Detalle d : lista) {
            con2 += d.personasToque2 > 0 ? 1 : 0;
            con3 += d.personasToque3 > 0 ? 1 : 0;
            conCad += d.personasCaducadas > 0 ? 1 : 0;
        }
        List<String> partes = new List<String>();
        if (con2 > 0) {
            partes.add(registros(con2) + ' con toque 2');
        }
        if (con3 > 0) {
            partes.add(registros(con3) + ' con toque 3');
        }
        if (conCad > 0) {
            partes.add(registros(conCad) + ' con encuesta caducada sin contestar');
        }
        String resumen = String.join(partes, ' · ');
        String titulo = lista.size() + (lista.size() == 1 ? ' registro con novedades' : ' registros con novedades');
        String hola = String.isBlank(nombre) ? 'Hola' : 'Hola ' + nombre;
        String fuente = EncuestaCorreo.FUENTE;

        List<String> h = new List<String>();
        h.add('<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1">');
        h.add('<meta name="color-scheme" content="light only"><meta name="supported-color-schemes" content="light only"><title>Encuestas de satisfacción: ' + titulo.escapeHtml4() + '</title>');
        h.add('<style>body{margin:0!important;padding:0!important;}table{border-collapse:collapse;}img{border:0;outline:none;}@media only screen and (max-width:620px){.wrap{width:100%!important;}.pad{padding-left:20px!important;padding-right:20px!important;}.h1{font-size:24px!important;}}</style></head>');
        h.add('<body bgcolor="#f7f7f7" style="margin:0;padding:0;background-color:#f7f7f7;' + fuente + 'color:#2b2f33;">');
        h.add('<div style="display:none;max-height:0;overflow:hidden;opacity:0;">' + resumen.escapeHtml4() + '</div>');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0" bgcolor="#f7f7f7"><tr><td align="center" style="padding:24px 12px;">');
        h.add('<table role="presentation" class="wrap" width="600" cellspacing="0" cellpadding="0" style="width:600px;max-width:600px;">');
        h.add('<tr><td bgcolor="#ffffff" style="background-color:#ffffff;border:1px solid #e3e5e7;border-radius:20px;overflow:hidden;">');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0">');
        // Encabezado
        h.add('<tr><td class="pad" bgcolor="#5b6670" style="background-color:#5b6670;background-image:linear-gradient(165deg,#5b6670 0%,#4b555e 100%);padding:32px 40px 34px;border-radius:20px 20px 0 0;">');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="margin:0 0 22px;"><tr>');
        h.add('<td valign="middle" style="' + fuente + 'font-size:13px;font-weight:700;color:#ffffff;"><span style="color:#b2c433;font-size:15px;">&#9679;</span>&nbsp; Seguimiento de encuestas de satisfacción</td>');
        h.add('<td align="right" valign="middle" width="125"><img src="' + EncuestaCorreo.LOGO_URL + '" alt="Brivé" width="101" height="40" style="display:block;width:101px;height:40px;" align="right"></td>');
        h.add('</tr></table>');
        h.add('<h1 class="h1" style="margin:0;' + fuente + 'font-size:28px;line-height:1.15;font-weight:700;color:#ffffff;">' + titulo.escapeHtml4() + '.</h1>');
        h.add('</td></tr>');
        // Resumen
        h.add('<tr><td class="pad" style="padding:28px 40px 8px;' + fuente + 'font-size:16px;line-height:1.6;color:#2b2f33;">');
        h.add('<p style="margin:0 0 12px;font-size:18px;font-weight:700;">' + hola.escapeHtml4() + ',</p>');
        h.add('<p style="margin:0 0 6px;">De tus registros, hoy:</p>');
        h.add('<p style="margin:0;font-weight:700;">' + resumen.escapeHtml4() + '</p>');
        h.add('</td></tr>');
        // Registros
        h.add('<tr><td class="pad" style="padding:16px 40px 8px;">');
        for (Detalle d : lista) {
            List<String> filas = new List<String>();
            if (d.personasCaducadas > 0) {
                filas.add('<span style="display:inline-block;margin:4px 6px 0 0;padding:2px 10px;border-radius:999px;background:#feded8;color:#ba0517;font-size:13px;font-weight:700;">Caducó sin contestar · ' + personas(d.personasCaducadas).escapeHtml4() + '</span>');
            }
            if (d.personasToque2 > 0) {
                filas.add('<span style="display:inline-block;margin:4px 6px 0 0;padding:2px 10px;border-radius:999px;background:#e3f3e7;color:#2e844a;font-size:13px;font-weight:700;">Toque 2 · ' + personas(d.personasToque2).escapeHtml4() + '</span>');
            }
            if (d.personasToque3 > 0) {
                filas.add('<span style="display:inline-block;margin:4px 6px 0 0;padding:2px 10px;border-radius:999px;background:#e3f3e7;color:#2e844a;font-size:13px;font-weight:700;">Toque 3 · ' + personas(d.personasToque3).escapeHtml4() + '</span>');
            }
            List<String> sub = new List<String>();
            sub.add(d.tipo);
            if (String.isNotBlank(d.cuenta)) {
                sub.add(d.cuenta);
            }
            if (String.isNotBlank(d.solucion)) {
                sub.add(d.solucion);
            }
            h.add('<div style="border-top:1px solid #e3e5e7;padding:12px 0;' + fuente + '">');
            h.add('<a href="' + enlaceDelRegistro(d.id).escapeHtml4() + '" style="font-size:16px;font-weight:700;color:#2b2f33;text-decoration:underline;">' + String.valueOf(d.nombre).escapeHtml4() + '</a>');
            sub.add(rolDe(d, destino) + (rolDe(d, destino) == 'Consultor asociado' && String.isNotBlank(d.seg.responsableNombre) ? ' de ' + d.seg.responsableNombre : ''));
            h.add('<div style="font-size:13px;color:#5b6670;margin-top:2px;">' + String.join(sub, ' · ').escapeHtml4() + '</div>');
            h.add('<div>' + String.join(filas, '') + '</div>');
            String corto = resumenCorto(d);
            if (String.isNotBlank(corto)) {
                h.add('<div style="font-size:13px;color:#2b2f33;margin-top:6px;">' + corto.escapeHtml4() + '</div>');
            }
            String cad = caducadosTexto(d);
            if (String.isNotBlank(cad)) {
                h.add('<div style="font-size:13px;color:#ba0517;margin-top:2px;">Sin contestar: ' + cad.escapeHtml4() + '</div>');
            }
            h.add('</div>');
        }
        h.add('</td></tr>');
        // Botón
        h.add('<tr><td class="pad" align="left" style="padding:12px 40px 12px;">');
        h.add('<table role="presentation" cellspacing="0" cellpadding="0"><tr><td align="center" bgcolor="#b2c433" style="background-color:#b2c433;border-radius:10px;"><a href="' + enlaceDelDashboard().escapeHtml4() + '" target="_blank" style="display:inline-block;padding:14px 28px;' + fuente + 'font-size:16px;font-weight:700;color:#2b2f33;text-decoration:none;border-radius:10px;">Ver el dashboard de encuestas &rarr;</a></td></tr></table>');
        h.add('</td></tr>');
        // Nota
        h.add('<tr><td class="pad" bgcolor="#f4f7e1" style="background-color:#f4f7e1;border-left:3px solid #b2c433;padding:16px 40px;' + fuente + 'font-size:14px;line-height:1.6;color:#2b2f33;">');
        h.add('Informativo: los toques 2 y 3 salen solos a las 9:00 a. m.');
        h.add('</td></tr></table></td></tr>');
        h.add('<tr><td align="center" style="padding:20px 12px 8px;' + fuente + 'font-size:12px;line-height:1.7;color:#5b6670;">Brivé · Seguimiento de encuestas de satisfacción</td></tr>');
        h.add('</table></td></tr></table></body></html>');

        List<String> texto = new List<String>{ hola + ',', '', 'De tus registros, hoy: ' + resumen + '.', '' };
        for (Detalle d : lista) {
            List<String> que = new List<String>();
            if (d.personasCaducadas > 0) {
                que.add('caducó sin contestar (' + personas(d.personasCaducadas) + ')');
            }
            if (d.personasToque2 > 0) {
                que.add('toque 2 (' + personas(d.personasToque2) + ')');
            }
            if (d.personasToque3 > 0) {
                que.add('toque 3 (' + personas(d.personasToque3) + ')');
            }
            texto.add('- ' + d.nombre + ' [' + d.tipo + (String.isNotBlank(d.cuenta) ? ' · ' + d.cuenta : '') + ']: ' + String.join(que, ', '));
            texto.add('  ' + enlaceDelRegistro(d.id));
            String cortoTxt = resumenCorto(d);
            if (String.isNotBlank(cortoTxt)) {
                texto.add('  ' + cortoTxt);
            }
            String cadTxt = caducadosTexto(d);
            if (String.isNotBlank(cadTxt)) {
                texto.add('  Sin contestar: ' + cadTxt);
            }
        }
        texto.add('');
        texto.add('Dashboard de encuestas: ' + enlaceDelDashboard());

        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ destino });
        m.setOrgWideEmailAddressId(remitenteId);
        m.setSubject('Encuestas de satisfacción: ' + titulo + ' (' + resumen + ')');
        m.setPlainTextBody(String.join(texto, '\n'));
        m.setHtmlBody(String.join(h, '\n'));
        m.setSaveAsActivity(false);
        return m;
    }

    private static String especialistaDe(Detalle d) {
        return String.isNotBlank(d.seg.responsableNombre) ? d.seg.responsableNombre : 'el especialista del Centro de Especialidad';
    }

    /** Correos del cliente a quienes hoy les salió el tercer intento (para buscarlos), a lo más tres y cuántos más. */
    private static String clientesDelToque3(Detalle d) {
        List<String> correos = new List<String>();
        for (Persona pe : d.seg.personas) {
            if (pe.toque == 3 && pe.caduco != true && String.isNotBlank(pe.correo) && !correos.contains(pe.correo)) {
                correos.add(pe.correo);
            }
        }
        Integer total = correos.size();
        while (correos.size() > 3) {
            correos.remove(correos.size() - 1);
        }
        return String.join(correos, ', ') + (total > 3 ? ' y ' + (total - 3) + ' más' : '');
    }

    private static String cuentaDe(Detalle d) {
        return String.isNotBlank(d.cuenta) ? d.cuenta : 'sin cuenta';
    }

    private static String oportunidadDe(Detalle d) {
        return String.isNotBlank(d.seg.oportunidadNombre) ? d.seg.oportunidadNombre : 'sin nombre';
    }

    /** El texto de la campanita del dueño de la oportunidad (una por registro). */
    public static String avisoParaDueno(Detalle d) {
        return 'Cuenta: ' + cuentaDe(d) + ' · Oportunidad: ' + oportunidadDe(d) + '. Tercer intento: ' + especialistaDe(d) + ' envió la encuesta de satisfacción' +
            (d.seg.caduca != null ? ' y caduca el ' + fecha(d.seg.caduca) : '') + '. Contacta a tu cliente para apoyarlo o coordínate con tu especialista.';
    }

    /** Correo al dueño de la oportunidad cuando sale el tercer intento: pide apoyar para conseguir la respuesta del cliente. */
    public static Messaging.SingleEmailMessage armarParaDueno(String nombre, String destino, List<Detalle> detalles, Id remitenteId) {
        String hola = String.isBlank(nombre) ? 'Hola' : 'Hola ' + nombre;
        String fuente = EncuestaCorreo.FUENTE;
        Boolean uno = detalles.size() == 1;
        String titulo = 'Tu cliente aún no contesta su encuesta';
        String intro = 'Tu especialista del Centro de Especialidad envió la encuesta de satisfacción y ya va el tercer intento para que el cliente la conteste.';
        String pedido = 'Ponte en contacto con tu cliente para brindarle apoyo y conseguir su respuesta, o coordínate con tu especialista.';
        String asunto = 'Apoya a conseguir la encuesta de satisfacción: ' +
            (uno ? (String.isNotBlank(detalles[0].cuenta) ? detalles[0].cuenta : detalles[0].nombre) + (detalles[0].seg.caduca != null ? ' (caduca ' + fecha(detalles[0].seg.caduca) + ')' : '')
                 : detalles.size() + ' registros en tercer intento');

        List<String> h = new List<String>();
        h.add('<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1">');
        h.add('<meta name="color-scheme" content="light only"><title>' + titulo.escapeHtml4() + '</title></head>');
        h.add('<body bgcolor="#f7f7f7" style="margin:0;padding:0;background-color:#f7f7f7;' + fuente + 'color:#2b2f33;">');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0" bgcolor="#f7f7f7"><tr><td align="center" style="padding:24px 12px;">');
        h.add('<table role="presentation" width="600" cellspacing="0" cellpadding="0" style="width:100%;max-width:600px;background-color:#ffffff;border:1px solid #e3e5e7;border-radius:20px;">');
        h.add('<tr><td bgcolor="#5b6670" style="background-color:#5b6670;padding:28px 32px;border-radius:20px 20px 0 0;">');
        h.add('<img src="' + EncuestaCorreo.LOGO_URL + '" alt="Brivé" width="101" height="40" style="display:block;width:101px;height:40px;margin:0 0 18px;">');
        h.add('<h1 style="margin:0;' + fuente + 'font-size:24px;line-height:1.2;font-weight:700;color:#ffffff;">' + titulo.escapeHtml4() + '.</h1></td></tr>');
        h.add('<tr><td style="padding:24px 32px 8px;' + fuente + 'font-size:16px;line-height:1.6;color:#2b2f33;">');
        h.add('<p style="margin:0 0 12px;font-size:18px;font-weight:700;">' + hola.escapeHtml4() + ',</p>');
        h.add('<p style="margin:0 0 12px;">' + intro.escapeHtml4() + '</p>');
        h.add('<p style="margin:0;font-weight:700;">' + pedido.escapeHtml4() + '</p></td></tr>');
        h.add('<tr><td style="padding:16px 32px 24px;">');
        List<String> texto = new List<String>{ hola + ',', '', intro, pedido };
        for (Detalle d : detalles) {
            String sub = d.tipo + (String.isNotBlank(d.solucion) ? ' · ' + d.solucion : '');
            String especialista = especialistaDe(d) + (String.isNotBlank(d.seg.responsableCorreo) ? ' (' + d.seg.responsableCorreo + ')' : '');
            String clientes = clientesDelToque3(d);
            List<String> lineas = new List<String>{ 'Cuenta: ' + cuentaDe(d), 'Oportunidad: ' + oportunidadDe(d), 'Tu especialista: ' + especialista };
            if (String.isNotBlank(clientes)) {
                lineas.add('Sin contestar: ' + clientes);
            }
            if (d.seg.caduca != null) {
                lineas.add('La encuesta caduca el ' + fecha(d.seg.caduca));
            }
            h.add('<div style="border-top:1px solid #e3e5e7;padding:12px 0;' + fuente + 'font-size:14px;line-height:1.7;color:#2b2f33;">');
            h.add('<a href="' + enlaceDelRegistro(d.id).escapeHtml4() + '" style="font-size:16px;font-weight:700;color:#2b2f33;text-decoration:underline;">' + String.valueOf(d.nombre).escapeHtml4() + '</a>');
            h.add('<div style="font-size:13px;color:#5b6670;">' + sub.escapeHtml4() + '</div>');
            texto.add('');
            texto.add('- ' + d.nombre + ' [' + sub + ']');
            for (String linea : lineas) {
                if (linea.startsWith('Oportunidad: ') && d.seg.oportunidadId != null) {
                    h.add('<div>Oportunidad: <a href="' + enlaceDelRegistro(d.seg.oportunidadId).escapeHtml4() + '" style="color:#2b2f33;text-decoration:underline;">' + oportunidadDe(d).escapeHtml4() + '</a></div>');
                } else {
                    h.add('<div>' + linea.escapeHtml4() + '</div>');
                }
                texto.add('  ' + linea);
            }
            texto.add('  ' + enlaceDelRegistro(d.id));
            h.add('</div>');
        }
        h.add('</td></tr></table>');
        h.add('<p style="margin:16px 0 0;' + fuente + 'font-size:12px;color:#5b6670;">Brivé · Seguimiento de encuestas de satisfacción</p>');
        h.add('</td></tr></table></body></html>');

        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ destino });
        m.setOrgWideEmailAddressId(remitenteId);
        m.setSubject(asunto);
        m.setPlainTextBody(String.join(texto, '\n'));
        m.setHtmlBody(String.join(h, '\n'));
        m.setSaveAsActivity(false);
        return m;
    }
}
