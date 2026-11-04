# Arquitectura y decisiones

## Modelo (2 objetos + catálogo en metadata)

Diagrama con todos los campos de cada objeto (fuente: `docs/diagramas/01-modelo-objetos.mmd`; imagen: `docs/diagramas/01-modelo-objetos.png`):

```mermaid
erDiagram
    Programa_de_Acompa_amiento__c ||--o{ Encuesta__c : "Programa__c (Mes 3, 6, 9)"
    Capacitaci_n__c ||--o{ Encuesta__c : "Capacitacion__c (express)"
    Delivery_y_Desarrollo__c ||--o{ Encuesta__c : "Implementacion__c (express)"
    Account ||--o{ Encuesta__c : "Cuenta__c"
    Contact ||--o{ Encuesta__c : "Contacto__c"
    Encuesta__c ||--|{ Respuesta_Encuesta__c : "master-detail"
    Encuesta_Definicion__mdt ||--|{ Encuesta_Pregunta__mdt : "Definicion__c = DeveloperName"
    Encuesta_Definicion__mdt ||..o{ Encuesta__c : "Definicion__c = MasterLabel"
    Encuesta_Pregunta__mdt ||..o{ Respuesta_Encuesta__c : "Clave__c = Clave_Pregunta__c"

    Encuesta__c {
        autonumber Name "Folio"
        text Token__c "64 hex, unico, unico secreto del enlace"
        text Definicion__c "nombre de la encuesta: Mes 3, Express Proyecto"
        text Estatus__c "Pendiente, Enviada, Contestada, Expirada, Reemplazada"
        datetime Fecha_Envio__c
        datetime Fecha_Expiracion__c
        datetime Fecha_Respuesta__c
        text Area_Proceso__c "Clientes Felices, Centro de Especialidad"
        text Origen_Objeto__c
        text Origen_Id__c "unico, solo migracion legacy"
        lookup Cuenta__c
        lookup Contacto__c
        lookup Programa__c
        lookup Capacitacion__c
        lookup Implementacion__c
        text Especialista__c "instantanea al crear"
        text Solucion__c "instantanea al crear"
        text Referencia__c "nombre de la capacitacion o proyecto"
        text Tipo_Servicio__c "tipo de sesion"
        longtext Objetivos_Compra__c "solo programas"
        number Puntaje__c "promedio de preguntas que puntuan"
        text Categoria__c "NPS: Promotor, Pasivo, Detractor"
        text Nombre_Respondiente__c "si corrigio su nombre"
        checkbox Es_Adicional__c "reservado: asistente adicional"
        number Numero_Toque__c "reservado: reenvios"
        formula Contacto_Nombre__c
        formula Contacto_Correo__c
        formula Nombre_Comercial_de_la_Cuenta__c
        formula Nivel_Satisfaccion__c
        formula Mes_Envio__c
        formula Dias_Desde_Envio__c
        formula Dias_Para_Contestar__c
    }
    Respuesta_Encuesta__c {
        autonumber Name "RESP-000000"
        masterdetail Encuesta__c
        text Clave_Pregunta__c "llave de reporte"
        text Pregunta__c "texto vigente al contestar"
        number Valor_Numerico__c "estrellas 1 a 10"
        longtext Valor_Texto__c "opcion u opciones con punto y coma"
        longtext Frases__c "frases elegidas o resumen"
        longtext Comentario__c
        text Grupo__c "TEMAS: el aspecto"
        text Opcion__c "TEMAS: aspecto o tema elegido, agrupable"
    }
    Encuesta_Definicion__mdt {
        text Label "nombre: Mes 3, Express Proyecto"
        checkbox Activa__c
        text Area__c
        text Origen__c "Programa, Capacitacion, Implementacion"
        text Etiqueta_Servicio__c "rotulo de la referencia"
        text Titulo__c
        longtext Bienvenida__c
        number Dias_Vigencia__c
        text Lateral_Kicker__c
        text Lateral_Titulo__c
        text Lateral_Descripcion__c
        text Lateral_Pie__c
    }
    Encuesta_Pregunta__mdt {
        text DeveloperName
        text Definicion__c "DeveloperName de la definicion"
        text Clave__c "llave de reporte, no se renombra"
        text Tipo__c "OPCIONES, ESTRELLAS, MULTIPLE, TEMAS"
        number Orden__c
        checkbox Activa__c
        checkbox Obligatoria__c
        checkbox Entra_En_Puntaje__c
        checkbox Es_Nps__c
        longtext Config__c "JSON de la pantalla"
    }
```

