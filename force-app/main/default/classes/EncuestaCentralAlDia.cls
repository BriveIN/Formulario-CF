/**
 * @description Pone al día la vista central (`Encuesta__c`) con lo que los clientes contestaron desde el sitio. El cliente entra como
 * usuario invitado y no puede escribir en la vista central, así que la copia la hace quien abre el panel (o los bloques de la cuenta y de
 * la oportunidad), en el momento de consultar; el proceso por hora (`EncuestaCentralSyncJob`) queda como respaldo.
 * Corre sin sharing para poder copiar encuestas de cualquier dueño; solo copia datos que ya existen.
 */
public without sharing class EncuestaCentralAlDia {
    /** Cuántos días hacia atrás se buscan respuestas sin copiar. */
    @TestVisible private static final Integer DIAS = 14;

    /**
     * Copia a la vista central las encuestas contestadas en los últimos días que aún no están ahí como contestadas.
     * Nunca lanza excepción: si no se puede, la consulta del panel sigue con lo que ya hay.
     * @return Cuántas encuestas copió.
     */
    public static Integer ponerAlDia() {
        try {
            Datetime desde = Datetime.now().addDays(-DIAS);
            Map<Id, Encuesta_CE__c> contestadas = new Map<Id, Encuesta_CE__c>([
                SELECT Id FROM Encuesta_CE__c
                WHERE Estatus__c = :EncuestaCEService.ESTATUS_CONTESTADA AND Fecha_Respuesta__c >= :desde
                ORDER BY Fecha_Respuesta__c DESC LIMIT 200
            ]);
            if (contestadas.isEmpty()) {
                return 0;
            }
            Set<String> yaCopiadas = new Set<String>();
            for (Encuesta__c c : [
                SELECT Origen_Id__c FROM Encuesta__c
                WHERE Origen_Objeto__c = 'Encuesta_CE__c' AND Estatus__c = :EncuestaCEService.ESTATUS_CONTESTADA AND Origen_Id__c IN :idsComoTexto(contestadas.keySet())
            ]) {
                yaCopiadas.add(c.Origen_Id__c);
            }
            Set<Id> faltantes = new Set<Id>();
            for (Id id : contestadas.keySet()) {
                if (!yaCopiadas.contains(String.valueOf(id))) {
                    faltantes.add(id);
                }
            }
            return faltantes.isEmpty() ? 0 : EncuestaCentralSync.sincronizar(faltantes);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'No se pudo poner al día la vista central: ' + e.getMessage());
            return 0;
        }
    }

    private static List<String> idsComoTexto(Set<Id> ids) {
        List<String> texto = new List<String>();
        for (Id id : ids) {
            texto.add(String.valueOf(id));
        }
        return texto;
    }
}
