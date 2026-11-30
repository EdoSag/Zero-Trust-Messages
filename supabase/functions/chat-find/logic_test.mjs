// Runs logic.ts under Node 22 (node --experimental-strip-types logic_test.mjs).
import assert from 'node:assert/strict';
import { createHmac, createHash } from 'node:crypto';
import { allowed, bytea, code, e164, fromBase64, hashes, peppered, sha256, toBase64 } from './logic.ts';

assert.equal(e164('+972 50-123-4567'), '+972501234567');
assert.equal(e164('050-1234567'), null);
assert.equal(e164('+0123456789'), null);
assert.equal(e164('+1234567'), null);
assert.equal(e164(42), null);
assert.ok(allowed('+972501234567', '+972'));
assert.ok(!allowed('+447700900123', '+972'));
assert.ok(allowed('+447700900123', '+972, +44'));
assert.ok(!allowed('+972501234567', 'x,+'));
assert.equal(code('123456'), '123456');
assert.equal(code('12a456'), null);
assert.equal(code(123456), null);

const h = await sha256('+972501234567');
assert.deepEqual(Buffer.from(h), createHash('sha256').update('+972501234567').digest());
const p = await peppered('pepper-pepper-pepper', h);
assert.deepEqual(Buffer.from(p), createHmac('sha256', 'pepper-pepper-pepper').update(h).digest());
assert.equal(bytea(new Uint8Array([0, 255])), '\\x00ff');
// The app sends standard base64 with padding; url-safe works too.
const std = Buffer.from(h).toString('base64');
assert.deepEqual(fromBase64(std), h);
assert.deepEqual(fromBase64(toBase64(h)), h);
assert.equal(fromBase64('***'), null);
const list = hashes([std, toBase64(h), Buffer.alloc(32, 1).toString('base64')], 200);
assert.equal(list.length, 2, 'repeats are counted once');
assert.equal(hashes([Buffer.alloc(31).toString('base64')], 200), null);
assert.equal(hashes([], 200), null);
assert.equal(hashes(Array(201).fill(std), 200), null);
assert.equal(hashes('x', 200), null);
console.log('chat-find logic: all checks passed');