| Pieza | Qué guarda |
|---|---|
| `Encuesta__c` | Una encuesta enviada **a una persona**: `Token__c`, `Definicion__c` (nombre de la encuesta: "Mes 3", "Express Proyecto"), `Estatus__c`, fechas, lookups a Cuenta, Contacto y al registro de origen (`Programa__c`, `Capacitacion__c` o `Implementacion__c`), instantáneas al crearla (`Especialista__c`, `Solucion__c`, `Referencia__c`, `Tipo_Servicio__c`, `Objetivos_Compra__c`), `Puntaje__c`, `Categoria__c` (NPS), `Nombre_Respondiente__c`. `Es_Adicional__c` y `Numero_Toque__c` existen pero **aún no se usan** (ver "Lo que quedó fuera"). |
| `Respuesta_Encuesta__c` | Una fila por pregunta **contestada**: `Clave_Pregunta__c`, `Pregunta__c` (texto vigente al contestar), `Valor_Numerico__c` (estrellas 1-10), `Valor_Texto__c` (opción / opciones con `;`), `Frases__c`, `Comentario__c`. Toda opción elegida se copia a `Opcion__c` (texto corto, agrupable): en OPCIONES en la misma fila; en MULTIPLE una fila `<clave>_opcion` por opción; en `TEMAS` una fila por aspecto y por tema (`Grupo__c`, `Opcion__c`). Master-detail de `Encuesta__c`. |
| `Encuesta_Definicion__mdt` | Una encuesta del catálogo: título, bienvenida, panel lateral, área, **origen** (`Programa`, `Capacitacion`, `Implementacion`), etiqueta del servicio, días de vigencia, `Activa__c`. |
| `Encuesta_Pregunta__mdt` | Una pantalla: `Definicion__c` (DeveloperName), `Clave__c`, `Tipo__c` (OPCIONES / ESTRELLAS / MULTIPLE / TEMAS), `Orden__c`, `Obligatoria__c`, `Entra_En_Puntaje__c`, `Es_Nps__c`, `Config__c` (JSON). |

Relaciones que **no** son lookup (se hacen por texto): `Encuesta__c.Definicion__c` = *MasterLabel* de la definición; `Encuesta_Pregunta__mdt.Definicion__c` = *DeveloperName* de la definición; `Respuesta_Encuesta__c.Clave_Pregunta__c` = `Clave__c` de la pregunta.

Dos campos de `Encuesta__c` con una trampa: `Token__c` y `Origen_Id__c` son **únicos**. `Origen_Id__c` es la llave de la sincronización legacy desde `Encuesta_CE__c`/`Encuesta_Calidad__c` (una fila legacy = una encuesta); no se llena con el Id del registro de origen, porque un mismo registro puede tener varias encuestas.

**Por qué así:** una encuesta que no usa un campo no lo tiene vacío (no hay objeto ancho), y una pregunta nueva es una fila de metadata, no un campo ni código.
Para reportes, `Respuesta_Encuesta__c` se filtra por `Clave_Pregunta__c` (p. ej. `nps`, `ejecutivo`, `sesion`, que se repiten entre Mes 3/6/9) y se agrupa por `Encuesta__r.Definicion__c`.

`Config__c` (JSON) lleva lo que solo la pantalla necesita: `etiqueta`, `titulo`, `pregunta`, `descripcion`, `opciones`, `detalles`, `frases` (por opción o por POSITIVO/MEJORA),
`tituloFrases`, `extremos`, `inicial`/`paso`, `excluyente`, `columnas`, `nota`, `comentario`, `comentarioSiElige`, `mostrarObjetivos`... El servidor valida opciones y frases contra ese mismo JSON.

