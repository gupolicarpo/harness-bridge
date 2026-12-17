import assert from 'node:assert/strict';
import test from 'node:test';
import { discordTargets, inspectDiscordChannel } from '../app/Bridge Discord Review.mjs';

const server = '111111111111111111';
const general = '222222222222222222';
const help = '333333333333333333';
const author = '444444444444444444';
const message = '555555555555555555';
const first = 'Pode conferir a mensagem do usuario exampl no support channel?';

test('a username correction keeps the channel from the preceding request', () => {
  assert.deepEqual(discordTargets(first), { channel: 'support', author: 'exampl' });
  assert.deepEqual(discordTargets('Example 42 o nome do usuario', [first]),
    { channel: 'support', author: 'Example 42' });
  assert.deepEqual(discordTargets('Analise o usuário "Example 42" no #support'),
    { channel: 'support', author: 'Example 42' });
});

test('replays the logged retry and reference to the same channel', () => {
  const correction = 'Example 42 o nome do usuario';
  const retry = 'busque de novo';
  const change = 'E o canal Support na área geral?';
  assert.deepEqual(discordTargets(retry, [correction, first]), { channel: 'support', author: 'Example 42' });
  assert.deepEqual(discordTargets('Nesse canal preciso que você explique como abrir um chamado.',
    [change, retry, correction, first]), { channel: 'Support', author: undefined });
  assert.deepEqual(discordTargets('busque novamente no #general', [correction, first]),
    { channel: 'general', author: undefined });
});

test('scopes Discord search to the resolved channel and author and verifies the returned excerpts', async () => {
  const match = { id: message, channel_id: help, author: { id: author, username: 'example42' }, content: 'Example' };
  const read = async (action, args) => {
    switch (action) {
      case 'channel':
        assert.equal(args.channel_id, general);
        return { guild_id: server, name: 'General' };
      case 'channels':
        return [{ id: help, name: '🆘│𝐒𝐮𝐩𝐩𝐨𝐫𝐭', type: 0 }];
      case 'members':
        return [{ user: match.author }];
      case 'search':
        assert.deepEqual(args.channel_id, [help]);
        assert.deepEqual(args.author_id, [author]);
        return { messages: [[match, { ...match, channel_id: general }, { ...match, author: { id: general } }]] };
      default:
        assert.fail(action);
    }
  };
  const result = await inspectDiscordChannel(read, general, {
    includeText: true,
    question: 'Example 42 o nome do usuario',
    previous: [first],
  });
  assert.equal(result.channel, help);
  assert.equal(result.mode, 'search');
  assert.equal(result.reviewed, 1);
  assert.equal(result.excerpts[0].author, 'example42');
  assert.equal(result.excerpts[0].link, 'https://discord.com/channels/' + server + '/' + help + '/' + message);
});

test('fails a named channel lookup instead of using the default channel', async () => {
  const read = async action => {
    if (action === 'channel') return { guild_id: server, name: 'General' };
    if (action === 'channels') return [{ id: general, type: 0, name: 'General' }];
    assert.fail(action);
  };
  await assert.rejects(inspectDiscordChannel(read, general, { includeText: true, question: 'Cheque #support' }),
    { message: 'discord-channel-not-found' });
});
