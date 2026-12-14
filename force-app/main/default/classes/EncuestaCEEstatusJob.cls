/**
 * @description Proceso programado que mueve el estatus de las encuestas según el tiempo que llevan sin contestar.
 *
 * Reglas (el reloj corre desde el PRIMER envío, `Fecha_Envio__c`; volver a mandar el enlace no lo reinicia):
 *  - A los 3 días hábiles (lunes a viernes, sin fines de semana) de enviada y sin contestar:
 *    `Enviada` pasa a `Sin respuesta` (etiqueta "Sin respuesta - hacer seguimiento"). El enlace sigue funcionando: si el
 *    cliente contesta, pasa a `Contestada` (etiqueta "Completada").
 *  - A los 15 días naturales de enviada y sin contestar, `Enviada` o `Sin respuesta` pasan a `Expirada` (etiqueta
 *    "Caducada") y el enlace deja de servir.
 *  - `Pendiente`, `Contestada` y `Reemplazada` no se tocan.
 *
 * Los 3 días hábiles son lunes a viernes en la zona horaria del usuario que programa el proceso; no se consideran días
 * festivos. Corre cada hora, así que un cambio puede tardar hasta una hora en reflejarse. Si el proceso estuvo detenido, la
 * siguiente corrida se pone al día.
 *
 * Programarlo una sola vez por org: `EncuestaCEEstatusJob.programar();` (Apex anónimo).
 */
public without sharing class EncuestaCEEstatusJob implements Schedulable {
    public static final String NOMBRE_TRABAJO = 'Encuestas CE: actualizar estados';
    /** Cada hora, en punto. */
    public static final String CRON_CADA_HORA = '0 0 * * * ?';
    /** Tope por corrida: las que sobren se atienden en la siguiente. */
    private static final Integer MAXIMO_POR_CORRIDA = 2000;

    /** Cuántas encuestas cambiaron de estatus en una corrida. */
    public class Resultado {
        public Integer aSeguimiento = 0;
        public Integer caducadas = 0;
    }

    /** Programa el proceso cada hora. Lanza excepción si ya existe uno con ese nombre. */
    public static Id programar() {
        return System.schedule(NOMBRE_TRABAJO, CRON_CADA_HORA, new EncuestaCEEstatusJob());
    }

    public void execute(SchedulableContext contexto) {
        actualizarEstados(Datetime.now());
    }

    /**
     * @description Aplica las reglas de tiempo a todas las encuestas enviadas y sin contestar.
     * @param ahora Momento contra el que se mide (separado para poder probarlo con fechas fijas).
     * @return Cuántas pasaron a seguimiento y cuántas caducaron.
     */
    public static Resultado actualizarEstados(Datetime ahora) {
        Resultado resultado = new Resultado();
        // Prefiltro: tres días hábiles son, como mínimo, tres días naturales.
        Datetime desde = ahora.addDays(-EncuestaCEService.DIAS_SEGUIMIENTO_HABILES);
        List<Encuesta_CE__c> candidatas = (List<Encuesta_CE__c>) Database.queryWithBinds(
            'SELECT Id, Estatus__c, Fecha_Envio__c FROM Encuesta_CE__c ' +
            'WHERE Estatus__c IN (:enviada, :sinRespuesta) AND Fecha_Envio__c != NULL AND Fecha_Envio__c <= :desde ' +
            'ORDER BY Fecha_Envio__c ASC LIMIT ' + MAXIMO_POR_CORRIDA,
            new Map<String, Object>{
                'enviada' => EncuestaCEService.ESTATUS_ENVIADA,
                'sinRespuesta' => EncuestaCEService.ESTATUS_SIN_RESPUESTA,
                'desde' => desde
            },
            AccessLevel.SYSTEM_MODE
        );

        List<Encuesta_CE__c> cambios = new List<Encuesta_CE__c>();
        for (Encuesta_CE__c e : candidatas) {
            if (e.Fecha_Envio__c.addDays(EncuestaCEService.DIAS_VIGENCIA_DEFAULT) <= ahora) {
                e.Estatus__c = EncuestaCEService.ESTATUS_EXPIRADA;
                resultado.caducadas++;
                cambios.add(e);
            } else if (
                e.Estatus__c == EncuestaCEService.ESTATUS_ENVIADA &&
                sumarDiasHabiles(e.Fecha_Envio__c, EncuestaCEService.DIAS_SEGUIMIENTO_HABILES) <= ahora
            ) {
                e.Estatus__c = EncuestaCEService.ESTATUS_SIN_RESPUESTA;
                resultado.aSeguimiento++;
                cambios.add(e);
            }
        }
        if (!cambios.isEmpty()) {
            // allOrNone = false: una encuesta con problemas no debe impedir que se actualicen las demás.
            Database.update(cambios, false, AccessLevel.SYSTEM_MODE);
        }
        return resultado;
    }

    /**
     * Suma días hábiles (lunes a viernes) conservando la hora. Los sábados y domingos no cuentan: 3 días hábiles después
     * de un viernes a las 10:00 es el miércoles a las 10:00.
     * @param inicio Momento de partida (el envío).
     * @param dias Días hábiles a sumar.
     * @return Momento en que se cumplen esos días hábiles.
     */
    @TestVisible
    private static Datetime sumarDiasHabiles(Datetime inicio, Integer dias) {
        Datetime d = inicio;
        Integer contados = 0;
        while (contados < dias) {
            d = d.addDays(1);
            String diaDeLaSemana = d.format('u'); // 1 = lunes ... 7 = domingo
            if (diaDeLaSemana != '6' && diaDeLaSemana != '7') {
                contados++;
            }
        }
        return d;
    }
}