## Cómo se arma una encuesta (flujo completo)

```mermaid
sequenceDiagram
    autonumber
    actor Cliente
    participant LWC as encuestaFormulario<br/>+ encuestaPasos
    participant Ctl as EncuestaController
    participant Svc as EncuestaService
    participant DB as Encuesta__c<br/>Respuesta_Encuesta__c
    participant Cat as Metadata<br/>(definición y preguntas)

    Cliente->>LWC: abre .../encuestas/?t=TOKEN
    LWC->>Ctl: obtenerEncuesta(token)
    Ctl->>Svc: obtenerVista(token)
    Svc->>DB: busca por token (SYSTEM_MODE)
    Svc->>Cat: definición + preguntas activas
    Note over Svc: En TEMAS resuelve los temas<br/>de la solución del cliente
    Svc-->>LWC: estado + pantallas + datos del cliente
    alt LISTA
        LWC-->>Cliente: bienvenida y pantallas
        Cliente->>LWC: contesta y envía
        LWC->>Ctl: enviarRespuestas(token, JSON, nombre)
        Ctl->>Svc: guardarRespuestas
        Svc->>DB: busca por token FOR UPDATE
        Svc->>Svc: valida todo en servidor
        alt hay errores
            Svc-->>LWC: errores por pregunta (no guarda nada)
        else todo bien
            Svc->>DB: Encuesta__c Contestada, puntaje, NPS
            Svc->>DB: filas de Respuesta_Encuesta__c
            Svc-->>LWC: éxito
            LWC-->>Cliente: gracias
        end
    else CONTESTADA / EXPIRADA / REEMPLAZADA / NO_ENCONTRADA
        LWC-->>Cliente: aviso del estado del enlace
    end
```

Estatus de una encuesta (`Estatus__c`):

```mermaid
stateDiagram-v2
    [*] --> Pendiente: se crea la encuesta<br/>(token + datos precargados)
    Pendiente --> Enviada: el flow manda el correo<br/>(Fecha_Envio__c)
    Pendiente --> Reemplazada: se crea un enlace nuevo<br/>para el mismo registro y encuesta
    Enviada --> Reemplazada: se crea un enlace nuevo<br/>sin haber contestado
    Pendiente --> Contestada: el cliente contesta
    Enviada --> Contestada: el cliente contesta
    Enviada --> Expirada: pasa Fecha_Expiracion__c
    Contestada --> [*]
    Expirada --> [*]
    Reemplazada --> [*]
    note right of Expirada
        Hoy se detecta al abrir el enlace (vencida = no sirve).
        Aún no hay proceso que cambie el estatus guardado.
    end note
```

## Encuestas express (Centro de Especialidad)

Tres definiciones, **dos pantallas** cada una (menos de un minuto):

| Definición | `Origen__c` | Pantalla 1: calificación (obligatoria, 1-10, entra en el puntaje) | Pantalla 2: `Detalles` (opcional) |
|---|---|---|---|
| Express Capacitación | `Capacitacion` | "¿Qué tan satisfecho estás con tu especialista en esta capacitación?" | Aspectos: Especialista, Contenido, Aprendizaje, Tiempos |
| Express Implementación | `Implementacion` | "...en esta implementación?" | Aspectos: Objetivos, Asesoría, Seguimiento, Entregables |
| Express Proyecto | `Implementacion` | "...en este proyecto?" | Aspectos: Objetivos, Asesoría, Seguimiento, Entregables (temas propios de proyecto) |

