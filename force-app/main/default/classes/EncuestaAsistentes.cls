/**
 * @description Saca los correos de la "Lista de Asistentes" de una capacitación o implementación. El campo es texto libre: puede traer
 * "Nombre" <correo@x.com>; otros@x.com, un correo por línea, o texto sin correos (un nombre, un número): solo se toman los que parecen correo.
 * Sirve para que el envío (automático o manual) les llegue a todos los asistentes sin tener que escribirlos uno por uno.
 */
public with sharing class EncuestaAsistentes {
    private static final Pattern CORREO = Pattern.compile('[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}');

    /** Correos de la lista que se aceptan y los que se descartan (solo si la lista está restringida al dominio de la cuenta). */
    public class Resultado {
        public List<String> aceptados = new List<String>();
        public List<String> descartados = new List<String>();
        /** Dominio de la cuenta contra el que se comparó (null = el contacto comercial no tiene correo). */
        public String dominio;
    }

    /** Dominio de un correo en minúsculas ("Ana@Acme.com" -> "acme.com"); null si no es un correo. */
    public static String dominioDe(String correo) {
        if (String.isBlank(correo) || !correo.contains('@')) {
            return null;
        }
        String d = correo.substringAfterLast('@').trim().toLowerCase();
        return String.isBlank(d) ? null : d;
    }

    /** ¿El correo es del dominio de la cuenta o de un subdominio suyo (ventas.acme.com para acme.com)? */
    @TestVisible
    private static Boolean esDelDominio(String correo, String dominio) {
        String d = dominioDe(correo);
        return d != null && dominio != null && (d == dominio || d.endsWith('.' + dominio));
    }

    /**
     * Saca los correos de la lista y los reparte: los del dominio del contacto comercial (aceptados) y el resto (descartados, no se les manda
     * encuesta). Sin dominio de referencia no se acepta ninguno.
     * @param correoComercial Correo del contacto comercial del registro (de ahí sale el dominio de la cuenta).
     */
    /**
     * Restringir la lista de asistentes al dominio de la cuenta: se controla con la etiqueta Encuesta_Lista_Solo_Dominio_Cuenta ("true" = solo el
     * dominio del contacto comercial; cualquier otro valor = abierta a todos los dominios, que es lo que se pidió). Las pruebas la fuerzan con la variable.
     */
    @TestVisible
    public static Boolean soloDominioDeLaCuenta;

    public static Boolean restringirAlDominio() {
        return soloDominioDeLaCuenta != null ? soloDominioDeLaCuenta : Label.Encuesta_Lista_Solo_Dominio_Cuenta.trim().toLowerCase() == 'true';
    }

    public static Resultado clasificar(String texto, Set<String> excluir, String correoComercial) {
        Resultado r = new Resultado();
        r.dominio = dominioDe(correoComercial);
        Boolean restringir = restringirAlDominio();
        for (String correo : extraerCorreos(texto, excluir)) {
            if (!restringir || esDelDominio(correo, r.dominio)) {
                r.aceptados.add(correo);
            } else {
                r.descartados.add(correo);
            }
        }
        return r;
    }

    /**
     * @param texto Contenido de `Lista_de_Asistentes__c`.
     * @param excluir Correos que no deben salir (el contacto responsable, los que ya recibieron la encuesta), en minúsculas.
     * @return Correos únicos en minúsculas, en el orden en que aparecen.
     */
    public static List<String> extraerCorreos(String texto, Set<String> excluir) {
        List<String> salida = new List<String>();
        if (String.isBlank(texto)) {
            return salida;
        }
        Set<String> vistos = new Set<String>();
        if (excluir != null) {
            vistos.addAll(excluir);
        }
        Matcher m = CORREO.matcher(texto);
        while (m.find()) {
            String correo = m.group().toLowerCase();
            if (vistos.add(correo)) {
                salida.add(correo);
            }
        }
        return salida;
    }
}