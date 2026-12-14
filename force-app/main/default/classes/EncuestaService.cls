/**
 * @description Lógica de negocio de las encuestas de calidad (Mes 3, Mes 6...).
 *
 * Responsabilidades:
 *  1. Crear la encuesta de un cliente con su token y los datos precargados.
 *  2. Resolver un token a la vista que pinta el formulario (preguntas + valores precargados).
 *  3. Validar y guardar las respuestas del cliente.
 *
 * Diseño:
 *  - Las preguntas NO están escritas aquí: viven en el custom metadata `Pregunta_Encuesta__mdt`.
 *    Cada pregunta apunta a un campo de `Encuesta_Calidad__c` (Campo_Destino__c), así los dashboards
 *    pueden usar campos reales. Para agregar una pregunta basta un registro de metadata y un campo.
 *  - La clase es `inherited sharing`: hereda el modo de quien la llama. `EncuestaController`
 *    (sin sharing, porque lo invoca el guest user) la usa con token; los procesos internos la usan con sharing.
 *  - Toda validación se repite aquí aunque el LWC ya valide: el navegador nunca es de fiar.
 *
 * NPS (referencia para dashboards): la pregunta de recomendación usa la escala 1 a 10 del formulario original.
 *  - Promotor: 9 o 10 · Pasivo: 7 u 8 · Detractor: 1 a 6.
 *  - % NPS = % promotores - % detractores. Los cortes viven en la fórmula `Encuesta_Calidad__c.Categoria_NPS__c`;
 *    si Power BI usaba otros, cambiarlos ahí y no en los dashboards.
 *
 * @see EncuestaController punto de entrada público (LWC)
 * @see EncuestaDto contrato con el front-end
 */