- **No hay NPS** en las express: `Categoria__c` queda vacío y el indicador es el promedio de la calificación (`Puntaje__c`).
- **Vigencia:** 15 días (`Dias_Vigencia__c`).
- **Qué encuesta corresponde a una implementación** (Implementación o Proyecto, según `Tipo_de_Ejecucion__c` del registro) lo decide quien la crea; el servicio solo exige que el Id sea del tipo de objeto de la definición.
- **Crear la encuesta:** `EncuestaService.obtenerOCrearParaRegistros(ids, 'Express Capacitación', null, false)`. Copia contacto, cuenta, especialista (responsable), solución y nombre del registro (`Referencia__c`); en capacitaciones también el tipo de sesión. Reutiliza el enlace vigente y, si se fuerza uno nuevo, el anterior sin contestar queda `Reemplazada`. Es la misma lógica que los programas (`obtenerOCrearParaProgramas`), parametrizada por origen.

### Pantalla `TEMAS` (aspectos y temas)

La respuesta del cliente es `{ valores: [aspectos], temas: { aspecto: [temas] }, comentario }`. Se configura en el `Config__c` de la pregunta:

```json
{ "etiqueta": "Detalles", "titulo": "Cuéntanos más", "pregunta": "¿Sobre qué aspectos quieres opinar?", "maxTemas": 2,
  "aspectos": [
    { "nombre": "Especialista", "temas": ["Dominio del tema", "Amabilidad", "..."] },
    { "nombre": "Aprendizaje",  "temas": ["Comprender el tema", "Aplicarlo"],
      "porSolucion": { "Evaluatest": ["Cargar perfiles", "..."], "Evou": ["Diseñar perfiles", "..."] } }
  ],
  "comentario": true }
```

- `porSolucion`: si la solución del cliente **contiene** la llave (sin importar mayúsculas) se usan esos temas; si no, los de `temas`. El servidor manda al formulario solo los temas que le tocan; el cliente nunca recibe los de otras soluciones, y al guardar se valida contra la misma lista.
- Validación en servidor: aspectos y temas deben existir, los temas solo cuelgan de aspectos elegidos y hay un tope por aspecto (`maxTemas`, 2 por omisión). Si algo falla no se guarda nada.
- Qué se guarda (así se pueden contar en reportes estándar):

```mermaid
flowchart LR
    subgraph CFG["Encuesta_Pregunta__mdt (Tipo TEMAS) · Config__c"]
        J["aspectos: Especialista, Contenido,<br/>Aprendizaje (porSolucion), Tiempos<br/>maxTemas: 2"]
    end
    J -->|"el servidor deja solo los temas<br/>de la solución del cliente"| V["Pantalla del cliente<br/>1) elige aspectos<br/>2) por cada aspecto, hasta 2 temas<br/>3) comentario opcional"]
    V -->|"{ valores, temas, comentario }"| VAL["validarTemas (servidor)<br/>aspectos y temas existen · temas solo de aspectos elegidos · máximo por aspecto"]
    VAL -->|error| ERR["no se guarda nada"]
    VAL -->|ok| F1["1 fila · Clave = detalles<br/>Valor_Texto__c = aspectos<br/>Frases__c = resumen<br/>Comentario__c"]
    VAL -->|ok| F2["n filas · Clave = detalles_aspecto<br/>Grupo__c = Opcion__c = aspecto"]
    VAL -->|ok| F3["m filas · Clave = detalles_tema<br/>Grupo__c = aspecto<br/>Opcion__c = tema"]
    F2 --> REP["Reportes estándar:<br/>contar Opcion__c, agrupar por Grupo__c<br/>filtrar por Clave_Pregunta__c y por<br/>Encuesta__r.Definicion__c"]
    F3 --> REP
```

## Satisfacción en el negocio

`EncuestaTrigger` (after insert, update, delete en `Encuesta__c`) llama a `EncuestaSatisfaccion`, que mantiene el porcentaje de satisfacción en el registro de origen de las express:

