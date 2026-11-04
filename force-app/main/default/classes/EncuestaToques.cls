/**
 * @description Candado de envíos y calendario de "toques" de las encuestas express (Capacitación, Implementación y Proyecto).
 * Funciones puras: reciben las encuestas anteriores de UNA persona para UN registro y UNA encuesta, y deciden si se le puede
 * mandar ahora y qué toque sería. No consultan ni escriben nada.
 *
 * Reglas (las mismas del sistema anterior):
 *  - Si ya contestó, no se le vuelve a mandar.
 *  - El toque 1 es el envío inicial; el toque 2 se puede mandar a los 5 días del primer envío y el toque 3 a los 10; no hay un cuarto.
 *  - Entre un toque y el siguiente deben pasar al menos 5 días, para que un toque tardío no se empalme con el siguiente.
 *  - Cada toque es una encuesta nueva con su propio plazo; la anterior sin contestar queda "Reemplazada" (lo hace EncuestaService).
 *  - Una encuesta creada que nunca se mandó (Pendiente) no cuenta como toque y se reutiliza.
 */
public inherited sharing class EncuestaToques {
    /** Máximo de veces que se le manda la misma encuesta a la misma persona para el mismo registro. */
    public static final Integer MAX_TOQUES = 3;
    /** Días desde el primer envío a partir de los cuales se puede mandar cada toque (el 1 es el inicial). */
    public static final List<Integer> DIAS_DE_TOQUE = new List<Integer>{ 0, 5, 10 };
    /** Mínimo de días entre un toque y el siguiente. */
    public static final Integer DIAS_MINIMOS_ENTRE_TOQUES = 5;

    public class Decision {
        /** true = se le puede mandar ahora. */
        public Boolean puede = true;
        /** Número de toque que sería (1 a MAX_TOQUES). */
        public Integer toque = 1;
        /** Desde cuándo se puede mandar ese toque (null si es el primero o si ya no habrá más). */
        public Datetime desde;
        /** true = no habrá más toques: ya contestó o ya se mandaron los 3. */
        public Boolean termino = false;
        public String motivo;
        /** Encuesta creada que nunca se mandó: se reutiliza en lugar de crear otra. */
        public Encuesta__c pendiente;
    }

    /** @param previas Encuestas anteriores de la misma persona, registro y encuesta (cualquier estatus); null si no hay. */
    public static Decision decidir(List<Encuesta__c> previas, Datetime ahora) {
        Decision d = new Decision();
        if (previas == null) {
            return d;
        }
        Integer enviadas = 0;
        Datetime primerEnvio;
        Datetime ultimoEnvio;
        for (Encuesta__c p : previas) {
            if (p.Estatus__c == EncuestaService.ESTATUS_CONTESTADA) {
                d.puede = false;
                d.termino = true;
                d.motivo = 'Ya contestó esta encuesta.';
                return d;
            }
            if (p.Fecha_Envio__c != null) {
                enviadas++;
                primerEnvio = primerEnvio == null || p.Fecha_Envio__c < primerEnvio ? p.Fecha_Envio__c : primerEnvio;
                ultimoEnvio = ultimoEnvio == null || p.Fecha_Envio__c > ultimoEnvio ? p.Fecha_Envio__c : ultimoEnvio;
            }
            if (d.pendiente == null && p.Estatus__c == EncuestaService.ESTATUS_PENDIENTE && p.Fecha_Envio__c == null
                && (p.Fecha_Expiracion__c == null || p.Fecha_Expiracion__c > ahora)) {
                d.pendiente = p;
            }
        }
        d.toque = enviadas + 1;
        if (enviadas >= MAX_TOQUES) {
            d.puede = false;
            d.termino = true;
            d.pendiente = null;
            d.toque = MAX_TOQUES;
            d.motivo = 'Ya se le enviaron los ' + MAX_TOQUES + ' toques sin que contestara.';
            return d;
        }
        if (enviadas > 0) {
            d.desde = fechaDelSiguienteToque(primerEnvio, ultimoEnvio, enviadas + 1);
            if (ahora < d.desde) {
                d.puede = false;
                d.pendiente = null;
                d.motivo = 'Ya se le envió el ' + ultimoEnvio.format('dd/MM/yyyy') + ' (toque ' + enviadas + ' de ' + MAX_TOQUES
                    + '). El toque ' + (enviadas + 1) + ' se podrá enviar a partir del ' + d.desde.format('dd/MM/yyyy') + '.';
            }
        }
        return d;
    }

    /** Desde cuándo se puede mandar el toque indicado: el calendario desde el primer envío y un mínimo desde el último. */
    @TestVisible
    private static Datetime fechaDelSiguienteToque(Datetime primerEnvio, Datetime ultimoEnvio, Integer toque) {
        Datetime porCalendario = primerEnvio.addDays(DIAS_DE_TOQUE[toque - 1]);
        Datetime porSeparacion = ultimoEnvio.addDays(DIAS_MINIMOS_ENTRE_TOQUES);
        return porCalendario > porSeparacion ? porCalendario : porSeparacion;
    }

    /** Llave de la persona dentro de un registro: el contacto del registro, o el correo de un asistente adicional. */
    public static String llavePersona(Encuesta__c e) {
        return e.Es_Adicional__c == true ? 'A|' + (e.Correo_Destinatario__c == null ? '' : e.Correo_Destinatario__c.toLowerCase()) : 'P';
    }

    public static String llavePrincipal() {
        return 'P';
    }

    public static String llaveAdicional(String correo) {
        return 'A|' + correo.toLowerCase();
    }
}
