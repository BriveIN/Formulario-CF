// Pruebas de la lógica pura del rediseño por pantallas. Ejecutar: node --test scripts/
import test from 'node:test';
import assert from 'node:assert/strict';
import {
    rangoDe, llenadoDeEstrella, puntajeDesdeFraccion, textoEstrellas, frasesVisibles, alternar,
    aplicarCambio, claveDeFrases, frasesDe, validarPantalla, armarEnvio, respuestaInicial, temasDeAspectosElegidos
} from '../force-app/main/default/lwc/encuestaPasosUtil/encuestaPasosUtil.js';
import { DEFINICION } from '../preview/mocks/rediseno.js';

const [objetivos, ejecutivo, siguiente, nps] = DEFINICION.pantallas;

test('cada media estrella vale un punto y el corte positivo es 4 estrellas', () => {
    assert.equal(rangoDe(0), null);
    assert.equal(rangoDe(7), 'MEJORA'); // 3,5 estrellas
    assert.equal(rangoDe(8), 'POSITIVO'); // 4 estrellas
    assert.equal(textoEstrellas(9), '4,5 de 5');
    assert.equal(textoEstrellas(4), '2 de 5');
});

test('el llenado de cada estrella sale del puntaje', () => {
    const llenos = (p) => [1, 2, 3, 4, 5].map((i) => llenadoDeEstrella(p, i));
    assert.deepEqual(llenos(0), [0, 0, 0, 0, 0]);
    assert.deepEqual(llenos(1), [0.5, 0, 0, 0, 0]);
    assert.deepEqual(llenos(7), [1, 1, 1, 0.5, 0]);
    assert.deepEqual(llenos(10), [1, 1, 1, 1, 1]);
});

test('la posición horizontal se convierte en puntaje de 1 a 10 sin salirse del rango', () => {
    assert.equal(puntajeDesdeFraccion(-0.2), 1);
    assert.equal(puntajeDesdeFraccion(0), 1);
    assert.equal(puntajeDesdeFraccion(0.09), 1);
    assert.equal(puntajeDesdeFraccion(0.11), 2);
    assert.equal(puntajeDesdeFraccion(0.5), 5);
    assert.equal(puntajeDesdeFraccion(0.99), 10);
    assert.equal(puntajeDesdeFraccion(1.4), 10);
});

test('las frases aparecen de a poco y una elegida nunca se esconde', () => {
    const f = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];
    assert.deepEqual(frasesVisibles(f, [], 3, 2), ['a', 'b', 'c']);
    assert.deepEqual(frasesVisibles(f, ['a'], 3, 2), ['a', 'b', 'c', 'd', 'e']);
    assert.deepEqual(frasesVisibles(f, ['a', 'b'], 3, 2), f);
    // se eligió una lejana y luego se quitaron las demás: sigue visible
    assert.deepEqual(frasesVisibles(f, ['e'], 3, 0), ['a', 'b', 'c', 'd', 'e']);
    // sin `inicial` se ven todas
    assert.deepEqual(frasesVisibles(f, []), f);
});

test('la opción excluyente se elige sola', () => {
    assert.deepEqual(alternar(['x', 'y'], 'ninguna', 'ninguna'), ['ninguna']);
    assert.deepEqual(alternar(['ninguna'], 'x', 'ninguna'), ['x']);
    assert.deepEqual(alternar(['x'], 'x', 'ninguna'), []);
});

test('las frases ofrecidas dependen de la respuesta', () => {
    assert.equal(frasesDe(objetivos, respuestaInicial(objetivos)).length, 0);
    assert.equal(claveDeFrases(objetivos, { valor: 'No' }), 'No');
    assert.equal(frasesDe(objetivos, { valor: 'Sí' })[0], 'Resolvió lo que compramos');
    assert.equal(frasesDe(ejecutivo, { puntaje: 9 })[0], 'Siempre disponible');
    assert.equal(frasesDe(ejecutivo, { puntaje: 6 })[0], 'Poca presencia');
    assert.equal(frasesDe(nps, { puntaje: 9 }).length, 0, 'el NPS no ofrece frases');
});

