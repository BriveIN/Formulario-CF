# Encuestas de calidad (Mes 3, 6, 9 y express: Capacitación, Implementación, Proyecto)

Un solo proyecto para todas las encuestas a clientes: un correo con enlace único, **un formulario único** (Experience Cloud,
público) con los datos del cliente precargados, y **dos objetos** que alimentan los dashboards:

Vista general (el detalle de cada diagrama está en [docs/arquitectura.md](docs/arquitectura.md); las imágenes y sus fuentes, en `docs/diagramas/`):

```mermaid
flowchart LR
    subgraph ORIGEN["Registros de origen (Salesforce)"]
        P["Programa de<br/>acompañamiento"]
        C["Capacitación"]
        I["Implementación /<br/>Proyecto"]
    end
    subgraph ENVIO["Creación del enlace (hoy por Apex; los flows se conectan después)"]
        FA["EncuestaFlowAction<br/>(Mes 3, 6, 9)"]
        SVC["EncuestaService<br/>obtenerOCrearParaProgramas<br/>obtenerOCrearParaRegistros"]
    end
    subgraph CAT["Catálogo (metadata)"]
        D["Encuesta_Definicion__mdt"]
        Q["Encuesta_Pregunta__mdt<br/>Config__c = JSON"]
    end
    subgraph DATOS["Datos"]
        E["Encuesta__c"]
        R["Respuesta_Encuesta__c"]
    end
    subgraph SITIO["Sitio público (Experience Cloud, guest)"]
        F["encuestaFormulario<br/>token en ?t="]
        PA["encuestaPasos<br/>+ Estrellas, Frases, PasosUtil"]
        CT["EncuestaController<br/>without sharing, única puerta"]
    end
    P --> FA
    C --> SVC
    I --> SVC
    FA --> SVC
    SVC -->|lee| D
    SVC -->|crea con token| E
    F --> CT
    PA --> F
    CT --> SVC
    SVC -->|lee preguntas| Q
    SVC -->|valida y guarda| R
    SVC -->|puntaje, NPS, estatus| E
    E --- R
    CLI(["Cliente<br/>correo con enlace"]) --> F
```

Lo único que cambia entre encuestas son sus preguntas, y eso es **metadata**: agregar la encuesta 7 no toca código.

## Estado (EvaTest)

| Pieza | Estado |
|---|---|
| Modelo `Encuesta__c` + `Respuesta_Encuesta__c` | Desplegado en EvaTest |
| Encuestas del programa de acompañamiento: Mes 3, Mes 6, Mes 9 | Desplegadas; **preguntas en validación** |
| Encuestas express (Centro de Especialidad): Capacitación, Implementación, Proyecto (Fase 2) | Desplegadas y contestadas de punta a punta como anónimo en EvaTest |
| Pantalla `TEMAS` (aspectos y, de cada uno, sus temas; una fila por elección para poder contar en reportes) | Desplegada |
| Apex (`EncuestaService`, `EncuestaController`, `EncuestaDto`, `EncuestaFlowAction`) y `EncuestaSatisfaccion` + `EncuestaTrigger` | 36 pruebas, 36/36 en EvaTest (`EncuestaService` 96 %, `EncuestaSatisfaccion` 100 %) |
| Satisfacción de la capacitación/implementación (porcentaje que leen los reportes del negocio) | Se llena sola al contestar una express (trigger sobre `Encuesta__c`) |
| Formulario único (`encuestaFormulario` → `encuestaPasos`) y sitio | Desplegado en EvaTest |
| Flows de envío y plantillas de correo (Mes 3/6/9 y express) | **No se han tocado** (decisión: primero modelo y funcionalidad) |
| Dashboards sobre los 2 objetos; retiro en bi-tests de `Encuesta_Calidad__c`, `Encuesta_CE__c` y `EncuestaCentralSync` | Fase 3 |

