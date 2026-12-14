/**
 * Promedio de calificación de una cuenta, para la tarjeta de la página de la Cuenta (usuarios internos).
 * Promedia el `Puntaje__c` (1 a 10) de todas las encuestas Contestada de la cuenta y lo desglosa por área,
 * porque la recomendación (Clientes Felices) y la calificación del especialista (Centro de Especialidad) no son lo mismo.
 * Corre en USER_MODE: respeta permisos de campo y sharing de quien lo usa.
 */
public with sharing class EncuestaCuentaController {

    public class Grupo {
        @AuraEnabled public String area;
        @AuraEnabled public Decimal promedio;
        @AuraEnabled public Integer total;
    }

    public class Item {
        @AuraEnabled public Id id;
        @AuraEnabled public String folio;
        @AuraEnabled public String definicion;
        @AuraEnabled public Decimal puntaje;
        @AuraEnabled public Date fecha;
        // Para el encabezado de la ventana de respuestas
        @AuraEnabled public String nombre;
        @AuraEnabled public String correo;
        @AuraEnabled public String cuenta;
        @AuraEnabled public String referencia;
        public Id origenId;
        @AuraEnabled public String estatus;
        @AuraEnabled public Integer toque;
        @AuraEnabled public Boolean adicional;
        @AuraEnabled public Datetime fechaEnvio;
        @AuraEnabled public Datetime fechaRespuesta;
    }

    public class Resumen {
        /** Promedio de todas las encuestas contestadas con puntaje (un decimal); null si no hay ninguna. */
        @AuraEnabled public Decimal promedio;
        @AuraEnabled public Integer total = 0;
        @AuraEnabled public List<Grupo> porArea = new List<Grupo>();
        /** Las encuestas contestadas más recientes (hasta MAX_LISTA), para listarlas y abrir sus respuestas. */
        @AuraEnabled public List<Item> recientes = new List<Item>();
    }

    private static final Integer MAX_LISTA = 50;

    @AuraEnabled(cacheable=true)
    public static Resumen getResumen(Id cuentaId) {
        if (cuentaId == null) {
            throw new AuraHandledException('Falta la cuenta.');
        }
        Resumen salida = new Resumen();
        Decimal sumaTotal = 0;
        try {
            for (AggregateResult ar : [
                SELECT Area_Proceso__c area, COUNT(Id) n, SUM(Puntaje__c) suma
                FROM Encuesta__c
                WHERE Cuenta__c = :cuentaId AND Estatus__c = 'Contestada' AND Puntaje__c != NULL
                WITH USER_MODE
                GROUP BY Area_Proceso__c
            ]) {
                Integer n = (Integer) ar.get('n');
                Decimal suma = (Decimal) ar.get('suma');
                Grupo g = new Grupo();
                g.area = (String) ar.get('area');
                g.total = n;
                g.promedio = (suma / n).setScale(1, RoundingMode.HALF_UP);
                salida.porArea.add(g);
                salida.total += n;
                sumaTotal += suma;
            }
            for (Encuesta__c e : [
                SELECT Id, Name, Definicion__c, Puntaje__c, Fecha_Respuesta__c, CreatedDate, Estatus__c, Fecha_Envio__c,
                       Contacto_Nombre__c, Nombre_Respondiente__c, Correo_Destinatario__c, Contacto_Correo__c, Cuenta__r.Name,
                       Referencia__c, Numero_Toque__c, Es_Adicional__c, Capacitacion__c, Implementacion__c
                FROM Encuesta__c
                WHERE Cuenta__c = :cuentaId AND Estatus__c = 'Contestada' AND Puntaje__c != NULL
                WITH USER_MODE
                ORDER BY Fecha_Respuesta__c DESC NULLS LAST, CreatedDate DESC
                LIMIT :MAX_LISTA
            ]) {
                Item i = new Item();
                i.id = e.Id;
                i.folio = e.Name;
                i.definicion = e.Definicion__c;
                i.puntaje = e.Puntaje__c;
                i.fecha = (e.Fecha_Respuesta__c != null ? e.Fecha_Respuesta__c : e.CreatedDate).date();
                i.nombre = String.isNotBlank(e.Contacto_Nombre__c) ? e.Contacto_Nombre__c : e.Nombre_Respondiente__c;
                i.correo = String.isNotBlank(e.Correo_Destinatario__c) ? e.Correo_Destinatario__c : e.Contacto_Correo__c;
                i.cuenta = e.Cuenta__r?.Name;
                i.referencia = e.Referencia__c;
                i.origenId = e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c;
                i.estatus = e.Estatus__c;
                i.toque = e.Numero_Toque__c == null ? null : e.Numero_Toque__c.intValue();
                i.adicional = e.Es_Adicional__c == true;
                i.fechaEnvio = e.Fecha_Envio__c;
                i.fechaRespuesta = e.Fecha_Respuesta__c;
                salida.recientes.add(i);
            }
            Set<Id> origenes = new Set<Id>();
            for (Item i : salida.recientes) {
                if (i.origenId != null) {
                    origenes.add(i.origenId);
                }
            }
            Map<Id, String> nombres = EncuestaService.nombresDe(origenes);
            for (Item i : salida.recientes) {
                if (nombres.containsKey(i.origenId)) {
                    i.referencia = nombres.get(i.origenId);
                }
            }
        } catch (Exception ex) {
            throw new AuraHandledException('No se pudieron leer las encuestas de la cuenta: ' + ex.getMessage());
        }
        if (salida.total > 0) {
            salida.promedio = (sumaTotal / salida.total).setScale(1, RoundingMode.HALF_UP);
        }
        return salida;
    }
}