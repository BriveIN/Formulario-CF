# Encuestas de calidad (Mes 3 / Mes 6)

Reemplaza los formularios de Microsoft Forms + dashboards de Power BI por un flujo completo dentro de Salesforce:
un correo con enlace único, un formulario LWC público (Experience Cloud) con los datos del cliente ya precargados,
y un objeto propio (`Encuesta_Calidad__c`) que alimenta los dashboards de NPS.

```
Programa de acompañamiento ──► Encuesta_Calidad__c (token, datos precargados)
        │                              ▲
        └─ correo PA_Mes_3 / PA_Mes_6  │  guarda respuestas
              enlace  …/encuestas/?t=<token>
                          │
                  c-encuesta-formulario ──► EncuestaController ──► EncuestaService
```

## Estado

| Pieza | Estado |
|---|---|
| Modelo de datos (`Encuesta_Calidad__c`, `Pregunta_Encuesta__mdt`) | Listo, desplegado en `bi-tests` |
| Apex (`EncuestaService`, `EncuestaController`) + 12 pruebas | Listo, 12/12 en `bi-tests` |
| LWC `encuestaFormulario` / `encuestaPregunta` / `encuestaUtil` | Listos; probados como cliente anónimo en el sitio |
| Preguntas Mes 3 | Activas (del formulario actual) |
| Preguntas Mes 6 | **Borrador inactivo**, deducido del dashboard; confirmar con el formulario real |
| Sitio de Experience Cloud (guest user) | Publicado en `bi-tests`; flujo completo probado (`/encuestas/?t=<token>`) |
| Envío del correo con el enlace (Flow o Apex) | Pendiente |
| Dashboards | Pendiente |

## Estructura

```
force-app/main/default/
├── objects/Encuesta_Calidad__c/     objeto, campos, fórmula NPS, validación
├── objects/Pregunta_Encuesta__mdt/  definición de preguntas (editable sin código)
├── customMetadata/                  preguntas de Mes 3 (activas) y Mes 6 (borrador)
├── classes/                         EncuestaService, EncuestaController, EncuestaDto, pruebas
├── lwc/encuestaFormulario/          contenedor: URL, Apex, pantallas
├── lwc/encuestaPregunta/            una pregunta (texto, opciones, escala)
├── lwc/encuestaUtil/                visibilidad y validación (lógica pura)
└── permissionsets/                  acceso de usuarios internos
sandbox-only/                        SOLO sandbox, no se despliega a producción: pestaña "Enviar encuesta de prueba"
                                     (LWC + Apex con protecciones), plantilla PA_Mes_3_Prueba y su permission set
scripts/encuestaUtil.test.mjs        pruebas de la lógica pura
docs/arquitectura.md                 decisiones, seguridad, cómo extender
```

## Comandos

```bash
sf project deploy start -o bi-tests -d force-app          # desplegar (solo sandbox)
sf project deploy start -o bi-tests -d sandbox-only       # herramienta de pruebas (NUNCA a producción)
sf org assign permset -o bi-tests -n Encuesta_Calidad_Interno   # una vez por usuario
sf apex run test -o bi-tests -n EncuestaServiceTest -r human -w 10
node --test scripts/encuestaUtil.test.mjs                 # lógica del front, sin org
```

## Ver el formulario en local (sin Salesforce)

```bash
npm install        # o enlazar node_modules de otro proyecto con las mismas dependencias
npm run dev        # http://localhost:3001/?t=listo
```

Apex y `lightning/navigation` están simulados (`preview/mocks`, `preview/stubs`). El valor de `?t=` elige el escenario:
`listo` (formulario Mes 3), `contestada`, `expirada`, `noencontrada`, `error`, `lento` (carga eterna, para ver el skeleton).
`npm test` corre las pruebas de la lógica del front.

## Identidad visual

Colores, tipografía y reglas salen de `docs/Paleta/marca.py` (guía de marca Pantone de Brivé). Los tokens `--enc-*`
están en `lwc/encuestaFormulario/encuestaFormulario.css`; ahí se cambia la apariencia. El logo es el static resource
`brive_logo`. Regla de la guía: sin mayúsculas sostenidas; texto oscuro sobre lima, blanco sobre gris.

## Tareas comunes

- **Cambiar el texto / orden / obligatoriedad de una pregunta:** editar el registro de `Pregunta_Encuesta__mdt`.
- **Agregar una pregunta:** crear el campo en `Encuesta_Calidad__c` + un registro de metadata apuntando a él.
  Si es de opción única/múltiple, las opciones salen del picklist del campo. No hace falta tocar Apex ni LWC.
- **Activar Mes 6:** confirmar preguntas y marcar `Activa__c` en los registros `M6_*`.

Detalles de diseño, seguridad y los pendientes en [docs/arquitectura.md](docs/arquitectura.md).