- Se dispara solo cuando una encuesta pasa a `Contestada`, deja de estarlo o se borra. Las de programa (Mes 3, 6, 9) se ignoran: no tienen capacitación ni implementación.
- **Promedio de promedios:** por registro, promedia el `Puntaje__c` de todas sus encuestas contestadas (cada asistente pesa igual) y lo multiplica por 10. Tres asistentes con 9, 8 y 8 dan 83.33 %.
- Escribe en `Capacitaci_n__c.Satisfaccion_capacitacion__c` (sin decimales) o en `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c` (2 decimales). Estos campos los leen reportes del negocio, como "Proyectos finalizados - Satisfacción".
- Recalcula siempre con **todas** las encuestas contestadas del registro, no suma sobre el valor anterior; si una contestada cambia de estatus, de registro o se borra, el dato se corrige solo.
- Si un registro se queda sin encuestas contestadas **no se borra su valor** (puede haber uno capturado a mano). Todo va en `SYSTEM_MODE` y, si el registro no se puede guardar (una regla de validación), solo deja un aviso en el log: nunca tira la respuesta del cliente.
- Para llenar los que se contestaron antes del trigger, en Apex anónimo: `EncuestaSatisfaccion.recalcularTodo();` (sobrescribe el valor).

## Reglas de negocio

- **Escala única, de 1 a 10, en TODAS las encuestas** (Mes 3/6/9 y express): 5 estrellas con medias, cada media estrella vale 1 punto. No existe el 0 (sin calificar = sin contestar) ni otras escalas. El rango vive en `EncuestaService.PUNTAJE_MIN/PUNTAJE_MAX` y en `encuestaPasosUtil.js` (`PUNTAJE_MIN/MAX`); un puntaje fuera de rango o decimal se rechaza en el servidor. La satisfacción en el negocio es esa misma escala ×10 (9.0 = 90 %). NPS: 9-10 Promotor, 7-8 Pasivo, 1-6 Detractor (`Categoria__c`). Frases positivas desde 8, de mejora por debajo.
- **Puntaje:** promedio de las preguntas marcadas `Entra_En_Puntaje__c` (en Mes 3/6/9 solo el NPS; en las express, la calificación del especialista). Las calificaciones de sesión y ejecutivo se guardan como respuestas pero no entran al NPS.
- **Un enlace se contesta una sola vez** (`FOR UPDATE`). Si se crea otro para el mismo programa y encuesta, el anterior sin contestar pasa a `Reemplazada` (no `Expirada`, para no contar como cliente que no contestó). El flow reutiliza el vigente si corre dos veces.
- **Todo se valida en el servidor:** opciones contra el JSON, frases según la respuesta, rango 1-10, obligatorias. Si algo falla no se guarda nada.

## Seguridad

- El cliente entra como **guest user** del sitio, sin acceso al objeto. `EncuestaController` es `without sharing` y es la **única** puerta; su "permiso" es el token (256 bits, un solo uso, con vencimiento).
- Nunca aceptar un Id de registro ni devolver datos que no sean los de la encuesta del token; token inexistente y erróneo son indistinguibles (`NO_ENCONTRADA`).
- Consultas y DML con `AccessLevel.SYSTEM_MODE` (como guest, un SOQL normal devuelve 0 filas aunque el perfil tenga permisos). Las pruebas de Apex corren como admin y **no** cubren al guest: probar el enlace sin sesión.
- Perfil del guest (`profiles/`): solo acceso a `EncuestaController`. Un deploy de perfil solo suma permisos.
- Usuarios internos: permission set `Encuesta_Calidad_Interno` (lectura). Sin él, los campos nuevos no son visibles ni en pruebas de Apex.

## Qué se puede cambiar después (y qué no)

Todo el contenido (textos, orden, opciones, frases, qué encuestas existen) se edita en metadata sin tocar código. Lo que sí pide cuidado una vez que hay respuestas:
la `Clave__c` de una pregunta y los valores de `opciones` (se guardan como texto) — cambiarlos parte el histórico en dos.

## Lo que quedó fuera de la Fase 2 (y su destino)

Antes de migrar se analizó el código express de bi-tests (`EncuestaCE*`: ~5,000 líneas de Apex y ~4,800 de LWC). Solo la **captura** era "encuesta"; el resto es envío, seguimiento, escritura al negocio y analítica:

