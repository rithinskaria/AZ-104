import assert from 'node:assert/strict';
import test from 'node:test';
import { buildCommand, isSafeLabel } from '../src/command.js';

test('builds architecture-specific ACR commands with public, safe build arguments', () => {
  const common = { tag: 'v2', edition: 'build-two', theme: 'cyan' };
  assert.equal(
    buildCommand({ ...common, platform: 'linux/amd64' }),
    'az acr build --registry $acr --image az104/build-studio:v2 --file Dockerfile --platform linux/amd64 --build-arg LAB_EDITION=build-two --build-arg LAB_THEME=cyan .',
  );
  assert.match(buildCommand({ ...common, platform: 'linux/arm64' }), /--platform linux\/arm64/);
});

test('refuses invalid image tags, editions, architectures and themes', () => {
  const args = { tag: 'v2', edition: 'build-two', platform: 'linux/amd64', theme: 'cyan' };
  assert.equal(isSafeLabel('bad tag'), false);
  for (const change of [
    { tag: 'v2;whoami' },
    { edition: 'second build' },
    { platform: 'linux/arm/v7' },
    { theme: 'custom;command' },
  ]) {
    assert.throws(() => buildCommand({ ...args, ...change }));
  }
});