Lo que el sistema de express de bi-tests (`EncuestaCE*`) hacía y **no** se migró (con su destino) está en
[docs/arquitectura.md → Lo que quedó fuera](docs/arquitectura.md#lo-que-quedó-fuera-de-la-fase-2-y-su-destino).

## Estructura

```
force-app/main/default/
├── objects/Encuesta__c/              encuesta enviada (campos de datos, token, puntaje, categoría)
├── objects/Respuesta_Encuesta__c/    una respuesta por pregunta (valor numérico/texto, frases, comentario)
├── objects/Encuesta_Definicion__mdt/ catálogo de encuestas (bienvenida, panel lateral, vigencia)
├── objects/Encuesta_Pregunta__mdt/   catálogo de preguntas (tipo OPCIONES/ESTRELLAS/MULTIPLE/TEMAS, orden, obligatoria, puntaje, JSON de la pantalla)
├── customMetadata/                   Mes 3 / 6 / 9 y Express Capacitación / Implementación / Proyecto
├── classes/                          EncuestaService, EncuestaController, EncuestaDto, EncuestaFlowAction, EncuestaSatisfaccion + pruebas
├── triggers/EncuestaTrigger          satisfacción de la capacitación/implementación al contestar una express
├── lwc/encuestaFormulario/           contenedor: token, Apex, avisos (vencida, contestada...)
├── lwc/encuestaPasos/ (+Estrellas, Frases, PasosUtil)   el formulario por pantallas
└── permissionsets/                   lectura para usuarios internos
docs/diagramas/                       diagramas (fuente .mmd de Mermaid + .svg + .png)
sandbox-only/                         SOLO sandbox: pestaña "Enviar encuesta de prueba" (no desplegada en EvaTest)
```

## Tareas comunes (sin código)

- **Cambiar texto, orden, opciones o frases de una pregunta:** editar su `Encuesta_Pregunta__mdt` (`Config__c` es JSON).
- **Agregar una pregunta a una encuesta:** nuevo registro `Encuesta_Pregunta__mdt` con `Definicion__c` = DeveloperName de la encuesta.
- **Agregar una encuesta nueva:** un `Encuesta_Definicion__mdt` + sus preguntas. El `Origen__c` de la definición dice de dónde sale: `Programa` (flow con `EncuestaFlowAction`, `tipo` = nombre de la encuesta), `Capacitacion` o `Implementacion` (Apex: `EncuestaService.obtenerOCrearParaRegistros`).
- **Cambiar los aspectos o temas de una express:** editar el JSON `Config__c` de la pregunta `Detalles` (`Encuesta_Pregunta.EC_Detalles`, `EI_Detalles`, `EP_Detalles`). Los temas de "Aprendizaje" de Capacitación cambian según la solución (`porSolucion`).
- **Crear una encuesta express de prueba (sin enviar correo)**, en Apex anónimo: `EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ <IdCapacitacionOImplementacion> }, 'Express Capacitación', null, false)`; el enlace es `EncuestaService.urlEncuesta(encuesta.Token__c)`.
- **Apagar una pregunta o encuesta:** `Activa__c` = false.
- **Cuidado:** no renombrar `Clave__c` de una pregunta que ya tiene respuestas (es la llave en `Respuesta_Encuesta__c.Clave_Pregunta__c`).

## Reportes

- **Promedio de la calificación del especialista:** `Respuesta_Encuesta__c` con `Clave_Pregunta__c = especialista`, agrupado por `Encuesta__r.Definicion__c` o `Encuesta__r.Especialista__c`; promedio de `Valor_Numerico__c` (o `Encuesta__c.Puntaje__c`). Las express se mandan a varios asistentes: cada uno es su propia `Encuesta__c`, así que el promedio por capacitación o proyecto sale de agrupar por `Capacitacion__c` / `Implementacion__c`.
- **Cuántas veces eligieron un aspecto o un tema:** `Clave_Pregunta__c = detalles_aspecto` o `detalles_tema`; contar filas agrupando por `Grupo__c` y `Opcion__c`.
- **Contar opciones** (Sí/Parcialmente/No de `objetivos`, o cada necesidad de `necesidades`/`siguiente`): en las preguntas OPCIONES la opción va en `Opcion__c` de la misma fila; en las MULTIPLE hay una fila `<clave>_opcion` por cada opción elegida (agrupar por `Opcion__c`).
- Los campos de texto largo (`Valor_Texto__c`, `Frases__c`, `Comentario__c`) **no se pueden agrupar** en reportes; por eso toda elección va también en `Opcion__c` (texto corto) y, en los temas, el aspecto en `Grupo__c`.

## Comandos

```bash
sf project deploy start -o EvaTest -d force-app/main/default/objects -d force-app/main/default/customMetadata \
   -d force-app/main/default/classes -d force-app/main/default/lwc -d force-app/main/default/permissionsets
sf org assign permset -o EvaTest -n Encuesta_Calidad_Interno      # una vez por usuario (si no, no ve los campos nuevos)
sf apex run test -o EvaTest -n EncuestaServiceTest -r human -c -w 10
node --test scripts/*.test.mjs                                    # lógica pura del front
```

Los cambios del LWC solo llegan a los clientes al **republicar el sitio** (LWR). Si `sf community publish` falla, se publica con
`sf api request rest -X POST /services/data/v62.0/connect/communities/<NetworkId>/publish -b '{}'`.

## Ver el formulario en local (sin Salesforce)

```bash
npm install && npm run dev   # http://localhost:3001/
```

Apex está simulado (`preview/mocks`). Ahí vive el prototipo de diseño.

## Identidad visual

Colores y tipografía salen de `docs/Paleta/marca.py` (guía Pantone de Brivé). Regla: sin mayúsculas sostenidas; texto oscuro sobre lima, blanco sobre gris.

Decisiones, seguridad y pendientes: [docs/arquitectura.md](docs/arquitectura.md).
