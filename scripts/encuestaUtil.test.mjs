// Pruebas de la lógica pura del formulario. Ejecutar: node --test scripts/
import test from 'node:test';
import assert from 'node:assert/strict';
import {
    codigosVisibles, validar, armarEnvio, respuestasIniciales, tituloDe
} from '../force-app/main/default/lwc/encuestaUtil/encuestaUtil.js';

const preguntas = [
    { codigo: 'Empresa', tipoRespuesta: 'Texto', soloLectura: true, obligatoria: true, valorInicial: 'Acme' },
    { codigo: 'Correo', tipoRespuesta: 'Correo', obligatoria: true, valorInicial: 'ana@acme.test' },
    { codigo: 'Cumple', tipoRespuesta: 'Opcion unica', obligatoria: true, opciones: ['Sí', 'No'] },
    { codigo: 'Impacto', tipoRespuesta: 'Texto largo', dependeDe: 'Cumple', dependeValor: 'Sí' },
    { codigo: 'Ayuda', tipoRespuesta: 'Texto largo', obligatoria: true, dependeDe: 'Cumple', dependeValor: 'No' },
    { codigo: 'Nps', tipoRespuesta: 'Escala', obligatoria: true, escalaMin: 1, escalaMax: 10 }
];

test('precarga valores iniciales y listas vacías para opción múltiple', () => {
    const r = respuestasIniciales([...preguntas, { codigo: 'Temas', tipoRespuesta: 'Opcion multiple', valorInicial: 'Clima;Otra' }]);
    assert.equal(r.Empresa, 'Acme');
    assert.equal(r.Cumple, '');
    assert.deepEqual(r.Temas, ['Clima', 'Otra']);
});

test('la rama Sí/No decide qué pregunta se ve', () => {
    assert.deepEqual([...codigosVisibles(preguntas, { Cumple: 'Sí' })].sort(), ['Correo', 'Cumple', 'Empresa', 'Impacto', 'Nps']);
    assert.ok(codigosVisibles(preguntas, { Cumple: 'No' }).has('Ayuda'));
    assert.ok(!codigosVisibles(preguntas, { Cumple: '' }).has('Impacto'));
});

test('una pregunta cuyo padre está oculto también se oculta', () => {
    const encadenadas = [
        { codigo: 'A', tipoRespuesta: 'Opcion unica' },
        { codigo: 'B', tipoRespuesta: 'Opcion unica', dependeDe: 'A', dependeValor: 'x' },
        { codigo: 'C', tipoRespuesta: 'Texto', dependeDe: 'B', dependeValor: 'y' }
    ];
    assert.ok(!codigosVisibles(encadenadas, { A: 'otro', B: 'y' }).has('C'));
});

test('valida solo obligatorias visibles y editables', () => {
    const e = validar(preguntas, { Empresa: '', Correo: 'mal', Cumple: 'Sí', Nps: '' });
    assert.deepEqual(Object.keys(e).sort(), ['Correo', 'Nps']); // Empresa es solo lectura; Ayuda está oculta
});

test('el envío excluye solo lectura y ocultas, y convierte la escala a número', () => {
    const envio = armarEnvio(preguntas, { Empresa: 'Acme', Correo: 'ana@acme.test', Cumple: 'Sí', Impacto: 'bien', Ayuda: 'no va', Nps: '9' });
    assert.deepEqual(envio, { Correo: 'ana@acme.test', Cumple: 'Sí', Impacto: 'bien', Nps: 9 });
});

test('título del encabezado', () => {
    assert.deepEqual(tituloDe('Mes 3'), { mes: 'Mes 3', subtitulo: 'Cumplimiento de objetivos' });
});