| Bloque en bi-tests | Qué hace | Decisión / destino |
|---|---|---|
| Captura al cliente (`EncuestaCEController`, formulario, aspectos y temas) | Responder la encuesta | **Migrado** a este modelo (Fase 2) |
| Toques y candado de reenvío (hasta 3 envíos: días 0, 5 y 10, mínimo 5 días entre uno y otro) | Reenviar a quien no contesta | **Implementado, manual** (`EncuestaToques`, ver "Envío desde Capacitación e Implementación"). Cada toque es una encuesta nueva; la anterior sin contestar queda `Reemplazada` |
| Job de estatus (`EncuestaCEEstatusJob`: "Sin respuesta" a los 3 días hábiles, caducar a los 15 días) | Mover el estatus por tiempo | **No implementado por ahora.** Hoy una encuesta vencida deja de servir al abrir el enlace, pero su estatus guardado no cambia |
| Recuadro "Enviar encuesta" en Capacitación/Implementación, con asistentes adicionales (cada uno su enlace) | Ruta de envío manual | **Implementado** como `encuestaEnviarRegistro` + `EncuestaRegistroController` (ver "Envío desde Capacitación e Implementación"). El adicional se identifica por `Encuesta__c.Correo_Destinatario__c` (campo nuevo) y `Es_Adicional__c`; nombre y cargo los captura el formulario al contestar. `Ultima_Encuesta__c` y `Estatus_Encuesta` no se migran |
| Satisfacción en el negocio (`EncuestaCETrigger` + `EncuestaCESatisfaccion` → `Capacitaci_n__c.Satisfaccion_capacitacion__c`, `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c`) | Alimentar campos que leen los reportes del negocio | **Migrado** como `EncuestaTrigger` + `EncuestaSatisfaccion` (ver "Satisfacción en el negocio"). `Ultima_Encuesta__c` y `Estatus_Encuesta` no se migran: eran del recuadro de envío |
| Panel interno y vista de la cuenta (`EncuestaCEPanelController`, `encuestaCePanel`, `encuestaCeExpressAnalisis`, `encuestaCeCuenta`: ~3,150 líneas) | Analítica | **No se migra.** Primero registros y reportes estándar; luego panel y dashboards nuevos sobre `Encuesta__c`/`Respuesta_Encuesta__c` (Fase 3) |
| Herramienta de envío de prueba (`EncuestaCEEnviarController`, solo sandbox) | Mandar correo de prueba | Sigue en `sandbox-only/`, no desplegada en EvaTest |

## Envío desde Capacitación e Implementación (toques)

Recuadro **"Enviar encuesta de satisfacción"** en las páginas de registro de Capacitación e Implementación, arriba de la **columna derecha** (junto a "Publicar" y los demás componentes). Solo lo ve quien tiene el permission set `Encuesta_Calidad_Envio_Registro` (permiso personalizado `Enviar_Encuestas_Registro`); hoy, solo el usuario de Isaac. El servidor exige el permiso, no solo se oculta.

