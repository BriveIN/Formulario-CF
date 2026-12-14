/**
 * @description Copia las encuestas de los objetos de origen (Encuesta_CE__c, Encuesta_Calidad__c, ...) a la vista central
 * (Encuesta__c + Respuesta_Encuesta__c) sin modificar el origen ni su lógica.
 *
 * Todo sale de metadata, así que una encuesta nueva no requiere cambiar esta clase:
 *  - `Definicion_Encuesta_Central__mdt`: una por tipo de encuesta (MasterLabel = valor de `Tipo__c`); dice el área, el
 *    objeto de origen y, si lo hay, el campo de categoría (NPS).
 *  - `Pregunta_Central__mdt`: una por pregunta; dice qué campo del origen la guarda, su texto, si es escala y si entra al puntaje.
 *
 * Reglas:
 *  - Puntaje = promedio de las preguntas de escala marcadas `Entra_En_Puntaje__c` (el cero cuenta como valor).
 *  - Solo las preguntas activas se copian como respuesta; una respuesta vacía no genera fila.
 *  - Es idempotente: cada encuesta se identifica por el Id del origen y sus respuestas se vuelven a crear.
 *  - El origen debe tener los campos comunes (Tipo__c, Estatus__c, fechas, Cuenta__c, Contacto__c). El nombre comercial, el nombre y el correo no se copian: Encuesta__c los lee de la cuenta y el contacto.
 *
 * Se corre a mano (`EncuestaCentralSync.sincronizar();`), con `EncuestaCentralSyncJob` (cada hora) y, en cuanto un cliente contesta, con
 * `EncuestaCentralSyncAlResponder`, para que el panel no espere a la siguiente hora.
 */
