import { pathToFileURL } from 'node:url';

const api = 'https://www.patreon.com/api/oauth2/v2/';
const reportLimit = 12;

function dateValue(value) {
  return Date.parse(value) || 0;
}

export async function readPatreon({ action, token, campaignId, since, until }, request = fetch) {
  if (!token || typeof token !== 'string' || /[\s\r\n]/.test(token)) throw new Error('patreon-auth');
  const signal = AbortSignal.timeout(45_000);

  async function list(path, fields, onPage) {
    const url = new URL(path, api);
    url.search = new URLSearchParams({ ...fields, 'page[count]': '100' });
    const pages = [];
    const cursors = new Set();
    while (true) {
      // Only a cursor is taken from the response. The credential always goes to the same API host.
      const response = await request(url.toString(), {
        method: 'GET', redirect: 'error', signal,
        headers: { Authorization: 'Bearer ' + token, Accept: 'application/json' },
      });
      if (response.status === 403 && /\/(members|posts)$/.test(path)) {
        throw new Error('patreon-' + path.split('/').at(-1) + '-forbidden');
      }
      if ([401, 403].includes(response.status)) throw new Error('patreon-auth');
      if (response.status === 429) throw new Error('patreon-limit');
      if (!response.ok) throw new Error('patreon-unavailable');
      const body = await response.json();
      if (!Array.isArray(body.data)) throw new Error('patreon-unavailable');
      if (onPage) onPage(body);
      else pages.push(...body.data);
      const next = body.meta?.pagination?.cursors?.next;
      if (!next) return pages;
      if (cursors.has(next)) throw new Error('patreon-unavailable');
      cursors.add(next);
      url.searchParams.set('page[cursor]', next);
    }
  }

  if (action === 'campaigns') {
    const campaigns = await list('campaigns', { 'fields[campaign]': 'creation_name' });
    return { campaigns: campaigns.filter(({ id }) => /^\d+$/.test(id)).map(({ id, attributes }) => ({
      id, title: attributes?.creation_name || id,
    })) };
  }

  if (!['snapshot', 'members-since', 'cancellations-since'].includes(action) || !/^\d+$/.test(campaignId)) throw new Error('patreon-campaign');
  const path = 'campaigns/' + campaignId;
  if (action !== 'snapshot') {
    const start = Date.parse(since);
    const end = Date.parse(until);
    if (!Number.isFinite(start) || !Number.isFinite(end) || start > end) throw new Error('patreon-unavailable');
    if (action === 'cancellations-since') {
      const cancelledMembers = new Set();
      await list(path + '/members', { include: 'pledge_history', 'fields[pledge-event]': 'type,date' }, body => {
        const events = new Map((body.included ?? [])
          .filter(event => event.type === 'pledge-event').map(event => [event.id, event.attributes]));
        for (const member of body.data) {
          const history = member.relationships?.pledge_history?.data;
          if (!member.id || !Array.isArray(history)) throw new Error('patreon-history-unavailable');
          for (const link of history) {
            const event = events.get(link.id);
            if (!event?.type) throw new Error('patreon-history-unavailable');
            if (event.type !== 'pledge_delete') continue;
            const date = Date.parse(event.date);
            if (!Number.isFinite(date)) throw new Error('patreon-history-unavailable');
            if (date >= start && date <= end) cancelledMembers.add(member.id);
          }
        }
      });
      return { cancelledCount: cancelledMembers.size };
    }
    const members = await list(path + '/members', { 'fields[member]': 'pledge_relationship_start' });
    const dates = members.map(({ attributes }) => Date.parse(attributes?.pledge_relationship_start));
    return {
      startedCount: dates.filter(date => date >= start && date <= end).length,
      undatedCount: dates.filter(date => !Number.isFinite(date)).length,
    };
  }
  const [members, posts] = await Promise.all([
    list(path + '/members', { 'fields[member]': 'full_name,patron_status,pledge_relationship_start,last_charge_date,last_charge_status' }),
    list(path + '/posts', { 'fields[post]': 'title,published_at' }),
  ]);
  const people = members.map(({ attributes: member }) => ({
    name: member?.full_name || '',
    started: member?.pledge_relationship_start || '',
    membership: member?.patron_status || '',
    charge: member?.last_charge_status || '',
    chargedAt: member?.last_charge_date || '',
  }));
  const counts = new Map();
  for (const { charge } of people) counts.set(charge, (counts.get(charge) || 0) + 1);
  return {
    memberCount: people.length,
    chargeCounts: [...counts].sort(([first], [second]) => first.localeCompare(second)),
    recentMembers: people.filter(member => dateValue(member.started))
      .sort((a, b) => dateValue(b.started) - dateValue(a.started)).slice(0, reportLimit),
    recentCharges: people.filter(member => dateValue(member.chargedAt))
      .sort((a, b) => dateValue(b.chargedAt) - dateValue(a.chargedAt)).slice(0, reportLimit),
    recentPosts: posts.map(({ attributes: post }) => ({ title: post?.title || '', published: post?.published_at || '' }))
      .filter(post => dateValue(post.published)).sort((a, b) => dateValue(b.published) - dateValue(a.published)).slice(0, reportLimit),
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    let input = '';
    for await (const chunk of process.stdin.setEncoding('utf8')) input += chunk;
    console.log(JSON.stringify(await readPatreon(JSON.parse(input))));
  } catch (error) {
    const known = ['patreon-auth', 'patreon-limit', 'patreon-campaign', 'patreon-members-forbidden', 'patreon-posts-forbidden', 'patreon-history-unavailable'];
    console.log(JSON.stringify({ error: known.includes(error.message) ? error.message : 'patreon-unavailable' }));
    process.exitCode = 1;
  }
}