- **Qué encuesta:** Capacitación → *Express Capacitación*; Implementación (`Delivery_y_Desarrollo__c`) → *Express Implementación* o *Express Proyecto* según `Tipo_de_Ejecucion__c`.
- **A quién:** el contacto del registro (su correo se puede cambiar; una casilla permite **no** mandarle, y se desmarca sola cuando ya no se le puede enviar) y hasta 10 asistentes adicionales, cada uno con su propia `Encuesta__c` (`Es_Adicional__c`, sin contacto, identificado por `Correo_Destinatario__c`).
- **Toques** (`EncuestaToques`, funciones puras con 100 % de cobertura): por persona y registro, hasta 3 envíos mientras no conteste. Toque 2 desde el día 5 del primer envío y toque 3 desde el día 10, con 5 días mínimo entre uno y otro. Si ya contestó o ya van 3, no se manda. Es **manual**: el recuadro avisa cuándo toca (no hay tarea programada).
- **Cada toque es una encuesta nueva** con su plazo (`EncuestaService.crearParaPersona`); la anterior sin contestar de **esa misma persona** queda `Reemplazada` (no se tocan las de los demás asistentes). Una encuesta creada y nunca enviada no cuenta como toque y se reutiliza.
- **Historial** en el recuadro, repartido por estado (**Completada**, **Enviada**, **Vencida**) y **contraído** por defecto: cada grupo es una píldora con su conteo ("Completada (2)") que se despliega; cada persona es una tarjeta con su nombre, "Asistente adicional", "Contestó en el toque 1 de 3", correo · cuenta · registro y fechas de envío y respuesta (y, si no ha contestado, cuándo vence y cuándo toca el siguiente toque). "Ver respuestas" abre una **ventana emergente** (`encuestaRespuestasModal`, modal nativo de Salesforce) con la calificación y todas las respuestas, cargadas al abrirla (`EncuestaRegistroController.obtenerRespuestas`, que solo entrega encuestas de ese registro). La lógica de presentación está en `encuestaRespuestasUtil` (pruebas en `scripts/encuestaRespuestasUtil.test.mjs`).
- **Protecciones:** solo sandbox; solo a `@brivesoluciones.com` (`DOMINIOS_PERMITIDOS`), por lo que **el correo real de un contacto de cliente no se puede usar** (hay que escribir uno permitido); remitente `clientesfelices@brivesoluciones.com`; confirmación antes de enviar.
- **Correo** (`EncuestaCorreo`): texto sencillo, el mismo formato para las 3 express; el toque 2 y 3 llevan "Recordatorio". **El texto es provisional**: falta aprobarlo.
- **Requisito en la org:** que el sandbox permita correo (Configuración → Disponibilidad de correo → "Todo el correo electrónico"). Si no, cada envío falla con un aviso claro y la encuesta queda Pendiente.
- **Páginas modificadas en EvaTest:** `Capacitaci_n_P_gina_de_registro8` (valor por defecto de la org), `…registro9` (tipo de registro *Pagada*) y `…registro10` (tipo *Continua*) —en la app Ventas Brivé la página de Capacitación depende del tipo de registro y del perfil, por eso son tres— e `Implementaci_n_P_gina_de_registro` (única) (se agregó el recuadro a la columna derecha, con regla de visibilidad por permiso). Son páginas del negocio: antes de llevar esto a producción hay que decidir cómo se publican.

Pendientes: toques automáticos (tarea programada), job de estatus por tiempo, definir el texto final del correo y a qué buzón corresponde cada área, y permitir clientes reales cuando se decida (hoy está bloqueado a propósito).

## Pendientes

| Tema | Estado |
|---|---|
| Preguntas de Mes 3 / 6 / 9 | En validación (vienen del artifact de diseño) |
| Preguntas y temas de las express | Migrados tal cual de bi-tests (`Aspecto_Encuesta_CE__mdt`, `Tema_Encuesta_CE__mdt`); revisar con el Centro de Especialidad |
| Reportes por opción en Mes 3/6/9 | **Resuelto**: `Opcion__c` en OPCIONES y una fila `<clave>_opcion` por opción en MULTIPLE |
| Datos históricos de bi-tests | **No se migran**: son datos de prueba y se borran junto con `Encuesta_Calidad__c`, `Encuesta_CE__c` y `EncuestaCentralSync` |
| Prototipo local (`preview/`): no incluye aún la pantalla `TEMAS` | Pendiente |
| Tarjeta plegable de comentario (artifact) | Ya portada en `encuestaPasos` |
| Dashboards; retiro de `Encuesta_Calidad__c`, `Encuesta_CE__c`, `EncuestaCentralSync` en bi-tests | Fase 3 |
| Flow de envío: Mes 3/6/9 (pasar `tipo` = "Mes 9" y plantilla) y express | Pendiente |
| Prefijo del sitio en EvaTest: la org lo muestra como `encuestasvforcesite` | Verificar el enlace final antes de producción |