test('cambiar de grupo de frases descarta las elegidas; dentro del mismo grupo se conservan', () => {
    const r = { puntaje: 10, frases: ['Respuesta rápida'], comentario: 'hola' };
    assert.deepEqual(aplicarCambio(ejecutivo, r, { puntaje: 8 }).frases, ['Respuesta rápida']);
    const baja = aplicarCambio(ejecutivo, r, { puntaje: 5 });
    assert.deepEqual(baja.frases, []);
    assert.equal(baja.comentario, 'hola', 'el comentario no se pierde');
    assert.deepEqual(aplicarCambio(objetivos, { valor: 'Sí', frases: ['x'] }, { valor: 'No' }).frases, []);
});

test('solo se exige la calificación; frases y comentario son opcionales', () => {
    assert.match(validarPantalla(objetivos, respuestaInicial(objetivos)), /opción/);
    assert.match(validarPantalla(ejecutivo, respuestaInicial(ejecutivo)), /estrellas/);
    assert.match(validarPantalla(siguiente, respuestaInicial(siguiente)), /al menos/);
    assert.equal(validarPantalla(ejecutivo, { puntaje: 1, frases: [], comentario: '' }), '');
    assert.equal(validarPantalla(siguiente, { valores: ['x'], comentario: '' }), '');
});

test('el envío es un objeto por pantalla sin textos vacíos', () => {
    const respuestas = {
        objetivos: { valor: 'Sí', frases: ['Cumplido a tiempo'], comentario: '  ' },
        ejecutivo: { puntaje: 9, frases: [], comentario: ' Muy bien ' },
        siguiente: { valores: ['Llevar Brivé a más áreas'], comentario: '' },
        nps: { puntaje: 10, frases: [], comentario: '' }
    };
    assert.deepEqual(armarEnvio(DEFINICION.pantallas, respuestas), {
        objetivos: { valor: 'Sí', frases: ['Cumplido a tiempo'] },
        ejecutivo: { puntaje: 9, comentario: 'Muy bien' },
        siguiente: { valores: ['Llevar Brivé a más áreas'] },
        nps: { puntaje: 10 }
    });
});

// ---- Pantalla TEMAS (aspectos y sus temas) ----------------------------------------------------
const TEMAS = { codigo: 'detalles', tipo: 'TEMAS', obligatoria: false, comentario: true };

test('TEMAS: empieza vacía y al quitar un aspecto se van sus temas', () => {
    assert.deepEqual(respuestaInicial(TEMAS), { valores: [], temas: {}, comentario: '' });
    let r = aplicarCambio(TEMAS, respuestaInicial(TEMAS), { valores: ['Especialista', 'Contenido'] });
    r = aplicarCambio(TEMAS, r, { temas: { Especialista: ['Claridad'], Contenido: ['Temario', 'Estructura'] } });
    r = aplicarCambio(TEMAS, r, { valores: ['Contenido'] });
    assert.deepEqual(r.temas, { Contenido: ['Temario', 'Estructura'] });
});

test('TEMAS: los temas vacíos y los de aspectos no elegidos no se conservan', () => {
    assert.deepEqual(temasDeAspectosElegidos({ A: [], B: ['x'], C: ['y'] }, ['A', 'B']), { B: ['x'] });
    assert.deepEqual(temasDeAspectosElegidos(undefined, undefined), {});
});

test('TEMAS: opcional por omisión; si fuera obligatoria pide al menos un aspecto', () => {
    assert.equal(validarPantalla(TEMAS, respuestaInicial(TEMAS)), '');
    assert.notEqual(validarPantalla({ ...TEMAS, obligatoria: true }, respuestaInicial(TEMAS)), '');
});

test('TEMAS: el envío lleva aspectos, temas y comentario sin vacíos', () => {
    const r = { valores: ['Especialista', 'Tiempos'], temas: { Especialista: ['Claridad'], Tiempos: [], Otro: ['x'] }, comentario: ' Bien ' };
    assert.deepEqual(armarEnvio([TEMAS], { detalles: r }), {
        detalles: { valores: ['Especialista', 'Tiempos'], temas: { Especialista: ['Claridad'] }, comentario: 'Bien' }
    });
});
