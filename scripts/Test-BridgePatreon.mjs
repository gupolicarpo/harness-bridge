import assert from 'node:assert/strict';
import test from 'node:test';
import { readPatreon } from '../app/Bridge Patreon.mjs';

const member = (full_name, last_charge_status, date) => ({ attributes: {
  full_name, last_charge_status, last_charge_date: date, pledge_relationship_start: date, email: 'not-requested@example.invalid',
} });

test('lists and reads the selected campaign with only fixed Patreon GET requests', async () => {
  const calls = [];
  const get = async (target, options) => {
    const url = new URL(target);
    calls.push(url.pathname);
    assert.equal(url.origin, 'https://www.patreon.com');
    assert.equal(options.method, 'GET');
    assert.equal(options.redirect, 'error');
    assert.equal(options.headers.Authorization, 'Bearer synthetic-token');

    if (url.pathname.endsWith('/campaigns')) {
      return Response.json({ data: [{ id: '123', attributes: { creation_name: 'Fixture' } }] });
    }
    if (url.pathname.endsWith('/members')) {
      assert.equal(url.searchParams.get('fields[member]').includes('email'), false);
      if (url.searchParams.get('page[cursor]')) {
        return Response.json({ data: [member('New Member', 'Declined', '2026-03-01T10:00:00Z')] });
      }
      return Response.json({
        data: [member('Prior Member', 'Paid', '2026-02-01T10:00:00Z'), member('Free Member', null, null)],
        meta: { pagination: { cursors: { next: 'a/+= [cursor]' } } },
        links: { next: 'https://unrelated.example.invalid/path' },
      });
    }
    assert.equal(url.searchParams.get('fields[post]'), 'title,published_at');
    return Response.json({ data: [
      { attributes: { title: 'Unpublished Draft', published_at: null } },
      { attributes: { title: 'Published Post', published_at: '2026-04-04T10:00:00Z', content: 'unused' } },
    ] });
  };

  const token = 'synthetic-token';
  assert.deepEqual(await readPatreon({ action: 'campaigns', token }, get), { campaigns: [{ id: '123', title: 'Fixture' }] });
  const result = await readPatreon({ action: 'snapshot', token, campaignId: '123' }, get);
  assert.equal(result.memberCount, 3);
  assert.deepEqual(result.chargeCounts, [['', 1], ['Declined', 1], ['Paid', 1]]);
  assert.deepEqual(result.recentMembers.map(row => row.name), ['New Member', 'Prior Member']);
  assert.deepEqual(result.recentCharges.map(row => row.charge), ['Declined', 'Paid']);
  assert.deepEqual(result.recentPosts, [{ title: 'Published Post', published: '2026-04-04T10:00:00Z' }]);
  assert.equal(JSON.stringify(result).includes('example.invalid'), false);
  assert.deepEqual(calls, [
    '/api/oauth2/v2/campaigns', '/api/oauth2/v2/campaigns/123/members',
    '/api/oauth2/v2/campaigns/123/posts', '/api/oauth2/v2/campaigns/123/members',
  ]);
});

test('rejects invalid credentials, campaign IDs, rate limiting, and repeated cursors', async () => {
  const query = { action: 'campaigns', token: 'synthetic-token' };
  const makeResponse = status => async () => new Response(null, { status });
  const unexpected = () => assert.fail('Unexpected outbound request');
  await assert.rejects(readPatreon({ ...query, token: 'invalid\nheader' }, unexpected), /patreon-auth/);
  await assert.rejects(readPatreon({ ...query, action: 'snapshot', campaignId: '../outside' }, unexpected), /patreon-campaign/);
  await assert.rejects(readPatreon(query, makeResponse(401)), /patreon-auth/);
  await assert.rejects(readPatreon(query, makeResponse(429)), /patreon-limit/);
  await assert.rejects(readPatreon({ ...query, action: 'snapshot', campaignId: '123' }, makeResponse(403)), /patreon-(members|posts)-forbidden/);
  await assert.rejects(readPatreon(query, async () => Response.json({
    data: [], meta: { pagination: { cursors: { next: 'repeat' } } },
  })), /patreon-unavailable/);
});

test('counts all dated memberships in the week using only the members permission', async () => {
  const starts = [
    '2026-12-13T22:59:59Z', '2026-12-13T23:00:00Z',
    ...Array(14).fill('2026-12-16T12:00:00Z'),
    '2026-12-17T17:00:01Z', null,
  ];
  let pages = 0;
  const result = await readPatreon({
    action: 'members-since', token: 'synthetic-token', campaignId: '123',
    since: '2026-12-14T00:00:00+01:00', until: '2026-12-17T18:00:00+01:00',
  }, async target => {
    const url = new URL(target);
    assert.match(url.pathname, /\/campaigns\/123\/members$/);
    assert.equal(url.searchParams.get('fields[member]'), 'pledge_relationship_start');
    const first = pages++ === 0;
    return Response.json({
      data: (first ? starts.slice(0, 10) : starts.slice(10)).map(date => ({ attributes: { pledge_relationship_start: date } })),
      ...(first ? { meta: { pagination: { cursors: { next: 'page-two' } } } } : {}),
    });
  });
  assert.equal(pages, 2);
  assert.deepEqual(result, { startedCount: 15, undatedCount: 1 });
});

test('counts distinct members with dated cancellation events across pages', async () => {
  const query = {
    action: 'cancellations-since', token: 'synthetic-token', campaignId: '123',
    since: '2026-12-14T00:00:00+01:00', until: '2026-12-17T18:00:00+01:00',
  };
  const member = (id, links) => ({
    id, relationships: { pledge_history: { data: links.map(id => ({ id, type: 'pledge-event' })) } },
  });
  const event = (id, date, type = 'pledge_delete') => ({ id, type: 'pledge-event', attributes: { type, date } });
  const matched = event('1', '2026-12-13T23:00:00Z');
  const valid = event('2', '2026-12-15T00:00:00Z');
  const count = await readPatreon(query, async target => {
    const url = new URL(target);
    assert.equal(url.searchParams.get('include'), 'pledge_history');
    assert.equal(url.searchParams.get('fields[pledge-event]'), 'type,date');
    if (url.searchParams.has('page[cursor]')) {
      return Response.json({ data: [member('same', ['1']), member('second', ['2'])], included: [matched, valid] });
    }
    return Response.json({
      data: [member('same', ['1', '2']), member('excluded', ['3', '4'])],
      included: [matched, valid, event('3', '2026-12-13T22:59:59Z'), event('4', '2026-12-15T00:00:00Z', 'pledge_downgrade')],
      meta: { pagination: { cursors: { next: 'next-page' } } },
    });
  });
  assert.deepEqual(count, { cancelledCount: 2 });
  await assert.rejects(readPatreon(query, async () => Response.json({
    data: [member('missing-history', ['4'])],
  })), /patreon-history-unavailable/);
});