public inherited sharing class EncuestaCentralSync {
    private static final Set<String> COMUNES = new Set<String>{
        'Id', 'Tipo__c', 'Estatus__c', 'Fecha_Envio__c', 'Fecha_Respuesta__c', 'Fecha_Expiracion__c', 'Cuenta__c', 'Contacto__c'
    };

    /** El tipo del objeto de origen (describe global). */
    private static Schema.SObjectType tipoDe(String objeto) {
        return Schema.getGlobalDescribe().get(objeto);
    }

    /** @return Cuántas encuestas quedaron en la vista central (de todos los orígenes). */
    public static Integer sincronizar() {
        return sincronizar(null);
    }

    /**
     * @param idsCE Solo estas encuestas de `Encuesta_CE__c` (lo que se acaba de contestar); null = todas, de todos los orígenes.
     * @return Cuántas encuestas se copiaron a la vista central.
     */
    public static Integer sincronizar(Set<Id> idsCE) {
        Map<String, Definicion_Encuesta_Central__mdt> definiciones = new Map<String, Definicion_Encuesta_Central__mdt>();
        // SYSTEM_MODE: el usuario invitado del sitio dispara esta copia al contestar y no puede leer el metadata con una consulta normal.
        for (Definicion_Encuesta_Central__mdt d : (List<Definicion_Encuesta_Central__mdt>) Database.query(
            'SELECT MasterLabel, Area__c, Origen_Objeto__c, Campo_Categoria__c, Campo_Especialista__c FROM Definicion_Encuesta_Central__mdt WHERE Activa__c = true', AccessLevel.SYSTEM_MODE
        )) {
            if (idsCE == null || d.Origen_Objeto__c == 'Encuesta_CE__c') {
                definiciones.put(d.MasterLabel, d);
            }
        }
        Map<String, List<Pregunta_Central__mdt>> preguntas = new Map<String, List<Pregunta_Central__mdt>>();
        for (Pregunta_Central__mdt p : (List<Pregunta_Central__mdt>) Database.query(
            'SELECT Definicion__c, Campo_Origen__c, Texto__c, Tipo_Respuesta__c, Escala_Max__c, Entra_En_Puntaje__c, Orden__c ' +
            'FROM Pregunta_Central__mdt WHERE Activa__c = true ORDER BY Orden__c ASC', AccessLevel.SYSTEM_MODE
        )) {
            if (!preguntas.containsKey(p.Definicion__c)) {
                preguntas.put(p.Definicion__c, new List<Pregunta_Central__mdt>());
            }
            preguntas.get(p.Definicion__c).add(p);
        }

        // Una consulta por objeto de origen, con todos los campos que necesitan sus definiciones.
        Map<String, Set<String>> camposPorOrigen = new Map<String, Set<String>>();
        for (Definicion_Encuesta_Central__mdt d : definiciones.values()) {
            Set<String> campos = camposPorOrigen.containsKey(d.Origen_Objeto__c) ? camposPorOrigen.get(d.Origen_Objeto__c) : new Set<String>(COMUNES);
            camposPorOrigen.put(d.Origen_Objeto__c, campos);
            if (String.isNotBlank(d.Campo_Categoria__c)) {
                campos.add(d.Campo_Categoria__c);
            }
            if (String.isNotBlank(d.Campo_Especialista__c)) {
                campos.add(d.Campo_Especialista__c);
            }
            for (Pregunta_Central__mdt p : preguntas.containsKey(d.MasterLabel) ? preguntas.get(d.MasterLabel) : new List<Pregunta_Central__mdt>()) {
                campos.add(p.Campo_Origen__c);
            }
        }

        List<Encuesta__c> centrales = new List<Encuesta__c>();
        Map<String, List<Respuesta_Encuesta__c>> respuestasPorOrigen = new Map<String, List<Respuesta_Encuesta__c>>();
        for (String origen : camposPorOrigen.keySet()) {
            Set<String> campos = new Set<String>(camposPorOrigen.get(origen));
            Boolean esCE = origen == 'Encuesta_CE__c';
            if (esCE) {
                campos.addAll(new Set<String>{
                    'Capacitacion__c', 'Implementacion__c', 'Capacitacion__r.Soluci_n_Adquirida__c', 'Implementacion__r.Soluci_n_adquirida__c',
                    'Numero_Toque__c', 'Es_Asistente_Adicional__c'
                });
            } else if (tipoDe(origen).getDescribe().fields.getMap().containsKey('Programa__c')) {
                campos.add('Programa__c');
            }
            Map<String, Schema.SObjectField> descripcion = esCE ? new Map<String, Schema.SObjectField>() : tipoDe(origen).getDescribe().fields.getMap();
            Boolean soloEstas = idsCE != null && esCE;
            for (SObject e : Database.queryWithBinds(
                'SELECT ' + String.join(new List<String>(campos), ', ') + ' FROM ' + origen + (soloEstas ? ' WHERE Id IN :idsCE' : ''),
                new Map<String, Object>{ 'idsCE' => idsCE }, AccessLevel.SYSTEM_MODE
            )) {
                Definicion_Encuesta_Central__mdt d = definiciones.get((String) e.get('Tipo__c'));
                if (d == null || d.Origen_Objeto__c != origen) {
                    continue;
                }
                Encuesta__c c = comunes(e, d);
                if (String.isNotBlank(d.Campo_Especialista__c)) {
                    c.Especialista__c = (String) e.get(d.Campo_Especialista__c);
                }
                if (esCE) {
                    c.Numero_Toque__c = (Decimal) e.get('Numero_Toque__c');
                    c.Es_Adicional__c = e.get('Es_Asistente_Adicional__c') == true;
                    c.Capacitacion__c = (Id) e.get('Capacitacion__c');
                    c.Implementacion__c = (Id) e.get('Implementacion__c');
                    if (c.Capacitacion__c != null) {
                        c.Solucion__c = (String) e.getSObject('Capacitacion__r').get('Soluci_n_Adquirida__c');
                    } else if (c.Implementacion__c != null) {
                        c.Solucion__c = (String) e.getSObject('Implementacion__r').get('Soluci_n_adquirida__c');
                    }
                } else if (descripcion.containsKey('Programa__c')) {
                    c.Programa__c = (Id) e.get('Programa__c');
                }
                if (String.isNotBlank(d.Campo_Categoria__c)) {
                    c.Categoria__c = (String) e.get(d.Campo_Categoria__c);
                }
                List<Respuesta_Encuesta__c> respuestas = new List<Respuesta_Encuesta__c>();
                Decimal suma = 0;
                Integer n = 0;
                for (Pregunta_Central__mdt p : preguntas.containsKey(d.MasterLabel) ? preguntas.get(d.MasterLabel) : new List<Pregunta_Central__mdt>()) {
                    Object valor = e.get(p.Campo_Origen__c);
                    if (valor == null || String.isBlank(String.valueOf(valor))) {
                        continue;
                    }
                    Respuesta_Encuesta__c r = new Respuesta_Encuesta__c(Clave_Pregunta__c = p.Campo_Origen__c, Pregunta__c = p.Texto__c);
                    if (p.Tipo_Respuesta__c == 'Escala') {
                        r.Valor_Numerico__c = Decimal.valueOf(String.valueOf(valor));
                        if (p.Entra_En_Puntaje__c == true) {
                            suma += r.Valor_Numerico__c;
                            n++;
                        }
                    } else {
                        r.Valor_Texto__c = String.valueOf(valor);
                    }
                    respuestas.add(r);
                }
                c.Puntaje__c = n == 0 ? null : (suma / n).setScale(1, RoundingMode.HALF_UP);
                centrales.add(c);
                respuestasPorOrigen.put(e.Id, respuestas);
            }
        }

        upsert centrales Encuesta__c.Origen_Id__c;
        delete Database.queryWithBinds(
            'SELECT Id FROM Respuesta_Encuesta__c WHERE Encuesta__r.Origen_Id__c IN :origenes',
            new Map<String, Object>{ 'origenes' => respuestasPorOrigen.keySet() }, AccessLevel.SYSTEM_MODE
        );
        List<Respuesta_Encuesta__c> nuevas = new List<Respuesta_Encuesta__c>();
        for (Encuesta__c c : centrales) {
            for (Respuesta_Encuesta__c r : respuestasPorOrigen.get(c.Origen_Id__c)) {
                r.Encuesta__c = c.Id;
                nuevas.add(r);
            }
        }
        insert nuevas;
        return centrales.size();
    }

    private static Encuesta__c comunes(SObject e, Definicion_Encuesta_Central__mdt d) {
        return new Encuesta__c(
            Origen_Id__c = e.Id,
            Origen_Objeto__c = d.Origen_Objeto__c,
            Area_Proceso__c = d.Area__c,
            Definicion__c = (String) e.get('Tipo__c'),
            Estatus__c = (String) e.get('Estatus__c'),
            Fecha_Envio__c = (Datetime) e.get('Fecha_Envio__c'),
            Fecha_Respuesta__c = (Datetime) e.get('Fecha_Respuesta__c'),
            Fecha_Expiracion__c = (Datetime) e.get('Fecha_Expiracion__c'),
            Cuenta__c = (Id) e.get('Cuenta__c'),
            Contacto__c = (Id) e.get('Contacto__c')
        );
    }
}