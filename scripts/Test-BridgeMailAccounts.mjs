import assert from 'node:assert/strict';
import test from 'node:test';
import { searchConnectedGmail } from '../app/Bridge Composio Connect.mjs';

test('searches each distinct active private Gmail mailbox and keeps results tied to it', async () => {
  const identities = new Map([
    ['primary', 'personal@example.test'], ['duplicate', 'PERSONAL@example.test'],
    ['work', 'work@example.test'], ['studio', 'studio@example.test'],
    ['project', 'project@example.test'],
  ]);
  const accounts = [...identities.keys()].map(id => ({ id, status: 'active', account_type: 'PRIVATE' }));
  accounts.push({ id: 'pending', status: 'initiated', account_type: 'PRIVATE' },
    { id: 'shared', status: 'active', account_type: 'SHARED' });
  const calls = [];
  const client = {
    async callTool({ name, arguments: args }) {
      assert.equal(name, 'COMPOSIO_MULTI_EXECUTE_TOOL');
      assert.equal(args.sync_response_to_workbench, false);
      assert.equal(args.tools.length, 1);
      const { tool_slug: tool, account, arguments: input } = args.tools[0];
      assert(identities.has(account), 'must never read an inactive or shared connection');
      calls.push({ account, tool });
      let data;
      if (tool === 'GMAIL_GET_PROFILE') {
        data = { emailAddress: identities.get(account) };
      } else {
        assert.equal(tool, 'GMAIL_FETCH_EMAILS');
        assert.equal(input.user_id, 'me');
        assert.equal(input.query, 'subject:"example subject"');
        assert.equal(input.include_payload, false);
        assert.equal(input.verbose, false);
        data = { messages: [{ messageId: account + '-message', subject: account, messageTimestamp: '2026-01-01T12:00:00Z' }] };
      }
      return { structuredContent: { data: { results: [{ response: { successful: true, data } }] } } };
    },
  };
  const result = await searchConnectedGmail(client, { results: { gmail: { accounts } } }, 'primary', 'example subject');
  assert.deepEqual(result.mailboxes.map(box => [box.mailbox, box.messages[0].subject]), [
    ['personal@example.test', 'primary'], ['work@example.test', 'work'],
    ['studio@example.test', 'studio'], ['project@example.test', 'project'],
  ]);
  assert.equal(result.mailboxes[0].messages[0].id, 'primary-message');
  assert.equal(result.mailboxes[1].messages[0].id, undefined);
  assert.deepEqual(calls.filter(call => call.tool === 'GMAIL_FETCH_EMAILS').map(call => call.account),
    ['primary', 'work', 'studio', 'project']);
});