public inherited sharing class EncuestaService {
    public static final String ESTATUS_PENDIENTE = 'Pendiente';
    public static final String ESTATUS_ENVIADA = 'Enviada';
    public static final String ESTATUS_CONTESTADA = 'Contestada';
    public static final String ESTATUS_EXPIRADA = 'Expirada';
    /** Había un enlace sin contestar y se mandó uno más nuevo: el viejo deja de servir. */
    public static final String ESTATUS_REEMPLAZADA = 'Reemplazada';

    /** Días que un enlace acepta respuestas si no se indica otra cosa. */
    public static final Integer DIAS_VIGENCIA_DEFAULT = 30;

    private static final Pattern CORREO_VALIDO = Pattern.compile('^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$');
    private static final String SEPARADOR_MULTI = ';';

    public class EncuestaException extends Exception {}

    // ------------------------------------------------------------------ Creación

    /**
     * @description Genera un token aleatorio de 64 caracteres hexadecimales (256 bits).
     * Es el único secreto del enlace, por eso sale de `Crypto` y no de `Math.random()`.
     * @return Token listo para guardar en `Token__c`.
     */
    public static String generarToken() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(256));
    }

    /** Ruta del sitio de Experience Cloud donde vive el formulario (ver docs/arquitectura.md). */
    public static final String RUTA_SITIO = '/encuestas';

    /**
     * @description Arma el enlace público de una encuesta.
     * El dominio se deriva del propio org (`mi-dominio.my.salesforce.com` -> `mi-dominio.my.site.com`), así el
     * mismo código sirve en sandbox y en producción. Si algún día el sitio usa un dominio propio, cambiar aquí.
     * @param token Valor de `Encuesta_Calidad__c.Token__c`.
     * @return URL completa, p. ej. https://brive.my.site.com/encuestas/?t=...
     */
    public static String urlEncuesta(String token) {
        String host = URL.getOrgDomainUrl().getHost().replace('.my.salesforce.com', '.my.site.com');
        return 'https://' + host + RUTA_SITIO + '/?t=' + token;
    }

    /** Resultado de crear encuestas en bloque: las que salieron bien y el motivo de las que no. */
    public class ResultadoCreacion {
        /** Id del programa -> encuesta vigente (nueva o reutilizada). */
        public Map<Id, Encuesta_Calidad__c> encuestas = new Map<Id, Encuesta_Calidad__c>();
        /** Id del programa -> motivo por el que no se pudo crear. */
        public Map<Id, String> errores = new Map<Id, String>();
    }

    /**
     * @description Crea (sin enviar) la encuesta de un programa de acompañamiento, precargando
     * empresa, contacto, correo y consultor desde el programa.
     * @param programaId Id de `Programa_de_Acompa_amiento__c`.
     * @param tipo Valor de `Encuesta_Calidad__c.Tipo__c` (p. ej. "Mes 3").
     * @param diasVigencia Días de vida del enlace; null usa `DIAS_VIGENCIA_DEFAULT`.
     * @return La encuesta insertada, con Token__c y Estatus__c = Pendiente.
     * @throws EncuestaException si el programa no existe o no tiene contacto con correo.
     */
    public static Encuesta_Calidad__c crearParaPrograma(Id programaId, String tipo, Integer diasVigencia) {
        List<Programa_de_Acompa_amiento__c> programas = consultarProgramas(new Set<Id>{ programaId });
        if (programas.isEmpty()) {
            throw new EncuestaException('No se encontró el programa de acompañamiento ' + programaId);
        }
        Encuesta_Calidad__c encuesta = construir(programas[0], tipo, diasVigencia);
        Database.insert(encuesta, AccessLevel.SYSTEM_MODE);
        return encuesta;
    }

    /**
     * @description Versión en bloque y tolerante para el flow del correo: devuelve la encuesta vigente de cada
     * programa, reutilizando una existente (Pendiente o Enviada y sin vencer) para que, si el flow corre dos veces
     * el mismo día, no se duplique ni cambie el enlace. Un programa con problemas (sin contacto, sin correo) NO
     * detiene a los demás: queda en `errores`.
     *
     * Las consultas y el DML van en SYSTEM_MODE: este código lo invoca un flow programado, sin un usuario con
     * permisos sobre `Encuesta_Calidad__c`.
     *
     * @param programaIds Programas a los que enviar la encuesta.
     * @param tipo "Mes 3" o "Mes 6".
     * @param diasVigencia Días de vida del enlace nuevo; null usa `DIAS_VIGENCIA_DEFAULT`.
     * @return Encuestas por programa y errores por programa.
     */
    public static ResultadoCreacion obtenerOCrearParaProgramas(Set<Id> programaIds, String tipo, Integer diasVigencia) {
        return obtenerOCrearParaProgramas(programaIds, tipo, diasVigencia, false);
    }

    /**
     * @description Igual que la anterior, pero con `forzarNueva = true` NO reutiliza nada: cada programa recibe
     * una encuesta nueva (con su propio enlace y su propio registro). Lo usa la herramienta de pruebas, donde cada
     * envío debe ser independiente. El flow real usa `false` para que una corrida repetida no duplique encuestas.
     * Las encuestas anteriores no se tocan: siguen existiendo y sus enlaces siguen vigentes.
     */
    public static ResultadoCreacion obtenerOCrearParaProgramas(Set<Id> programaIds, String tipo, Integer diasVigencia, Boolean forzarNueva) {
        ResultadoCreacion resultado = new ResultadoCreacion();

        // 1) Reutilizar lo vigente (salvo que se pida una nueva)
        if (forzarNueva != true) {
            List<Encuesta_Calidad__c> vigentes = (List<Encuesta_Calidad__c>) Database.queryWithBinds(
                'SELECT Id, Token__c, Programa__c, Estatus__c FROM Encuesta_Calidad__c ' +
                'WHERE Programa__c IN :ids AND Tipo__c = :tipo AND Estatus__c IN (:pendiente, :enviada) ' +
                'AND (Fecha_Expiracion__c = NULL OR Fecha_Expiracion__c > :ahora) ORDER BY CreatedDate DESC',
                new Map<String, Object>{
                    'ids' => programaIds, 'tipo' => tipo, 'pendiente' => ESTATUS_PENDIENTE,
                    'enviada' => ESTATUS_ENVIADA, 'ahora' => Datetime.now()
                },
                AccessLevel.SYSTEM_MODE
            );
            for (Encuesta_Calidad__c e : vigentes) {
                if (!resultado.encuestas.containsKey(e.Programa__c)) { // la más reciente gana
                    resultado.encuestas.put(e.Programa__c, e);
                }
            }
        }

        // 2) Crear las que faltan
        Set<Id> faltantes = new Set<Id>(programaIds);
        faltantes.removeAll(resultado.encuestas.keySet());
        List<Encuesta_Calidad__c> nuevas = new List<Encuesta_Calidad__c>();
        Map<Id, Programa_de_Acompa_amiento__c> porId = new Map<Id, Programa_de_Acompa_amiento__c>(consultarProgramas(faltantes));
        for (Id programaId : faltantes) {
            if (!porId.containsKey(programaId)) {
                resultado.errores.put(programaId, 'No se encontró el programa de acompañamiento.');
                continue;
            }
            try {
                nuevas.add(construir(porId.get(programaId), tipo, diasVigencia));
            } catch (EncuestaException e) {
                resultado.errores.put(programaId, e.getMessage());
            }
        }
        if (!nuevas.isEmpty()) {
            Database.insert(nuevas, AccessLevel.SYSTEM_MODE);
            for (Encuesta_Calidad__c e : nuevas) {
                resultado.encuestas.put(e.Programa__c, e);
            }
            reemplazarAnteriores(nuevas, tipo);
        }
        return resultado;
    }

    /**
     * Cuando se manda un enlace nuevo, el anterior del mismo cliente y del mismo mes (tipo) y sin contestar deja de
     * servir: pasa a "Reemplazada". Así nadie puede contestar dos veces ni dejar un enlace viejo abierto que cuente
     * doble en el NPS. Se usa un estatus propio (y no "Expirada") para que, al medir la tasa de respuesta, una
     * encuesta reemplazada no cuente como un cliente que no contestó. Las ya contestadas no se tocan.
     */
    private static void reemplazarAnteriores(List<Encuesta_Calidad__c> nuevas, String tipo) {
        Set<Id> programas = new Set<Id>();
        Set<Id> idsNuevas = new Set<Id>();
        for (Encuesta_Calidad__c e : nuevas) {
            programas.add(e.Programa__c);
            idsNuevas.add(e.Id);
        }
        List<Encuesta_Calidad__c> anteriores = (List<Encuesta_Calidad__c>) Database.queryWithBinds(
            'SELECT Id FROM Encuesta_Calidad__c WHERE Programa__c IN :programas AND Tipo__c = :tipo ' +
            'AND Estatus__c IN (:pendiente, :enviada) AND Id NOT IN :idsNuevas',
            new Map<String, Object>{
                'programas' => programas, 'tipo' => tipo, 'pendiente' => ESTATUS_PENDIENTE,
                'enviada' => ESTATUS_ENVIADA, 'idsNuevas' => idsNuevas
            },
            AccessLevel.SYSTEM_MODE
        );
        for (Encuesta_Calidad__c e : anteriores) {
            e.Estatus__c = ESTATUS_REEMPLAZADA;
        }
        if (!anteriores.isEmpty()) {
            Database.update(anteriores, AccessLevel.SYSTEM_MODE);
        }
    }

    /** Programas con los datos que se precargan. SYSTEM_MODE por la misma razón que el resto del camino del flow. */
    private static List<Programa_de_Acompa_amiento__c> consultarProgramas(Set<Id> ids) {
        return (List<Programa_de_Acompa_amiento__c>) Database.queryWithBinds(
            'SELECT Id, CuentaAsociada__c, CuentaAsociada__r.Name, Contacto__c, Contacto__r.Name, ' +
            'Contacto__r.Email, Propietario__c, Propietario__r.Name FROM Programa_de_Acompa_amiento__c WHERE Id IN :ids',
            new Map<String, Object>{ 'ids' => ids }, AccessLevel.SYSTEM_MODE
        );
    }

    /** Arma (sin insertar) la encuesta de un programa; lanza EncuestaException si no hay a quién enviarla. */
    private static Encuesta_Calidad__c construir(Programa_de_Acompa_amiento__c p, String tipo, Integer diasVigencia) {
        if (p.Contacto__c == null || String.isBlank(p.Contacto__r.Email)) {
            throw new EncuestaException('El programa no tiene un contacto con correo electrónico.');
        }
        Integer dias = diasVigencia == null ? DIAS_VIGENCIA_DEFAULT : diasVigencia;
        return new Encuesta_Calidad__c(
            Token__c = generarToken(),
            Tipo__c = tipo,
            Estatus__c = ESTATUS_PENDIENTE,
            Programa__c = p.Id,
            Cuenta__c = p.CuentaAsociada__c,
            Contacto__c = p.Contacto__c,
            Empresa__c = p.CuentaAsociada__r?.Name,
            Nombre_Completo__c = p.Contacto__r.Name,
            Correo__c = p.Contacto__r.Email,
            Consultor_Nombre__c = p.Propietario__r?.Name,
            Fecha_Expiracion__c = Datetime.now().addDays(dias)
        );
    }

    // ------------------------------------------------------------------ Lectura

    /**
     * @description Resuelve un token a lo que necesita el formulario.
     * Nunca lanza excepción por un token malo: devuelve estado NO_ENCONTRADA para no revelar
     * si un token "casi correcto" existe.
     * @param token Valor del parámetro `t` del enlace.
     * @return Vista con estado y, si el enlace está LISTA, tipo y preguntas con valores precargados.
     */
    public static EncuestaDto.Vista obtenerVista(String token) {
        EncuestaDto.Vista vista = new EncuestaDto.Vista();
        Encuesta_Calidad__c encuesta = buscarPorToken(token, false);
        vista.estado = estadoDe(encuesta);
        if (vista.estado != EncuestaDto.LISTA) {
            return vista;
        }
        vista.tipo = encuesta.Tipo__c;
        for (Pregunta_Encuesta__mdt p : preguntasActivas(encuesta.Tipo__c)) {
            vista.preguntas.add(aDto(p, encuesta));
        }
        return vista;
    }

    // ------------------------------------------------------------------ Escritura

    /**
     * @description Valida y guarda las respuestas. Un enlace solo se puede contestar una vez.
     *
     * Reglas (todas del lado servidor):
     *  - Preguntas no visibles (por su dependencia) se ignoran aunque vengan en el envío.
     *  - Preguntas de solo lectura se ignoran: el valor precargado no se puede alterar.
     *  - Las obligatorias visibles deben tener valor.
     *  - Opciones y rangos se validan contra el picklist del campo y la escala configurada.
     *  - Si hay cualquier error, no se guarda nada.
     *
     * @param token Token del enlace.
     * @param respuestas Mapa código de pregunta -> valor (String, número o lista para opción múltiple).
     * @return Resultado con éxito, o con mensaje general / errores por pregunta.
     */
    public static EncuestaDto.Resultado guardarRespuestas(String token, Map<String, Object> respuestas) {
        EncuestaDto.Resultado resultado = new EncuestaDto.Resultado();
        // FOR UPDATE: dos envíos simultáneos del mismo enlace no pueden contestar ambos.
        Encuesta_Calidad__c encuesta = buscarPorToken(token, true);
        String estado = estadoDe(encuesta);
        if (estado != EncuestaDto.LISTA) {
            resultado.mensaje = mensajePorEstado(estado);
            return resultado;
        }

        Map<String, Object> enviadas = respuestas == null ? new Map<String, Object>() : respuestas;
        Map<String, String> valorEfectivo = new Map<String, String>(); // para evaluar dependencias
        Map<String, Schema.SObjectField> camposObjeto = Schema.SObjectType.Encuesta_Calidad__c.fields.getMap();

        for (Pregunta_Encuesta__mdt p : preguntasActivas(encuesta.Tipo__c)) {
            if (!esVisible(p, valorEfectivo)) {
                continue;
            }
            Schema.SObjectField campo = camposObjeto.get(p.Campo_Destino__c);
            if (campo == null) {
                throw new EncuestaException('La pregunta ' + p.DeveloperName + ' apunta a un campo inexistente: ' + p.Campo_Destino__c);
            }
            if (p.Solo_Lectura__c == true) {
                valorEfectivo.put(p.DeveloperName, textoDe(encuesta.get(p.Campo_Destino__c)));
                continue;
            }

            String normalizado = normalizar(enviadas.get(p.DeveloperName));
            valorEfectivo.put(p.DeveloperName, normalizado);

            if (String.isBlank(normalizado)) {
                if (p.Obligatoria__c == true) {
                    resultado.errores.put(p.DeveloperName, 'Esta pregunta es obligatoria.');
                } else {
                    encuesta.put(p.Campo_Destino__c, null);
                }
                continue;
            }
            String error = validarYAsignar(p, campo.getDescribe(), normalizado, encuesta);
            if (error != null) {
                resultado.errores.put(p.DeveloperName, error);
            }
        }

        if (!resultado.errores.isEmpty()) {
            resultado.mensaje = 'Revisa las preguntas marcadas.';
            return resultado;
        }

        encuesta.Estatus__c = ESTATUS_CONTESTADA;
        encuesta.Fecha_Respuesta__c = Datetime.now();
        Database.update(encuesta, AccessLevel.SYSTEM_MODE);
        resultado.exito = true;
        return resultado;
    }

    // ------------------------------------------------------------------ Internos

    /** Campos que se leen de la encuesta (los mismos que usan las preguntas y el estado). */
    private static final String CAMPOS_ENCUESTA =
        'Id, Tipo__c, Estatus__c, Fecha_Expiracion__c, Empresa__c, Nombre_Completo__c, Correo__c, ' +
        'Consultor_Nombre__c, Cumple_Objetivos__c, Impacto__c, Ayuda_Requerida__c, Mejora__c, ' +
        'Recomendacion__c, Temas_Prioritarios__c, Necesita_Apoyo__c, Detalle_Apoyo__c';

    /**
     * Busca por token. `bloquear` aplica FOR UPDATE (solo al guardar). Devuelve null si no existe.
     *
     * Se consulta en SYSTEM_MODE a propósito: el cliente entra como guest user y, en este org, ni
     * `without sharing` ni los permisos del perfil bastan para que su SOQL normal vea el registro
     * (devuelve 0 filas). SYSTEM_MODE ignora sharing, CRUD y FLS; el único control de acceso es el token.
     */
    private static Encuesta_Calidad__c buscarPorToken(String token, Boolean bloquear) {
        if (String.isBlank(token) || token.length() != 64) {
            return null;
        }
        String soql = 'SELECT ' + CAMPOS_ENCUESTA + ' FROM Encuesta_Calidad__c WHERE Token__c = :token LIMIT 1'
            + (bloquear ? ' FOR UPDATE' : '');
        List<Encuesta_Calidad__c> filas = (List<Encuesta_Calidad__c>) Database.queryWithBinds(
            soql, new Map<String, Object>{ 'token' => token }, AccessLevel.SYSTEM_MODE
        );
        return filas.isEmpty() ? null : filas[0];
    }

    /** Traduce el registro a uno de los estados del contrato con el LWC. */
    private static String estadoDe(Encuesta_Calidad__c encuesta) {
        if (encuesta == null) {
            return EncuestaDto.NO_ENCONTRADA;
        }
        if (encuesta.Estatus__c == ESTATUS_CONTESTADA) {
            return EncuestaDto.CONTESTADA;
        }
        if (encuesta.Estatus__c == ESTATUS_REEMPLAZADA) {
            return EncuestaDto.REEMPLAZADA;
        }
        Boolean vencida = encuesta.Fecha_Expiracion__c != null && encuesta.Fecha_Expiracion__c < Datetime.now();
        if (encuesta.Estatus__c == ESTATUS_EXPIRADA || vencida) {
            return EncuestaDto.EXPIRADA;
        }
        return EncuestaDto.LISTA;
    }

    private static String mensajePorEstado(String estado) {
        if (estado == EncuestaDto.CONTESTADA) {
            return 'Esta encuesta ya fue contestada. ¡Gracias!';
        }
        if (estado == EncuestaDto.EXPIRADA) {
            return 'Este enlace ya no está vigente.';
        }
        if (estado == EncuestaDto.REEMPLAZADA) {
            return 'Este enlace fue reemplazado por uno más reciente. Revisa tu correo.';
        }
        return 'No encontramos esta encuesta.';
    }

    /**
     * Preguntas activas del tipo, ordenadas (el orden se resuelve en SOQL, no en memoria).
     * SYSTEM_MODE por la misma razón que `buscarPorToken`: el guest no tiene acceso directo al metadata.
     */
    private static List<Pregunta_Encuesta__mdt> preguntasActivas(String tipo) {
        return (List<Pregunta_Encuesta__mdt>) Database.queryWithBinds(
            'SELECT DeveloperName, Orden__c, Texto__c, Tipo_Respuesta__c, Campo_Destino__c, Obligatoria__c, ' +
            'Solo_Lectura__c, Depende_De__c, Depende_Valor__c, Escala_Min__c, Escala_Max__c ' +
            'FROM Pregunta_Encuesta__mdt WHERE Activa__c = true AND Tipo_Encuesta__c = :tipo ORDER BY Orden__c ASC',
            new Map<String, Object>{ 'tipo' => tipo }, AccessLevel.SYSTEM_MODE
        );
    }

    private static EncuestaDto.Pregunta aDto(Pregunta_Encuesta__mdt p, Encuesta_Calidad__c encuesta) {
        EncuestaDto.Pregunta dto = new EncuestaDto.Pregunta();
        dto.codigo = p.DeveloperName;
        dto.texto = p.Texto__c;
        dto.tipoRespuesta = p.Tipo_Respuesta__c;
        dto.obligatoria = p.Obligatoria__c == true;
        dto.soloLectura = p.Solo_Lectura__c == true;
        dto.dependeDe = p.Depende_De__c;
        dto.dependeValor = p.Depende_Valor__c;
        dto.escalaMin = p.Escala_Min__c?.intValue();
        dto.escalaMax = p.Escala_Max__c?.intValue();
        dto.valorInicial = textoDe(encuesta.get(p.Campo_Destino__c));
        if (p.Tipo_Respuesta__c == 'Opcion unica' || p.Tipo_Respuesta__c == 'Opcion multiple') {
            dto.opciones = opcionesDe(p.Campo_Destino__c);
        }
        return dto;
    }

    /** Opciones activas del picklist del campo destino: una sola fuente de verdad. */
    private static List<String> opcionesDe(String campoApi) {
        List<String> opciones = new List<String>();
        Schema.DescribeFieldResult d = Schema.SObjectType.Encuesta_Calidad__c.fields.getMap().get(campoApi).getDescribe();
        for (Schema.PicklistEntry e : d.getPicklistValues()) {
            if (e.isActive()) {
                opciones.add(e.getValue());
            }
        }
        return opciones;
    }

    /** Una pregunta es visible si no depende de otra, o si la otra es visible y tiene el valor esperado. */
    private static Boolean esVisible(Pregunta_Encuesta__mdt p, Map<String, String> valorEfectivo) {
        if (String.isBlank(p.Depende_De__c)) {
            return true;
        }
        // Si la pregunta padre no se evaluó (oculta o inexistente), esta tampoco se muestra.
        return valorEfectivo.containsKey(p.Depende_De__c) && valorEfectivo.get(p.Depende_De__c) == p.Depende_Valor__c;
    }

    /** Convierte cualquier valor recibido del navegador a texto comparable ("" si no hay). */
    private static String normalizar(Object valor) {
        if (valor == null) {
            return '';
        }
        if (valor instanceof List<Object>) {
            List<String> partes = new List<String>();
            for (Object o : (List<Object>) valor) {
                if (o != null && String.isNotBlank(String.valueOf(o))) {
                    partes.add(String.valueOf(o).trim());
                }
            }
            return String.join(partes, SEPARADOR_MULTI);
        }
        return String.valueOf(valor).trim();
    }

    private static String textoDe(Object valor) {
        return valor == null ? null : String.valueOf(valor);
    }

    /**
     * Valida el valor según el tipo de pregunta y lo asigna al campo destino.
     * @return mensaje de error, o null si todo bien.
     */
    private static String validarYAsignar(Pregunta_Encuesta__mdt p, Schema.DescribeFieldResult campo,
                                          String valor, Encuesta_Calidad__c encuesta) {
        String tipo = p.Tipo_Respuesta__c;
        if (tipo == 'Correo') {
            if (!CORREO_VALIDO.matcher(valor).matches()) {
                return 'Escribe un correo electrónico válido.';
            }
        } else if (tipo == 'Escala') {
            Integer n;
            try {
                n = Integer.valueOf(valor);
            } catch (Exception e) {
                return 'Elige un número de la escala.';
            }
            Integer min = p.Escala_Min__c?.intValue() ?? 1;
            Integer max = p.Escala_Max__c?.intValue() ?? 10;
            if (n < min || n > max) {
                return 'Elige un valor entre ' + min + ' y ' + max + '.';
            }
            encuesta.put(p.Campo_Destino__c, n);
            return null;
        } else if (tipo == 'Opcion unica' || tipo == 'Opcion multiple') {
            Set<String> permitidas = new Set<String>(opcionesDe(p.Campo_Destino__c));
            for (String parte : valor.split(SEPARADOR_MULTI)) {
                if (!permitidas.contains(parte)) {
                    return 'Selecciona una opción de la lista.';
                }
            }
            if (tipo == 'Opcion unica' && valor.contains(SEPARADOR_MULTI)) {
                return 'Selecciona una sola opción.';
            }
        }
        Integer maxLongitud = campo.getLength();
        if (maxLongitud > 0 && valor.length() > maxLongitud) {
            return 'Máximo ' + maxLongitud + ' caracteres.';
        }
        encuesta.put(p.Campo_Destino__c, valor);
        return null;
    }
}
